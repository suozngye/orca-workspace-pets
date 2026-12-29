import AppKit
import SwiftUI

private let mint = Color(red: 0.40, green: 0.88, blue: 0.75)

extension AgentPhase {
    var color: Color {
        switch self {
        case .working: return mint
        case .waiting: return .orange
        case .completed: return .green
        case .failed: return .red
        case .finished, .idle, .unknown: return .gray
        }
    }

    var symbol: String {
        switch self {
        case .working: return "ellipsis"
        case .waiting: return "exclamationmark"
        case .completed: return "checkmark"
        case .failed: return "xmark"
        case .finished, .idle: return "minus"
        case .unknown: return "questionmark"
        }
    }
}

private struct DragRegionsPreferenceKey: PreferenceKey {
    struct Regions: Equatable {
        var pillFrame: CGRect = .zero
        var interactiveFrames: [CGRect] = []
    }

    static var defaultValue = Regions()

    static func reduce(value: inout Regions, nextValue: () -> Regions) {
        let next = nextValue()
        if !next.pillFrame.isEmpty { value.pillFrame = next.pillFrame }
        value.interactiveFrames.append(contentsOf: next.interactiveFrames)
    }
}

private extension View {
    func trackPillArea() -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: DragRegionsPreferenceKey.self,
                    value: .init(pillFrame: proxy.frame(in: .global), interactiveFrames: [])
                )
            }
        )
    }

    func trackInteractiveArea() -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: DragRegionsPreferenceKey.self,
                    value: .init(pillFrame: .zero, interactiveFrames: [proxy.frame(in: .global)])
                )
            }
        )
    }
}

struct CompanionBar: View {
    @ObservedObject var store: WorkspaceStore
    let dragStarted: () -> Void
    let dragFinished: (_ moved: Bool) -> Void
    let dragRegionsChanged: (PanelDragHitTester) -> Void

    init(
        store: WorkspaceStore,
        dragStarted: @escaping () -> Void = {},
        dragFinished: @escaping (_ moved: Bool) -> Void,
        dragRegionsChanged: @escaping (PanelDragHitTester) -> Void = { _ in }
    ) {
        self.store = store
        self.dragStarted = dragStarted
        self.dragFinished = dragFinished
        self.dragRegionsChanged = dragRegionsChanged
    }

    var body: some View {
        HStack(spacing: 4) {
            DragHandle(started: dragStarted, finished: dragFinished)
                .frame(width: 20, height: 60)
                .help("拖动此处或面板空白区域移动，靠近屏幕边缘可吸附")

            if store.workspaces.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.isRefreshing ? "连接 Orca…" : "暂无工作区")
                        .font(.system(size: 13, weight: .medium))
                    Text(store.connectionError == nil ? "活跃工作区会出现在这里" : "点击右侧按钮重试连接")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 236, alignment: .leading)
            } else {
                ForEach(store.visible) { workspace in
                    WorkspacePet(store: store, workspace: workspace)
                }
                if store.visible.isEmpty {
                    Text("工作区已隐藏")
                        .font(.system(size: 12))
                        .frame(width: 170)
                }
            }

            VStack(spacing: 9) {
                Button {
                    store.toggleList()
                } label: {
                    Group {
                        if store.overflowCount > 0 {
                            Text("+\(store.overflowCount)").font(.system(size: 11, weight: .semibold))
                        } else {
                            Image(systemName: "square.grid.2x2").font(.system(size: 12))
                        }
                    }
                    .frame(width: 32, height: 25)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .trackInteractiveArea()
                .accessibilityLabel("全部工作区")
                .help("查看全部工作区，选择固定或隐藏")
                .popover(isPresented: $store.showsAll, arrowEdge: .top) {
                    WorkspaceList(store: store)
                }

                Button {
                    if store.connectionError != nil { store.showsConnection.toggle() }
                    else { store.refresh() }
                } label: {
                    Image(systemName: store.connectionError == nil ? "arrow.clockwise" : "wifi.exclamationmark")
                        .font(.system(size: 11))
                        .foregroundStyle(store.connectionError == nil ? Color.secondary : Color.orange)
                        .frame(width: 32, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.isRefreshing)
                .trackInteractiveArea()
                .accessibilityLabel(store.connectionError == nil ? "刷新状态" : "连接状态")
                .help(store.connectionError ?? "每 4 秒自动刷新，点击立即刷新")
                .popover(isPresented: $store.showsConnection, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("连接状态").font(.headline)
                        Text(store.connectionError ?? "已连接 Orca").font(.system(size: 12))
                        if let date = store.lastSyncedAt {
                            Text("上次同步 \(date.formatted(date: .omitted, time: .standard))")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Button("重新连接") { store.refresh(); store.showsConnection = false }
                    }
                    .padding(18).frame(width: 300)
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(minHeight: 76)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.13), lineWidth: 1))
        .trackPillArea()
        .padding(8)
        .onPreferenceChange(DragRegionsPreferenceKey.self) { regions in
            dragRegionsChanged(
                PanelDragHitTester(
                    pillFrame: regions.pillFrame,
                    cornerRadius: 24,
                    interactiveFrames: regions.interactiveFrames
                )
            )
        }
        .preferredColorScheme(.dark)
        .alert("打开工作区", isPresented: Binding(
            get: { store.actionError != nil },
            set: { if !$0 { store.clearActionError() } }
        )) {
            Button("知道了") { store.clearActionError() }
        } message: {
            Text(store.actionError ?? "")
        }
    }
}

