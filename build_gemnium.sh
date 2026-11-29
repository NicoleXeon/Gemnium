#!/usr/bin/env bash
set -euo pipefail

CHROMIUM_TAG="159.0.8154.33"
GEMNIUM_REVISION="-r4"
WORKDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="gemnium-builder:latest"
CONTAINER_NAME="gemnium-builder"
CONTAINER_USER="builder"

cd "$WORKDIR"
mkdir -p "$WORKDIR/patches" "$WORKDIR/ccache" "$WORKDIR/releases"

# 0. Mount dedicated ccache volume if configured in /etc/fstab
if [ -f /etc/fstab ] && grep -qs "$WORKDIR/ccache" /etc/fstab && ! mountpoint -q "$WORKDIR/ccache"; then
  echo "==> Mounting $WORKDIR/ccache..."
  sudo mount "$WORKDIR/ccache"
  docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
fi

# 1. Idempotent Dockerfile generation
cat << 'DOCKERFILE' > "$WORKDIR/Dockerfile.tmp"
FROM ubuntu:24.04

ARG USER_ID=1000
ARG GROUP_ID=1000
ARG BUILDER_USER=builder
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      ccache \
      curl \
      file \
      git \
      gnupg \
      imagemagick \
      jq \
      librsvg2-bin \
      lsb-release \
      python3 \
      python3-pip \
      rsync \
      sudo \
      unzip \
      wget \
      xz-utils \
      zip && \
    rm -rf /var/lib/apt/lists/*

RUN userdel -r ubuntu 2>/dev/null || true && \
    groupadd -f -g "${GROUP_ID}" "${BUILDER_USER}" && \
    useradd -m -u "${USER_ID}" -g "${GROUP_ID}" -s /bin/bash "${BUILDER_USER}" && \
    echo "${BUILDER_USER} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${BUILDER_USER}" && \
    chmod 0440 "/etc/sudoers.d/${BUILDER_USER}"

USER ${BUILDER_USER}
WORKDIR /workspace
DOCKERFILE

NEED_IMAGE_BUILD=0
if [ ! -f "$WORKDIR/Dockerfile" ] || ! cmp -s "$WORKDIR/Dockerfile.tmp" "$WORKDIR/Dockerfile"; then
  mv "$WORKDIR/Dockerfile.tmp" "$WORKDIR/Dockerfile"
  NEED_IMAGE_BUILD=1
else
  rm -f "$WORKDIR/Dockerfile.tmp"
fi

if ! docker image inspect "$IMAGE_NAME" >/dev/null 2>&1; then
  NEED_IMAGE_BUILD=1
fi

if [ "$NEED_IMAGE_BUILD" -eq 1 ]; then
  echo "==> Building Docker image $IMAGE_NAME..."
  docker build --network=host \
    --build-arg USER_ID="$(id -u)" \
    --build-arg GROUP_ID="$(id -g)" \
    --build-arg BUILDER_USER="$CONTAINER_USER" \
    -t "$IMAGE_NAME" \
    "$WORKDIR"
  docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
fi

# 2. Idempotent persistent container lifecycle
if ! docker container inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
  echo "==> Creating persistent container $CONTAINER_NAME..."
  docker run -d \
    --name "$CONTAINER_NAME" \
    --network=host \
    -v "$WORKDIR:$WORKDIR" \
    -w "$WORKDIR" \
    "$IMAGE_NAME" \
    sleep infinity >/dev/null
elif [ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME")" != "true" ]; then
  echo "==> Starting existing container $CONTAINER_NAME..."
  docker start "$CONTAINER_NAME" >/dev/null
fi

# 3. Generate inner container build script
cat << 'INNER' > "$WORKDIR/.inner_build.sh"
#!/usr/bin/env bash
set -euo pipefail

CHROMIUM_TAG="$1"
WORKDIR="$2"
GEMNIUM_REVISION="${3:-}"
CHROMIUM_REPO="https://chromium.googlesource.com/chromium/src.git"

cd "$WORKDIR"

GOOGLE_API_KEY=""
GOOGLE_DEFAULT_CLIENT_ID=""
GOOGLE_DEFAULT_CLIENT_SECRET=""
if [ -f "$WORKDIR/apikeys.env" ]; then
  set -a
  source "$WORKDIR/apikeys.env"
  set +a
fi

ANDROID_KEYSTORE_PATH=""
ANDROID_KEYSTORE_NAME=""
ANDROID_KEYSTORE_PASSWORD=""
if [ -f "$WORKDIR/signing.env" ]; then
  set -a
  source "$WORKDIR/signing.env"
  set +a
fi

# Isolated ccache configuration
export CCACHE_DIR="$WORKDIR/ccache"
export CCACHE_BASEDIR="$WORKDIR/chromium/src"
export CCACHE_SLOPPINESS="include_file_mtime,time_macros"
export CCACHE_NOHASHDIR="true"
export CCACHE_COMPRESS="true"
ccache --max-size=75G >/dev/null

# depot_tools & bootstrap
if [ ! -d "$WORKDIR/depot_tools/.git" ]; then
  echo "==> Cloning depot_tools..."
  git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "$WORKDIR/depot_tools"
fi
export PATH="$WORKDIR/depot_tools:$PATH"

if [ ! -f "$WORKDIR/depot_tools/python3_bin_reldir.txt" ]; then
  echo "==> Bootstrapping depot_tools..."
  DEPOT_TOOLS_UPDATE=1 "$WORKDIR/depot_tools/ensure_bootstrap"
fi
export DEPOT_TOOLS_UPDATE=0
export GCLIENT_SUPPRESS_GIT_VERSION_WARNING=1

# .gclient config for Android
mkdir -p "$WORKDIR/chromium"
cat << 'GCLIENT' > "$WORKDIR/chromium/.gclient"
solutions = [
  {
    "name": "src",
    "url": "https://chromium.googlesource.com/chromium/src.git",
    "managed": False,
    "custom_deps": {},
    "custom_vars": {},
  },
]
target_os = ["android"]
GCLIENT

# Shallow tag fetch & gclient sync (only runs when CHROMIUM_TAG changes)
mkdir -p "$WORKDIR/chromium/src"
cd "$WORKDIR/chromium/src"

if [ ! -d .git ]; then
  git init
  git remote add origin "$CHROMIUM_REPO"
fi

CURRENT_TAG=""
if [ -f "$WORKDIR/chromium/.synced_tag" ]; then
  CURRENT_TAG="$(cat "$WORKDIR/chromium/.synced_tag")"
fi

if [ "$CURRENT_TAG" != "$CHROMIUM_TAG" ]; then
  echo "==> Fetching upstream Chromium tag $CHROMIUM_TAG (shallow)..."
  git fetch --depth 1 origin "+refs/tags/${CHROMIUM_TAG}:refs/tags/${CHROMIUM_TAG}"
  git checkout -f -B gemnium-base "refs/tags/${CHROMIUM_TAG}"
  git clean -fd -e out/

  echo "==> Cleaning stale git locks and running gclient sync (--jobs=4)..."
  find "$WORKDIR/chromium/src" -path "*/.git/*.lock" -delete 2>/dev/null || true
  gclient sync -D --no-history --nohooks --jobs=4

  if [ ! -f /var/lib/gemnium-deps.stamp ]; then
    echo "==> Installing Chromium Android build dependencies..."
    sudo ./build/install-build-deps.sh --android --no-prompt
    sudo touch /var/lib/gemnium-deps.stamp
  fi

  echo "==> Running gclient runhooks..."
  gclient runhooks
  echo "$CHROMIUM_TAG" > "$WORKDIR/chromium/.synced_tag"
  rm -f "$WORKDIR/chromium/.applied_patches_hash"
else
  echo "==> Chromium $CHROMIUM_TAG already synced; skipping fetch/sync."
  if [ ! -f /var/lib/gemnium-deps.stamp ]; then
    echo "==> Installing Chromium Android build dependencies..."
    sudo ./build/install-build-deps.sh --android --no-prompt
    sudo touch /var/lib/gemnium-deps.stamp
  fi
fi

# 4. Declarative patch, icon & string branding overlay
shopt -s nullglob
PATCH_FILES=("$WORKDIR"/patches/*.patch)
ICON_FILES=("$WORKDIR"/icons/android_res/mipmap-*/*.png)
shopt -u nullglob

