version = "1.0.1"
author = "Gabriel Arrouye"
description = "Nim GUI DSL and SwiftUI project generator."
license = "MIT"
srcDir = "src"
skipDirs = @["tests", "examples", "benchmarks", ".github", "scripts"]

requires "nim >= 2.0.0"


task test, "Run the project test suite":
  exec "nim c -r tests/gui/test_gui_parser_and_sema.nim"
  exec "nim c -r tests/gui/test_gui_codegen_golden.nim"
  exec "nim c -r tests/gui/test_gui_bridge_codegen_golden.nim"
  exec "nim c -r tests/gui/test_gui_bridge_generation.nim"
  exec "nim c -r tests/gui/test_gui_runtime_lifecycle.nim"
  exec "nim c -r tests/gui/test_gui_macro_file.nim"

task testMms, "Run GUI generator tests under ARC, ORC, and AtomicARC":
  for mm in ["arc", "orc", "atomicArc"]:
    exec "nim c -r --threads:on --mm:" & mm & " tests/gui/test_gui_parser_and_sema.nim"
    exec "nim c -r --threads:on --mm:" & mm & " tests/gui/test_gui_codegen_golden.nim"
    exec "nim c -r --threads:on --mm:" & mm & " tests/gui/test_gui_bridge_codegen_golden.nim"
    exec "nim c -r --threads:on --mm:" & mm & " tests/gui/test_gui_bridge_generation.nim"
    exec "nim c -r --threads:on --mm:" & mm & " tests/gui/test_gui_macro_file.nim"
  # The Swift/ABI behavior is independent of the generator's memory manager.
  exec "nim c -r tests/gui/test_gui_runtime_lifecycle.nim"
