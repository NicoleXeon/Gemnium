#!/usr/bin/env python3
"""
Gemnium Source Endpoint Catalog & Build Gatekeeper
Extracts live network URLs from Chromium source files (ignoring comments and
test trees by default) and halts the build if any uncatalogued endpoint appears.
"""

import argparse
import os
import re
import sys
import time
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SKIP_DIRS = {
    ".git",
    "out",
}

TEST_DIR_NAMES = {
    "test",
    "tests",
    "testing",
    "testdata",
    "unittests",
    "browsertests",
    "perf_tests",
    "fuzzers",
}

SCANNABLE_EXTENSIONS = {
    ".c",
    ".cc",
    ".cpp",
    ".cxx",
    ".gn",
    ".gni",
    ".grd",
    ".grdp",
    ".h",
    ".hh",
    ".hpp",
    ".html",
    ".java",
    ".js",
    ".json",
    ".kt",
    ".m",
    ".mm",
    ".mojo",
    ".mojom",
    ".proto",
    ".py",
    ".ts",
    ".xml",
}

URL_PATTERN = re.compile(
    r"""(?P<url>(?:https?|wss?)://[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]+)"""
)

C_STYLE_STRIP = re.compile(
    r"""
    (?P<string>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
    |(?P<comment>/\*[\s\S]*?\*/|//[^\r\n]*)
    """,
    re.VERBOSE,
)

HASH_STYLE_STRIP = re.compile(
    r"""
    (?P<string>\"\"\"[\s\S]*?\"\"\"|'''[\s\S]*?'''|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
    |(?P<comment>\#[^\r\n]*)
    """,
    re.VERBOSE,
)

XML_STYLE_STRIP = re.compile(r"<!--[\s\S]*?-->")

