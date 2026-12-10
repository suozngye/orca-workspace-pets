import AppKit
import Carbon
import Combine
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class CompanionApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let store = WorkspaceStore()
    private var panel: FloatingPanel!
    private var statusItem: NSStatusItem!
    private var screenObserver: NSObjectProtocol?
    private var previewPanel: FloatingPanel?
    private var previewSubscription: AnyCancellable?
    private var shortcut: GlobalShortcut?
    private var shortcutError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        createPanel()
        createStatusItem()
        registerShortcut()
        store.onLayoutChange = { [weak self] in
            self?.resizePanel()
            self?.positionPreview()
        }
        store.onStatusChange = { [weak self] in self?.updateStatusItem() }
        previewSubscription = store.$previewID.removeDuplicates().sink { [weak self] id in
            self?.updatePreview(id)
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.keepPanelOnScreen() }
        store.start()
        panel.orderFrontRegardless()
    }

    private func createPanel() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin: NSPoint
        if let saved = UserDefaults.standard.string(forKey: "panelOrigin") {
            origin = NSPointFromString(saved)
        } else {
            origin = NSPoint(x: screen.maxX - 352, y: screen.minY + 130)
        }
        panel = FloatingPanel(contentRect: NSRect(origin: origin, size: NSSize(width: 340, height: 112)),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Orca 工作区伙伴"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: CompanionBar(store: store) { [weak self] in
            self?.keepPanelOnScreen(snapping: true)
        })
        keepPanelOnScreen()
    }

    private func resizePanel() {
        let width = store.visible.isEmpty ? (store.workspaces.isEmpty ? 340 : 280) : 100 + store.visible.count * 68
        guard panel.frame.width != CGFloat(width) else { return }
        var frame = panel.frame
        frame.size.width = CGFloat(width)
        panel.setFrame(frame, display: true)
        keepPanelOnScreen()
    }

    private func keepPanelOnScreen(snapping: Bool = false) {
        guard let panel else { return }
        let frame = panel.frame
        let screen = NSScreen.screens.max {
            let left = $0.visibleFrame.intersection(frame)
            let right = $1.visibleFrame.intersection(frame)
            return left.width * left.height < right.width * right.height
        } ?? NSScreen.main
        guard let visible = screen?.visibleFrame.insetBy(dx: 8, dy: 8) else { return }
        var origin = NSPoint(
            x: min(max(frame.minX, visible.minX), visible.maxX - frame.width),
            y: min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        )
        if snapping {
            if origin.x - visible.minX < 28 { origin.x = visible.minX }
            if visible.maxX - origin.x - frame.width < 28 { origin.x = visible.maxX - frame.width }
            if origin.y - visible.minY < 28 { origin.y = visible.minY }
            if visible.maxY - origin.y - frame.height < 28 { origin.y = visible.maxY - frame.height }
        }
        panel.setFrameOrigin(origin)
        UserDefaults.standard.set(NSStringFromPoint(origin), forKey: "panelOrigin")
    }

    func windowDidMove(_ notification: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "panelOrigin")
    }

    private func updatePreview(_ id: String?) {
        if let previewPanel {
            panel.removeChildWindow(previewPanel)
            previewPanel.orderOut(nil)
            self.previewPanel = nil
        }
        guard let id, store.workspaces.contains(where: { $0.id == id }) else { return }
        let preview = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 342, height: 340),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        preview.title = "工作区进展"
        preview.isOpaque = false
        preview.backgroundColor = .clear
        preview.hasShadow = true
        preview.level = .floating
        preview.hidesOnDeactivate = false
        preview.becomesKeyOnlyIfNeeded = true
        preview.isReleasedWhenClosed = false
        preview.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        preview.contentView = NSHostingView(rootView:
            WorkspacePreview(store: store, workspaceID: id)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.13), lineWidth: 1))
                .padding(6)
        )
        previewPanel = preview
        positionPreview(for: id)
        panel.addChildWindow(preview, ordered: .above)
        preview.orderFrontRegardless()
    }

    private func positionPreview(for requestedID: String? = nil) {
        guard let previewPanel, let id = requestedID ?? store.previewID else { return }
        let height = previewPanel.contentView?.fittingSize.height ?? 340
        let size = NSSize(width: 342, height: min(max(height, 190), 450))
        let index = store.visible.firstIndex(where: { $0.id == id }) ?? 0
        let anchorX = panel.frame.minX + 80 + CGFloat(index) * 68
        let screen = NSScreen.screens.first { $0.visibleFrame.contains(panel.frame.origin) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame.insetBy(dx: 8, dy: 8) else { return }
        let x = min(max(anchorX - size.width / 2, visible.minX), visible.maxX - size.width)
        let above = panel.frame.maxY + 6
        let y = above + size.height <= visible.maxY ? above : panel.frame.minY - size.height - 6
        previewPanel.setFrame(NSRect(x: x, y: max(visible.minY, y), width: size.width, height: size.height), display: true)
    }

    private func createStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐋"
        statusItem.button?.font = .systemFont(ofSize: 15)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusItem()
    }

    private func updateStatusItem() {
        statusItem.button?.toolTip = shortcutError ?? store.connectionError
            ?? "Orca 工作区伙伴 · ⌥O 显示/隐藏 · \(store.runningCount) 个运行中 · \(store.waitingCount) 个等你处理"
    }

    private func registerShortcut() {
        let shortcut = GlobalShortcut(keyCode: UInt32(kVK_ANSI_O), modifiers: UInt32(optionKey)) { [weak self] in
            self?.togglePanel()
        }
        do {
            try shortcut.start()
            self.shortcut = shortcut
        } catch {
            shortcutError = "Option + O · \(error.localizedDescription)"
        }
        updateStatusItem()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: "Orca 工作区伙伴", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let status = NSMenuItem(title: store.connectionError == nil
            ? "\(store.workspaces.count) 个工作区 · \(store.runningCount) 个运行中 · \(store.waitingCount) 个待处理"
            : "连接暂时中断，会自动重试", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        let toggle = NSMenuItem(title: panel.isVisible ? "隐藏悬浮条" : "显示悬浮条",
                                action: #selector(togglePanel), keyEquivalent: shortcut?.isRegistered == true ? "o" : "")
        toggle.target = self
        toggle.keyEquivalentModifierMask = .option
        menu.addItem(toggle)
        if let shortcutError {
            let error = NSMenuItem(title: shortcutError, action: nil, keyEquivalent: "")
            error.isEnabled = false
            menu.addItem(error)
        }
        addMenuItem(menu, title: "刷新状态", action: #selector(refresh))
        addMenuItem(menu, title: "恢复隐藏的图标", action: #selector(restoreHidden))
        menu.addItem(.separator())
        addMenuItem(menu, title: "退出工作区伙伴", action: #selector(quit), key: "q")
    }

    private func addMenuItem(_ menu: NSMenu, title: String, action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            store.dismissTransientUI()
            panel.orderOut(nil)
        } else {
            keepPanelOnScreen()
            panel.orderFrontRegardless()
        }
    }

    @objc private func refresh() { store.refresh() }
    @objc private func restoreHidden() { store.restoreHidden() }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        shortcut?.stop()
        store.stop()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }
}

if CommandLine.arguments.contains("--check") {
    do {
        let snapshot = try OrcaClient().fetch()
        let summary: [String: Any] = [
            "connected": true,
            "workspaces": snapshot.worktrees.count,
            "running": snapshot.worktrees.reduce(0) { $0 + $1.runningCount },
            "waiting": snapshot.worktrees.reduce(0) { $0 + $1.waitingCount },
            "truncated": snapshot.truncated ?? false
        ]
        let data = try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    } catch {
        fputs("\(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else {
    let app = NSApplication.shared
    let delegate = CompanionApp()
    app.delegate = delegate
    app.run()
}
