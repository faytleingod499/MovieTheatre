#!/bin/sh
# Runs inside the decompiled game. Needs Godot 3.5.3, ffmpeg, and a 90 s test clip at /tmp/clip90.mp4.
here="$(cd "$(dirname "$0")" && pwd)"
GAME=${GAME:-/home/claude/wf-game/decomp}
GODOT=${GODOT:-/home/claude/godot/Godot_v3.5.3-stable_linux_headless.64}
[ -f /tmp/clip90.mp4 ] || ffmpeg -v error -f lavfi -i testsrc2=s=1280x720:r=30 -f lavfi -i sine=f=440 -t 90 -c:v libx264 -preset veryfast -c:a aac -y /tmp/clip90.mp4
mkdir -p "$GAME/mods" && ln -sfn "$here/../source/mods/MovieTheatre" "$GAME/mods/MovieTheatre"
TESTS="$here" timeout 330 "$GODOT" --path "$GAME" -s "$here/e_mt.gd" 2>&1 | grep -E "^(ok|FAIL|SUMMARY|positions|after)|MovieTheatre|mods/" 
