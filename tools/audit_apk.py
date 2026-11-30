#!/usr/bin/env python3
"""
Gemnium Compiled APK Gatekeeper
Inspects the built APK (native .so libraries, DEX class/package namespaces,
and embedded network URLs) and halts release export if unreviewed binaries
or phone-home endpoints appear.
"""

import argparse
import hashlib
import re
import struct
import sys
import zipfile
from pathlib import Path

URL_RE = re.compile(rb"(?:https?|wss?)://[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]{6,}")

IGNORED_URL_PREFIXES = (
    "http://www.w3.org/",
    "https://www.w3.org/",
    "http://schemas.android.com/",
    "https://schemas.android.com/",
    "http://schemas.xmlsoap.org/",
    "https://schemas.xmlsoap.org/",
    "http://ns.adobe.com/",
    "https://ns.adobe.com/",
    "http://purl.org/",
    "https://purl.org/",
    "http://localhost",
    "https://localhost",
    "http://127.0.0.1",
    "https://127.0.0.1",
    "http://example.com",
    "https://example.com",
    "http://example.org",
    "https://example.org",
)

SUSPICIOUS_DOMAINS = (
    "googleapis.com",
    "google.com",
    "gstatic.com",
    "googleusercontent.com",
    "googlevideo.com",
    "gvt1.com",
    "gvt2.com",
    "firebase",
    "crashlytics",
    "app-measurement.com",
    "doubleclick.net",
    "google-analytics.com",
)


def read_uleb128(buf: bytes, offset: int) -> tuple[int, int]:
    result = 0
    shift = 0
    while offset < len(buf):
        b = buf[offset]
        offset += 1
        result |= (b & 0x7F) << shift
        if (b & 0x80) == 0:
            break
        shift += 7
    return result, offset


def parse_dex_strings(dex_bytes: bytes) -> list[str]:
    """Extract all strings from a Dalvik .dex string_ids table using stdlib only."""
    if len(dex_bytes) < 0x70 or not dex_bytes.startswith(b"dex\n"):
        return []

    string_ids_size, string_ids_off = struct.unpack_from("<II", dex_bytes, 0x38)
    strings: list[str] = []

    for i in range(string_ids_size):
        entry_off = string_ids_off + i * 4
        if entry_off + 4 > len(dex_bytes):
            break
        (str_data_off,) = struct.unpack_from("<I", dex_bytes, entry_off)
        if str_data_off >= len(dex_bytes):
            continue
        _, pos = read_uleb128(dex_bytes, str_data_off)
        end = dex_bytes.find(b"\x00", pos)
        if end == -1:
            continue
        s = dex_bytes[pos:end].decode("utf-8", errors="ignore")
        if s:
            strings.append(s)

    return strings


def clean_url(url: str) -> str:
    return url.rstrip(".,;:)]}>\"'\\")


def is_ignored_url(url: str) -> bool:
    return len(url) < 10 or url.startswith(IGNORED_URL_PREFIXES)


def inspect_apk(apk_path: Path) -> tuple[dict[str, tuple[str, int]], set[str], dict[str, set[str]]]:
    native_libs: dict[str, tuple[str, int]] = {}
    dex_packages: set[str] = set()
    url_sources: dict[str, set[str]] = {}

    with zipfile.ZipFile(apk_path, "r") as zf:
        for info in zf.infolist():
            name = info.filename
            data = zf.read(name)

            if name.endswith(".so"):
                digest = hashlib.sha256(data).hexdigest()
                native_libs[name] = (digest, info.file_size)
                for match in URL_RE.finditer(data):
                    url = clean_url(match.group(0).decode("ascii", errors="ignore"))
                    if not is_ignored_url(url):
                        url_sources.setdefault(url, set()).add(name)

            elif name.startswith("classes") and name.endswith(".dex"):
                for s in parse_dex_strings(data):
                    if s.startswith("L") and s.endswith(";") and "/" in s:
                        pkg_parts = s[1:-1].split("/")[:-1]
                        if pkg_parts:
                            prefix = ".".join(pkg_parts[:4])
                            dex_packages.add(prefix)
                    if "://" in s:
                        for match in URL_RE.finditer(s.encode("utf-8", errors="ignore")):
                            url = clean_url(match.group(0).decode("ascii", errors="ignore"))
                            if not is_ignored_url(url):
                                url_sources.setdefault(url, set()).add(name)

            elif name.endswith((".xml", ".json", ".js", ".html", ".properties")):
                for match in URL_RE.finditer(data):
                    url = clean_url(match.group(0).decode("ascii", errors="ignore"))
                    if not is_ignored_url(url):
                        url_sources.setdefault(url, set()).add(name)

    return native_libs, dex_packages, url_sources


def write_baseline(
    baseline_path: Path,
    native_libs: dict[str, tuple[str, int]],
    dex_packages: set[str],
    url_sources: dict[str, set[str]],
) -> None:
    lines = [
        "# Gemnium Compiled APK Security Baseline",
        "# Tracks native .so libraries, DEX package namespaces, and embedded URLs inside the built APK.",
    ]
    for lib in sorted(native_libs):
        digest, size = native_libs[lib]
        lines.append(f"LIB\t{lib}\t{digest}\t{size}")
    for pkg in sorted(dex_packages):
        lines.append(f"PKG\t{pkg}")
    for url in sorted(url_sources):
        lines.append(f"URL\t{url}")
    baseline_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def load_baseline(baseline_path: Path) -> tuple[dict[str, tuple[str, int]], set[str], set[str]]:
    libs: dict[str, tuple[str, int]] = {}
    pkgs: set[str] = set()
    urls: set[str] = set()

    for raw in baseline_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        kind = parts[0]
        if kind == "LIB" and len(parts) == 4:
            libs[parts[1]] = (parts[2], int(parts[3]))
        elif kind == "PKG" and len(parts) == 2:
            pkgs.add(parts[1])
        elif kind == "URL" and len(parts) == 2:
            urls.add(parts[1])

    return libs, pkgs, urls


