# Tests for the nimghostty wrapper. Run with `nimble test`
# (needs libghostty-vt built: `nimble buildghostty`).

import std/[unittest, strutils]

import nimghostty

suite "terminal emulation":
  test "plain text round trip":
    let t = newTerminal(40, 5)
    t.write("Hello, World!\r\n")
    t.write("\x1b[1;32mGreen Text\x1b[0m\r\n")
    check t.plainText().contains("Hello, World!")
    check t.plainText().contains("Green Text")

  test "cursor positioning and erasing":
    let t = newTerminal(40, 5)
    t.write("line one\r\nline two\r\n")
    t.write("\x1b[1;1HXXXX")   # overwrite start of line one
    check t.plainText().contains("XXXX one")
    check t.plainText().contains("line two")

  test "resize":
    let t = newTerminal(40, 5)
    t.write("a\r\nb\r\n")
    t.resize(20, 3)
    check t.plainText().contains('a')

  test "reset clears the screen":
    let t = newTerminal(40, 5)
    t.write("scratch that")
    t.reset()
    check t.plainText().strip() == ""

suite "render state":
  test "dirty rows report changed content":
    let t = newTerminal(20, 3)
    let rs = newRenderState()
    t.write("abc")
    rs.update(t)
    var seen = ""
    for (y, cells) in rs.rows:
      for c in cells: seen.add c.text
    check seen.contains("abc")
    rs.clean() # pretend we drew the frame

    # second frame without changes: no dirty rows
    rs.update(t)
    var dirty = 0
    for (_, cells) in rs.dirtyRows: dirty += cells.len
    check dirty == 0

    t.write("de")
    rs.update(t)
    dirty = 0
    for (_, cells) in rs.dirtyRows: dirty += cells.len
    check dirty > 0

  test "styles are reported":
    let t = newTerminal(20, 3)
    let rs = newRenderState()
    t.write("\x1b[1mB\x1b[0m")
    rs.update(t)
    var foundBold = false
    for (_, cells) in rs.rows:
      for c in cells:
        if c.text == "B" and (c.style.flags and styleFlagBold) != 0:
          foundBold = true
    check foundBold

  test "cursor position":
    let t = newTerminal(20, 3)
    let rs = newRenderState()
    t.write("abcd")
    rs.update(t)
    let pos = rs.cursorPos()
    check pos.x == 4 and pos.y == 0