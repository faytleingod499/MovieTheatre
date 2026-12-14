#!/bin/bash
# Builds out/MovieTheatre-<version>.zip. GODOT=<Godot 3.5 binary> ./build.sh
set -e
cd "$(dirname "$0")"
GODOT=${GODOT:-godot}
"$GODOT" --no-window -s pack.gd >/dev/null
V=$(python3 -c "import json;print(json.load(open('thunderstore/manifest.json'))['version_number'])")
T=$(mktemp -d)
cp thunderstore/manifest.json thunderstore/README.md thunderstore/CHANGELOG.md thunderstore/icon.png LICENSE "$T/"
mkdir -p "$T/GDWeave/mods/MovieTheatre" out
cp package/MovieTheatre/manifest.json package/MovieTheatre/MovieTheatre.pck "$T/GDWeave/mods/MovieTheatre/"
rm -f "out/MovieTheatre-$V.zip"
(cd "$T" && zip -qr - .) > "out/MovieTheatre-$V.zip"
rm -rf "$T"
echo "out/MovieTheatre-$V.zip"
