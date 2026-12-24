## Execute generated Swift with a local, instrumented bridge. No windows,
## networking or Xcode project build are required.
import std/[os, strutils, tempfiles]
when defined(macosx):
  import std/osproc
import cps/gui

proc testLifecycle() =
  let root = createTempDir("cps-gui-life-", "")
  defer: removeDir(root)
  let entry = root / "app.gui"
  writeFile(root / "bridge.nim", "# supplied by the test dylib")
  writeFile(entry, """
component Counter {
  Text(String(fired))
}
component Entries {
  Text(String(entries.count))
}
component Wrapper {
  Entries()
}
component Input {
  TextField("Packet", text: packet)
}
app Lifecycle {
  window {
    title: "Lifecycle probe"
    width: 900
    height: 600
    minWidth: 480
    minHeight: 320
    closeAppOnLastWindowClose: true
  }
  tokens {
    scene.singleWindow = true
    scene.observeFields = "Counter,Entries,Input,Wrapper"
    scene.keepAlivePreference = "probe.keepAlive"
    bridge.outputOnly = "snapshot,packet,query,reply"
    bridge.messages = "Read,packet,snapshot; Inspect,query,reply"
  }
  model Entry {
    value: Int
  }
  state {
    fired: Int = 0
    lines: String[] = []
    entries: Entry[] = []
    snapshot: String = ""
    packet: String = ""
    query: String = ""
    reply: String = ""
  }
  action Tick owner swift
  action Schedule owner swift
  action Replace owner swift
  action Poll owner nim
  action AppShutdown owner nim
  action First owner nim
  action Second owner nim
  action Read(value: String) owner nim
  action Inspect(value: String) owner nim
  reducer {
    on Tick {
      set fired = fired + 1
    }
    on Schedule {
      emit timer.interval(id: "pulse", ms: 60000, action: Tick)
      emit timer.debounce(id: "input", ms: 60000, action: Tick)
      emit timer.once(id: "once", ms: 60000, action: Tick)
    }
    on Replace {
      emit timer.interval(id: "pulse", ms: 60000, action: Tick)
      emit timer.debounce(id: "input", ms: 1, action: Tick)
      emit timer.once(id: "once", ms: 1, action: Tick)
      emit timer.once(ms: 0, action: Tick)
      emit timer.once(ms: 0, action: Tick)
    }
  }
  bridge {
    nimEntry: "bridge.nim"
  }
}
""")

  let gen = generateGuiProject(entry, root, defaultGenerateOptions())
  doAssert not gen.diagnostics.hasErrors
  let app = root / "Lifecycle"
  let swift = app / "App" / "Generated"
  let main = readFile(swift / "GUI.generated.swift")
  let runtime = readFile(swift / "GUIRuntime.generated.swift")
  doAssert main.contains("""#if os(macOS)
    Window("Lifecycle probe", id: "main") { content() }
#else
    WindowGroup("Lifecycle probe") { content() }
#endif""")
  doAssert main.contains("  var body: some Scene {\n    mainScene {")
  doAssert main.contains(".frame(minWidth: 480.0, minHeight: 320.0)")
  doAssert main.contains(".defaultSize(width: 900.0, height: 600.0)")
  doAssert not main.contains("NSApplication.shared.windows.first")
  doAssert not main.contains("window.setContentSize(")
  doAssert main.contains("let _ = store.fieldChanges.changed_fired")
  doAssert main.contains("let _ = store.fieldChanges.changed_entries")
  doAssert main.contains("struct Component_Input: View {\n  @ObservedObject var store: GUIStore")
  doAssert not main.contains("fieldChanges.changed_packet")
  doAssert not main.contains("fieldChanges.changed_lines")
  doAssert main.contains("applicationShouldTerminateAfterLastWindowClosed")
  doAssert main.contains("!UserDefaults.standard.bool(forKey: \"probe.keepAlive\")")
  doAssert not main.contains("guiBridgeEncodeString(state.snapshot)")
  doAssert main.contains("let replyEvents = PassthroughSubject<Data, Never>()")
  doAssert main.contains("case let .inspect(message)")
  doAssert not main.contains("guiBridgeEncodeString(state.query)")
  doAssert not main.contains("KeyboardShortcutMonitor")
  doAssert main.contains("guard !runtime.isShuttingDown")
  doAssert main.contains("runtime.shutdown(actionTag: 4, completion: completion)")
  doAssert not runtime.contains("try? await Task.sleep")
  doAssert runtime.contains("finishShutdown(unload: joined)")

  # Disabling the opt-in must keep the original scene even with the same
  # close policy and title.
  writeFile(entry, readFile(entry).replace("scene.singleWindow = true", "scene.singleWindow = false"))
  let multi = generateGuiProject(entry, root / "multi", defaultGenerateOptions())
  doAssert not multi.diagnostics.hasErrors
  let multiMain = readFile(root / "multi/Lifecycle/App/Generated/GUI.generated.swift")
  doAssert multiMain.contains("  var body: some Scene {\n    WindowGroup(\"Lifecycle probe\") {")
  doAssert not multiMain.contains("private func mainScene")

  let valid = readFile(entry)
  doAssert not multiMain.contains(".commands {")
  let withCommands = valid.replace("scene.singleWindow = false",
    "scene.singleWindow = false\n    scene.commands = \"LibraryCommands\"")
  writeFile(entry, withCommands)
  let menus = generateGuiProject(entry, root / "menus", defaultGenerateOptions())
  doAssert not menus.diagnostics.hasErrors
  let menuSource = readFile(root / "menus/Lifecycle/App/Generated/GUI.generated.swift")
  doAssert menuSource.contains(".commands { LibraryCommands(store: store) }")
  doAssert menuSource.contains("@StateObject private var store = GUIStore()")
  doAssert not menuSource.contains("sender.hide(nil)")
  writeFile(entry, withCommands.replace("scene.commands =",
    "scene.isolateCommands = true\n    scene.hideOnQuit = true\n    scene.commands ="))
  let isolated = generateGuiProject(entry, root / "isolated", defaultGenerateOptions())
  doAssert not isolated.diagnostics.hasErrors
  let stableSource = readFile(root / "isolated/Lifecycle/App/Generated/GUI.generated.swift")
  doAssert stableSource.contains("@SceneState private var store = GUIStore()")
  doAssert stableSource.contains("if !sender.isHidden { sender.hide(nil) }")
  doAssert stableSource.find("sender.hide(nil)") < stableSource.find("    onShutdown {")
  doAssert stableSource.contains("sender.reply(toApplicationShouldTerminate: true)")
  doAssert stableSource.contains("applicationShouldHandleReopen")
  doAssert stableSource.contains("struct GUIRootView: View {\n  let store: GUIStore")
  doAssert stableSource.contains(".commands { LibraryCommands(store: store) }")
  doAssert stableSource.contains("struct Component_Input: View {\n  @ObservedObject var store: GUIStore")
  doAssert stableSource.contains("struct Component_Wrapper: View {\n  let store: GUIStore")
  for bad in ["", "_", "12Type", "Broken()", "Type.With.A.Dot", "Type+more"]:
    writeFile(entry, withCommands.replace("LibraryCommands", bad))
    doAssert generateGuiProject(entry, root / "bad", defaultGenerateOptions()).diagnostics.hasErrors
  writeFile(entry, valid.replace("Counter,Entries,Input", "Counter,Missing"))
  doAssert generateGuiProject(entry, root / "bad", defaultGenerateOptions()).diagnostics.hasErrors
  for bad in ["Inspect,query,snapshot", "Read,query,reply", "Inspect,packet,reply",
              "Inspect,snapshot,reply", "Inspect,fired,reply", "Inspect,query,missing"]:
    writeFile(entry, valid.replace("Inspect,query,reply", bad))
    doAssert generateGuiProject(entry, root / "bad", defaultGenerateOptions()).diagnostics.hasErrors
  writeFile(entry, valid)

  when defined(macosx):
    if findExe("swiftc").len == 0:
      echo "SKIP: Swift compiler unavailable"
      return
    # Keep the generated store, app delegate, runtime and bridge as-is.
    # Run an async command-line entry point in place of the SwiftUI scene.
    var code = main.replace("@main\n", "")
    # Command Line Tools can compile SwiftUI, but have no Xcode preview plug-in.
    while "#Preview {" in code:
      let first = code.find("#Preview {")
      let last = code.find("\n}", first)
      doAssert last > first
      code.delete(first .. last + 1)
    writeFile(root / "App.swift", code)
    writeFile(root / "bridge.c", """
#include "GUIBridge.generated.h"
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static void record(char event) {
  FILE *out = fopen("events", "a");
  fputc(event, out);
  fclose(out);
}
static int32_t dispatch(const uint8_t *bytes, uint32_t len, GUIBridgeDispatchOutput *out) {
  // Both polling and ordinary action requests must advertise array support.
  if (len < 8 || bytes[6] != 7 || bytes[7] != 0) abort();
  static uint32_t emitted[] = {GUI_BRIDGE_ACTION_FIRST, GUI_BRIDGE_ACTION_SECOND,
                              GUI_BRIDGE_ACTION_POLL, GUI_BRIDGE_ACTION_POLL};
  static int firstPoll = 1;
  switch (bytes[0]) {
    case GUI_BRIDGE_ACTION_READ: {
      if (len != 17 || bytes[4] != 1 || bytes[8] != 5 || bytes[10] != 4 ||
          bytes[12] != 1 || bytes[16] != 'q') abort();
      static uint8_t message[] = {1,0,0,0, 4,0,8,0, 3,0,0,0, 0,255,1};
      out->statePatch = (GUIBridgeBuffer){message, sizeof message};
      break;
    }
    case GUI_BRIDGE_ACTION_INSPECT: {
      if (len != 17 || bytes[4] != 1 || bytes[8] != 6 || bytes[10] != 4 ||
          bytes[12] != 1 || bytes[16] != 'i') abort();
      static uint8_t combined[] = {3,0,0,0, 7,0,8,0, 1,0,0,0, 2,
                                   4,0,8,0, 1,0,0,0, 3,
                                   7,0,8,0, 1,0,0,0, 4};
      out->statePatch = (GUIBridgeBuffer){combined, sizeof combined};
      break;
    }
    case GUI_BRIDGE_ACTION_POLL:
      record('P');
      if (firstPoll) {
        firstPoll = 0;
        out->emittedActions = (GUIBridgeBuffer){(uint8_t*)emitted, sizeof emitted};
      }
      break;
    case GUI_BRIDGE_ACTION_FIRST: record('A'); break;
    case GUI_BRIDGE_ACTION_SECOND: record('B'); break;
    case GUI_BRIDGE_ACTION_APPSHUTDOWN: record('S'); break;
    default: abort();
  }
  return 0;
}
static int32_t waitShutdown(int32_t timeoutMs) {
  usleep(30000);
  record('W');
  return getenv("SIMULATE_TIMEOUT") ? 1 : 0;
}
__attribute__((destructor)) static void unloaded(void) { record('U'); }
const GUIBridgeFunctionTable *gui_bridge_get_table(void) {
  static const GUIBridgeFunctionTable table = {
    .abiVersion = GUI_BRIDGE_ABI_VERSION, .dispatch = dispatch, .waitShutdown = waitShutdown
  };
  return &table;
}
""")
    writeFile(root / "Probe.swift", """
import Foundation
import Darwin
import Combine
import Observation
@main struct Probe {
  @MainActor final class Counter {
    var changes = 0
  }
  @MainActor static func testViewUpdates() {
    let store = GUIStore()
    let counter = Counter()
    withObservationTracking {
      _ = store.fieldChanges.changed_entries
    } onChange: {
      MainActor.assumeIsolated { counter.changes += 1 }
    }
    store.state.lines.append("unrelated")
    store.state.fired = 123
    precondition(store.fieldChanges.changed_fired && counter.changes == 0)
    store.state.entries.append(Entry(value: 1))
    precondition(counter.changes == 1 && store.fieldChanges.changed_entries)
    store.state.fired = 123
    precondition(store.fieldChanges.changed_fired && store.fieldChanges.changed_entries)
    store.state.entries[0].value = 2
    precondition(!store.fieldChanges.changed_entries)
  }
  static func testArrayPatches() {
    var state = GUIState()
    func apply(_ field: UInt16, _ type: UInt8, _ json: String) -> Bool {
      guiBridgeApplyPatchField(state: &state, fieldId: field, valueType: type, payload: Data(json.utf8))
    }

    precondition(apply(4, 4, "large") && state.snapshot == "large")
    precondition(guiBridgeEncodeRequestFields(actionTag: 5, state: state).map { $0.fieldId } == [1])
    precondition(apply(2, 5, #"["a","b","c"]"#))
    precondition(apply(2, 6, #"{"previousCount":3,"removeFirst":1,"items":["d","e"]}"#))
    precondition(state.lines == ["b", "c", "d", "e"])
    let updated = #"{"previousCount":4,"indices":[0,3],"items":["B","E"]}"#
    precondition(apply(2, 7, updated))
    precondition(state.lines == ["B", "c", "d", "E"])
    let before = state.lines
    precondition(!apply(1, 7, updated) && state.fired == 0)
    precondition(!apply(2, 6, #"{"previousCount":3,"removeFirst":1,"items":[]}"#))
    precondition(!apply(2, 6, #"{"previousCount":4,"removeFirst":5,"items":[]}"#))
    precondition(!apply(2, 8, updated))
    for invalid in [
      #"{"previousCount":3,"indices":[0],"items":["x"]}"#,
      #"{"previousCount":4,"indices":[],"items":[]}"#,
      #"{"previousCount":4,"indices":[0,1],"items":["x"]}"#,
      #"{"previousCount":4,"indices":[0],"items":["x","y"]}"#,
      #"{"previousCount":4,"indices":[-1],"items":["x"]}"#,
      #"{"previousCount":4,"indices":[1,4],"items":["x","y"]}"#,
      #"{"previousCount":4,"indices":[1,1],"items":["x","y"]}"#,
      #"{"previousCount":4,"indices":[2,1],"items":["x","y"]}"#,
      #"{"previousCount":4,"indices":[0,1.5],"items":["x","y"]}"#,
      #"{"previousCount":4,"indices":[0,1],"items":["x",42]}"#,
      #"{"previousCount":4,"indices":[0]}"#,
      "{"
    ] {
      precondition(!apply(2, 7, invalid))
      precondition(state.lines == before, "invalid array patch changed the field")
    }

    precondition(apply(3, 4, #"[{"value":1},{"value":2}]"#))
    precondition(apply(3, 7, #"{"previousCount":2,"indices":[1],"items":[{"value":20}]}"#))
    precondition(state.entries.map { $0.value } == [1, 20])
  }

  @MainActor static func main() async throws {
    alarm(15) // A missing callback must fail the test instead of hanging CI.
    testArrayPatches()
    testViewUpdates()
    let store = GUIStore()
    var changed = false
    var received = Data()
    let update = store.$state.dropFirst().sink { _ in changed = true }
    let event = store.snapshotEvents.sink { received = $0 }
    store.send(.read(value: "q"))
    precondition(!changed && received == Data([0,255,1]) && store.state.packet.isEmpty)
    event.cancel()
    var events = [String]()
    let firstEvent = store.snapshotEvents.sink { events.append("A\($0[0])") }
    let secondEvent = store.replyEvents.sink { events.append("B\($0[0])") }
    store.send(.inspect(value: "i"))
    precondition(!changed && events == ["B2", "A3", "B4"])
    precondition(store.state.query.isEmpty && store.state.reply.isEmpty)
    firstEvent.cancel()
    secondEvent.cancel()
    update.cancel()
    store.send(.schedule)
    try await Task.sleep(for: .milliseconds(10))
    store.send(.replace)
    for _ in 0..<300 {
      if store.state.fired >= 4 { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    precondition(store.state.fired == 4, "replacement fired a canceled timer")

    store.send(.poll)
    // Two emitted actions must be delivered in order, while the two
    // redundant poll requests share one dispatch on the main queue.
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
    let (callbacks, sink) = AsyncStream<Int>.makeStream()
    store.shutdown { sink.yield(1) }
    store.shutdown { sink.yield(2) }
    store.send(.poll)
    store.send(.tick)
    var it = callbacks.makeAsyncIterator()
    let first = await it.next()
    let second = await it.next()
    precondition(first == 1 && second == 2)
    store.send(.poll)
    store.send(.tick)
    try await Task.sleep(for: .milliseconds(10))
    precondition(store.state.fired == 4, "action escaped shutdown")
    let trace = try String(contentsOfFile: "events", encoding: .utf8)
    let timedOut = ProcessInfo.processInfo.environment["SIMULATE_TIMEOUT"] != nil
    precondition(trace == (timedOut ? "PABPSW" : "PABPSWU"), "unexpected lifecycle: \(trace)")
  }
}
""")
    let previousDir = getCurrentDir()
    setCurrentDir(root)
    defer: setCurrentDir(previousDir)
    let target = (when defined(arm64): "arm64" else: "x86_64") & "-apple-macosx14.0"
    doAssert execCmd("cc -dynamiclib -I Lifecycle/Bridge/Generated bridge.c -o bridge.dylib") == 0
    doAssert execCmd("swiftc -swift-version 6 -j 1 -parse-as-library -target " & target &
      " App.swift Probe.swift Lifecycle/App/Generated/GUIRuntime.generated.swift" &
      " Lifecycle/App/Generated/GUIBridgeSwift.generated.swift -o probe") == 0
    for mode in ["", "SIMULATE_TIMEOUT=1 "]:
      writeFile("events", "")
      doAssert execCmd(mode & "GUI_BRIDGE_DYLIB=./bridge.dylib ./probe") == 0

    # AppKit enters a nested event loop on terminateLater. Calling terminate
    # inside a main-queue callback must not require another main-queue turn.
    writeFile(root / "Quit.swift", """
import AppKit
import Darwin
@main struct Quit {
  @MainActor static func main() {
    alarm(8)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let delegate = GUILifecycleDelegate()
    app.delegate = delegate
    let store = GUIStore()
    if ProcessInfo.processInfo.environment["NO_BRIDGE"] == nil {
      store.send(.read(value: "q"))
    }
    GUILifecycleDelegate.onShutdown = { done in store.shutdown(completion: done) }
    DispatchQueue.main.async { NSApp.terminate(nil) }
    withExtendedLifetime(delegate) { app.run() }
  }
}
""")
    doAssert execCmd("swiftc -swift-version 6 -j 1 -parse-as-library -target " & target &
      " App.swift Quit.swift Lifecycle/App/Generated/GUIRuntime.generated.swift" &
      " Lifecycle/App/Generated/GUIBridgeSwift.generated.swift -o quit") == 0
    for mode in ["", "NO_BRIDGE=1 ", "SIMULATE_TIMEOUT=1 "]:
      writeFile("events", "")
      doAssert execCmd(mode & "GUI_BRIDGE_DYLIB=./bridge.dylib ./quit") == 0
      let trace = readFile("events")
      if mode == "NO_BRIDGE=1 ": doAssert trace.len == 0
      elif mode == "": doAssert trace == "SWU"
      else: doAssert trace.startsWith("SW")
    echo "PASS: AppKit termination from a main-queue callback, with and without a loaded bridge"

testLifecycle()
echo "PASS: GUI array updates, timer replacement and bridge shutdown"
