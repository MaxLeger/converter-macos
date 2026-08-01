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

APP="$PWD/build/Build/Products/Release/Converter.app"
if [[ -d "$APP" ]]; then
  open -R "$APP"
  echo "Built: $APP"
else
  echo "Build completed, but the .app location was not found. Check Xcode's build output."
fi
