## vtshowcase — print every terminal feature terminate should render, one
## section at a time. Run it inside terminate:
##
##   nim c --outdir:build tests/vtshowcase.nim
##   ./build/vtshowcase        (pauses for Enter between sections)
##   ./build/vtshowcase --all  (dump everything, no pauses — good for
##                              piping into a file or diffing)
##
## Sections: styles, palettes (16/256/truecolor), cursor shapes, hyperlinks,
## unicode, scroll regions, window title, alternate screen, mouse tracking,
## bell.
import std/[strformat, strutils, terminal, os]

let allMode = "--all" in commandLineParams()

proc pause(title: string) =
  if allMode: return
  stdout.write(&"\n\x1b[1;33m-- {title} --\x1b[0m  (Enter to continue, q to quit)\n")
  stdout.flushFile()
  let line = stdin.readLine()
  if line.strip().toLowerAscii() == "q": quit(0)

proc hr() = stdout.write("\x1b[90m" & "─".repeat(60) & "\x1b[0m\n")

proc styles() =
  stdout.write("\n\x1b[1mText styles\x1b[0m\n")
  stdout.write("  normal        ")
  stdout.write("  \x1b[1mbold\x1b[0m            ")
  stdout.write("  \x1b[2mfaint\x1b[0m            ")
  stdout.write("  \x1b[3mitalic\x1b[0m         ")
  stdout.write("  \x1b[4;1;3mbold italic underline\x1b[0m\n")
  stdout.write("  \x1b[4msingle underline\x1b[0m    ")
  stdout.write("  \x1b[9;31mstrikethrough\x1b[0m       ")
  stdout.write("  \x1b[7minverse\x1b[0m           ")
  stdout.write("  \x1b[8;31minvisible (red under here)\x1b[0m\n")
  stdout.write("  blinking:     ")
  stdout.write("  \x1b[5mslow blink\x1b[0m  ")
  stdout.write("  \x1b[6;33mrapid blink\x1b[0m\n")
  stdout.write("  combined:     ")
  stdout.write("  \x1b[1;3;4;9;7mbold+italic+u+s+inverse\x1b[0m\n")
  hr()

proc palette16() =
  stdout.write("\n\x1b[1m16-colour palette (foreground)\x1b[0m\n")
  for i in 30 .. 37:
    stdout.write(&"\x1b[{i}m {i} \x1b[0m")
  stdout.write("\n")
  for i in 90 .. 97:
    stdout.write(&"\x1b[{i}m {i} \x1b[0m")
  stdout.write("\n\n\x1b[1m16-colour palette (background)\x1b[0m\n")
  for i in 40 .. 47:
    stdout.write(&"\x1b[{i};30m {i} \x1b[0m")
  stdout.write("\n")
  for i in 100 .. 107:
    stdout.write(&"\x1b[{i};30m {i} \x1b[0m")
  stdout.write("\n")
  hr()

proc palette256() =
  stdout.write("\n\x1b[1m256-colour cube (38;5;n)\x1b[0m\n")
  # 6x6x6 cube rows, then the greyscale ramp — every cell labelled.
  for row in 0 .. 5:
    for base in [0, 36, 72, 108, 144, 180, 216]:
      for col in 0 .. 5:
        let n = base + row * 36 + col * 6
        stdout.write(&"\x1b[48;5;{n}m\x1b[30m{n:3d}\x1b[0m")
    stdout.write("\n")
  stdout.write("greyscale: ")
  for n in 232 .. 255:
    stdout.write(&"\x1b[48;5;{n}m \x1b[0m")
  stdout.write(&"  232-255\n")
  hr()

