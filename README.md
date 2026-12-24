<p align="center">
  <img src="icons/Gemnium_Logo512.png" alt="Gemnium Logo" width="256" height="256" />
</p>

# Gemnium Browser

Gemnium is a lean, de-Googled Chromium browser for Android (`com.gemnium.browser`) that runs full desktop Manifest V3 extensions on phone handsets without Google sign-in, telemetry, or background phone-home traffic.

Rather than maintaining a heavy C++ fork that lags months behind upstream security fixes, Gemnium builds directly on upstream Chromium's `is_desktop_android` target (currently tracking `160.0.8195.60`) with a small, auditable Java/XML patchset. You get stock Chromium speed and site compatibility, desktop extensions inside the 3-dot menu, native HTML bookmark import/export, and optional adopted SD card caching.

**[Download APK (GitHub Releases)](https://github.com/NicoleXeon/Gemnium/releases)** &nbsp;|&nbsp; **[Add to Obtainium (One-Click Import)](https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22com.gemnium.browser%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2FNicoleXeon%2FGemnium%22%2C%22author%22%3A%22NicoleXeon%22%2C%22name%22%3A%22Gemnium%22%7D)**

> **Device Compatibility (`ARMv8.2-A`+):** Official binaries require a 64-bit SoC from roughly 2018 or newer (Snapdragon 845/710+, Kirin 980+, Exynos 9810+, Tensor, or Dimensity). See [Device Compatibility & Legacy Builds](#device-compatibility--legacy-builds) if you run older ARMv8.0-A hardware.

> **Christmas Release (`160.0.8195.60-r1`):** Merry Christmas! Treat this build as a small holiday present: `160.0.8195.60-r1` enables Profile-Guided Optimization (`chrome_pgo_phase = 2`) to speed up hot paths and cut `libchrome.so` by ~36.1 MB (15.6%, from 231.0 MB down to 194.9 MB), strips out more DevTools AI and Gemini Enterprise leftovers, and passed both the live packet audit (`audit_gemnium.sh`) and `exodus-standalone` (0 trackers).

## Screenshots

<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/1.jpg" alt="Gemnium 3-dot menu with desktop extensions" width="240" />
  &nbsp;&nbsp;
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/2.jpg" alt="uBlock Origin Lite popup running natively in Gemnium" width="240" />
  &nbsp;&nbsp;
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/3.jpg" alt="About Gemnium 159.0.8154.33-r5" width="240" />
</p>

## Key Features

- **Desktop Extensions on Phone Viewports:** Enables Chromium's native `ExtensionsToolbarCoordinator` on `ToolbarPhone` and exposes installed extensions with full-color icons and native HTML popups directly inside the main 3-dot app menu (`04-extensions-ui.patch`).
- **No Google Sign-In or Telemetry:** Strips Google account sign-in and sync entry points, removes dead Autofill with Google UI and subpage entries, and disables background services, field trial configs, and reporting at build time (`02-degoogle.patch`).
- **Clean Manifest & Zero Trackers:** Removes residual Google Play Services, Firebase Cloud Messaging (`c2dm`, `FirebaseInstanceIdReceiver`, `FirebaseMessagingService`), `GoogleApiActivity`, AdServices (`ACCESS_ADSERVICES_ATTRIBUTION`, `AD_SERVICES_CONFIG`, `android.ext.adservices`), `CURRENT_ACCOUNT_ACCESS`, and `aicore` bindings from the merged `AndroidManifest.xml`, verified at 0 trackers via `exodus-standalone`.
- **Fast & Lean (PGO + Slimmed Binary):** Enables Profile-Guided Optimization (`chrome_pgo_phase = 2`) in `160.0.8195.60-r1` to optimize hot paths and shrink cold code, cutting `libchrome.so` by ~36.1 MB (15.6%, from 231.0 MB to 194.9 MB) for tighter memory footprint and better cache efficiency. Builds on the earlier subsystem and locale diet (`args.gn` disabling ARCore, Cardboard, OpenXR, VR, and Kerberos; `06-slim-locales.patch` disabling grammatical gender variants and trimming `.pak` bundles to 46 core locales, which previously brought the APK down from ~350 MB to ~281 MiB / ~137 MiB compressed).
- **Native HTML Bookmark Import & Export:** Adds **Import bookmarks** and **Export bookmarks** directly to the Bookmark Manager overflow menu (`05-bookmarks-import-export.patch`), wiring Android's Storage Access Framework (`ACTION_OPEN_DOCUMENT` / `ACTION_CREATE_DOCUMENT`) to Chromium's native `StablePortabilityDataImporter` and `bookmark_html_writer`.
- **Configurable Disk & Adoptable SD Cache:** Adds a top-level **Caching** settings screen (`07-adoptable-cache.patch`) to offload HTTP and media cache writes onto adopted SD storage while keeping the `isolatedProcess` sandbox intact on internal `/data`, alongside a custom `--disk-cache-size` slider.
- **Automated Supply-Chain & Endpoint Audit Gates:** Integrates a pre-build source endpoint gatekeeper (`tools/audit_endpoints.py`) and a post-build compiled APK X-ray gatekeeper (`tools/audit_apk.py`) directly into `build_gemnium.sh` to detect newly introduced background endpoints, native libraries, or DEX packages across upstream Chromium upgrades.
- **Third-Party Autofill Support:** Works cleanly with Android Autofill providers such as Bitwarden and self-hosted Vaultwarden instances.
- **Adreno Vulkan Stability Fix:** Includes targeted GPU workaround patch for Qualcomm Adreno devices (`01-gpu-rendering.patch`).
- **Reproducible Containerized Build:** Single-script Ubuntu 24.04 Docker harness with `ccache` integration and shallow tag sync.

## Installing Extensions

The Chrome Web Store hides install buttons when it detects a mobile user agent. To install add-ons:

1. Open the [Chrome Web Store](https://chromewebstore.google.com) and navigate to the extension you want.
2. Open the 3-dot app menu and temporarily toggle **Desktop site**. The **Add to Chrome** button will appear.
3. Install the extension and switch **Desktop site** back off.
4. Open the 3-dot menu again: your installed extension will appear there and work just like it does on desktop Chromium.

## Updates, Releases & Device Compatibility

Prebuilt `arm64-v8.2a` APKs are published directly under **GitHub Releases** roughly once a month to track upstream Chromium security milestones, along with occasional patchset revisions on the same milestone. (Because a full `arm64-v8.2a` Chromium build sits around ~281 MiB—down from ~350 MiB—well above IzzyOnDroid's 30 MB per-app limit, GitHub Releases paired with Obtainium is the primary distribution channel.)

To keep Gemnium strictly zero-telemetry with zero background network connections on startup, no self-update checker is built into the browser. Instead, track new builds externally using **Obtainium**:

1. Install [Obtainium](https://github.com/ImranR98/Obtainium) on your Android device.
2. Tap **Add App** and paste this repository's GitHub URL.
3. Obtainium will poll GitHub Releases, verify the signing certificate, and notify or install updates cleanly without adding updater bloat to the browser.

[**Add Gemnium to Obtainium (One-Click Import)**](https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22com.gemnium.browser%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2FNicoleXeon%2FGemnium%22%2C%22author%22%3A%22NicoleXeon%22%2C%22name%22%3A%22Gemnium%22%7D)

### Device Compatibility & Legacy Builds

Starting with Chromium M160 (`160.0.8195.35`), upstream's `is_desktop_android` target compiles C++ and Rust code with unconditional ARMv8.2-A instructions (`LSE`, `LRCPC`, `DotProd`, and `FP16`). Official Gemnium binaries follow upstream Chromium's baseline and require a 64-bit SoC from roughly 2018 or newer (Snapdragon 845/710+, Kirin 980+, Exynos 9810+, Tensor, or Dimensity). Older ARMv8.0-A handsets (such as Kirin 970 or Snapdragon 835/660) will crash on launch with `SIGILL`.

Gemnium aims to track upstream Chromium security patches as closely as possible, and as a one-woman army on an aging Xeon workstation (~8 hours per cold compile, plus several hours on every upstream minor update that would be doubled), building and auditing dual `arm64-v8a` and `arm64-v8.2a` release trees is simply not sustainable—so official releases align roughly with the active LineageOS device lifecycle. If you want to run Gemnium on legacy ARMv8.0-A hardware, clone this repository, enable `patches/00-armv8a-compat.patch.disabled`, and compile your own build (see [Building for Legacy ARMv8.0-A Handsets](#building-for-legacy-armv80-a-handsets)).

## Philosophy

Gemnium is built around a simple rule: **a browser should be something you can actually use every day without it getting in your way, while keeping Google telemetry strictly at bay.**

Aggressive privacy forks often pile on hundreds of brittle C++ patches that lag months behind upstream security releases, break desktop add-ons, or cause random crashes on real-world sites. Gemnium takes the opposite approach: stay close to upstream Chromium's current stable milestone, keep the patchset surgical and transparent, let modern Manifest V3 extensions work out of the box, and strip out Google's background services, trackers, and phone-home endpoints so the browser stays fast, reliable, and quiet on the wire.

Because long-term maintainability comes first, **issues and pull requests asking to add new UI elements, built-in adblockers, or bespoke features to the C++ or Java codebase will be closed without merging.** If you want extra functionality, install a Manifest V3 extension or write a lightweight one yourself. Keeping customization in sandboxed JavaScript means a single **Clear storage** tap brings the browser right back to stock without bloating the core engine. If you want a heavily modified Chromium build, you are welcome to clone this repository, apply your own patches, and publish your own fork. Bug reports, upstream rebase fixes, and telemetry regression catches are always welcome.

**Who This Is For (And Who Should Walk Away):** Gemnium is built for _tech-savvy_ people who care about software freedom, network hygiene, and keeping their browsing data off third-party telemetry servers. We stay current with upstream security patches, and we rip out Google/Firebase/AdServices baggage and cloud Safe Browsing lookups so your activity isn't being shipped out to external servers for profiling and data harvesting.
  
But the internet is a hostile place, and stripping out cloud reputation checks changes the risk profile. Gemnium isn't designed to hold your hand or act as a safety net for careless browsing. If you don't know your way around the internet, stick to a mainstream browser that provides those guardrails by default. If you do know your way around and want a lean, de-Googled Chromium build under your own control and that doesn't phone home, welcome aboard.

## Patchset Overview

The patchset is organized by functional area in `patches/` and applied in order during build:

- `01-gpu-rendering.patch`: Resolves rendering glitches on Adreno GPUs by disabling ANGLE/Vulkan feature overrides.
- `02-degoogle.patch`: Removes Google account sign-in and sync UI hooks (including null-safe guards around `SignInPreference` for M160's activityless sign-in flow, and dropping the obsolete `IdentityDiscController.java` override after upstream removed the class in M160), forces platform autofill, hides the dead Autofill with Google option and subpage entry, strips telemetry/privacy links and the `?` targeted help button (`ClearBrowsingDataFragment`) from settings (adapted around M160 `SettingsIaReorganization` entries), disables `kDbdPasswordRemovalOnAndroid` in `components/browsing_data/core/features.cc`, disables background Google services and endpoints (Android Omaha scheduler/client, C++ `update_client` & `activity_reporter` `update.googleapis.com` endpoints, Gaia `/ListAccounts` cookie-jar polling, `NullAccountManagerDelegate` system account isolation, component updater, variations/Finch, network time sync, Safety Hub service, Safe Browsing, Google Private Prefetch Proxy, password leak detection, Gemini Live in Chrome (`glic-cic`), DevTools AI (`aida_client.h`: `kDoConversationUrl`, `kCompleteCodeUrl`, `kRegisterClientEventUrl`), and Gemini Enterprise (`geic_managed_tab.cc` redirector origin plus gutted `IsAllowedGeminiEnterpriseHost` and `IsAllowedGeminiEnterprisePreProductionHost` allowlists in `geic_url_allowlist.cc`)), and strips residual Google/Firebase/AdServices/AICore permissions, receivers, services, and queries from `AndroidManifest.xml` via `tools:node="remove"`.
- `03-branding.patch`: Sets Gemnium package branding, widget titles, and adaptive launcher icon resources, and adds the attribution card and repository link to `AboutChromeSettings`.
- `04-extensions-ui.patch`: Wires `ExtensionsToolbarCoordinator` into `ToolbarPhone`, lists installed extensions in the 3-dot menu, and anchors extension popups cleanly on mobile screens.
- `05-bookmarks-import-export.patch`: Adds native HTML bookmark import and export to the Bookmark Manager menu via Android's Storage Access Framework (`ACTION_OPEN_DOCUMENT` and `ACTION_CREATE_DOCUMENT`), backed by Chromium's `StablePortabilityDataImporter` and `bookmark_html_writer`.
- `06-slim-locales.patch`: Disables grammatical gender translation variants (`translate_genders = false`) and filters Android APK resource and `.pak` packaging (`ui_locales`, `android_locale_pak_assets`, and `aapt_locale_allowlist`) to 46 core languages (`gemnium_locales`), trimming `.pak` bundles from 324 to 46 and halving `resources.arsc` without breaking upstream GRIT output assertions.
- `07-adoptable-cache.patch`: Adds a top-level **Caching** settings screen (`CacheSettings` and custom `DiskCacheSizePreference` slider) localized across 16 core languages, routing `PathUtils` cache directories to `getExternalCacheDir()` when adopted external storage is enabled (`Chrome.Gemnium.UseAdoptableCache`) with background cache migration and fallback to internal `/data`, and passing `--disk-cache-size` (`Chrome.Gemnium.DiskCacheSizeMb`) during startup in `SplitCompatApplication`.

## Adoptable SD Card Caching & Sandbox Architecture (`160.0.8195.35-r2`)

Starting with **`160.0.8195.35-r2`**, Gemnium adds an opt-in **Caching** screen under Settings that lets you move the browser's HTTP and media disk cache onto an adopted SD card and set a manual disk cache cap.

### Why Not Just Set `android:installLocation="preferExternal"` in `AndroidManifest.xml`?

Moving an entire Chromium APK onto adopted external storage (`/mnt/expand`) breaks Android's multi-process security model:

1. **SELinux & `isolatedProcess` Restrictions:** Chromium executes untrusted web content inside `android:isolatedProcess="true"` renderer and utility services running under ephemeral `isolated_app` UIDs. Android's PackageManager and SELinux policy restrict `isolated_app` domains from mapping native `.so` libraries or accessing private application paths across expanded external volumes. Simply flipping `installLocation` in the manifest will not make Chromium run cleanly from an SD card.
2. **Refusing to Gut the Sandbox:** The alternative—stripping `isolatedProcess` out of `AndroidManifest.xml` so everything runs inside a single unsandboxed browser UID (the way Firefox/Gecko operates on Android)—would destroy Chromium's site isolation and renderer sandboxing. Trading away a core security boundary just to move files onto an SD card is a non-starter.

### The Middle Ground

- **Sandbox & Profile Stay on `/data`:** The APK, native libraries, cookies, bookmarks, and `isolatedProcess` renderer sandbox remain strictly on internal `/data`, where Android's SELinux rules expect them.
- **High-Churn Cache Moves to Adopted SD:** Modern devices solder non-replaceable internal flash while treating storage wear as disposable to push recurring cloud storage subscriptions. Offloading constant HTTP and media cache writes onto replaceable adopted SD storage spares internal NAND flash from unnecessary wear without weakening browser security.
- **Zero Impact When Unused:** If no adopted SD card is present or the toggle is left disabled, nothing changes at all—Gemnium keeps its cache in internal `/data` with Chromium's default automatic sizing.

## Build Prerequisites

- **OS:** x86_64 Linux host with Docker installed.
- **Hardware:** 64 GB+ RAM recommended (or heavy swap) for linking `libchrome.so`, plus ~250 GB free disk space (`chromium/src`, `out/Release`, and `ccache`).
- **Build Time:** A cold full compile takes roughly 8 hours (tested on an Intel Xeon E5-2687W v2); subsequent incremental builds with `ccache` take minutes.

## Building from Source

1. Clone this repository and optionally create an environment file (blank keys are fine):
   ```bash
   cp apikeys.env.example apikeys.env
   ```

2. Run the build script (pass `--audit` to force a full source endpoint scan on an unchanged tag, or `--no-audit` to skip the prompt when `endpoint.txt` already exists):
   ```bash
   ./build_gemnium.sh
   ```

3. Once complete, the compiled APK is written to:
   ```text
   releases/Gemnium-[baseline Chromium]-[Gemnium Release]-arm64-v8.2a.apk
   ```

4. Install onto your device over ADB:
   ```bash
   adb install -r Gemnium-*.apk
   ```

### Building for Legacy ARMv8.0-A Handsets

To target pre-2018 ARMv8.0-A devices, enable the optional compatibility patch before running `./build_gemnium.sh` (note that changing compiler flags triggers a full cold recompile):

```bash
mv patches/00-armv8a-compat.patch.disabled patches/00-armv8a-compat.patch
./build_gemnium.sh
```

## Automated Supply-Chain & Endpoint Audit Gates

To prevent upstream Chromium milestone bumps (such as the `v159` -> `v160.0.8195.35` bump) from silently introducing new Google phoning-home URLs or prebuilt proprietary binaries, `build_gemnium.sh` runs a two-stage automated audit pipeline around every build using two tracked baseline files in the repository root (`endpoint.txt` and `apk_baseline.txt`).

### What Each Tool Does

1. **`tools/audit_endpoints.py` (Pre-Build Source Endpoint Gatekeeper):**
  - Strips C/C++/Java/JS, Python/GN, and XML/HTML comments across source, build, resource, and manifest files (ignoring test trees and standard W3C/Android XML schema namespaces) and extracts every live `http://`, `https://`, `ws://`, and `wss://` URL.
  - Compares the sorted catalog against `endpoint.txt` and writes a `URL -> file:line` lookup map to `endpoint_detail.txt`.
  - **Hard Gate:** If even one new uncatalogued URL appears in the patched source tree, `audit_endpoints.py` prints the exact `file:line` offenders, prints step-by-step remediation commands, and **halts compilation (`exit 1`) before Ninja runs**.
2. **`tools/audit_apk.py` (Post-Build Compiled APK X-Ray Gatekeeper):**
  - Runs unconditionally after `autoninja` finishes and before `ChromePublic.apk` is copied to `releases/`.
  - Inspects the compiled APK archive directly (using Python's standard library, with zero external SDK dependencies): hashes every bundled `lib/arm64-v8a/*.so`, parses every `classes*.dex` string table to extract all Java/Kotlin package namespaces, and extracts every embedded URL inside native libraries, DEX bytecode, and packaged XML/JSON/JS assets.
  - **Hard Gate:** Compares against `apk_baseline.txt` and **aborts release export (`exit 1`)** if any new `.so` library, new DEX package prefix (flagging `google` or `firebase` namespaces), or new embedded URL appears inside the compiled binary, catching payloads hidden inside prebuilt `.aar` or `.jar` blobs that static source regexes cannot see without cluttering git with host-toolchain hashes.

### How to Operate & Triage

- **Automatic vs. Prompted Execution:**
  - **Initial run or upstream `CHROMIUM_TAG` bump:** `build_gemnium.sh` forces the pre-build source endpoint scan automatically without prompting and explains why in the build log.
  - **Subsequent builds on the same tag:** `build_gemnium.sh` asks `Scan source tree for new endpoints? [y/N]` with a 10-second auto-skip timeout so incremental rebuilds stay fast. You can override this with `./build_gemnium.sh --audit` or `./build_gemnium.sh --no-audit`.
  - **Post-build APK check:** Always runs automatically at the end of every build (takes under 1 second).
- **Inspecting & Rejecting Unwanted Additions:**
  - Trace which GN target pulled a new `.so` library into the Android APK:
    ```bash
    cd chromium/src && gn path out/Release //chrome/android:chrome_public_apk <target>
    ```
- Strip unwanted dependencies or endpoints via a new `.patch` file in `patches/` and re-run `./build_gemnium.sh`.
- **Accepting Reviewed Changes into Git Baselines:**
  - Whenever an audit halts and you have verified the additions are harmless, refresh the corresponding baseline with `--update` and commit it:
    ```bash
    # Accept reviewed source endpoints:
    python3 tools/audit_endpoints.py chromium/src --catalog endpoint.txt --detail-out endpoint_detail.txt --update

    # Accept reviewed compiled APK contents:
    python3 tools/audit_apk.py chromium/src/out/Release/apks/ChromePublic.apk --baseline apk_baseline.txt --update
    ```

## Network Audit & Verification (`160.0.8195.60-r1`)

Rather than relying on build flags alone, every Gemnium release is audited both statically and at the packet level:

- **Static Binary & Manifest Hardening:** The merged `AndroidManifest.xml` is stripped of residual Google, Firebase, AdServices, and AICore permissions and components, signed with APK Signature Scheme v2 (`apksigner`), diffed against `apk_baseline.txt` (`tools/audit_apk.py`) to block unexpected `.so` libraries, DEX packages, or embedded URLs, and verified with `exodus-standalone` (0 trackers).
- **Live Wire Packet Audit (`tools/audit_gemnium.sh`):** Empirically verified at the link layer using a reproducible bash harness built around `tcpdump`, `tshark`, NetworkManager Wi-Fi hotspot isolation, and USB ADB automation.

### How `tools/audit_gemnium.sh` Works

1. **Isolated Hotspot Capture:** Connects the Android handset to a dedicated Linux Wi-Fi hotspot (`nmcli` / `dnsmasq`) and locks `tcpdump` onto the handset's link-layer MAC address (`ether host <MAC>`).
2. **75-Second Idle Baseline (`baseline.pcap`):** Automatically force-stops Gemnium via USB ADB (`am force-stop`, with `--manual` fallback) and captures background Android OS and carrier radio traffic to establish a clean control baseline.
3. **45-Second Cold-Start Capture (`coldstart.pcap`):** Arms `tcpdump` first, then cold-launches Gemnium via ADB (`am start`) onto a blank New Tab Page without user interaction, recording every DNS query, TLS/QUIC SNI handshake, and outbound socket connection from millisecond zero.
4. **45-Second Live Navigation Capture (`browse.pcap`):** Arms `tcpdump` and navigates Gemnium to a known target URL (`https://example.com` by default) via ADB `VIEW` intent to verify live page loads and DNS resolution on the wire.
5. **Automated `tshark` Diff & Telemetry Check:** Runs an automated check for Google/telemetry domains across both active traces, verifies DNS query/response records for the target host, extracts and deduplicates all DNS query names (`dns.qry.name`) and TLS SNI hostnames (`tls.handshake.extensions_server_name`) across all three `.pcap` traces, diffs them via `comm`, and lists every outbound `IP:port` endpoint.

### Running the Audit Yourself (And please open an issue if you spot anything that should not be there)

```bash
# Prerequisites on Debian/Ubuntu:
sudo apt install -y tcpdump tshark network-manager adb

# Start a Wi-Fi hotspot on your Linux host, connect your Android device
# (enable USB debugging and plug in via USB for hands-free ADB automation,
# or pass --manual for interactive prompts), then run:
./tools/audit_gemnium.sh --redact
```

### Verified `160.0.8195.60-r1` Cold-Start, Live Navigation & Exodus Results

Static scan via `exodus-standalone` passed with **0 trackers**, **44 permissions**, and **2 AndroidX libraries** (`androidx.window.extensions`, `androidx.window.sidecar`). Compiled APK audit (`tools/audit_apk.py`) passed with **0 new native libraries** (3 `.so`), **0 new DEX packages** (380), and **0 new embedded URLs** (1,650).

Live packet capture tested on the physical handset (`160.0.8195.60-r1`, 75s idle / 45s cold-start / 45s live navigation to `https://example.com`, automated via USB ADB):

```text
=== GEMNIUM NETWORK AUDIT (20261224-083520) ===
Interface: wlan0 | Device IP: [REDACTED_IP] | Device MAC: [REDACTED_MAC]
Windows: idle=75s, coldstart=45s, browse=45s (https://example.com) | Mode: ADB

--- [0] GOOGLE / TELEMETRY DOMAIN CHECK (COLD START + LIVE NAVIGATION) ---
PASS: Zero Google domains detected during Gemnium cold start or live navigation.

--- [1] KNOWN TARGET DNS QUERY / RESPONSE CHECK (example.com) ---
QUERY example.com -
RESPONSE example.com -
RESPONSE example.com 172.66.147.243,104.20.23.154

--- [2] NEW DOMAINS SEEN ONLY DURING GEMNIUM COLD START ---
api.whatsapp.net
g.whatsapp.net
staticcdn.duckduckgo.com
[REDACTED_HOST]

--- [3] NEW DOMAINS SEEN ONLY DURING LIVE NAVIGATION ---
example.com

--- [4] ALL DOMAINS IN IDLE BASELINE ---
(NONE)

--- [5] OUTBOUND IP:PORT ENDPOINTS (COLD START + LIVE NAVIGATION) ---
<HOTSPOT_GW>,[REDACTED_IP] TCP/1349
<HOTSPOT_GW> TCP/53
172.66.147.243 TCP/443
185.153.237.99 TCP/4500
<PRIVATE_LAN_IP> TCP/443
52.142.125.222 TCP/443
57.144.63.32 TCP/443
57.144.63.33 TCP/5222
```

*(Note: `staticcdn.duckduckgo.com` at `52.142.125.222:443` is DuckDuckGo's static CDN fetching the default search engine favicon on cold start, `example.com` at `172.66.147.243:443` is the live navigation target, and `[REDACTED_HOST]` is a private self-hosted service (BitWarden) contacted by an installed extension. `api.whatsapp.net` / `g.whatsapp.net` (`57.144.63.32:443`, `57.144.63.33:5222`) are background WhatsApp traffic, `185.153.237.99:4500` is carrier Wi-Fi Calling IPsec NAT-T, and `<PRIVATE_LAN_IP>:443` is local RFC 1918 LAN traffic. The `<HOTSPOT_GW>,[REDACTED_IP] TCP/1349` line is a `tshark` formatting quirk quoting a late UDP/53 DNS response inside an ICMP Type 3 Code 3 Port Unreachable packet from the phone to ephemeral port `1349`.)*

## Roadmap / TODO

- ~~**Custom Release Key Signing (`v159+`):** Dedicated release keystore signing is now wired in via `signing.env` and `build_gemnium.sh` so builds use a consistent release signature rather than a debug key.~~
- ~~**Full De-Googling & Endpoint Eradication (`v159-r4`):** Stripped Google sign-in, sync, Google Services UI, dead Autofill/Passwords UI, Safety Check update/Safe Browsing cards, Safe Browsing + GMS bridges, Android Omaha update scheduler/client, C++ `update_client` & `activity_reporter` `update.googleapis.com` endpoints, Gaia `/ListAccounts` polling, `NullAccountManagerDelegate` system account isolation, component updater, variations/Finch, network time sync, Google Private Prefetch Proxy, and password breach checks.~~
- ~~**Connectivity Check Audit (`v159-r4`):** Verified zero background Google traffic on cold start via `tools/audit_gemnium.sh` (`tcpdump` + `tshark`).~~
- ~~**Manifest Hardening & Tracker Audit (`v159-r5`):** Stripped residual `c2dm`, `C2D_MESSAGE`, `CURRENT_ACCOUNT_ACCESS`, AdServices, AICore, and Firebase AAR manifest entries via `tools:node="remove"`, verified with `apksigner` and `exodus-standalone` (0 trackers), and added BSD-3-Clause `LICENSE` and Fastlane metadata.~~
- ~~**Automated Supply-Chain & Endpoint Build Gates (`v159-r5+`):** Added pre-build source endpoint gatekeeper (`tools/audit_endpoints.py`) and post-build compiled APK X-ray gatekeeper (`tools/audit_apk.py`) wired directly into `build_gemnium.sh`.~~
- ~~**Consolidate Patchset by Functional Area (`159.0.8154.58-r2`):** Regrouped the chronological `01` through `07` patches into logical functional units (`01-gpu-rendering` through `05-bookmarks-import-export`) to simplify upstream milestone rebases.~~
- ~~**Native HTML Bookmark Import & Export (`159.0.8154.58-r2`):** Wired Chromium's `StablePortabilityDataImporter` and `bookmark_html_writer` into the Android Bookmark Manager overflow menu via Storage Access Framework file pickers.~~
- <del>**Chromium M160 Milestone Rebase (`160.0.8195.35`):** Rebased the 5-patch functional series onto M160 (adapting `02-degoogle.patch` around `SettingsIaReorganization` privacy XML changes, null-safe `SignInPreference` initialization under activityless sign-in, and upstream removal of `IdentityDiscController.java`, stripping `glic-cic` and `aicode` endpoints, and updating `BookmarkBridge` context in `05-bookmarks-import-export.patch`); full compile, endpoint/APK baseline refresh, and on-device `audit_gemnium.sh` packet audit completed and verified.</del>
- <del>**APK Size Diet & Locale Pruning (`160.0.8195.35-r1`):** Disabled unused ARCore, Cardboard, OpenXR, VR, and Kerberos subsystems in `args.gn` (dropping `libarcore_sdk_c.so` and `libimpress_api_jni.so`) and added `06-slim-locales.patch` to disable grammatical gender translation variants and filter Android `.pak` and `aapt` resource packaging to 46 core locales, reducing the signed `arm64-v8a` APK from ~350 MB to 281 MiB (~137 MiB compressed).</del>
- <del>**Configurable Disk & Adoptable SD Cache (`160.0.8195.35-r2`):** Added `07-adoptable-cache.patch` with a dedicated **Caching** settings page, custom disk cache size slider (`--disk-cache-size`), adopted SD card cache routing with background directory migration (preserving the `/data` `isolatedProcess` sandbox), and 16-language `.xtb` localization.</del>
- <del>**Delete Browsing Data Cleanup (`160.0.8195.35-r3`):** Updated `02-degoogle.patch` to strip the `?` targeted help menu item (`menu_id_targeted_help`) from `ClearBrowsingDataFragment` and disable `kDbdPasswordRemovalOnAndroid` in `components/browsing_data/core/features.cc`.</del>
- <del>**Christmas Release: PGO, AI/GE Purge & Audits (`160.0.8195.60-r1`):** Rebased onto `160.0.8195.60`, enabled Profile-Guided Optimization (`chrome_pgo_phase = 2`) for faster execution and a ~36.1 MB (15.6%) smaller `libchrome.so` (231.0 MB down to 194.9 MB), stripped remaining DevTools AI (`aida_client.h`) and Gemini Enterprise (`geic_managed_tab.cc`, `geic_url_allowlist.cc`) endpoints in `02-degoogle.patch`, refreshed `apk_baseline.txt`, and passed both `audit_gemnium.sh` (0 Google domains) and `exodus-standalone` (0 trackers).</del>
- <del>**Upstream Milestone Cadence:** Track monthly Chromium stable tags (`160.0.8195.35+`) while keeping the Java/XML patchset small and declarative.</del>

## Credits & Acknowledgements

Gemnium is inspired by [Cromite](https://github.com/uazo/cromite), which provides a great de-Googled baseline on Android, and [ungoogled-chromium](https://github.com/ungoogled-software/ungoogled-chromium), which pioneered systematic endpoint and binary supply-chain auditing across upstream releases. While the upstream Cromite patchset felt a bit too aggressive for my daily driver and lacked the freedom to install arbitrary desktop add-ons, and ungoogled-chromium relies on heavy tree-wide domain substitution, this project started from wanting a lighter touch: keeping the full extension ecosystem intact while using non-destructive build-time diff gates (`audit_endpoints.py` and `audit_apk.py`) to keep Google baggage out.

The name **Gemnium** is a fusion of **Chromium** and **Gemini**, which I used as a research and debugging reference to navigate Chromium's Android Java layer (I am comfortable in C++, whereas Chromium's Java UI plumbing is another universe entirely). Every patch in this repository was written, tested, and verified by hand over days of compiling on an aging (like fine wine) Intel Xeon E5-2687W v2, followed by packet-level network audits on a real handset. No AI models, SDKs, or services are bundled into the build, and nothing here is blindly generated boilerplate. In the name of transparency, I am noting the tooling openly here.

## Contributing

Gemnium is published **in the open** to give back to the FOSS and de-Googled Android community. Rather than hiding modifications inside an opaque fork, every change is broken into clean, reviewable patches and a reproducible Docker build harness so other developers and power users can inspect, audit, adapt, and build on the work.

Contributions are *genuinely* welcome, whether that means tightening Java/XML UI patches, catching edge-case regressions on specific devices or Android versions, auditing background network behavior, or improving build reproducibility. If you open an issue or submit a pull request, keep changes focused, explain the why behind the patch, and test against a clean build where possible so the patchset stays lean and maintainable.

## Disclaimer

Gemnium is an independent, unofficial build of the open-source Chromium project and is not affiliated with, endorsed by, or supported by Google LLC.
