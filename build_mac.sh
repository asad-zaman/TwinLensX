#!/bin/sh
# Builds the release app and installs it in ~/Applications.
set -e
cd "$(dirname "$0")"
"${FLUTTER:-flutter}" build macos --release
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/TwinLensX.app"
cp -R build/macos/Build/Products/Release/twinlens.app "$HOME/Applications/TwinLensX.app"
# On an Apple silicon Mac, drop the Intel half. Otherwise an Intel program (such as an
# Intel build of git) starts the app in Intel mode, and macOS warns about it.
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then
  APP="$HOME/Applications/TwinLensX.app"
  find "$APP" -type f | while read -r f; do
    case "$(lipo -archs "$f" 2>/dev/null)" in
      *x86_64*arm64*|*arm64*x86_64*) lipo "$f" -thin arm64 -output "$f" ;;
    esac
  done
  codesign --force --deep --sign - "$APP"
fi
echo "Installed $HOME/Applications/TwinLensX.app"
