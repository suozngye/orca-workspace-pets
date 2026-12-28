import AppKit
import SwiftUI

final class WorkspaceStore: ObservableObject {
    @Published private(set) var workspaces: [Workspace] = []
    @Published private(set) var connectionError: String?
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var pins: [String]
    @Published private(set) var hidden: Set<String>
    @Published private(set) var isRefreshing = false
    @Published private(set) var openingID: String?
    @Published private(set) var actionError: String?
    @Published var previewID: String?
    @Published var showsAll = false
    @Published var showsConnection = false

    var onLayoutChange: (() -> Void)?
    var onStatusChange: (() -> Void)?
    private let preferences: UserDefaults
    private let reader = OrcaClient()
    private let navigator = OrcaClient()
    private let readQueue = DispatchQueue(label: "local.orca-pets.refresh", qos: .utility)
    private let navigationQueue = DispatchQueue(label: "local.orca-pets.navigation", qos: .userInitiated)
    private var timer: Timer?
    private var hoverWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var listWork: DispatchWorkItem?

    init(preferences: UserDefaults = .standard, initialWorkspaces: [Workspace] = []) {
        self.preferences = preferences
        self.workspaces = initialWorkspaces
        pins = preferences.stringArray(forKey: "pinnedWorkspaces") ?? []
        hidden = Set(preferences.stringArray(forKey: "hiddenWorkspaces") ?? [])
    }

    var ordered: [Workspace] { Workspace.ordered(workspaces, pins: pins, hidden: hidden) }
    var visible: [Workspace] { Array(ordered.prefix(5)) }
    var overflowCount: Int { max(0, ordered.count - visible.count) }
    var runningCount: Int { workspaces.reduce(0) { $0 + $1.runningCount } }
    var waitingCount: Int { workspaces.reduce(0) { $0 + $1.waitingCount } }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.refresh() }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    func stop() {
        timer?.invalidate()
        hoverWork?.cancel()
        closeWork?.cancel()
        listWork?.cancel()
        reader.cancel()
        navigator.cancel()
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        readQueue.async { [weak self] in
            guard let self else { return }
            let result = Result { try self.reader.fetch() }
            DispatchQueue.main.async {
                self.isRefreshing = false
                switch result {
                case .success(let snapshot):
                    self.workspaces = snapshot.worktrees
                    self.connectionError = nil
                    self.lastSyncedAt = Date()
                    if let previewID = self.previewID, !snapshot.worktrees.contains(where: { $0.id == previewID }) {
                        self.previewID = nil
                    }
                case .failure(let error):
                    self.connectionError = error.localizedDescription
                }
                self.onLayoutChange?()
                self.onStatusChange?()
            }
        }
    }

    func isPinned(_ workspace: Workspace) -> Bool { pins.contains(workspace.id) }

    func togglePin(_ workspace: Workspace) {
        if let index = pins.firstIndex(of: workspace.id) {
            pins.remove(at: index)
        } else {
            pins.append(workspace.id)
        }
        preferences.set(pins, forKey: "pinnedWorkspaces")
        onLayoutChange?()
    }

    func hide(_ workspace: Workspace) {
        hidden.insert(workspace.id)
        preferences.set(Array(hidden), forKey: "hiddenWorkspaces")
        previewID = nil
        onLayoutChange?()
    }

    func restoreHidden() {
        hidden.removeAll()
        preferences.removeObject(forKey: "hiddenWorkspaces")
        onLayoutChange?()
    }

    func hover(_ workspace: Workspace, inside: Bool) {
        hoverWork?.cancel()
        closeWork?.cancel()
        if inside {
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.showsAll, self.openingID == nil else { return }
                self.previewID = workspace.id
            }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        } else {
            scheduleClose()
        }
    }

    func hoverPreview(inside: Bool) {
        closeWork?.cancel()
        if !inside { scheduleClose() }
    }

    func showPreview(_ workspace: Workspace) {
        hoverWork?.cancel()
        closeWork?.cancel()
        listWork?.cancel()
        showsAll = false
        previewID = workspace.id
    }

    func toggleList() {
        hoverWork?.cancel()
        closeWork?.cancel()
        listWork?.cancel()
        let shouldShow = !showsAll
        previewID = nil
        let work = DispatchWorkItem { [weak self] in self?.showsAll = shouldShow }
        listWork = work
        DispatchQueue.main.async(execute: work)
    }

    func dismissTransientUI() {
        hoverWork?.cancel()
        closeWork?.cancel()
        listWork?.cancel()
        previewID = nil
        showsAll = false
        showsConnection = false
    }

    private func scheduleClose() {
        let work = DispatchWorkItem { [weak self] in self?.previewID = nil }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
    }

    func open(_ workspace: Workspace) {
        guard openingID == nil else { return }
        dismissTransientUI()
        openingID = workspace.id
        navigationQueue.async { [weak self] in
            guard let self else { return }
            let result = Result { try self.navigator.activate(workspace) }
            DispatchQueue.main.async {
                self.openingID = nil
                switch result {
                case .success(let url):
                    if let url {
                        if !NSWorkspace.shared.open(url) {
                            self.actionError = "系统未能打开 Orca 链接，请确认 Orca 已安装。"
                        }
                    } else {
                        NSRunningApplication.runningApplications(withBundleIdentifier: "com.stablyai.orca").first?.activate()
                    }
                case .failure(let error):
                    self.actionError = error.localizedDescription
                }
            }
        }
    }

    func clearActionError() { actionError = nil }
}
