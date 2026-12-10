import Foundation
import AppKit
import Carbon

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError(message) }
    checks += 1
}

func workspace(_ attributes: [String: Any] = [:], agents: [[String: Any]] = []) throws -> Workspace {
    var object: [String: Any] = ["worktreeId": "repo::/example", "displayName": "示例", "agents": agents]
    object.merge(attributes) { _, new in new }
    return try JSONDecoder().decode(Workspace.self, from: JSONSerialization.data(withJSONObject: object))
}

let running = try workspace(agents: [["state": "working", "mainAgent": ["state": "working"], "stateStartedAt": 20]])
check(running.phase == .working, "Working agent should animate")
check(running.runningCount == 1, "Running count should use agent state")

let waiting = try workspace(agents: [["state": "waiting", "activity": ["status": "needs-you"]], ["state": "working"]])
check(waiting.phase == .waiting, "Needs input must take priority over working")
check(waiting.waitingCount == 1 && waiting.runningCount == 1, "Mixed agent counts should remain separate")

let complete = try workspace(agents: [["state": "done", "mainAgent": ["state": "done", "outcome": "success"]]])
check(complete.phase == .completed, "Successful round should show completed")
let failed = try workspace(agents: [["state": "done", "mainAgent": ["state": "done", "outcome": "failure"]]])
check(failed.phase == .failed, "Finished failed round must show failure")
let unknown = try workspace(agents: [[:]])
check(unknown.phase == .unknown, "Missing state must remain unknown")
let finished = try workspace(agents: [["state": "done"]])
check(finished.phase == .finished, "Round end without outcome must not claim successful completion")

let recovered = try workspace(agents: [
    ["state": "done", "stateStartedAt": 10, "mainAgent": ["outcome": "failure"]],
    ["state": "done", "stateStartedAt": 30, "mainAgent": ["outcome": "success"]]
])
check(recovered.phase == .completed, "An old failed conversation must not override newer success")

