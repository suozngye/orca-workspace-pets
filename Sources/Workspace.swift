import Foundation

enum AgentPhase: String {
    case working, waiting, completed, failed, finished, idle, unknown

    var title: String {
        switch self {
        case .working: return "运行中"
        case .waiting: return "等你处理"
        case .completed: return "本轮完成"
        case .failed: return "运行失败"
        case .finished: return "本轮结束"
        case .idle: return "空闲"
        case .unknown: return "状态待确认"
        }
    }
}

struct AgentActivity: Decodable {
    let status: String?
    let unread: Bool?
    let sortAt: Double?
    let title: String?
}

struct MainAgent: Decodable {
    let state: String?
    let outcome: String?
    let stateStartedAt: Double?
}

struct WorkspaceAgent: Decodable, Identifiable {
    let paneKey: String?
    let orcaSessionId: String?
    let state: String?
    let agentType: String?
    let taskTitle: String?
    let conversationName: String?
    let lastAssistantMessage: String?
    let stateStartedAt: Double?
    let mainAgent: MainAgent?
    let activity: AgentActivity?

    var id: String { orcaSessionId ?? paneKey ?? title }
    var title: String { taskTitle ?? conversationName ?? activity?.title ?? "Agent" }
    var timestamp: Double { activity?.sortAt ?? mainAgent?.stateStartedAt ?? stateStartedAt ?? 0 }
    var isUnread: Bool { activity?.unread == true }

    var phase: AgentPhase {
        let states = [activity?.status, mainAgent?.state, state].compactMap { $0 }
        if states.contains(where: { ["needs-you", "needs-input", "waiting", "blocked", "permission"].contains($0) }) {
            return .waiting
        }
        if states.contains(where: { ["working", "running", "replying"].contains($0) }) {
            return .working
        }
        if mainAgent?.outcome == "failure" || states.contains("failed") || states.contains("error") {
            return .failed
        }
        if mainAgent?.outcome == "success" { return .completed }
        if states.contains("done") || states.contains("finished") { return .finished }
        if states.contains("idle") { return .idle }
        return .unknown
    }
}

struct WorkspaceIdentity: Decodable {
    let key: String?
}

struct Workspace: Decodable, Identifiable {
    let worktreeId: String
    let identity: WorkspaceIdentity?
    let hostId: String?
    let workspaceKind: String?
    let displayName: String?
    let repo: String?
    let path: String?
    let branch: String?
    let isArchived: Bool?
    let isPinned: Bool?
    let lastActivityAt: Double?
    let unread: Bool?
    let comment: String?
    let bot: String?
    let botHome: Bool?
    let agents: [WorkspaceAgent]?

    var id: String { "\(hostId ?? "local")|\(identity?.key ?? worktreeId)" }
    var name: String { displayName ?? path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "工作区" }
    var selector: String {
        if let key = identity?.key { return "identity:\(key)" }
        return worktreeId.hasPrefix("folder:") ? worktreeId : "id:\(worktreeId)"
    }
    var currentAgents: [WorkspaceAgent] { agents ?? [] }
    var latestAgent: WorkspaceAgent? { currentAgents.max { $0.timestamp < $1.timestamp } }
    var runningCount: Int { currentAgents.filter { $0.phase == .working }.count }
    var waitingCount: Int { currentAgents.filter { $0.phase == .waiting }.count }
    var unreadCount: Int { currentAgents.filter(\.isUnread).count }
    var hasUnread: Bool { unread == true || unreadCount > 0 }
    var timestamp: Double { max(lastActivityAt ?? 0, latestAgent?.timestamp ?? 0) }
    var updatedDate: Date? { timestamp > 0 ? Date(timeIntervalSince1970: timestamp / 1000) : nil }

    var phase: AgentPhase {
        if waitingCount > 0 { return .waiting }
        if runningCount > 0 { return .working }
        return latestAgent?.phase ?? .idle
    }

    var relevantAgent: WorkspaceAgent? {
        currentAgents.filter { $0.phase == .waiting }.max { $0.timestamp < $1.timestamp }
            ?? currentAgents.filter { $0.phase == .working }.max { $0.timestamp < $1.timestamp }
            ?? latestAgent
    }

    var priority: Int {
        if phase == .waiting { return 0 }
        if phase == .working { return 1 }
        if hasUnread { return 2 }
        return 3
    }

    var animal: String {
        let animals = ["🐋", "🐬", "🐙", "🦭", "🐠", "🦈", "🦀", "🪼"]
        let hash = id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return animals[Int(hash % UInt64(animals.count))]
    }

    static func ordered(_ workspaces: [Workspace], pins: [String], hidden: Set<String>) -> [Workspace] {
        let pinRanks = Dictionary(pins.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return workspaces.filter { $0.isArchived != true && !hidden.contains($0.id) }.sorted {
            let leftPin = pinRanks[$0.id] ?? Int.max
            let rightPin = pinRanks[$1.id] ?? Int.max
            if leftPin != rightPin { return leftPin < rightPin }
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.timestamp != $1.timestamp { return $0.timestamp > $1.timestamp }
            return $0.id < $1.id
        }
    }
}

struct WorkspaceSnapshot: Decodable {
    let worktrees: [Workspace]
    let truncated: Bool?
    let hostScope: HostScope?

    struct HostScope: Decodable {
        let omittedHostIds: [String]?
    }
}

struct OrcaResponse<Value: Decodable>: Decodable {
    let ok: Bool
    let result: Value?
    let error: OrcaError?

    struct OrcaError: Decodable {
        let code: String?
        let message: String?
    }
}