proc truecolor() =
  stdout.write("\n\x1b[1m24-bit truecolour (48;2;r;g;bm)\x1b[0m\n")
  # A hue sweep: full saturation across the spectrum, plus a luminance ramp.
  for h in 0 .. 59:
    let t = h.float / 60.0 * 6.0
    let (r, g, b) = block:
      if t < 1.0: (255, int(255 * t), 0)
      elif t < 2.0: (int(255 * (2 - t)), 255, 0)
      elif t < 3.0: (0, 255, int(255 * (t - 2)))
      elif t < 4.0: (0, int(255 * (4 - t)), 255)
      elif t < 5.0: (int(255 * (t - 4)), 0, 255)
      else: (255, 0, int(255 * (6 - t)))
    stdout.write(&"\x1b[48;2;{r};{g};{b}m \x1b[0m")
  stdout.write("\nluminance:  ")
  for l in 0 .. 24:
    let v = l * 10
    stdout.write(&"\x1b[48;2;{v};{v};{v}m\x1b[0m")
  stdout.write("\n")
  hr()

proc cursorShapes() =
  stdout.write("\n\x1b[1mCursor shapes (DECSCUSR)\x1b[0m — watch the caret\n")
  let names = ["default", "blinking block", "steady block", "blinking bar",
               "steady bar", "blinking underline", "steady underline"]
  for i in 0 .. 6:
    stdout.write(&"  \x1b[{i} q{names[i]:.<24}\x1b[0m")
    stdout.flushFile()
    sleep(1200) # let the caret shape actually render for a moment
  stdout.write("\x1b[0 q  (restored to default)\n")
  hr()

proc hyperlinks() =
  stdout.write("\n\x1b[1mOSC 8 hyperlinks\x1b[0m\n")
  stdout.write("  plain:   https://ghostty.org\n")
  stdout.write("  linked:  \x1b]8;;https://ghostty.org\x07ghostty.org\x1b]8;;\x07\n")
  stdout.write("  linked2: \x1b]8;;https://mintpl.at\x07mintpl.at\x1b]8;;\x07\n")
  hr()

proc unicode() =
  stdout.write("\n\x1b[1mUnicode\x1b[0m\n")
  stdout.write("  box drawing: ┌─┬─┐ │ ├─┼─┤ └─┴─┘ ╔═╗ ║ ╠╣ ╚═╝ ▀▄▌░█\n")
  stdout.write("  blocks:      ▁▂▃▄▅▆▇██ ▏▎▍▌▋▊▉\n")
  stdout.write("  arrows:      ←→↑↓ ↔↕ ⇐⇒ • · … «»\n")
  stdout.write("  accents:     éèêë Ǧ ü ñ å ø  (combining: e\u{0301})\n")
  stdout.write("  emoji wide:  🎉 🚀 🐍 🖥️  terminate\n")
  stdout.write("  CJK:         終端器 日本語 한국어\n")
  stdout.write("  symbols:     ✓ ✗ ★ ☰ ⚙ ⌘ ∞ ± × ÷ §¶\n")
  hr()

proc scrollRegion() =
  stdout.write("\n\x1b[1mScroll region (DECSTBM)\x1b[0m\n")
  # Lines 1..4 form a scrolling region; the rest of the screen is frozen.
  stdout.write("\x1b[1;4r")
  for i in 1 .. 12:
    stdout.write(&"region line {i:02}\n")
  stdout.write("\x1b[r") # reset region
  stdout.write("  (the region above scrolled while the border text stayed)\n")
  sleep(400)
  hr()

proc title() =
  stdout.write("\x1b[1mWindow title\x1b[0m — the tab/panel caption should say\n")
  stdout.write("  \"vtshowcase — styles demo\"\n")
  stdout.write("\x1b]2;vtshowcase — styles demo\x07")
  hr()