BRANDING_REV="gemnium-strings-v1"
if [ "${#PATCH_FILES[@]}" -eq 0 ] && [ "${#ICON_FILES[@]}" -eq 0 ]; then
  DESIRED_PATCH_HASH="$(printf '%s\n%s\n' "$BRANDING_REV" "$GEMNIUM_REVISION" | sha256sum | awk '{print $1}')"
else
  DESIRED_PATCH_HASH="$( (printf '%s\n%s\n' "$BRANDING_REV" "$GEMNIUM_REVISION"; sha256sum "${PATCH_FILES[@]}" "${ICON_FILES[@]}") | sha256sum | awk '{print $1}' )"
fi

APPLIED_PATCH_HASH=""
if [ -f "$WORKDIR/chromium/.applied_patches_hash" ]; then
  APPLIED_PATCH_HASH="$(cat "$WORKDIR/chromium/.applied_patches_hash")"
fi

if [ "$DESIRED_PATCH_HASH" != "$APPLIED_PATCH_HASH" ]; then
  echo "==> Resetting source tree to $CHROMIUM_TAG and applying ${#PATCH_FILES[@]} patch(es)..."
  git reset --hard "refs/tags/${CHROMIUM_TAG}"
  git clean -fd -e out/
  for p in "${PATCH_FILES[@]}"; do
    echo "    -> Applying $(basename "$p")"
    git apply --whitespace=nowarn "$p"
  done

  ABOUT_JAVA="$WORKDIR/chromium/src/chrome/android/java/src/org/chromium/chrome/browser/about_settings/AboutChromeSettings.java"
  if [ -f "$ABOUT_JAVA" ] && grep -q 'GEMNIUM_REVISION = ""' "$ABOUT_JAVA"; then
    python3 - "$ABOUT_JAVA" "$GEMNIUM_REVISION" << 'REVEOF'
