#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
dest="dist/ALFRED Edge Lab.app"
swift build -c release --product EdgeLab
Tools/MakeIcon.sh
stage=$(mktemp -d .build/bundle.XXXXXX)
app="$stage/ALFRED Edge Lab.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Tools/Info.plist "$app/Contents/Info.plist"
cp dist/EdgeLab.icns "$app/Contents/Resources/"
cp .build/release/EdgeLab "$app/Contents/MacOS/EdgeLab"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
file "$app/Contents/MacOS/EdgeLab"
zip="$stage/ALFRED-Edge-Lab-Mac.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
unzip -tq "$zip"

# Keep a running copy intact until the replacement passes verification.
if [ -e "$dest" ]; then
    mv "$dest" "$stage/previous.app"
fi
mv "$app" "$dest"
mv "$zip" dist/
