<p align="center">
  <img src="icons/android_res/mipmap-xxxhdpi/ic_launcher.png" alt="Gemnium Logo" width="112" height="112" />
</p>

# Gemnium

Gemnium is a blazing fast, self-compiled, de-Googled Chromium build for Android (`arm64-v8a`, package ID `com.gemnium.browser`) engineered for responsive performance, privacy, and native desktop extension support on phone handsets.

Instead of maintaining a heavy C++ fork, Gemnium builds directly on upstream Chromium's `is_desktop_android` architecture and layers a clean, declarative Java/XML patchset and GRIT string pass on top.

## Key Features

- **Blazing Fast & Lean:** Strips unnecessary Google account/sync overhead and field trial bloat so cold launches and page loads feel snappy and responsive compared to stock browser bloat.
- **Desktop Extensions on Phone Viewports:** Enables Chromium's native `ExtensionsToolbarCoordinator` on `ToolbarPhone` and exposes installed extensions with full-color icons and native HTML popups directly inside the main 3-dot app menu.
- **No Google Sign-In or Telemetry:** Strips Google account sign-in and sync entry points (`02-disable-google-signin.patch`), removes dead Autofill with Google UI and subpage entries (`05-degoogle-settings.patch`), and disables field trial configs and reporting at build time.
- **Third-Party Autofill Support:** Works cleanly with Android Autofill providers such as Bitwarden and self-hosted Vaultwarden instances (for increased privacy).
- **Adreno Vulkan Stability Fix:** Includes targeted GPU workaround (`01-fix-adreno-vulkan.patch`) for Qualcomm Adreno devices.
- **Reproducible Containerized Build:** Single-script Ubuntu 24.04 Docker harness with `ccache` integration and shallow tag sync.

## Installing Extensions

The Chrome Web Store hides install buttons when it detects a mobile user agent. To install add-ons:

1. Open the [Chrome Web Store](https://chromewebstore.google.com) and navigate to the extension you want.
2. Open the 3-dot app menu and temporarily toggle **Desktop site**. The **Add to Chrome** button will appear.
3. Install the extension and switch **Desktop site** back off.
4. Open the 3-dot menu again—your installed extension will appear there and work just like it does on desktop Chromium.

## Patchset Overview

- `01-fix-adreno-vulkan.patch`: Resolves rendering glitches on Adreno GPUs.
- `02-disable-google-signin.patch`: Removes Google account sign-in and sync UI hooks.
- `03-fix-extensions-menu.patch`: Wires `ExtensionsToolbarCoordinator` into `ToolbarPhone`, lists installed extensions in the 3-dot menu, and anchors extension popups cleanly on mobile screens.
- `04-gemnium-branding.patch`: Sets Gemnium package branding and launcher resources.
- `05-degoogle-settings.patch`: Forces platform autofill, hides the dead Autofill with Google option and subpage entry, and strips telemetry/privacy links from settings.
- `06-about-gemnium.patch`: Adds the attribution card and repository link to `AboutChromeSettings`.
- `07-disable-background-services.patch`: Disables background Google services (component updater, variations/Finch, network time sync, Safety Hub service, Safe Browsing, Google Private Prefetch Proxy, and password leak detection).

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
   chromium/src/out/Release/apks/ChromePublic.apk
   ```

4. Install onto your device over ADB:
   ```bash
   adb install -r chromium/src/out/Release/apks/ChromePublic.apk
   ```

## Updates & Releases

Prebuilt `arm64-v8a` APKs are published under **GitHub Releases** roughly once a month to track upstream Chromium security milestones, along with occasional patchset revisions on the same milestone.

To keep Gemnium strictly zero-telemetry with zero background network connections on startup, no self-update checker is built into the browser. Instead, track new builds externally using **Obtainium**:

1. Install [Obtainium](https://github.com/ImranR98/Obtainium) on your Android device.
2. Tap **Add App** and paste this repository's GitHub URL.
3. Obtainium will poll GitHub Releases, verify the signing certificate, and notify or install updates cleanly without adding updater bloat to the browser.

## Roadmap / TODO

- ~~Custom Release Key Signing (`v159+`):** Dedicated release keystore signing is now wired in via `signing.env` and `build_gemnium.sh` so builds use a consistent release signature rather than a debug key.~~
- ~~Background Google Services & Safe Browsing Removal (`v159-r3`):** Stripped Google sign-in, sync, Google Services UI, dead Autofill/Passwords UI, Safety Check update/Safe Browsing cards, Safe Browsing + GMS bridges, component updater, variations/Finch, network time sync, Google Private Prefetch Proxy, and password breach checks.~~
- **Connectivity Check Audit & IzzyOnDroid Readiness:** Audit any remaining connectivity check probes via packet capture on cold start for zero unsolicited background traffic before submitting to **IzzyOnDroid**.
- **Upstream Milestone Cadence:** Track monthly Chromium stable tags (`v160+`) while keeping the Java/XML patchset small and declarative.

## Credits & Acknowledgements

Gemnium is inspired by [Cromite](https://github.com/uazo/cromite), which provides a great de-Googled baseline on Android; the upstream Cromite patchset felt a bit too aggressive for my daily driver and lacked the freedom to install arbitrary desktop add-ons. This project started from wanting a lighter touch that keeps the full extension ecosystem without the Google baggage.

The name **Gemnium** is a fusion of **Chromium** and **Gemini** — without which this project could not exist (I'm comfortable navigating C++, but Java and I live in two completely different universes). Coding, debugging, and spending several days and countless hours compiling on my aging (like fine wine) Intel Xeon E5-2687W v2 was a hands-on engineering effort rather than vibe-coding, with a human in the loop and with hard work, with Google Gemini serving as an indispensable sparring partner for deciphering Chromium's Android Java architecture and tracking down the right UI hooks.

## Contributing

Gemnium is published in the open to give back to the FOSS and de-Googled Android community. Rather than hiding modifications inside an opaque fork, every change is broken into clean, reviewable patches and a reproducible Docker build harness so other developers and power users can inspect, audit, adapt, and build on the work.

Contributions are genuinely welcome, whether that means tightening Java/XML UI patches, catching edge-case regressions on specific devices or Android versions, auditing background network behavior, or improving build reproducibility. If you open an issue or submit a pull request, keep changes focused, explain the why behind the patch, and test against a clean build where possible so the patchset stays lean and maintainable.

## Disclaimer

Gemnium is an independent, unofficial build of the open-source Chromium project and is not affiliated with, endorsed by, or supported by Google LLC.
