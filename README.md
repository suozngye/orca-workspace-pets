# Orca Workspace Pets

A small macOS desktop companion that turns active and recent Orca workspaces into floating sea-animal icons. Watch Agent activity, preview the latest reply, and open a workspace while working in another app.

This project is independently maintained. It connects to your running Orca installation through the Orca CLI.

## Features

- A draggable floating strip with five workspace icons and an expandable workspace list.
- Workspace ordering by local pins, requests for your attention, running Agents, unread replies, and recent activity.
- Live status updates every four seconds, with multiple Agents summarized under their workspace.
- Hover previews with the task title, latest reply, and update time.
- Click to open a Git workspace or Bot in Orca.
- Local pinning, hiding, saved window position, and screen-edge snapping.
- A menu-bar whale and the global `Option + O` shortcut to show or hide the strip.

The interface currently uses Chinese labels.

## Requirements

- macOS 13 or later.
- Orca installed at `/Applications/Orca.app` and running.
- An Orca build providing `worktree ps --json`, `worktree activate`, and `bot list` commands. Development and local verification used Orca 1.4.301.
- Apple's Command Line Tools for building from source.

The companion processes workspace metadata locally through the installed Orca CLI. Pins, hidden workspaces, and window position are stored in macOS preferences.

## Install

Download the macOS archive from this repository's Releases page, extract it, and move `Orca Workspace Pets.app` to your Applications folder. Open Orca, then open the companion.

Release builds use local ad-hoc code signing. macOS may require you to approve opening a downloaded build through its normal security controls.

## Use

- Hover an icon to preview progress. Right-click and choose `查看进展` to open the same preview.
- Click an icon to open the corresponding workspace or Bot in Orca.
- Right-click to pin, unpin, or hide an icon.
- Click `+N` to browse the other workspaces and pin a workspace with its pin button.
- Drag the six dots on the left to move the strip.
- Press `Option + O` to show or hide the strip while the companion is running.
- Use the menu-bar whale to show, hide, refresh, restore hidden icons, or quit.

The shortcut occupies the macOS key combination normally used to type `ø`. Shortcut registration failures are shown in the menu bar.

## Build and test

```sh
bash scripts/build.sh
bash scripts/test.sh
"build/Orca Workspace Pets.app/Contents/MacOS/OrcaWorkspacePets" --check
```

The build script produces `build/Orca Workspace Pets.app` for the architecture of the build machine. The release archive identifies its architecture in the filename.

To build a release archive, run `bash scripts/package.sh`. Packaging removes macOS extended file metadata and maps build-machine source paths to relative paths.

The tests cover workspace decoding, Agent status aggregation, preview and list lifecycle, preference persistence, and global shortcut registration and event dispatch. The `--check` command verifies connectivity to a running Orca installation.

## Current limitations

- Git workspace navigation uses Orca's existing selected conversation.
- Ordinary folder workspaces require navigation through Orca's sidebar. Bot home workspaces use Orca's Bot links.
- Agent completion indicators describe the latest Agent turn.
- If Orca becomes unavailable, the companion retains the last snapshot, displays a disconnected state, and retries automatically.

## 中文说明

这是一个 macOS 桌面悬浮小应用，把活跃和近期的 Orca 工作区变成海洋动物图标。悬停查看进展，点击打开工作区，右键固定或隐藏。按 `Option + O` 显示或隐藏悬浮条。

运行前需要安装并打开 Orca。源码构建使用上面的三个命令。发布版采用本地签名，首次打开时可能需要在 macOS 安全设置中确认。

## License

The application source is distributed under the MIT License. The Twemoji app-icon artwork is distributed under CC BY 4.0 with attribution included in the source and app bundle. [MIT license](LICENSE) · [Artwork attribution](NOTICE.md)
