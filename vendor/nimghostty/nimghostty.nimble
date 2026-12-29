# Package

version       = "0.1.0"
author        = "enthus1ast"
description   = "Nim wrapper around libghostty-vt, the terminal emulation library from Ghostty"
license       = "MIT"
srcDir        = "src"

# Dependencies

requires "nim >= 2.4.4"

# Build libghostty-vt from the sibling ghostty checkout. Override the
# checkout location with the GHOSTTY_ROOT environment variable.
task buildghostty, "Build libghostty-vt from the ghostty checkout":
  let root = getEnv("GHOSTTY_ROOT", parentDir(getCurrentDir()) / "ghostty")
  echo "building libghostty-vt in ", root
  exec "zig build -Demit-lib-vt", root

task test, "Run the test suite":
  withDir "tests":
    exec "nim c -r --hints:off test1.nim"