IGNORED_PREFIXES = (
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


class ProgressBar:
    def __init__(self, total: int, label: str = "Scanning") -> None:
        self.total = max(total, 1)
        self.label = label
        self.is_tty = sys.stderr.isatty()
        self.start_time = time.monotonic()
        self.last_draw = 0.0
        self.last_pct_bucket = -1

    def update(self, current: int, extra: str = "") -> None:
        now = time.monotonic()
        done = current >= self.total
        if not done and (now - self.last_draw) < 0.08:
            return
        self.last_draw = now

        pct = min(100.0, (current / self.total) * 100.0)
        elapsed = max(now - self.start_time, 1e-6)
        rate = int(current / elapsed)

        if self.is_tty:
            width = 28
            filled = int(width * current // self.total)
            bar = "█" * filled + "░" * (width - filled)
            suffix = f" | {extra}" if extra else ""
            sys.stderr.write(
                f"\r    {self.label}: [{bar}] {pct:5.1f}% ({current:,}/{self.total:,}) {rate:,}/s{suffix}\033[K"
            )
            if done:
                sys.stderr.write("\n")
            sys.stderr.flush()
        else:
            bucket = int(pct // 10)
            if bucket > self.last_pct_bucket or done:
                self.last_pct_bucket = bucket
                suffix = f" ({extra})" if extra else ""
                sys.stderr.write(
                    f"    {self.label}: {pct:5.1f}% ({current:,}/{self.total:,}){suffix}\n"
                )
                sys.stderr.flush()


def strip_comments(text: str, suffix: str) -> str:
    if suffix in {".py", ".gn", ".gni"}:
        return HASH_STYLE_STRIP.sub(
            lambda m: m.group("string") if m.group("string") else "",
            text,
        )
    if suffix in {".xml", ".html", ".grd", ".grdp"}:
        return XML_STYLE_STRIP.sub("", text)
    return C_STYLE_STRIP.sub(
        lambda m: m.group("string") if m.group("string") else "",
        text,
    )


def normalize_url(raw_url: str) -> str:
    return raw_url.rstrip(".,;:)]}>\"'\\")


def scan_file(args: tuple[Path, Path]) -> list[tuple[str, str]]:
    file_path, root = args
    suffix = file_path.suffix.lower()
    rel_path = file_path.relative_to(root).as_posix()

    try:
        raw_text = file_path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return []

    if "://" not in raw_text:
        return []

    cleaned = strip_comments(raw_text, suffix)
    hits: list[tuple[str, str]] = []

    for line_no, line in enumerate(cleaned.splitlines(), start=1):
        if "://" not in line:
            continue
        for match in URL_PATTERN.finditer(line):
            url = normalize_url(match.group("url"))
            if len(url) < 10:
                continue
            if url.startswith(IGNORED_PREFIXES):
                continue
            hits.append((url, f"{rel_path}:{line_no}"))

    return hits


def collect_files(root: Path, include_tests: bool) -> list[tuple[Path, Path]]:
    files: list[tuple[Path, Path]] = []
    is_tty = sys.stderr.isatty()
    spinner = "|/-\\"
    step = 0
    last_draw = 0.0

    for dirpath, dirnames, filenames in os.walk(root):
        if include_tests:
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        else:
            dirnames[:] = [
                d
                for d in dirnames
                if d not in SKIP_DIRS and d.lower() not in TEST_DIR_NAMES
            ]
        base = Path(dirpath)
        for name in filenames:
            p = base / name
            if p.suffix.lower() in SCANNABLE_EXTENSIONS:
                files.append((p, root))

        now = time.monotonic()
        if is_tty and (now - last_draw) >= 0.1:
            last_draw = now
            sys.stderr.write(
                f"\r    Indexing sources {spinner[step % 4]} {len(files):,} files queued...\033[K"
            )
            sys.stderr.flush()
            step += 1

    if is_tty:
        sys.stderr.write(f"\r    Indexed {len(files):,} scannable source files.\033[K\n")
        sys.stderr.flush()

    return files


def load_catalog(catalog_path: Path) -> set[str]:
    urls: set[str] = set()
    if not catalog_path.exists():
        return urls
    for raw_line in catalog_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        urls.add(line)
    return urls


def write_catalog(catalog_path: Path, urls: list[str]) -> None:
    header = [
        "# Gemnium Source Endpoint Catalog",
        "# Auto-generated by tools/audit_endpoints.py after patch application.",
        "# Any new URL appearing in future Chromium releases will halt the build.",
    ]
    catalog_path.write_text("\n".join(header + urls) + "\n", encoding="utf-8")


def write_detail_report(detail_path: Path, url_locations: dict[str, list[str]]) -> None:
    lines = [
        "# Gemnium Endpoint Location Map (URL -> file:line)",
    ]
    for url in sorted(url_locations):
        locs = url_locations[url]
        sample = ", ".join(locs[:5])
        extra = f" (+{len(locs) - 5} more)" if len(locs) > 5 else ""
        lines.append(f"{url}\t{sample}{extra}")
    detail_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def print_endpoint_runbook(
    script_path: Path,
    src_dir: Path,
    catalog_path: Path,
    detail_path: Path | None,
    repo_dir: Path,
) -> None:
    detail_flag = f" --detail-out {detail_path}" if detail_path else ""
    update_cmd = f"python3 {script_path} {src_dir} --catalog {catalog_path}{detail_flag} --update"
    detail_note = (
        f"\n   - Full URL -> file:line map was also written to:\n       {detail_path}"
        if detail_path
        else ""
    )
    msg = f"""
================================================================================
GEMNIUM ENDPOINT GATEKEEPER GUIDE (HOW TO ACCEPT OR REJECT NEW URLS)
================================================================================
HALTED: Compilation aborted before Ninja because uncatalogued URL(s) appeared
        in the patched source tree.

1. INSPECT THE NEW URLS ABOVE:
   - Open the file:line locations listed under each '+' URL above inside:
       {src_dir}{detail_note}
   - Decide whether each URL is harmless (e.g., a documentation link, SVG/XML
     namespace, or a legitimate Web Store / user-initiated feature) or unwanted
     Google telemetry / background phoning-home.

2. HOW TO REJECT / BLOCK AN UNWANTED ENDPOINT:
   - Patch the offending file in {src_dir} (neutralize the URL, disable the
     service/feature flag, or block it in your network-layer patch).
   - Export your change as a patch in {repo_dir}/patches/ (for example,
     08-block-new-endpoints.patch) so it reapplies cleanly across upgrades.
   - Re-run:
       {repo_dir}/build_gemnium.sh

3. HOW TO ACCEPT HARMLESS ENDPOINTS INTO THE CATALOG:
   - Once you have patched out any bad URLs and want to approve the remaining
     new ones, update {catalog_path.name} and commit it to git:
       {update_cmd}
       cd {repo_dir} && git add {catalog_path.name} && git commit -m "Update endpoint catalog"
   - Then re-run {repo_dir}/build_gemnium.sh to proceed with compilation.
================================================================================
"""
    print(msg, file=sys.stderr)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Catalog and gatekeep network endpoints in Chromium source."
    )
    parser.add_argument("src_dir", type=Path, help="Path to patched Chromium src directory")
    parser.add_argument(
        "--catalog",
        type=Path,
        default=Path("endpoint.txt"),
        help="Path to tracked endpoints catalog (default: endpoint.txt)",
    )
    parser.add_argument(
        "--detail-out",
        type=Path,
        default=None,
        help="Optional path to write URL -> file:line location map",
    )
    parser.add_argument(
        "--update",
        action="store_true",
        help="Update endpoint.txt with the current catalog instead of failing on diffs",
    )
    parser.add_argument(
        "--include-tests",
        action="store_true",
        help="Include test/testdata directories in scan",
    )
    parser.add_argument(
        "--workers",
        type=int,
        default=os.cpu_count() or 8,
        help="Number of worker threads",
    )
    args = parser.parse_args()

    src_dir = args.src_dir.resolve()
    catalog_path = args.catalog.resolve()
    detail_path = args.detail_out.resolve() if args.detail_out else None
    script_path = Path(__file__).resolve()
    repo_dir = catalog_path.parent

    if not src_dir.is_dir():
        print(f"[!] Source directory not found: {src_dir}", file=sys.stderr)
        return 2

    print(f"[*] Scanning source endpoints in {src_dir} ...")
    files = collect_files(src_dir, include_tests=args.include_tests)
    progress = ProgressBar(len(files), label="Endpoints")

    url_locations: dict[str, list[str]] = defaultdict(list)
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        for idx, file_hits in enumerate(pool.map(scan_file, files, chunksize=256), start=1):
            for url, loc in file_hits:
                url_locations[url].append(loc)
            progress.update(idx, extra=f"{len(url_locations):,} unique URLs")

    sorted_urls = sorted(url_locations.keys())
    print(f"[*] Catalogued {len(sorted_urls):,} unique endpoints across {len(files):,} source files.")

    if detail_path:
        write_detail_report(detail_path, url_locations)

    if args.update or not catalog_path.exists():
        write_catalog(catalog_path, sorted_urls)
        print(f"[+] Endpoint catalog written to {catalog_path} ({len(sorted_urls):,} entries).")
        return 0

    known_urls = load_catalog(catalog_path)
    new_urls = [u for u in sorted_urls if u not in known_urls]
    retired_urls = [u for u in known_urls if u not in url_locations]

    if retired_urls:
        print(f"[*] {len(retired_urls):,} previously catalogued endpoints are gone in this revision.")

    if new_urls:
        print(
            f"\n[!] ENDPOINT AUDIT FAILED — {len(new_urls)} new uncatalogued endpoint(s) detected:\n",
            file=sys.stderr,
        )
        for url in new_urls:
            locs = url_locations[url]
            sample = ", ".join(locs[:3])
            more = f" (+{len(locs) - 3} more)" if len(locs) > 3 else ""
            print(f"  + {url}\n      -> {sample}{more}", file=sys.stderr)

        print_endpoint_runbook(script_path, src_dir, catalog_path, detail_path, repo_dir)
        return 1

    print("[+] Endpoint audit passed: 0 uncatalogued endpoints.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
