#!/bin/bash
# Direct projection tests, distinct from filming the monitor with an actual phone.
set -euo pipefail
clips=${1:?Pass the folder containing IMG_8212-score-stabilized.mp4 and IMG_8274.MOV}
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -f "$work/geometry" && rmdir "$work"' EXIT
c++ -std=c++17 -O3 -Wall -Wextra -I"$root/shared/score" "$root/tools/score-scan/geometry.cpp" \
    "$root/shared/score/ScorePanel.cpp" -o "$work/geometry"
ffmpeg -v error -i "$clips/IMG_8212-score-stabilized.mp4" -fps_mode passthrough \
    -pix_fmt rgba -f rawvideo - | "$work/geometry" rex
ffmpeg -v error -apply_cropping none -i "$clips/IMG_8274.MOV" \
    -vf 'trim=start_frame=0:end_frame=66,crop=1536:406:288:490' -fps_mode passthrough \
    -pix_fmt rgba -f rawvideo - | "$work/geometry" china