import sys
from pathlib import Path

path = Path(sys.argv[1])
rev = sys.argv[2]
escaped = rev.replace("\\", "\\\\").replace('"', '\\"')
text = path.read_text(encoding="utf-8")
path.write_text(text.replace('GEMNIUM_REVISION = "";', f'GEMNIUM_REVISION = "{escaped}";', 1), encoding="utf-8")
REVEOF
    echo "    -> Set About Gemnium version suffix to '${GEMNIUM_REVISION}'"
  fi

  if [ -d "$WORKDIR/icons/android_res" ]; then
    echo "==> Overlaying Gemnium adaptive launcher icons..."
    for density in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
      SRC_DIR="$WORKDIR/icons/android_res/mipmap-${density}"
      DST_DIR="$WORKDIR/chromium/src/chrome/android/java/res_chromium_base/mipmap-${density}"
      cp -f "$SRC_DIR/ic_launcher.png" "$DST_DIR/app_icon.png"
      cp -f "$SRC_DIR/ic_launcher_foreground.png" "$DST_DIR/layered_app_icon.png"
      cp -f "$SRC_DIR/ic_launcher_background.png" "$DST_DIR/layered_app_icon_background.png"
    done
  fi

  echo "==> Rebranding GRIT UI strings (Chromium/Chrome -> Gemnium)..."
  python3 - << 'PYEOF'
import os
import re

TARGET_DIRS = [
    "chrome/app",
    "chrome/browser/ui/android/strings",
    "components",
    "extensions/strings",
    "ui/strings",
]
EXTENSIONS = (".grd", ".grdp", ".xtb")

TAG_SPLIT_RE = re.compile(r"(<[^>]+>)")
CHROMIUM_RE = re.compile(r"\bChromium\b(?!\s+Authors\b)")
CHROME_RE = re.compile(
    r"(?:\bGoogle\s+)?\bChrome\b(?!\s+(?:Web Store|OS|Remote Desktop|Custom Tabs)\b)"
)

modified_files = 0
for base_dir in TARGET_DIRS:
    if not os.path.isdir(base_dir):
        continue
    for root, _, files in os.walk(base_dir):
        for fname in files:
            if not fname.endswith(EXTENSIONS):
                continue
            fpath = os.path.join(root, fname)
            with open(fpath, "r", encoding="utf-8") as f:
                original = f.read()
            if "Chromium" not in original and "Chrome" not in original:
                continue

            parts = TAG_SPLIT_RE.split(original)
            for idx in range(0, len(parts), 2):
                text = parts[idx]
                if "Chromium" in text:
                    text = CHROMIUM_RE.sub("Gemnium", text)
                if "Chrome" in text:
                    text = CHROME_RE.sub("Gemnium", text)
                parts[idx] = text

            updated = "".join(parts)
            if updated != original:
                with open(fpath, "w", encoding="utf-8") as f:
                    f.write(updated)
                modified_files += 1

