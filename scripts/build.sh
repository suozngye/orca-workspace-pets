#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
app_dir="$project_dir/build/Orca Workspace Pets.app"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"

build_arch="$(uname -m)"
swiftc -swift-version 5 -target "$build_arch-apple-macosx13.0" -O -framework AppKit -framework SwiftUI -framework Carbon \
  -gnone -file-prefix-map "$project_dir=." -debug-prefix-map "$project_dir=." \
  "$project_dir"/Sources/*.swift \
  -o "$app_dir/Contents/MacOS/OrcaWorkspacePets"

cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
if [[ -n "${BUNDLE_ID:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$app_dir/Contents/Info.plist"
fi
swift "$project_dir/scripts/make-icon.swift" "$project_dir/build/AppIcon.iconset" "$project_dir/Resources/whale.png"
iconutil --convert icns "$project_dir/build/AppIcon.iconset" --output "$app_dir/Contents/Resources/AppIcon.icns"
cp "$project_dir/LICENSE" "$project_dir/NOTICE.md" "$project_dir/Resources/LICENSE-Twemoji.txt" "$app_dir/Contents/Resources/"

xattr -cr "$app_dir"
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
