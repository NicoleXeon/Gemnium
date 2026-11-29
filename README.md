<p align="center">
  <img src="icons/Gemnium_Logo512.png" alt="Gemnium Logo" width="144" height="144" />
</p>

# Gemnium Browser

Gemnium is a blazing fast, self-compiled, de-Googled Chromium build for Android (`arm64-v8a`, package ID `com.gemnium.browser`) engineered for responsive performance, privacy, and native desktop extension support on phone handsets.

Instead of maintaining a heavy C++ fork, Gemnium builds directly on upstream Chromium's `is_desktop_android` architecture and layers a clean, declarative Java/XML patchset and GRIT string pass on top.

## Key Features

- **Blazing Fast & Lean:** Strips unnecessary Google account/sync overhead and field trial bloat so cold launches and page loads feel snappy and responsive compared to stock browser bloat.
- **Desktop Extensions on Phone Viewports:** Enables Chromium's native `ExtensionsToolbarCoordinator` on `ToolbarPhone` and exposes installed extensions with full-color icons and native HTML popups directly inside the main 3-dot app menu.
- **No Google Sign-In or Telemetry:** Strips Google account sign-in and sync entry points (`02-disable-google-signin.patch`), removes dead Autofill with Google UI and subpage entries (`05-degoogle-settings.patch`), and disables field trial configs and reporting at build time.
- **Clean Manifest & Zero Trackers (`-r5`):** Removes residual Google Play Services, Firebase Cloud Messaging (`c2dm`, `FirebaseInstanceIdReceiver`, `FirebaseMessagingService`), `GoogleApiActivity`, AdServices (`ACCESS_ADSERVICES_ATTRIBUTION`, `AD_SERVICES_CONFIG`, `android.ext.adservices`), `CURRENT_ACCOUNT_ACCESS`, and `aicore` bindings from the merged `AndroidManifest.xml`, verified at 0 trackers via `exodus-standalone`.
- **Third-Party Autofill Support:** Works cleanly with Android Autofill providers such as Bitwarden and self-hosted Vaultwarden instances (for increased privacy).
- **Adreno Vulkan Stability Fix:** Includes targeted GPU workaround (`01-fix-adreno-vulkan.patch`) for Qualcomm Adreno devices.
- **Reproducible Containerized Build:** Single-script Ubuntu 24.04 Docker harness with `ccache` integration and shallow tag sync.

## Screenshots

<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/1.jpg" alt="Gemnium 3-dot menu with desktop extensions" width="240" />
  &nbsp;&nbsp;
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/2.jpg" alt="uBlock Origin Lite popup running natively in Gemnium" width="240" />
  &nbsp;&nbsp;
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/3.jpg" alt="About Gemnium 159.0.8154.33-r5" width="240" />
</p>

## Installing Extensions

The Chrome Web Store hides install buttons when it detects a mobile user agent. To install add-ons:

