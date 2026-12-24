version = "1.0.1"
author = "Gabriel Arrouye"
description = "Nim GUI DSL and SwiftUI project generator."
license = "MIT"
srcDir = "src"
skipDirs = @["tests", "examples", "benchmarks", ".github", "scripts"]

requires "nim >= 2.0.0"

const generatorTests = [
  "parser_and_sema", "modifier_validation", "v2_owner_bridge", "v3_availability",
  "v3_parser_ops_types", "v3_unsupported_policy", "cli_v3_commands",
  "codegen_golden", "bridge_codegen_golden", "bridge_generation",
  "keychain_persistence", "macro_file", "macro_inline_parity", "macro_v3_frontends",
  "macro_window_sizing", "new_features", "swiftui_advanced_features", "ui_styling_features"
]

task test, "Run the project test suite":
  for suite in generatorTests:
    exec "nim c -r tests/gui/test_gui_" & suite & ".nim"
  exec "nim c -r tests/gui/test_gui_runtime_lifecycle.nim"

task testMms, "Run GUI generator tests under ARC, ORC, and AtomicARC":
  for mm in ["arc", "orc", "atomicArc"]:
    let dir = ".nimcache/tests-" & mm
    for suite in generatorTests:
      exec "nim c -r --threads:on --mm:" & mm & " --nimcache:" & dir & " --outdir:" & dir &
           " tests/gui/test_gui_" & suite & ".nim"
  # The Swift/ABI behavior is independent of the generator's memory manager.
  exec "nim c -r tests/gui/test_gui_runtime_lifecycle.nim"
