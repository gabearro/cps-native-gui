import std/[os, strutils]
import cps/gui

let tmpRoot = getTempDir() / "cps_gui_bridge_generation"
if dirExists(tmpRoot):
  removeDir(tmpRoot)
createDir(tmpRoot)

let entryFile = tmpRoot / "app.gui"
let bridgeEntry = tmpRoot / "bridge.nim"

writeFile(entryFile, """
component Root {
  Text("Bridge Harness")
}

app BridgeHarness {
  state {
    count: Int = 0
    lines: String[] = []
    numbers: Int[] = []
  }

  action SwiftInc owner swift
  action NimInc owner nim
  action Hybrid owner both

  reducer {
    on SwiftInc {
      set count = count + 1
    }
    on NimInc {
      set count = count + 2
    }
    on Hybrid {
      set count = count + 3
    }
  }

  bridge {
    nimEntry: "bridge.nim"
  }
}
""")

writeFile(bridgeEntry, """
proc bridgePlaceholder*() =
  discard
""")

let outDir = tmpRoot / "out"
let gen = generateGuiProject(entryFile, outDir, defaultGenerateOptions())
assert not gen.diagnostics.hasErrors
assert gen.bridge.enabled
assert normalizedPath(gen.bridge.entry) == normalizedPath(bridgeEntry)

let appRoot = outDir / "BridgeHarness"
let mainSwiftPath = appRoot / "App" / "Generated" / "GUI.generated.swift"
let runtimeSwiftPath = appRoot / "App" / "Generated" / "GUIRuntime.generated.swift"
let bridgeHeaderPath = appRoot / "Bridge" / "Generated" / "GUIBridge.generated.h"
let bridgeSwiftPath = appRoot / "Bridge" / "Generated" / "GUIBridgeSwift.generated.swift"
let bridgeNimPath = appRoot / "Bridge" / "Generated" / "GUIBridgeNim.generated.nim"
let bridgeScriptPath = appRoot / "Bridge" / "Nim" / "build_bridge.sh"
let bridgeImplPath = appRoot / "Bridge" / "Nim" / "bridge_impl.nim"

assert fileExists(mainSwiftPath)
assert fileExists(runtimeSwiftPath)
assert fileExists(bridgeHeaderPath)
assert fileExists(bridgeSwiftPath)
assert fileExists(bridgeNimPath)
assert fileExists(bridgeScriptPath)
assert fileExists(bridgeImplPath)

let mainSwift = readFile(mainSwiftPath)
let runtimeSwift = readFile(runtimeSwiftPath)
let bridgeHeader = readFile(bridgeHeaderPath)
let bridgeNim = readFile(bridgeNimPath)
assert mainSwift.contains("case .swiftInc: return .swift")
assert mainSwift.contains("case .nimInc: return .nim")
assert mainSwift.contains("case .hybrid: return .both")
assert mainSwift.contains("name: \"bridge.dispatch\"")
assert not mainSwift.contains("state.count = (state.count + 2)")
assert mainSwift.contains("let guiBridgeValueTypeJSON: UInt8 = 5")
assert mainSwift.contains("if owner != .nim { state = next }")
assert mainSwift.contains("let guiBridgeValueTypeArrayUpdate: UInt8 = 6")
assert mainSwift.contains("let guiBridgeValueTypeIndexedArrayUpdate: UInt8 = 7")
assert mainSwift.count("private func guiBridgeApplyArrayUpdate<") == 1
assert mainSwift.contains("return guiBridgeApplyArrayUpdate(&state.lines,")
assert mainSwift.contains("return guiBridgeApplyArrayUpdate(&state.numbers,")
assert not mainSwift.contains("guiBridgeApplyArrayUpdate(&state.count,")
assert mainSwift.contains("GUIBridgeArrayUpdate<Element>.self")
assert mainSwift.contains("GUIBridgeIndexedArrayUpdate<Element>.self")
assert mainSwift.count("update.previousCount == array.count") == 2
assert mainSwift.contains("(0...array.count).contains(update.removeFirst)")
assert mainSwift.contains("array.removeFirst(update.removeFirst)")
assert mainSwift.contains("array.append(contentsOf: update.items)")
assert runtimeSwift.contains("var capabilities = UInt16(3).littleEndian")
assert mainSwift.contains("func guiBridgeEncodeRequestFields(actionTag: UInt32, state: GUIState?) -> [GUIBridgeFieldValue]")
assert mainSwift.contains("func guiBridgeApplyPatchField(state: inout GUIState, fieldId: UInt16, valueType: UInt8, payload: Data) -> Bool")

assert runtimeSwift.contains("private var dispatchInFlight = false")
assert runtimeSwift.contains("private var pollQueued = false")
assert runtimeSwift.contains("var fieldCount = UInt16(fields.count).littleEndian")
assert runtimeSwift.contains("if guiBridgeApplyPatchField(state: &nextState, fieldId: fieldId, valueType: valueType, payload: payload)")
assert not runtimeSwift.contains("JSONSerialization.jsonObject(with: patchData")

assert bridgeHeader.contains("enum { GUI_BRIDGE_ABI_VERSION = 5u };")

assert bridgeNim.contains("GuiBridgeFieldValue* = object")
assert bridgeNim.contains("fields*: seq[GuiBridgeFieldValue]")
assert bridgeNim.contains("appendLeU16(result, count)")
assert bridgeNim.contains("result.fields.add GuiBridgeFieldValue(fieldId: fieldId, valueType: valueType, payload: payloadBytes)")
assert not bridgeNim.contains("stateBlob*: seq[byte]")

block isolatedDraft:
  let editor = tmpRoot / "editor.gui"
  let source = """
component LabelRow(value: String) {
  Button(action: InputChanged) { Text(value) }
}
component Root {
  LabelRow(value: inputText)
}
app Editor {
  tokens {
    bridge.liveInput = true
  }
  state {
    other: Int = 0
    inputText: String = ""
  }
  action Refresh owner nim
  action InputChanged owner nim
  bridge {
    nimEntry: "bridge.nim"
  }
}
"""
  for optIn in [false, true]:
    writeFile(editor, if optIn: source else: source.replace("liveInput = true", "liveInput = false"))
    let built = generateGuiProject(editor, outDir, defaultGenerateOptions())
    assert not built.diagnostics.hasErrors
    let swift = readFile(outDir / "Editor/App/Generated/GUI.generated.swift")
    assert ("func editInput(_ value: String)" in swift) == optIn
    assert ("@Published var state: GUIState" in swift) != optIn
    assert ("if actionTag == 1 {\n    return [GUIBridgeFieldValue(fieldId: 2," in swift) == optIn
    assert "struct Component_LabelRow: View {\n  let store: GUIStore" in swift
    assert "struct Component_Root: View {\n  @ObservedObject var store: GUIStore" in swift

let customMarker = "# custom bridge impl marker"
writeFile(bridgeImplPath, customMarker & "\n")

let regen = generateGuiProject(entryFile, outDir, defaultGenerateOptions())
assert not regen.diagnostics.hasErrors
assert readFile(bridgeImplPath).contains(customMarker)

echo "PASS: GUI bridge generation"