1. Open the [Chrome Web Store](https://chromewebstore.google.com) and navigate to the extension you want.
2. Open the 3-dot app menu and temporarily toggle **Desktop site**. The **Add to Chrome** button will appear.
3. Install the extension and switch **Desktop site** back off.
4. Open the 3-dot menu again: your installed extension will appear there and work just like it does on desktop Chromium.

## Patchset Overview

- `01-fix-adreno-vulkan.patch`: Resolves rendering glitches on Adreno GPUs.
- `02-disable-google-signin.patch`: Removes Google account sign-in and sync UI hooks.
- `03-fix-extensions-menu.patch`: Wires `ExtensionsToolbarCoordinator` into `ToolbarPhone`, lists installed extensions in the 3-dot menu, and anchors extension popups cleanly on mobile screens.
- `04-gemnium-branding.patch`: Sets Gemnium package branding and launcher resources.
- `05-degoogle-settings.patch`: Forces platform autofill, hides the dead Autofill with Google option and subpage entry, and strips telemetry/privacy links from settings.
- `06-about-gemnium.patch`: Adds the attribution card and repository link to `AboutChromeSettings`.
- `07-disable-background-services.patch`: Disables background Google services and endpoints (Android Omaha scheduler/client, C++ `update_client` & `activity_reporter` `update.googleapis.com` endpoints, Gaia `/ListAccounts` cookie-jar polling, `NullAccountManagerDelegate` system account isolation, component updater, variations/Finch, network time sync, Safety Hub service, Safe Browsing, Google Private Prefetch Proxy, and password leak detection) and strips residual Google/Firebase/AdServices/AICore permissions, receivers, services, and queries from `AndroidManifest.xml` via `tools:node="remove"`.

## Build Prerequisites

- **OS:** x86_64 Linux host with Docker installed.
- **Hardware:** 64 GB+ RAM recommended (or heavy swap) for linking `libchrome.so`, plus ~250 GB free disk space (`chromium/src`, `out/Release`, and `ccache`).
- **Build Time:** A cold full compile takes roughly 8 hours (tested on an Intel Xeon E5-2687W v2); subsequent incremental builds with `ccache` take minutes.

## Building from Source

1. Clone this repository and optionally create an environment file (blank keys are fine):
   ```bash
   cp apikeys.env.example apikeys.env
   ```

2. Run the build script:
   ```bash
   ./build_gemnium.sh
   ```

3. Once complete, the compiled APK is written to:
   ```text
   releases/Gemnium-[baseline Chromium]-[Gemnium Release]-arm64-v8a.apk
   ```

4. Install onto your device over ADB:
   ```bash
   adb install -r Gemnium-*.apk
   ```

## Network Audit & Verification (`159.0.8154.33-r4` / `-r5`)

Rather than relying on build flags alone, `159.0.8154.33-r4` was empirically audited at the packet level using `tools/audit_gemnium.sh`, a reproducible bash harness built around `tcpdump`, `tshark`, and NetworkManager Wi-Fi hotspot isolation. In `159.0.8154.33-r5`, the merged `AndroidManifest.xml` was additionally audited and stripped of residual Google/Firebase/AdServices/AICore permissions and components, verified with `apksigner` (APK Signature Scheme v2) and `exodus-standalone` (0 trackers) in preparation for IzzyOnDroid inclusion.

### How `tools/audit_gemnium.sh` Works

1. **Isolated Hotspot Capture:** Connects the Android handset to a dedicated Linux Wi-Fi hotspot (`nmcli` / `dnsmasq`) and locks `tcpdump` onto the handset's link-layer MAC address (`ether host <MAC>`).
2. **45-Second Idle Baseline (`baseline.pcap`):** Captures background Android OS and carrier radio traffic while Gemnium is force-stopped, establishing a clean control baseline.
3. **45-Second Cold-Start Capture (`coldstart.pcap`):** Launches Gemnium from a completely cold state onto a blank New Tab Page without user interaction and records every DNS query, TLS/QUIC SNI handshake, and outbound socket connection.
4. **Automated `tshark` Diff:** Extracts and deduplicates all DNS query names (`dns.qry.name`) and TLS SNI hostnames (`tls.handshake.extensions_server_name`) from both `.pcap` traces, diffs them via `comm`, and lists every outbound `IP:port` endpoint.

### Running the Audit Yourself. And please open an issue if you spot anything that should not be there.

```bash
# Prerequisites on Debian/Ubuntu:
sudo apt install -y tcpdump tshark network-manager

# Start a Wi-Fi hotspot on your Linux host, connect your Android device, then run:
./tools/audit_gemnium.sh --redact
```

### Verified `-r4` Cold-Start Result

Tested on a physical handset (a Xiaomi *Gauguin* running a customised LineageOS with MicroG, my daily driver) actively signed into microG (`159.0.8154.33-r4`, 45-second cold-start window):

```text
=== GEMNIUM COLD-START NETWORK AUDIT ===
Window: 45s

--- [1] NEW DOMAINS SEEN ONLY DURING GEMNIUM COLD START ---
staticcdn.duckduckgo.com

--- [2] ALL DOMAINS IN GEMNIUM CAPTURE ---
staticcdn.duckduckgo.com

--- [3] ALL DOMAINS IN IDLE BASELINE ---
(NONE)

--- [4] OUTBOUND IP:PORT ENDPOINTS DURING GEMNIUM CAPTURE ---
<HOTSPOT_GW>,<DEVICE_IP> TCP/2428
<HOTSPOT_GW> TCP/53
185.153.237.96 TCP/4500
52.142.125.222 TCP/443
```

- **Zero Google connections:** Zero DNS queries, TLS handshakes, or QUIC packets to `accounts.google.com`, `update.googleapis.com`, `clients2.google.com`, `safebrowsing.googleapis.com`, or any Google IP range.
- **`staticcdn.duckduckgo.com` (`52.142.125.222:443`):** One-time favicon fetch for the active default search engine (DuckDuckGo).
- **`185.153.237.96:4500`:** Android OS carrier IPSec NAT-T (VoWiFi keepalive), unrelated to Gemnium.

## Updates & Releases

Prebuilt `arm64-v8a` APKs are published under **GitHub Releases** roughly once a month to track upstream Chromium security milestones, along with occasional patchset revisions on the same milestone.

To keep Gemnium strictly zero-telemetry with zero background network connections on startup, no self-update checker is built into the browser. Instead, track new builds externally using **Obtainium**:

1. Install [Obtainium](https://github.com/ImranR98/Obtainium) on your Android device.
2. Tap **Add App** and paste this repository's GitHub URL.
3. Obtainium will poll GitHub Releases, verify the signing certificate, and notify or install updates cleanly without adding updater bloat to the browser.

## Roadmap / TODO

- ~~Custom Release Key Signing (`v159+`):** Dedicated release keystore signing is now wired in via `signing.env` and `build_gemnium.sh` so builds use a consistent release signature rather than a debug key.~~
- ~~Full De-Googling & Endpoint Eradication (`v159-r4`):** Stripped Google sign-in, sync, Google Services UI, dead Autofill/Passwords UI, Safety Check update/Safe Browsing cards, Safe Browsing + GMS bridges, Android Omaha update scheduler/client, C++ `update_client` & `activity_reporter` `update.googleapis.com` endpoints, Gaia `/ListAccounts` polling, `NullAccountManagerDelegate` system account isolation, component updater, variations/Finch, network time sync, Google Private Prefetch Proxy, and password breach checks.~~
- ~~Connectivity Check Audit (`v159-r4`):** Verified zero background Google traffic on cold start via `tools/audit_gemnium.sh` (`tcpdump` + `tshark`).~~
- ~~Manifest Hardening & Tracker Audit (`v159-r5`):** Stripped residual `c2dm`, `C2D_MESSAGE`, `CURRENT_ACCOUNT_ACCESS`, AdServices, AICore, and Firebase AAR manifest entries via `tools:node="remove"`, verified with `apksigner` and `exodus-standalone` (0 trackers), and added BSD-3-Clause `LICENSE` and Fastlane metadata for IzzyOnDroid.~~
- **IzzyOnDroid Submission:** Submit the audited `159.0.8154.33-r5` release to **IzzyOnDroid**.
- **Upstream Milestone Cadence:** Track monthly Chromium stable tags (`v160+`) while keeping the Java/XML patchset small and declarative.

## Credits & Acknowledgements

Gemnium is inspired by [Cromite](https://github.com/uazo/cromite), which provides a great de-Googled baseline on Android; the upstream Cromite patchset felt a bit too aggressive for my daily driver and lacked the freedom to install arbitrary desktop add-ons. This project started from wanting a lighter touch that keeps the full extension ecosystem without the Google baggage.

The name **Gemnium** is a fusion of **Chromium** and **Gemini**, without which this project could not exist (I'm comfortable navigating C++, but Java and I live in two completely different universes). Coding, debugging, and spending countless hours compiling on my aging (like fine wine, I should say) Intel Xeon E5-2687W v2, grinding nonstop for four days (and so was I) to ship a clean, zero-telemetry `-r4` release, was a hands-on engineering effort rather than blind vibe-coding. Call it AI-assisted engineering if you like, because Chromium's codebase is massive and I'm a lone woman on this project (so far), but every single line of code is human-reviewed, no AI models or services are bundled into the build, and Gemnium contains zero AI slop. Google Gemini simply served as an indispensable sparring partner for deciphering Chromium's Android Java architecture and tracking down the right UI hooks. In the name of transparency, I've openly declared it here.

## Contributing

Gemnium is published **in the open** to give back to the FOSS and de-Googled Android community. Rather than hiding modifications inside an opaque fork, every change is broken into clean, reviewable patches and a reproducible Docker build harness so other developers and power users can inspect, audit, adapt, and build on the work.

Contributions are *genuinely* welcome, whether that means tightening Java/XML UI patches, catching edge-case regressions on specific devices or Android versions, auditing background network behavior, or improving build reproducibility. If you open an issue or submit a pull request, keep changes focused, explain the why behind the patch, and test against a clean build where possible so the patchset stays lean and maintainable.

## Disclaimer

Gemnium is an independent, unofficial build of the open-source Chromium project and is not affiliated with, endorsed by, or supported by Google LLC.
