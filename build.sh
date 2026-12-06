#!/bin/zsh
# Builds Winery and packages it as build.noindex/Winery.app
# (".noindex" keeps Spotlight and Launchpad from listing this copy next to the installed app)
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=build.noindex/Winery.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Winery "$APP/Contents/MacOS/Winery"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/en.lproj Resources/es.lproj "$APP/Contents/Resources/"

# Icon (generated once from scripts/make-icon.swift)
if [[ ! -f Resources/AppIcon.icns ]]; then
  TMP=$(mktemp -d)
  swift scripts/make-icon.swift "$TMP/icon.png"
  mkdir "$TMP/AppIcon.iconset"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# DXVK-macOS (DirectX 10/11 through Vulkan/MoltenVK), pinned to one release and checked by SHA-256.
DXVK_URL="https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz"
DXVK_SHA="acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477"
DXVK_TGZ=.build/dxvk/dxvk.tar.gz
if [[ ! -f "$DXVK_TGZ" ]] || [[ "$(shasum -a 256 "$DXVK_TGZ" | cut -d' ' -f1)" != "$DXVK_SHA" ]]; then
  mkdir -p .build/dxvk
  curl -fsSL -o "$DXVK_TGZ" "$DXVK_URL"
fi
if [[ "$(shasum -a 256 "$DXVK_TGZ" | cut -d' ' -f1)" != "$DXVK_SHA" ]]; then
  echo "DXVK download does not match its SHA-256; not bundling it." >&2
else
  rm -rf .build/dxvk/x && mkdir -p .build/dxvk/x
  tar -xzf "$DXVK_TGZ" -C .build/dxvk/x --strip-components=1
  mkdir -p "$APP/Contents/Resources/dxvk"
  cp -R .build/dxvk/x/x64 .build/dxvk/x/x32 Resources/dxvk/LICENSE "$APP/Contents/Resources/dxvk/"
fi

# Mouse clicks for pointer-input programs such as Unity 6 games (Native/, see PointerFix.swift).
# Rebuilt with mingw-w64 when it is installed; otherwise the copies kept in Resources/native are used.
if command -v x86_64-w64-mingw32-gcc >/dev/null && command -v i686-w64-mingw32-gcc >/dev/null; then
  Native/build.sh "$PWD/Resources/native"
else
  echo "mingw-w64 not found: using the prebuilt files in Resources/native" >&2
fi
mkdir -p "$APP/Contents/Resources/native"
cp -R Resources/native/x64 Resources/native/x32 "$APP/Contents/Resources/native/"

codesign --force --sign - "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" 2>/dev/null || true
echo "Done: $APP"
