#!/bin/zsh
set -e
cd "$(dirname "$0")"

if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew is required to install yt-dlp and FFmpeg."
  echo "Install it from https://brew.sh, then run this file again."
  read -n 1 -s -r -p "Press any key to close..."
  exit 1
fi

brew install yt-dlp ffmpeg

echo ""
echo "Dependencies installed. Opening the Xcode project..."
open Converter.xcodeproj