def print_apk_runbook(
    script_path: Path,
    apk_path: Path,
    baseline_path: Path,
    repo_dir: Path,
) -> None:
    src_dir = repo_dir / "chromium" / "src"
    update_cmd = f"python3 {script_path} {apk_path} --baseline {baseline_path} --update"
    msg = f"""
================================================================================
GEMNIUM COMPILED APK AUDIT GUIDE (HOW TO ACCEPT OR REJECT APK ADDITIONS)
================================================================================
HALTED: The compiled APK contains new native binaries, Java/Kotlin packages,
        or embedded URLs that were not present in {baseline_path.name}.
        Release export to {repo_dir}/releases/ was blocked.

1. HOW TO TRACE & REJECT UNWANTED ADDITIONS:
   - If a [NEW .SO] appeared:
       Find which GN target built or bundled it inside {src_dir}:
         cd {src_dir} && gn path out/Release //chrome/android:chrome_public_apk <target>
   - If a [NEW PKG] (e.g. com.google.android.gms.*) appeared:
       Grep for that package path in {src_dir}/third_party/android_deps/ or
       {src_dir}/chrome/android/ to locate the Java/AAR dependency pulling it in.
   - If a [NEW URL] appeared inside libchrome.so or classes*.dex:
       Search for the domain in {src_dir} (note: it may have come from a prebuilt
       .aar/.jar blob if audit_endpoints.py did not catch it in source text).
   - Strip the dependency or endpoint via a patch in {repo_dir}/patches/ and
     re-run {repo_dir}/build_gemnium.sh.

2. HOW TO ACCEPT LEGITIMATE APK ADDITIONS (UPSTREAM REFACTORS / SAFE UPDATES):
   - If you reviewed the additions above and confirmed they are harmless, update
     {baseline_path.name} and commit it to git:
       {update_cmd}
       cd {repo_dir} && git add {baseline_path.name} && git commit -m "Update APK baseline"
   - Then re-run {repo_dir}/build_gemnium.sh (ccache is warm, so export takes seconds).
================================================================================
"""
    print(msg, file=sys.stderr)


def main() -> int:
    parser = argparse.ArgumentParser(description="Audit compiled Gemnium APK for new blobs/URLs.")
    parser.add_argument("apk_path", type=Path, help="Path to built ChromePublic.apk")
    parser.add_argument(
        "--baseline",
        type=Path,
        default=Path("apk_baseline.txt"),
        help="Path to tracked APK baseline (default: apk_baseline.txt)",
    )
    parser.add_argument(
        "--update",
        action="store_true",
        help="Update apk_baseline.txt with current APK contents",
    )
    args = parser.parse_args()

    apk_path = args.apk_path.resolve()
    baseline_path = args.baseline.resolve()
    script_path = Path(__file__).resolve()
    repo_dir = baseline_path.parent

    if not apk_path.is_file():
        print(f"[!] APK not found: {apk_path}", file=sys.stderr)
        return 2

    print(f"[*] Inspecting compiled APK: {apk_path} ...")
    native_libs, dex_packages, url_sources = inspect_apk(apk_path)
    print(
        f"[*] APK contains {len(native_libs)} native .so lib(s), "
        f"{len(dex_packages)} DEX package prefix(es), and {len(url_sources)} embedded URL(s)."
    )

    if args.update or not baseline_path.exists():
        write_baseline(baseline_path, native_libs, dex_packages, url_sources)
        print(f"[+] APK baseline written to {baseline_path}.")
        return 0

    base_libs, base_pkgs, base_urls = load_baseline(baseline_path)

    new_libs = [lib for lib in sorted(native_libs) if lib not in base_libs]
    new_pkgs = [pkg for pkg in sorted(dex_packages) if pkg not in base_pkgs]
    new_urls = [url for url in sorted(url_sources) if url not in base_urls]

    if new_libs or new_pkgs or new_urls:
        print(
            f"\n[!] APK SECURITY AUDIT FAILED — {len(new_libs)} new .so lib(s), "
            f"{len(new_pkgs)} new DEX package(s), and {len(new_urls)} new embedded URL(s) detected:\n",
            file=sys.stderr,
        )

        for lib in new_libs:
            digest, size = native_libs[lib]
            print(f"  [NEW .SO]  {lib} ({size:,} bytes, sha256={digest[:16]}...)", file=sys.stderr)

        for pkg in new_pkgs:
            flag = " <-- GOOGLE/TELEMETRY" if ("google" in pkg or "firebase" in pkg) else ""
            print(f"  [NEW PKG]  {pkg}{flag}", file=sys.stderr)

        for url in new_urls:
            where = ", ".join(sorted(url_sources[url]))
            flag = " <-- TELEMETRY DOMAIN" if any(d in url.lower() for d in SUSPICIOUS_DOMAINS) else ""
            print(f"  [NEW URL]  {url}{flag}\n             inside: {where}", file=sys.stderr)

        print_apk_runbook(script_path, apk_path, baseline_path, repo_dir)
        return 1

    print("[+] APK audit passed: 0 new native libraries, DEX packages, or embedded URLs.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
