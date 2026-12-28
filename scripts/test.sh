#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$project_dir/build"
swiftc -swift-version 5 -framework AppKit -framework SwiftUI -framework Carbon \
  "$project_dir/Sources/Workspace.swift" \
  "$project_dir/Sources/OrcaClient.swift" \
  "$project_dir/Sources/WorkspaceStore.swift" \
  "$project_dir/Sources/GlobalShortcut.swift" \
  "$project_dir/Sources/PanelBehavior.swift" \
  "$project_dir/Sources/CompanionViews.swift" \
  "$project_dir/Tests/main.swift" \
  -o "$project_dir/build/WorkspaceChecks"
"$project_dir/build/WorkspaceChecks"
