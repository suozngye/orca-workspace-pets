import Foundation
import AppKit
import Carbon
import SwiftUI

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
store.showsConnection = true
store.dismissTransientUI()
check(store.previewID == nil && !store.showsAll && !store.showsConnection, "Hiding should dismiss all transient UI")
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

// PanelDragHitTester checks
let emptyTester = PanelDragHitTester()
check(!emptyTester.shouldStartWindowDrag(at: CGPoint(x: 40, y: 40)), "Empty pill frame must not start window drag")

let pill = CGRect(x: 8, y: 8, width: 424, height: 96)
let pet0 = CGRect(x: 42, y: 18, width: 64, height: 76)
let pet1 = CGRect(x: 110, y: 18, width: 64, height: 76)
let allButton = CGRect(x: 386, y: 28, width: 32, height: 25)
let refreshButton = CGRect(x: 386, y: 62, width: 32, height: 22)
let hitTester = PanelDragHitTester(
    pillFrame: pill,
    cornerRadius: 24,
    interactiveFrames: [pet0, pet1, allButton, refreshButton]
)
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 24, y: 56)), "Left drag handle area should start window drag")
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 74, y: 12)), "Top pill margin should start window drag")
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 74, y: 100)), "Bottom pill margin should start window drag")
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 108, y: 56)), "Horizontal gap between pets should start window drag")
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 402, y: 57)), "Gap between right buttons should start window drag")
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 426, y: 56)), "Right pill margin should start window drag")
check(!hitTester.shouldStartWindowDrag(at: CGPoint(x: 74, y: 56)), "WorkspacePet button must not start window drag")
check(!hitTester.shouldStartWindowDrag(at: CGPoint(x: 142, y: 56)), "Second WorkspacePet button must not start window drag")
check(!hitTester.shouldStartWindowDrag(at: CGPoint(x: 402, y: 40)), "All-workspaces button must not start window drag")
check(!hitTester.shouldStartWindowDrag(at: CGPoint(x: 402, y: 73)), "Refresh button must not start window drag")
check(!hitTester.shouldStartWindowDrag(at: CGPoint(x: 2, y: 56)), "Outer shadow margin must not start window drag")
check(!hitTester.shouldStartWindowDrag(at: CGPoint(x: 9, y: 9)), "Outside rounded corner arc must not start window drag")
check(hitTester.shouldStartWindowDrag(at: CGPoint(x: 20, y: 20)), "Inside rounded corner arc should start window drag")

let bounds = CGRect(x: 0, y: 0, width: 340, height: 112)
check(
    PanelDragHitTester.viewPoint(fromLocalPoint: CGPoint(x: 50, y: 20), bounds: bounds, isFlipped: true) == CGPoint(x: 50, y: 20),
    "Flipped hosting view coordinates should pass through unchanged"
)
check(
    PanelDragHitTester.viewPoint(fromLocalPoint: CGPoint(x: 50, y: 20), bounds: bounds, isFlipped: false) == CGPoint(x: 50, y: 92),
    "Non-flipped view coordinates should flip vertically"
)

// PanelPlacement checks
let primaryScreen = CGRect(x: 0, y: 0, width: 1512, height: 949)
let upperScreen = CGRect(x: -1080, y: 982, width: 1920, height: 1080)
let dualScreens = [primaryScreen, upperScreen]

let stuckOffLeft = CGRect(x: -44, y: -19, width: 440, height: 112)
let recoveredOrigin = PanelPlacement.clampedOrigin(for: stuckOffLeft, in: dualScreens, fallback: primaryScreen, snapping: false)
check(recoveredOrigin == CGPoint(x: 8, y: 8), "Previously stuck {-44, -19} origin must clamp cleanly inside primary visible screen")