struct WorkspacePet: View {
    @ObservedObject var store: WorkspaceStore
    let workspace: Workspace
    @State private var hovered = false
    @State private var breathing = false

    private var connected: Bool { store.connectionError == nil }
    private var color: Color { connected ? workspace.phase.color : .gray }

    var body: some View {
        Button { store.open(workspace) } label: {
            VStack(spacing: 7) {
                ZStack(alignment: .bottomTrailing) {
                    Circle()
                        .fill(hovered ? Color.white.opacity(0.14) : Color.white.opacity(0.06))
                        .overlay(Circle().stroke(color.opacity(workspace.phase == .idle ? 0.25 : 0.65), lineWidth: 1.5))
                        .frame(width: 49, height: 49)
                    Text(workspace.animal)
                        .font(.system(size: 32))
                        .frame(width: 49, height: 49)
                        .offset(y: breathing && connected && workspace.phase == .working ? -2 : 1)
                    Image(systemName: connected ? workspace.phase.symbol : "questionmark")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(Color.black.opacity(0.8))
                        .frame(width: 15, height: 15)
                        .background(color, in: Circle())
                        .overlay(Circle().stroke(Color(red: 0.12, green: 0.14, blue: 0.17), lineWidth: 2))
                        .offset(x: 1, y: 1)
                    if workspace.hasUnread {
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                            .frame(width: 50, height: 50, alignment: .topTrailing)
                    }
                    if store.isPinned(workspace) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8)).foregroundStyle(.white.opacity(0.75))
                            .frame(width: 50, height: 50, alignment: .topLeading)
                    }
                    if workspace.runningCount + workspace.waitingCount > 1 {
                        Text("\(workspace.runningCount + workspace.waitingCount)")
                            .font(.system(size: 8, weight: .bold))
                            .padding(3).background(.black.opacity(0.6), in: Circle())
                            .frame(width: 50, height: 50, alignment: .bottomLeading)
                    }
                }
                Text(workspace.name)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.white.opacity(hovered ? 1 : 0.8))
            }
            .frame(width: 64, height: 76)
            .opacity(store.openingID == workspace.id ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .trackInteractiveArea()
        .accessibilityLabel("\(workspace.name)，\(connected ? workspace.phase.title : "连接中断")")
        .accessibilityAction(named: Text("查看进展")) { store.showPreview(workspace) }
        .onHover { inside in
            hovered = inside
            store.hover(workspace, inside: inside)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathing = true }
        }
        .contextMenu {
            Button("查看进展") { store.showPreview(workspace) }
            Button("打开工作区") { store.open(workspace) }
            Button(store.isPinned(workspace) ? "取消固定" : "固定到悬浮条") { store.togglePin(workspace) }
            Button("隐藏图标") { store.hide(workspace) }
        }
    }
}

struct WorkspacePreview: View {
    @ObservedObject var store: WorkspaceStore
    let workspaceID: String

