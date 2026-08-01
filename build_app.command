#!/bin/zsh
set -e
cd "$(dirname "$0")"

xcodebuild \
  -project Converter.xcodeproj \
  -scheme Converter \
  -configuration Release \
  -derivedDataPath "$PWD/build" \
  CODE_SIGNING_ALLOWED=NO \
  build

BUILT_APP="$PWD/build/Build/Products/Release/Converter.app"
ARCHIVE="$PWD/dist/Converter-macOS.zip"
if [[ -d "$BUILT_APP" ]]; then
  mkdir -p "$PWD/dist"
  ditto -c -k --sequesterRsrc --keepParent "$BUILT_APP" "$ARCHIVE"
  open -R "$BUILT_APP" 2>/dev/null || true
  echo "Built: $BUILT_APP"
  echo "Packaged: $ARCHIVE"
else
  echo "Build completed, but the .app location was not found. Check Xcode's build output."
fi