let pastTopRight = CGRect(x: 2000, y: 900, width: 440, height: 112)
let topRightOrigin = PanelPlacement.clampedOrigin(for: pastTopRight, in: dualScreens, fallback: primaryScreen, snapping: false)
check(topRightOrigin == CGPoint(x: 1512 - 8 - 440, y: 949 - 8 - 112), "Off-screen top-right panel must clamp within primary screen")

let onUpperScreen = CGRect(x: -600, y: 1400, width: 440, height: 112)
let upperOrigin = PanelPlacement.clampedOrigin(for: onUpperScreen, in: dualScreens, fallback: primaryScreen, snapping: false)
check(upperOrigin == CGPoint(x: -600, y: 1400), "In-bounds panel on secondary monitor must keep its position")

let offUpperLeft = CGRect(x: -1300, y: 1400, width: 440, height: 112)
let clampedUpperLeft = PanelPlacement.clampedOrigin(for: offUpperLeft, in: dualScreens, fallback: primaryScreen, snapping: false)
check(clampedUpperLeft == CGPoint(x: -1080 + 8, y: 1400), "Panel past secondary monitor left edge must clamp to secondary monitor")

let unpluggedMonitor = CGRect(x: 3200, y: 300, width: 440, height: 112)
let rescuedOrigin = PanelPlacement.clampedOrigin(for: unpluggedMonitor, in: [primaryScreen], fallback: primaryScreen, snapping: false)
check(rescuedOrigin == CGPoint(x: 1512 - 8 - 440, y: 300), "Panel stranded on disconnected monitor must clamp onto nearest visible screen")

let narrowScreen = CGRect(x: 0, y: 0, width: 320, height: 240)
let widePanel = CGRect(x: -50, y: 40, width: 440, height: 112)
let wideClamped = PanelPlacement.clampedOrigin(for: widePanel, in: [narrowScreen], fallback: narrowScreen, snapping: true)
check(wideClamped.x == 8, "Oversized panel on narrow screen must keep left drag edge visible")

let invalidFrame = CGRect(x: CGFloat.nan, y: CGFloat.infinity, width: 340, height: 112)
let safeFallback = PanelPlacement.clampedOrigin(for: invalidFrame, in: [primaryScreen], fallback: primaryScreen, snapping: false)
check(safeFallback.x.isFinite && safeFallback.y.isFinite && primaryScreen.contains(CGRect(origin: safeFallback, size: invalidFrame.size)),
      "Non-finite stored coordinates must recover inside visible screen")

let nearLeft = CGRect(x: 24, y: 200, width: 440, height: 112)
let unsnapped = PanelPlacement.clampedOrigin(for: nearLeft, in: [primaryScreen], fallback: primaryScreen, snapping: false)
let snapped = PanelPlacement.clampedOrigin(for: nearLeft, in: [primaryScreen], fallback: primaryScreen, snapping: true)
check(unsnapped == CGPoint(x: 24, y: 200), "Without snapping, in-bounds panel should not jump")
check(snapped == CGPoint(x: 8, y: 200), "With snapping, panel within snap distance should snap to edge")

let previewOnUpper = PanelPlacement.previewFrame(
    panelFrame: CGRect(x: -600, y: 1900, width: 440, height: 112),
    anchorOffsetX: 80,
    previewSize: CGSize(width: 342, height: 300),
    in: dualScreens,
    fallback: primaryScreen
)
check(previewOnUpper != nil && upperScreen.contains(previewOnUpper!), "Preview near top of secondary monitor should flip below panel and stay on screen")

// Live SwiftUI CompanionBar geometry & hit-tester integration check
var liveTester = PanelDragHitTester()
let testWindow = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 340, height: 112),
    styleMask: [.borderless],
    backing: .buffered,
    defer: false
)
let hostingView = NSHostingView(rootView: CompanionBar(
    store: store,
    dragStarted: {},
    dragFinished: { _ in },
    dragRegionsChanged: { liveTester = $0 }
))
hostingView.frame = NSRect(x: 0, y: 0, width: 340, height: 112)
testWindow.contentView = hostingView
hostingView.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(0.1))

