#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
bash "$project_dir/scripts/build.sh"
app_dir="$project_dir/build/Orca Workspace Pets.app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app_dir/Contents/Info.plist")"
build_arch="$(uname -m)"
archive="$project_dir/build/OrcaWorkspacePets-$version-macos-$build_arch.zip"

codesign --verify --deep --strict "$app_dir"
ditto --norsrc --noextattr --noqtn --noacl -c -k --keepParent "$app_dir" "$archive"
printf '%s\n' "$archive"