let minimal = try JSONDecoder().decode(Workspace.self, from: Data(#"{"worktreeId":"folder:legacy"}"#.utf8))
check(minimal.phase == .idle && minimal.selector == "folder:legacy", "Legacy folder data should decode")
check(minimal.runningCount == 0, "An open shell must not count as a working agent")
let identified = try workspace(["identity": ["key": "wt2:local:instance"]])
check(identified.selector == "identity:wt2:local:instance", "Navigation should use stable workspace identity")
let renamed = try workspace(["displayName": "重命名", "identity": ["key": "wt2:local:instance"]])
check(identified.id == renamed.id && identified.animal == renamed.animal, "Renaming must preserve pin and icon identity")
let otherHost = try workspace(["hostId": "other"])
let localHost = try workspace()
check(otherHost.id != localHost.id, "Host must be part of identity")

let idle = try workspace(["worktreeId": "idle", "lastActivityAt": 100])
let active = try workspace(["worktreeId": "active"], agents: [["state": "working"]])
let needsInput = try workspace(["worktreeId": "waiting"], agents: [["state": "waiting"]])
let unread = try workspace(["worktreeId": "unread", "unread": true])
let archive = try workspace(["worktreeId": "archived", "isArchived": true])
let ordered = Workspace.ordered([idle, active, needsInput, unread, archive], pins: [], hidden: [])
check(ordered.map(\.worktreeId) == ["waiting", "active", "unread", "idle"], "Attention then running then unread then recent")
let pinned = Workspace.ordered([idle, active, needsInput], pins: [idle.id, idle.id], hidden: [active.id])
check(pinned.map(\.worktreeId) == ["idle", "waiting"], "Local pin ordering and hiding should work with duplicate stored pins")

let client = OrcaClient()
let snapshot = try client.decode(WorkspaceSnapshot.self, data: Data(#"{"ok":true,"result":{"worktrees":[],"truncated":false}}"#.utf8))
check(snapshot.worktrees.isEmpty, "Empty successful snapshots should decode")
do {
    _ = try client.decode(WorkspaceSnapshot.self, data: Data(#"{"ok":false,"error":{"code":"runtime_unavailable","message":"offline"}}"#.utf8))
    fatalError("Failure responses must not become empty snapshots")
} catch {
    check(error.localizedDescription == "offline", "Orca error should be preserved")
}
do {
    _ = try client.decode(WorkspaceSnapshot.self, data: Data("invalid json".utf8))
    fatalError("Invalid snapshots must fail")
} catch { checks += 1 }

let suite = "local.orca-pets.tests.\(UUID().uuidString)"
let preferences = UserDefaults(suiteName: suite)!
defer { preferences.removePersistentDomain(forName: suite) }
let store = WorkspaceStore(preferences: preferences)
store.hover(running, inside: true)
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
check(store.previewID == running.id, "Hover should open a preview after a short delay")
store.hover(running, inside: false)
store.hoverPreview(inside: true)
RunLoop.main.run(until: Date().addingTimeInterval(0.6))
check(store.previewID == running.id, "Moving into the preview should keep it open")
store.hoverPreview(inside: false)
RunLoop.main.run(until: Date().addingTimeInterval(0.6))
check(store.previewID == nil, "Leaving both icon and preview should dismiss it")
store.showPreview(running)
check(store.previewID == running.id, "Accessibility action should open the same preview")
store.toggleList()
RunLoop.main.run(until: Date().addingTimeInterval(0.02))
check(store.previewID == nil && store.showsAll, "Opening the list should close preview before presenting it")
store.toggleList()
RunLoop.main.run(until: Date().addingTimeInterval(0.02))
check(!store.showsAll, "Clicking all workspaces again should close the list")
store.hover(running, inside: true)
store.dismissTransientUI()
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
check(store.previewID == nil, "Hiding should cancel a pending hover preview")
store.toggleList()
store.dismissTransientUI()
RunLoop.main.run(until: Date().addingTimeInterval(0.02))
check(!store.showsAll, "Hiding should cancel a pending workspace list")
store.showPreview(running)
store.dismissTransientUI()
check(store.previewID == nil && !store.showsAll, "Hiding should dismiss all transient UI")
store.togglePin(running)
check(store.isPinned(running), "Pin should take effect immediately")
let reloaded = WorkspaceStore(preferences: preferences)
check(reloaded.isPinned(running), "Pins should persist between launches")
store.togglePin(running)
check(!store.isPinned(running), "Unpin should take effect immediately")
store.hide(running)
check(store.hidden.contains(running.id), "Hidden workspaces should persist")
store.restoreHidden()
check(store.hidden.isEmpty, "Hidden workspaces should be recoverable")

NSApplication.shared.setActivationPolicy(.prohibited)
var presses = 0
let testModifiers = UInt32(controlKey | optionKey | cmdKey)
let shortcut = GlobalShortcut(keyCode: UInt32(kVK_F20), modifiers: testModifiers) { presses += 1 }
try shortcut.start()
check(shortcut.isRegistered, "A global hotkey should register")
try shortcut.start()
check(shortcut.isRegistered, "Starting twice should preserve the registration")

let duplicate = GlobalShortcut(keyCode: UInt32(kVK_F20), modifiers: testModifiers) { presses += 10 }
do {
    try duplicate.start()
    fatalError("An occupied hotkey must fail")
} catch {
    check(!duplicate.isRegistered && shortcut.isRegistered, "Conflicts should clean up only the failed registration")
}

func sendHotKey(_ identifier: EventHotKeyID) throws {
    var event: EventRef?
    let status = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(),
                             EventAttributes(kEventAttributeUserEvent), &event)
    guard status == noErr, let event else { fatalError("Cannot create hotkey event") }
    defer { ReleaseEvent(event) }
    var identifier = identifier
    let parameterStatus = SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           MemoryLayout<EventHotKeyID>.size, &identifier)
    guard parameterStatus == noErr else { fatalError("Cannot set hotkey identifier") }
    SendEventToEventTarget(event, GetApplicationEventTarget())
}

try sendHotKey(shortcut.identifier)
check(presses == 1, "The registered event should trigger exactly one action")
try sendHotKey(duplicate.identifier)
check(presses == 1, "Unrelated hotkey events should be ignored")
shortcut.stop()
check(!shortcut.isRegistered, "Stopping should unregister the hotkey")
try sendHotKey(shortcut.identifier)
check(presses == 1, "Stopped handlers should stop receiving actions")
try duplicate.start()
check(duplicate.isRegistered, "A released key combination should be reusable")
try sendHotKey(duplicate.identifier)
check(presses == 11, "The new owner should receive the hotkey event")
duplicate.stop()

print("\(checks) checks passed")
