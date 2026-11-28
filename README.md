<p align="center">
  <img src="icons/android_res/mipmap-xxxhdpi/ic_launcher.png" alt="Gemnium Logo" width="112" height="112" />
</p>

# Gemnium

Gemnium is a self-compiled, de-Googled Chromium build for Android (`arm64-v8a`,package ID `com.gemnium.browser`) with native desktop extension support enabled on phone handsets.

Instead of maintaining a heavy C++ fork, Gemnium builds directly on upstream Chromium's `is_desktop_android` architecture and layers a minimal, declarative Java/XML patchset and GRIT string pass on top.

## Key Features

* **Desktop Extensions on Phone Viewports:** Enables Chromium's native `ExtensionsToolbarCoordinator` on `ToolbarPhone` and exposes installed extensions with full-color icons and native HTML popups directly inside the main 3-dot app menu.
* **No Google Sign-In or Telemetry:** Strips Google account sign-in and sync entry points (`02-disable-google-signin.patch`) and disables field trial configs and reporting at build time.
* **Third-Party Autofill Support:** Works cleanly with Android Autofill providers such as Bitwarden and self-hosted Vaultwarden instances.
* **Adreno Vulkan Stability Fix:** Includes targeted GPU workaround (`01-fix-adreno-vulkan.patch`) for Qualcomm Adreno devices.
* **Reproducible Containerized Build:** Single-script Ubuntu 24.04 Docker harness with `ccache` integration and shallow tag sync.

## Installing Extensions

The Chrome Web Store hides install buttons when it detects a mobile user agent. To install add-ons:

1. Open the [Chrome Web Store](https://chromewebstore.google.com) and navigate to the extension you want.
2. Open the 3-dot app menu and temporarily toggle **Desktop site**. The **Add to Chrome** button will appear.
3. Install the extension and switch **Desktop site** back off.
4. Open the 3-dot menu again—your installed extension will appear there and work just like it does on desktop Chromium.

## Patchset Overview

* `01-fix-adreno-vulkan.patch`: Resolves rendering glitches on Adreno GPUs.
* `02-disable-google-signin.patch`: Removes Google account sign-in and sync UI hooks.
* `03-fix-extensions-menu.patch`: Wires `ExtensionsToolbarCoordinator` into `ToolbarPhone`, lists installed extensions in the 3-dot menu, and anchors extension popups cleanly on mobile screens.
* `04-gemnium-branding.patch`: Sets Gemnium package branding and launcher resources.

## Build Prerequisites

* **OS:** x86_64 Linux host with Docker installed.
* **Hardware:** 64 GB+ RAM recommended (or heavy swap) for linking `libchrome.so`, plus ~250 GB free disk space (`chromium/src`, `out/Release`, and `ccache`).
* **Build Time:** A cold full compile takes roughly 8 hours (tested on an Intel Xeon E5-2687W v2); subsequent incremental builds with `ccache` take minutes.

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

Prebuilt `arm64-v8a` APKs are published under **GitHub Releases** roughly once a month to track upstream Chromium security milestones.

To keep Gemnium strictly zero-telemetry with zero background network connections on startup, no self-update checker is built into the browser. Instead, track new builds externally using **Obtainium**:

1. Install [Obtainium](https://github.com/ImranR98/Obtainium) on your Android device.
2. Tap **Add App** and paste this repository's GitHub URL.
3. Obtainium will poll GitHub Releases, verify the signing certificate, and notify or install updates cleanly without adding updater bloat to the browser.

## Roadmap / TODO

* **Custom Release Key Signing (`v160`):** Switch from Chromium's public debug keystore to a dedicated release signing key via GN (`android_keystore_*`), with an optional read-only keystore mount in `build_gemnium.sh` so anyone cloning the repo can still build cleanly. *(Note: moving from `v159` to `v160` will require a one-time uninstall/reinstall due to the signature change.)*
* **Residual Network Endpoint Audit:** Stub out remaining upstream Google network endpoints (component updater, Safe Browsing, and connectivity checks) to maintain zero unsolicited background traffic and prepare for **IzzyOnDroid** repository inclusion.
* **Upstream Milestone Cadence:** Track monthly Chromium stable tags (`v160+`) while keeping the Java/XML patchset small and declarative.

## Credits & Acknowledgements

Gemnium is inspired by [Cromite](https://github.com/uazo/cromite), which provides a great de-Googled baseline on Android, the upstream Cromite patchset felt a bit too aggressive for my daily driver and lacked the freedom to install arbitrary desktop add-ons. This project started from wanting a lighter touch that keeps the full extension ecosystem without the Google baggage.

The name **Gemnium** is a fusion of **Gemini** and **Chromium**—without which this project could not exist (navigating C++ is one thing, but Java and I live in two completely different universes). Coding, debugging, and spending several days and countless hours compiling on my aging (like fine wine) Intel Xeon E5-2687W v2 was a hands-on engineering effort rather than vibe-coding, with Google Gemini serving as an indispensable sparring partner for deciphering Chromium's Android Java architecture and tracking down the right UI hooks.

## Disclaimer

Gemnium is an independent, unofficial build of the open-source Chromium project and is not affiliated with, endorsed by, or supported by Google LLC.
