#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
build="$root/.build"
name='수업 자막.app'
mkdir -p "$build"
stage="$(mktemp -d "$build/app.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/$name"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$root/Info.plist" "$bundle/Contents/"
cp "$root/engine/captions.py" "$bundle/Contents/Resources/"
cp -R "$root/Resources/." "$bundle/Contents/Resources/"
iconset="$stage/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$root/Assets/AppIcon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$root/Assets/AppIcon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns -o "$bundle/Contents/Resources/AppIcon.icns" "$iconset"
plutil -lint "$bundle/Contents/Info.plist"
xcrun swiftc -O -target arm64-apple-macos15.0 "$root"/Sources/*.swift \
    -o "$bundle/Contents/MacOS/ClassroomCaptions"

identity="${CAPTIONS_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity="$(security find-identity -v -p codesigning | awk '/Developer ID Application:/ {print $2; exit}')"
fi
codesign --force --timestamp=none --sign "${identity:--}" "$bundle"
codesign --verify --strict "$bundle"

destination="$build/$name"
if [[ "${1:-}" == '--install' ]]; then
    destination="$HOME/Applications/$name"
    mkdir -p "$HOME/Applications"
fi
if [[ -e "$destination" ]]; then
    current_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$destination/Contents/Info.plist")"
    if [[ "$current_id" != 'io.github.hyun2xyz.classroom-captions' ]]; then
        printf 'Different app already exists at %s\n' "$destination" >&2
        exit 1
    fi
    mv "$destination" "$stage/previous.app"
fi
if ! mv "$bundle" "$destination"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$destination"; fi
    exit 1
fi
printf '%s\n' "$destination"
