# Link Downloader — native Swift macOS app

A local SwiftUI app for downloading permitted media as MP3 audio or MP4 video.

## Setup

1. Double-click `setup.command` once. It installs Homebrew if needed, followed by `yt-dlp` and FFmpeg.
2. Open `Converter.xcodeproj` in Xcode.
3. Press Command-R to run.

## Build a standalone app

Double-click `build_app.command`. The built app appears at:

`build/Build/Products/Release/Converter.app`

## Features

- MP3 output at 128, 192, 256, or 320 kbps
- MP4 output at Best, 1080p, 720p, or 480p
- Prefers H.264/AAC for broadly compatible MP4 files, with fallback to the best available streams
- Single videos and playlists
- Optional metadata and thumbnail embedding
- Native folder picker, progress display, logs, and cancellation

Use only with media you own, public-domain media, or content you have permission to download.

## App icon

The supplied stamp artwork is included as the native macOS `AppIcon` asset at all required 1x and 2x sizes.
