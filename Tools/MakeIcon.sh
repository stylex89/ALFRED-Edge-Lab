#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=.build-icon
iconset="$work/EdgeLab.iconset"
mkdir -p "$iconset" "$work/ModuleCache" dist
if [ ! -x "$work/MakeIcon" ] || [ Tools/MakeIcon.swift -nt "$work/MakeIcon" ]; then
    xcrun swiftc -module-cache-path "$work/ModuleCache" Tools/MakeIcon.swift -o "$work/MakeIcon"
fi
"$work/MakeIcon" "$iconset"
if ! iconutil --convert icns --output "$work/EdgeLab.icns" "$iconset" 2>"$work/iconutil.log"; then
    echo "iconutil nicht verfügbar oder eingeschränkt. Erzeuge ICNS mit ImageIO." >&2
    "$work/MakeIcon" "$iconset" "$work/EdgeLab.icns"
fi
cp "$work/EdgeLab.icns" dist/EdgeLab.icns