print(f"    -> Rebranded {modified_files} string resource file(s).")
PYEOF

  echo "$DESIRED_PATCH_HASH" > "$WORKDIR/chromium/.applied_patches_hash"
else
  echo "==> Patch, icon & string set unchanged ($DESIRED_PATCH_HASH); keeping working tree."
fi

# 5. Idempotent GN args (stock Android defaults + custom package ID + ccache-compatible non-module C++)
mkdir -p "$WORKDIR/chromium/src/out/Release"
cat << GNARGS > "$WORKDIR/chromium/src/out/Release/args.gn.tmp"
is_desktop_android = true
target_os = "android"
target_cpu = "arm64"
chrome_public_manifest_package = "com.gemnium.browser"
is_component_build = false
is_debug = false
is_official_build = true
dcheck_always_on = false
symbol_level = 0
blink_symbol_level = 0
chrome_pgo_phase = 0
ffmpeg_branding = "Chrome"
proprietary_codecs = true
disable_fieldtrial_testing_config = true
enable_reporting = false
use_clang_modules = false
use_siso = true
cc_wrapper = "ccache"
google_api_key = "${GOOGLE_API_KEY}"
google_default_client_id = "${GOOGLE_DEFAULT_CLIENT_ID}"
google_default_client_secret = "${GOOGLE_DEFAULT_CLIENT_SECRET}"
GNARGS

if [ -n "$ANDROID_KEYSTORE_PATH" ] && [ -n "$ANDROID_KEYSTORE_NAME" ] && [ -n "$ANDROID_KEYSTORE_PASSWORD" ]; then
  cat << SIGNARGS >> "$WORKDIR/chromium/src/out/Release/args.gn.tmp"
android_keystore_path = "${ANDROID_KEYSTORE_PATH}"
android_keystore_name = "${ANDROID_KEYSTORE_NAME}"
android_keystore_password = "${ANDROID_KEYSTORE_PASSWORD}"
SIGNARGS
fi

if [ ! -f "$WORKDIR/chromium/src/out/Release/args.gn" ] || \
   ! cmp -s "$WORKDIR/chromium/src/out/Release/args.gn.tmp" "$WORKDIR/chromium/src/out/Release/args.gn"; then
  mv "$WORKDIR/chromium/src/out/Release/args.gn.tmp" "$WORKDIR/chromium/src/out/Release/args.gn"
  echo "==> Generating Ninja/Siso build files..."
  gn gen out/Release
else
  rm -f "$WORKDIR/chromium/src/out/Release/args.gn.tmp"
  if [ ! -f "$WORKDIR/chromium/src/out/Release/build.ninja" ]; then
    gn gen out/Release
  fi
fi

echo "==> Building chrome_public_apk (${CHROMIUM_TAG}${GEMNIUM_REVISION})..."
autoninja -C out/Release chrome_public_apk

# 6. Export named release APK & SHA-256 checksum
APK_SRC="$WORKDIR/chromium/src/out/Release/apks/ChromePublic.apk"
APK_NAME="Gemnium-${CHROMIUM_TAG}${GEMNIUM_REVISION}-arm64-v8a.apk"
RELEASE_DIR="$WORKDIR/releases"

if [ ! -f "$APK_SRC" ]; then
  echo "ERROR: Expected built APK not found at $APK_SRC" >&2
  exit 1
fi

mkdir -p "$RELEASE_DIR"
cp -f "$APK_SRC" "$RELEASE_DIR/$APK_NAME"
(
  cd "$RELEASE_DIR"
  sha256sum "$APK_NAME" > "${APK_NAME}.sha256"
)

echo "==> Packaged release artifact:"
echo "    $RELEASE_DIR/$APK_NAME"
cat "$RELEASE_DIR/${APK_NAME}.sha256"

echo "==> Build finished (${CHROMIUM_TAG}${GEMNIUM_REVISION}). ccache stats:"
ccache -s
INNER

chmod +x "$WORKDIR/build_gemnium.sh" "$WORKDIR/.inner_build.sh"
docker exec -u "$CONTAINER_USER" "$CONTAINER_NAME" "$WORKDIR/.inner_build.sh" "$CHROMIUM_TAG" "$WORKDIR" "$GEMNIUM_REVISION"
