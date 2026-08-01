#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "FFmpeg is required. Run setup.command first."
  exit 1
fi

SAMPLE_ROOT="$PWD/samples"
GENERATED_ROOT="$SAMPLE_ROOT/generated"
SAMPLE_OUTPUT="$SAMPLE_ROOT/slide-deck-demo.mp4"
mkdir -p "$GENERATED_ROOT" "$PWD/.build/sample-module-cache"

xcrun swift \
  -module-cache-path "$PWD/.build/sample-module-cache" \
  scripts/CreateSampleSlides.swift \
  "$GENERATED_ROOT"

narration=(
  "Converter keeps download and analysis separate. After a media file is saved, you can start a private local analysis whenever you are ready."
  "The visual timeline samples only one small frame per second. Perceptual hashes, color histograms, and luma differences identify stable slide changes without heavy frame by frame vision inference."
  "Converter aligns the complete timestamped transcript with each referenced representative slide. Optional optical character recognition can add searchable metadata, while the image and transcript remain authoritative."
  "The published folder contains transcript dot JSON, aligned dot JSON, and only the slide images referenced by the aligned timeline. Optical character recognition, when available, stays optional metadata."
)

for index in {1..4}; do
  padded=$(printf "%02d" "$index")
  say -v Samantha -r 185 -o "$GENERATED_ROOT/voice-$padded.aiff" "${narration[$index]}"
  ffmpeg -hide_banner -loglevel error -y \
    -loop 1 -i "$GENERATED_ROOT/slide-$padded.png" \
    -i "$GENERATED_ROOT/voice-$padded.aiff" \
    -vf "scale=1280:720:flags=lanczos,format=yuv420p" \
    -af "apad" \
    -t 9 -r 30 \
    -c:v libx264 -preset veryfast -crf 20 \
    -c:a aac -b:a 128k \
    "$GENERATED_ROOT/segment-$padded.mp4"
done

CONCAT_LIST="$GENERATED_ROOT/segments.txt"
: > "$CONCAT_LIST"
for segment in "$GENERATED_ROOT"/segment-*.mp4; do
  printf "file '%s'\n" "$segment" >> "$CONCAT_LIST"
done

ffmpeg -hide_banner -loglevel error -y \
  -f concat -safe 0 -i "$CONCAT_LIST" \
  -c copy -movflags +faststart \
  "$SAMPLE_OUTPUT"

echo "Created: $SAMPLE_OUTPUT"
