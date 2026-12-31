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
suite "key encoder":
  test "special keys (legacy mode)":
    let t = newTerminal(20, 3)
    let ke = newKeyEncoder()
    check ke.encode(t, keyEnter) == "\r"
    check ke.encode(t, keyBackspace) == "\x7f"
    check ke.encode(t, keyTab) == "\t"
    check ke.encode(t, keyEscape) == "\x1b"
    check ke.encode(t, keyDelete) == "\x1b[3~"
    check ke.encode(t, keyArrowUp) == "\x1b[A"
    check ke.encode(t, keyArrowRight) == "\x1b[C"
    check ke.encode(t, keyHome) == "\x1b[H"
    check ke.encode(t, keyF1) == "\x1bOP"

  test "ctrl and alt combos":
    let t = newTerminal(20, 3)
    let ke = newKeyEncoder()
    check ke.encode(t, keyC, mods = modsCtrl) == "\x03"
    check ke.encode(t, keyD, mods = modsCtrl) == "\x04"
    check ke.encode(t, keyA, mods = modsCtrl, unshifted = uint32('a')) ==
      "\x01"
    check ke.encode(t, keyA, mods = modsAlt, unshifted = uint32('a'),
                    utf8 = "a") == "\x1ba"

  test "bare printable keys encode to nothing":
    # Plain characters go through the platform's text input, not the
    # encoder: without modifiers and utf8 there is nothing to send.
    let t = newTerminal(20, 3)
    let ke = newKeyEncoder()
    check ke.encode(t, keyA) == ""
    check ke.encode(t, keyUnidentified) == ""

suite "window title (OSC 0/2)":
  test "title read back after OSC 2":
    let t = newTerminal(20, 3)
    check t.title == ""
    t.write("\x1b]2;hello title\x07")   # BEL-terminated
    check t.title == "hello title"
    t.write("\x1b]0;osc zero\x1b\\")    # ST-terminated, OSC 0
    check t.title == "osc zero"

  test "title changed callback":
    let t = newTerminal(20, 3)
    var fired = ""
    var hits = 0
    t.onTitleChanged(proc(title: string) = fired = title; inc hits)
    t.write("\x1b]2;first\x07")
    check fired == "first"
    check hits == 1
    t.write("\x1b]2;second\x07")
    check fired == "second"
    check hits == 2
    t.onTitleChanged(nil)               # removing works
    t.write("\x1b]2;ignored\x07")
    check fired == "second"
    check hits == 2
    check t.title == "ignored"          # the state itself still tracks it