proc altScreen() =
  if not allMode:
    stdout.write("\n\x1b[1mAlternate screen\x1b[0m — a little dashboard (Enter back)\n")
    stdout.flushFile()
    discard stdin.readLine()
  stdout.write("\x1b[?1049h\x1b[2J\x1b[H")
  stdout.write("\x1b[1;1H\x1b[7m ALTERNATE SCREEN \x1b[0m  (vim/htop live here)\n")
  for i in 1 .. 6:
    stdout.write(&"  dashboard row {i}: \x1b[32mok\x1b[0m  \x1b[33mwarn\x1b[0m  \x1b[31mfail\x1b[0m\n")
  stdout.write("  \x1b[44m\x1b[37m selected line \x1b[0m\n")
  stdout.flushFile()
  if not allMode:
    stdout.write("  (Enter to return to the main screen)\n")
    stdout.flushFile()
    discard stdin.readLine()
  stdout.write("\x1b[?1049l")
  stdout.write("  ...back on the main screen, scrollback intact\n")
  hr()

# Minimal termios binding (Nim 2.4 has no stdlib setRawMode).
type Termios* {.bycopy.} = object
  c_iflag*, c_oflag*, c_cflag*, c_lflag*: cuint
  c_line*: cuchar
  c_cc*: array[32, cuchar]
  c_ispeed*, c_ospeed*: cuint

proc tcgetattr(fd: cint, t: ptr Termios): cint {.importc.}
proc tcsetattr(fd: cint, actions: cint, t: ptr Termios): cint {.importc.}

proc withRawMode*(body: proc() {.closure.}) =
  var old: Termios
  if tcgetattr(0, old.addr) != 0:
    body()
    return
  var raw = old
  # Raw input: no echo, no line buffering, no signal keys.
  raw.c_lflag = raw.c_lflag and not (8'u32 or 2'u32 or 1'u32 or 4'u32) # ECHO|ICANON|ISIG|IEXTEN
  raw.c_cc[6] = 1.cchar # VMIN = 1
  raw.c_cc[5] = 0.cchar # VTIME = 0
  discard tcsetattr(0, 0, raw.addr)
  try:
    body()
  finally:
    discard tcsetattr(0, 0, old.addr)

proc mouseDemo() =
  stdout.write("\n\x1b[1mMouse tracking (SGR 1006 + any-event 1003)\x1b[0m\n")
  stdout.write("  click / drag inside this pane; events are echoed below.\n")
  stdout.write("  Press q to stop.\n")
  stdout.flushFile()
  if allMode:
    hr()
    return # no stdin interaction in dump mode
  stdout.write("\x1b[?1006h\x1b[?1003h")
  stdout.flushFile()
  var buf = ""
  var done = false
  withRawMode proc() {.closure.} =
    while not done:
      let ch = stdin.readChar()
      if ch == '\27':
        buf.add(ch)
        continue
      if buf.len > 0:
        buf.add(ch)
        if ch in {'M', 'm'}:
          stdout.write(&"  event: {buf}\n")
          stdout.flushFile()
          buf = ""
        elif buf.len > 64:
          buf = ""
      elif ch == 'q':
        done = true
  stdout.write("\x1b[?1006l\x1b[?1003l")
  stdout.flushFile()
  hr()

proc misc() =
  stdout.write("\n\x1b[1mMisc\x1b[0m\n")
  stdout.write("  bell: (you should hear/see a terminal bell) ")
  stdout.write("\x07")
  stdout.flushFile()
  sleep(300)
  stdout.write("\n  long-line wrap: ")
  stdout.write("word ".repeat(40))
  stdout.write("\n  reverse video line:\n")
  stdout.write("  \x1b[7m this line has inverted colours \x1b[0m\n")
  hr()

echo "\x1b[1mterminate vtshowcase\x1b[0m — a tour of everything a terminal emulator"
echo "should render. Sections pause for Enter unless --all."

styles();    pause("styles")
palette16(); pause("16-colour palette")
palette256();pause("256 colours")
truecolor(); pause("truecolour")
cursorShapes(); pause("cursor shapes")
hyperlinks();pause("hyperlinks")
unicode();   pause("unicode")
scrollRegion(); pause("scroll region")
title();     pause("title")
altScreen(); pause("alternate screen")
mouseDemo(); pause("mouse tracking")
misc()

stdout.write("\n\x1b[1;32mDone.\x1b[0m If any section looks wrong, note it in todos.md.\n")