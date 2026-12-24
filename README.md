# CPS Native GUI

A Nim DSL and code generator for native Apple applications. `.gui` files are
parsed, type-checked, lowered to a stable intermediate representation, and
emitted as a SwiftUI/Xcode project. An optional Nim bridge keeps reducers and
native services in Nim while SwiftUI owns rendering.

This is a generator, not a cross-platform widget emulation layer. The output is
normal Swift, SwiftUI, and Xcode project structure that can be inspected,
extended, and built with Apple's toolchain.

## Features

- Component, model, state, computed-state, action, and reducer declarations
- Swift-owned, Nim-owned, and shared actions
- SwiftUI project and Xcode scheme generation
- Typed Nim/Swift bridge with a versioned binary ABI
- Incremental regeneration that preserves custom bridge implementation files
- Semantic diagnostics with source locations
- macOS and iOS target metadata
- Strict or warn-and-passthrough handling for unsupported SwiftUI surface
- File and macro frontends with canonical IR parity checks
- Build, run, watch, and hot-reload orchestration on macOS

## Requirements

- Nim 2.0 or newer
- macOS with Xcode for generated project builds
- Parsing, semantic analysis, and generation can be tested without launching Xcode

## Install

```sh
nimble install https://github.com/gabearro/cps-native-gui@#v1.0.1
```

## A small application

```gui
component Root {
  Text("Counter")
}

app Counter {
  state {
    count: Int = 0
  }

  action Increment owner swift
  action Refresh owner nim

  reducer {
    on Increment {
      set count = count + 1
    }

    on Refresh {
      set count = count + 10
    }
  }

  bridge {
    nimEntry: "bridge.nim"
  }
}
```

## Generate a project

From a clone of this repository:

```sh
nim c -r src/cps/gui/cli.nim -- check app.gui
nim c -r src/cps/gui/cli.nim -- generate app.gui --out out
nim c -r src/cps/gui/cli.nim -- run app.gui --out out
```

The CLI also provides `build`, `dev`, `coverage`, `parity`, `emit`,
and `run-nim` commands.

For an app with one shared selection or sheet, set `scene.singleWindow = true`
inside the app's `tokens` block to generate a single SwiftUI `Window` on
macOS. Other platforms, older generators and apps without this setting keep
`WindowGroup`. The window's `closeAppOnLastWindowClose` policy is independent.

Use `scene.commands = "LibraryCommands"` inside the same block to add native
macOS menu commands. Define a SwiftUI `Commands` type with that name in a
custom Swift source, taking `let store: GUIStore`. The generator emits
`.commands { LibraryCommands(store: store) }` on the macOS scene. It accepts
one unqualified type name. Use SwiftUI focused values for commands that
depend on the current window or selection.

With `scene.isolateCommands = true`, the scene owns the store reference
without subscribing to every publication. The generated views still receive
their normal updates. This lets a frequently updating window keep native
menus stable while they are open. Supply the command state through focused
values or explicit observation in your custom commands.

On macOS 14 and iOS 17 or newer, use `scene.observeFields = "Sidebar,Detail"`
to limit read-only components to the state fields they reference. The
generator tracks both bare field names and `store.state.field` expressions.
It compares scalar values and array storage when the store publishes a
snapshot. A change to one array element refreshes that array's consumers.
The store still publishes the complete snapshot for Combine subscribers.
An opted-in component that only forwards the store has no subscription of
its own. Its children observe their own inputs.
Components with store bindings and apps using `bridge.liveInput` keep
whole-store observation.

Opt in only for value-type arrays and comparable scalar properties. Leave a
component on the default subscription if it passes the entire state or store
to a helper that reads other fields without observing them itself.

## Library API

```nim
import cps/gui

let diagnostics = checkGuiProject("app.gui")
if diagnostics.hasErrors:
  for diagnostic in diagnostics:
    echo diagnostic.formatDiagnostic()
else:
  let generated = generateGuiProject(
    "app.gui",
    "out",
    defaultGenerateOptions()
  )
  echo generated.projectPath
```

## Compile-time macro

```nim
import cps/gui/macros

guiFile(CounterModule, "app.gui")

let diagnostics = checkCounterModuleGui()
doAssert diagnostics.len == 0
echo CounterModuleGuiIrSignature()
```

The macro frontend and file frontend lower to the same canonical IR. Parity
tests exist specifically to keep those paths from drifting apart.

## Bridge model

Each action declares an owner:

- `swift`: reduced synchronously in generated Swift.
- `nim`: dispatched through the Nim bridge.
- `both`: available to both sides.

Generated request and patch frames use typed field IDs instead of serializing
the entire state object as JSON. The bridge implementation file is created once
and preserved on regeneration.

### Incremental array updates

The eight-byte request header contains a little-endian `u32` action tag, `u16`
field count and `u16` capability flags. A bridge can send a full JSON array
(value type 5) to any client. For smaller updates, check each capability bit
independently and ignore unknown bits. The generated Swift client sets both
bits below, including on polls.

| Request bit | Patch value type | JSON payload example |
| --- | --- | --- |
| 0 | 6 | `{"previousCount":3,"removeFirst":1,"items":["d"]}` |
| 1 | 7 | `{"previousCount":3,"indices":[0,2],"items":["A","C"]}` |

Both operations require `previousCount` to match the current array length.
Type 6 removes the specified number of items from the front and appends
`items`. Type 7 replaces existing elements at strictly increasing, zero-based
indices. Each index must be in range and have one corresponding item, with at
least one replacement. Swift rejects an invalid update without changing the
field. Send a full array when the base is uncertain or the client lacks the
capability for the requested operation.

### Large values and transient messages

These settings are optional. Place them inside the application's `tokens` block.

```text
bridge.outputOnly = "pieceMap,readRequest,readResult,query,reply"
bridge.messages = "ReadRange,readRequest,readResult;Inspect,query,reply"
scene.keepAlivePreference = "RunInMenuBar"
```

`bridge.outputOnly` omits comma-separated state names from ordinary requests.
Their stored field IDs and incoming patches stay unchanged. Use this for
snapshots that Swift displays and never edits.

Each entry in `bridge.messages` names a Nim-owned action with one `String`
argument, then two distinct stored `String` fields. Use a semicolon between
entries. Each action and field must be unique across these routes.
Dispatching the action sends only
the argument under the request field's ID. This also works when that field is
output-only. The generated store advertises capability bit 2 and delivers
patch value type 8 on the response field as raw `Data` through
`store.readResultEvents` or `store.replyEvents`. Messages arrive in order
on their respective streams after the state patches in the
frame. They do not update the published view state. Application code defines
the byte format and correlates requests and replies. An ordinary string patch
can carry a status or error through the regular field.

### Keeping a single-window app active

For apps with `closeAppOnLastWindowClose: true`, `scene.keepAlivePreference`
names a Boolean key in `UserDefaults.standard`. When enabled, closing the last
window leaves the application running. Provide a menu bar item or another way
to reopen it. Quit still calls the normal bridge shutdown path.

Set `scene.hideOnQuit = true` to hide the app's windows when a user quits
while the worker finishes saving. The app still waits for the shutdown
callback before replying to AppKit. This option leaves the last-window
preference and ordinary background operation unchanged.

## Development

```sh
nimble install -d -y
nimble test
nimble testMms
```

The generator library supports ARC, ORC, and AtomicARC. `nimble testMms`
runs its supported surface under all three memory managers.

Tests cover parsing, semantic checks, CLI parity, Swift output, bridge
generation and macro frontends. On macOS, the suite also type-checks a
generated SwiftUI application and exercises deferred AppKit termination
with a local bridge.

## License

MIT
