import AppKit
import Darwin

enum CompanionError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message): return message
        }
    }
}

final class OrcaClient {
    static let installedCLI = "/Applications/Orca.app/Contents/Resources/bin/orca"
    private let executable: String
    private let lock = NSLock()
    private var activeProcess: Process?

    init(executable: String = OrcaClient.installedCLI) {
        self.executable = executable
    }

    func cancel() {
        lock.lock()
        let process = activeProcess
        lock.unlock()
        if let process, process.isRunning { process.terminate() }
    }

    func run(_ arguments: [String]) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments + ["--environment", "local", "--json"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        lock.lock()
        activeProcess = process
        lock.unlock()
        defer {
            lock.lock()
            if activeProcess === process { activeProcess = nil }
            lock.unlock()
        }

        try process.run()
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard !data.isEmpty else {
            throw CompanionError.message("暂时连接不到 Orca，请确认 Orca 正在运行。")
        }
        return data
    }

    func decode<Value: Decodable>(_ type: Value.Type, data: Data) throws -> Value {
        let response = try JSONDecoder().decode(OrcaResponse<Value>.self, from: data)
        guard response.ok, let value = response.result else {
            throw CompanionError.message(response.error?.message ?? "Orca 暂时无法完成这个操作。")
        }
        return value
    }

    func fetch() throws -> WorkspaceSnapshot {
        let snapshot = try decode(WorkspaceSnapshot.self, data: run(["worktree", "ps", "--limit", "10000"]))
        guard snapshot.truncated != true else {
            throw CompanionError.message("Orca 返回的工作区列表不完整，稍后会自动重试。")
        }
        return snapshot
    }

    func activate(_ workspace: Workspace) throws -> URL? {
        if workspace.botHome == true, let botName = workspace.bot {
            struct BotList: Decodable {
                struct Bot: Decodable { let id: String; let name: String }
                let bots: [Bot]
            }
            let list = try decode(BotList.self, data: run(["bot", "list"]))
            guard let bot = list.bots.first(where: { $0.name == botName }),
                  let url = URL(string: "orca://bot/\(bot.id)") else {
                throw CompanionError.message("这个 Bot 当前无法定位，请在 Orca 中打开。")
            }
            return url
        }
        guard !workspace.worktreeId.hasPrefix("folder:") else {
            throw CompanionError.message("这个文件夹工作区需要从 Orca 侧栏打开。")
        }
        struct Activation: Decodable { let hostWindow: String? }
        let activation = try decode(Activation.self, data: run(["worktree", "activate", "--worktree", workspace.selector]))
        guard activation.hostWindow != "none", activation.hostWindow != "unavailable" else {
            throw CompanionError.message("Orca 窗口当前不可用，请打开 Orca 后重试。")
        }
        return nil
    }
}
