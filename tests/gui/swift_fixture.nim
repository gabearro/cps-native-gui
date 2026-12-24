## The standalone Swift compiler does not load Xcode's preview plug-in.
import std/strutils

proc withoutPreviews*(code: string): string =
  result = code
  while true:
    let first = result.find("#Preview {")
    if first < 0: break
    let last = result.find("\n}", first)
    doAssert last > first
    result.delete(first .. last + 1)
