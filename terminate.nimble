# Package

version       = "0.1.0"
author        = "enthus1ast"
description   = "Terminator-style terminal emulator: nimvcl UI, libghostty-vt emulation"
license       = "MIT"
bin           = @["terminate"]   # the other root .nim files are modules, not programs

# Dependencies

requires "nim >= 2.4.4"
# The fork carries DockSite.swapNodes (not in upstream Vyrnexis/nimvcl yet)
requires "https://github.com/enthus1ast/nimvcl"
requires "openparser >= 0.4.12"

# libghostty-vt is built from the vendored checkout:
#   cd vendor/nimghostty && nimble buildghostty
# (a task here would need the ghostty build toolchain; kept manual for now)