    var body: some View {
        if let workspace = store.workspaces.first(where: { $0.id == workspaceID }) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Text(workspace.animal).font(.system(size: 30))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(workspace.name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        Text(workspace.repo ?? "Orca 工作区")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.togglePin(workspace) } label: {
                        Image(systemName: store.isPinned(workspace) ? "pin.fill" : "pin")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.isPinned(workspace) ? "取消固定" : "固定到悬浮条")
                }

                HStack(spacing: 7) {
                    Circle().fill(workspace.phase.color).frame(width: 6, height: 6)
                    Text(store.connectionError == nil ? workspace.phase.title : "连接中断，显示上次状态")
                    if workspace.runningCount + workspace.waitingCount > 1 {
                        if workspace.runningCount > 0 { Text("· \(workspace.runningCount) 个运行中") }
                        if workspace.waitingCount > 0 { Text("· \(workspace.waitingCount) 个待处理") }
                    }
                }
                .font(.system(size: 11))

                Divider()
                if let agent = workspace.relevantAgent {
                    Text(agent.title).font(.system(size: 12, weight: .medium)).lineLimit(2)
                    if let reply = agent.lastAssistantMessage, !reply.isEmpty {
                        Text(String(reply.prefix(500)))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .lineLimit(7).textSelection(.enabled)
                    } else {
                        Text(agent.phase == .working ? "Agent 正在处理任务" : "暂无回复预览")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                } else if let comment = workspace.comment, !comment.isEmpty {
                    Text(comment).font(.system(size: 11)).lineLimit(6)
                } else {
                    Text("当前没有 Agent 活动").font(.system(size: 11)).foregroundStyle(.secondary)
                }

                HStack {
                    if let date = workspace.updatedDate {
                        Text(date, style: .relative)
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.open(workspace) } label: {
                        Text("打开工作区")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(mint, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18).frame(width: 330)
            .preferredColorScheme(.dark)
            .onHover { store.hoverPreview(inside: $0) }
        }
    }
}

struct WorkspaceList: View {
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("工作区").font(.system(size: 14, weight: .semibold))
                Spacer()
                if !store.hidden.isEmpty {
                    Button("恢复隐藏") { store.restoreHidden() }.font(.system(size: 11))
                }
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(store.ordered) { workspace in
                        HStack(spacing: 10) {
                            Button { store.open(workspace) } label: {
                                HStack(spacing: 10) {
                                    Text(workspace.animal).font(.system(size: 26))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(workspace.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                        Text(workspace.relevantAgent?.title ?? workspace.repo ?? "")
                                            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Circle().fill(store.connectionError == nil ? workspace.phase.color : .gray)
                                        .frame(width: 6, height: 6)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("打开 \(workspace.name)")
                            Button { store.togglePin(workspace) } label: {
                                Image(systemName: store.isPinned(workspace) ? "pin.fill" : "pin")
                                    .foregroundStyle(store.isPinned(workspace) ? mint : .secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(store.isPinned(workspace) ? "取消固定" : "固定") \(workspace.name)")
                        }
                        .padding(.vertical, 8).padding(.horizontal, 5)
                        .contextMenu {
                            Button("隐藏图标") { store.hide(workspace) }
                        }
                    }
                }
            }
            .frame(maxHeight: 390)
        }
        .padding(16).frame(width: 370)
        .preferredColorScheme(.dark)
    }
}

struct DragHandle: NSViewRepresentable {
    let started: () -> Void
    let finished: (_ moved: Bool) -> Void

    func makeNSView(context: Context) -> GripView { GripView(started: started, finished: finished) }
    func updateNSView(_ view: GripView, context: Context) {
        view.started = started
        view.finished = finished
    }

    final class GripView: NSView {
        var started: () -> Void
        var finished: (_ moved: Bool) -> Void

        init(started: @escaping () -> Void, finished: @escaping (_ moved: Bool) -> Void) {
            self.started = started
            self.finished = finished
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityLabel("拖动悬浮条")
        }

        required init?(coder: NSCoder) { fatalError("Use init(started:finished:)") }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.withAlphaComponent(0.3).setFill()
            for column in 0..<2 {
                for row in 0..<3 {
                    NSBezierPath(ovalIn: NSRect(x: 5 + column * 5, y: Int(bounds.midY) - 8 + row * 6, width: 2, height: 2)).fill()
                }
            }
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let startOrigin = window.frame.origin
            started()
            window.performDrag(with: event)
            finished(window.frame.origin != startOrigin)
        }
    }
}