check(!liveTester.pillFrame.isEmpty, "CompanionBar must report non-empty pill bounds")
check(abs(liveTester.pillFrame.height - 96) < 0.5, "Empty CompanionBar pill height should match populated 96pt height to avoid launch drift")
check(liveTester.interactiveFrames.count == 2, "Empty CompanionBar should report exactly the 2 right-side action buttons as interactive")
check(liveTester.shouldStartWindowDrag(at: CGPoint(x: liveTester.pillFrame.minX + 18, y: liveTester.pillFrame.midY)),
      "Live CompanionBar grip area should allow dragging")
check(liveTester.shouldStartWindowDrag(at: CGPoint(x: liveTester.pillFrame.midX, y: liveTester.pillFrame.midY)),
      "Live CompanionBar empty text area should allow dragging")
check(liveTester.shouldStartWindowDrag(at: CGPoint(x: liveTester.pillFrame.midX, y: liveTester.pillFrame.minY + 4)),
      "Live CompanionBar top margin should allow dragging")
check(liveTester.shouldStartWindowDrag(at: CGPoint(x: liveTester.pillFrame.midX, y: liveTester.pillFrame.maxY - 4)),
      "Live CompanionBar bottom margin should allow dragging")
for interactiveRect in liveTester.interactiveFrames {
    check(!liveTester.shouldStartWindowDrag(at: CGPoint(x: interactiveRect.midX, y: interactiveRect.midY)),
          "Live CompanionBar interactive buttons must remain clickable and not trigger drag")
}
check(!liveTester.shouldStartWindowDrag(at: CGPoint(x: 2, y: 2)),
      "Live CompanionBar outer transparent padding must not trigger drag")

// Populated 5-workspace CompanionBar + AppKit window-to-view coordinate conversion check
let populatedWorkspaces = try (0..<5).map { index in
    try workspace(["worktreeId": "ws-\(index)", "displayName": "工作区\(index)"])
}
let populatedStore = WorkspaceStore(preferences: preferences, initialWorkspaces: populatedWorkspaces)
var populatedTester = PanelDragHitTester()
let populatedWindow = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 440, height: 112),
    styleMask: [.borderless],
    backing: .buffered,
    defer: false
)
let populatedHosting = NSHostingView(rootView: CompanionBar(
    store: populatedStore,
    dragStarted: {},
    dragFinished: { _ in },
    dragRegionsChanged: { populatedTester = $0 }
))
populatedHosting.frame = NSRect(x: 0, y: 0, width: 440, height: 112)
populatedWindow.contentView = populatedHosting
populatedHosting.layoutSubtreeIfNeeded()
RunLoop.main.run(until: Date().addingTimeInterval(0.1))

func windowPointToViewPoint(_ windowPoint: CGPoint, in view: NSView) -> CGPoint {
    let local = view.convert(windowPoint, from: nil)
    return PanelDragHitTester.viewPoint(fromLocalPoint: local, bounds: view.bounds, isFlipped: view.isFlipped)
}

check(populatedTester.interactiveFrames.count == 7,
      "Populated 5-workspace CompanionBar must report 5 workspace buttons + 2 action buttons as interactive")

let sortedInteractive = populatedTester.interactiveFrames.sorted {
    abs($0.minX - $1.minX) > 1 ? $0.minX < $1.minX : $0.minY < $1.minY
}
let petFrames = Array(sortedInteractive.prefix(5))
let rightButtonFrames = Array(sortedInteractive.suffix(2)).sorted { $0.minY < $1.minY }
let topActionButton = rightButtonFrames[0]
let bottomActionButton = rightButtonFrames[1]

