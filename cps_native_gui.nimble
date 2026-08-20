version = "1.0.0"
author = "Gabriel Arroyo"
description = "Nim GUI DSL and SwiftUI project generator."
license = "MIT"
srcDir = "src"
skipDirs = @["tests", "examples", "benchmarks", ".github", "scripts"]

requires "nim >= 2.0.0"


task test, "Run the project test suite":
  exec "nim c -r tests/gui/test_gui_parser_and_sema.nim"
  exec "nim c -r tests/gui/test_gui_codegen_golden.nim"
  exec "nim c -r tests/gui/test_gui_bridge_generation.nim"
  exec "nim c -r tests/gui/test_gui_macro_file.nim"

