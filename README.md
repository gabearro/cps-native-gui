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

## Development

```sh
nimble install -d -y
nimble test
nimble testMms
```

The generator library supports ARC, ORC, and AtomicARC. `nimble testMms`
runs its supported surface under all three memory managers.

Tests cover parsing, semantic checks, golden Swift output, bridge generation,
and the macro frontend.

## License

MIT