// Verify top action button vs bottom action button via bottom-left AppKit window coordinates
let topButtonWindowPoint = CGPoint(x: topActionButton.midX, y: populatedHosting.bounds.height - topActionButton.midY)
let bottomButtonWindowPoint = CGPoint(x: bottomActionButton.midX, y: populatedHosting.bounds.height - bottomActionButton.midY)
let betweenButtonsWindowPoint = CGPoint(
    x: topActionButton.midX,
    y: populatedHosting.bounds.height - (topActionButton.maxY + bottomActionButton.minY) / 2
)
let topConverted = windowPointToViewPoint(topButtonWindowPoint, in: populatedHosting)
let bottomConverted = windowPointToViewPoint(bottomButtonWindowPoint, in: populatedHosting)
let betweenConverted = windowPointToViewPoint(betweenButtonsWindowPoint, in: populatedHosting)

check(topActionButton.contains(topConverted) && !bottomActionButton.contains(topConverted),
      "Window coordinate for top +N button must map accurately onto top button")
check(bottomActionButton.contains(bottomConverted) && !topActionButton.contains(bottomConverted),
      "Window coordinate for bottom refresh button must map accurately onto bottom button")
check(!populatedTester.shouldStartWindowDrag(at: topConverted),
      "Top +N button must not trigger window drag")
check(!populatedTester.shouldStartWindowDrag(at: bottomConverted),
      "Bottom refresh button must not trigger window drag")
check(populatedTester.shouldStartWindowDrag(at: betweenConverted),
      "Vertical gap between +N and refresh buttons must trigger window drag")

// Verify each workspace card is non-draggable while the 4pt gap between cards IS draggable
for (idx, petFrame) in petFrames.enumerated() {
    let petWindowPoint = CGPoint(x: petFrame.midX, y: populatedHosting.bounds.height - petFrame.midY)
    check(!populatedTester.shouldStartWindowDrag(at: windowPointToViewPoint(petWindowPoint, in: populatedHosting)),
          "Workspace card \(idx) must stay clickable and not trigger drag")
    if idx + 1 < petFrames.count {
        let gapX = (petFrame.maxX + petFrames[idx + 1].minX) / 2
        let gapWindowPoint = CGPoint(x: gapX, y: populatedHosting.bounds.height - petFrame.midY)
        check(populatedTester.shouldStartWindowDrag(at: windowPointToViewPoint(gapWindowPoint, in: populatedHosting)),
              "Gap between workspace cards \(idx) and \(idx + 1) should trigger window drag")
    }
}

// Verify top/bottom/left/right margins of the populated pill via AppKit window coordinates
let topMarginWindow = CGPoint(x: populatedTester.pillFrame.midX, y: populatedHosting.bounds.height - (populatedTester.pillFrame.minY + 4))
let bottomMarginWindow = CGPoint(x: populatedTester.pillFrame.midX, y: populatedHosting.bounds.height - (populatedTester.pillFrame.maxY - 4))
let leftHandleWindow = CGPoint(x: populatedTester.pillFrame.minX + 18, y: populatedHosting.bounds.height - populatedTester.pillFrame.midY)
let rightMarginWindow = CGPoint(x: populatedTester.pillFrame.maxX - 4, y: populatedHosting.bounds.height - populatedTester.pillFrame.midY)
check(populatedTester.shouldStartWindowDrag(at: windowPointToViewPoint(topMarginWindow, in: populatedHosting)),
      "Top margin of populated pill should trigger drag")
check(populatedTester.shouldStartWindowDrag(at: windowPointToViewPoint(bottomMarginWindow, in: populatedHosting)),
      "Bottom margin of populated pill should trigger drag")
check(populatedTester.shouldStartWindowDrag(at: windowPointToViewPoint(leftHandleWindow, in: populatedHosting)),
      "Left drag handle area of populated pill should trigger drag")
check(populatedTester.shouldStartWindowDrag(at: windowPointToViewPoint(rightMarginWindow, in: populatedHosting)),
      "Right margin of populated pill should trigger drag")

print("\(checks) checks passed")
