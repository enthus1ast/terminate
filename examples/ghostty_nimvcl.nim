## terminate demo: a working terminal window.
##
## libghostty-vt (through the nimghostty wrapper in vendor/nimghostty) does
## the VT emulation; nimvcl (SDL3) provides the window, fonts and input.
## The shell runs in a PTY (forkpty); its output is fed into the virtual
## terminal and the render state is drawn cell-by-cell with per-cell styles.
##
## Build from the terminate project root (needs libghostty-vt built once via
## `nimble buildghostty` in vendor/nimghostty):
##
##   nim c --threads:on --path:vendor/nimghostty/src examples/ghostty_nimvcl.nim
##
## Run the binary, type into the window. Ctrl+D or `exit` quits the shell.

import std/[os, strutils]
import nimvcl
import nimghostty

when defined(posix):
  {.passL: "-lutil".} # forkpty

  type
    Winsize {.bycopy.} = object
      row*, col*, xpixel*, ypixel*: uint16

  proc forkpty(amaster: ptr cint, name: cstring, termp: pointer,
               winp: pointer): cint {.importc, header: "<pty.h>".}
  proc ioctlWinSize(fd: cint, request: culong, arg: pointer): cint {.
    importc: "ioctl", header: "<sys/ioctl.h>".}
  proc readFd(fd: cint, buf: pointer, count: csize_t): cint {.
    importc: "read", header: "<unistd.h>".}
  proc writeFd(fd: cint, buf: pointer, count: csize_t): cint {.
    importc: "write", header: "<unistd.h>".}
  proc execv(path: cstring, argv: ptr cstring): cint {.
    importc, header: "<unistd.h>".}

let TIOCSWINSZ {.importc, header: "<sys/ioctl.h>".}: culong

const
  DefaultCols = 80
  DefaultRows = 24

type
  TermPane = ref object of PaintBox
    ## A terminal surface: libghostty-vt does the emulation, this paints it.
    term: Terminal
    rs: RenderState
    pal: array[256, GhosttyColorRgb]
    master: cint        ## PTY master fd
    watch: FdWatch      ## wakes the UI thread when the PTY has data
    blink: Timer
    cursorOn: bool
    redraw: bool
    mono: FontSpec
    cellW, cellH: float32
    cols, rows: int

method canFocus(p: TermPane): bool = true

proc feed(p: TermPane, s: string) =
  ## Write to the terminal and schedule a repaint.
  if s.len == 0: return
  p.term.write(s)
  p.redraw = true
  p.invalidate()

proc syncWindowSize(p: TermPane) =
  when defined(posix):
    var ws = Winsize(row: p.rows.uint16, col: p.cols.uint16)
    discard ioctlWinSize(p.master, TIOCSWINSZ, addr ws)

method paint(p: TermPane, c: Canvas) =
  # Cell metrics from the font.
  let fm = c.fontMetrics(p.mono)
  p.cellH = fm.lineHeight
  p.cellW = c.measureText("M", p.mono).w
  if p.cellW <= 0 or p.cellH <= 0: return

  let cols = max(1, int(p.width.float32 / p.cellW))
  let rows = max(1, int(p.height.float32 / p.cellH))
  if cols != p.cols or rows != p.rows:
    p.cols = cols
    p.rows = rows
    p.term.resize(cols, rows, p.cellW.int32, p.cellH.int32)
    p.syncWindowSize()
    p.redraw = true

  if p.redraw:
    p.rs.update(p.term)
    p.pal = p.rs.palette()
    p.redraw = false

  let def = p.rs.colors()
  c.clear(rgb(def.bg.r.int, def.bg.g.int, def.bg.b.int))

  proc resolve(col: GhosttyStyleColor, fallback: GhosttyColorRgb): Color =
    case GhosttyStyleColorTag(col.tag)
    of styleColorRgb:
      rgb(col.value.rgb.r.int, col.value.rgb.g.int, col.value.rgb.b.int)
    of styleColorPalette:
      let e = p.pal[col.value.palette.int]
      rgb(e.r.int, e.g.int, e.b.int)
    of styleColorNone:
      rgb(fallback.r.int, fallback.g.int, fallback.b.int)

  proc sameStyle(a, b: GhosttyStyle): bool =
    a.flags == b.flags and
    a.fgColor.tag == b.fgColor.tag and
    a.bgColor.tag == b.bgColor.tag

  # Draw every row, grouping cells into runs of equal style.
  for (y, cells) in p.rs.rows:
    if y >= p.rows.uint16: break
    let top = y.float32 * p.cellH
    var i = 0
    while i < cells.len:
      var j = i + 1
      while j < cells.len and sameStyle(cells[j].style, cells[i].style):
        inc j
      let st = cells[i].style
      let bg = resolve(st.bgColor, def.bg)
      let fg = resolve(st.fgColor, def.fg)
      let x = i.float32 * p.cellW
      let w = (j - i).float32 * p.cellW
      if bg.a != 0 and
         not (bg.r == def.bg.r and bg.g == def.bg.g and bg.b == def.bg.b):
        c.fillRect(rectF(x, top, w, p.cellH), bg)
      var run = ""
      for k in i ..< j: run.add cells[k].text
      if run.len > 0:
        c.textRect(run, p.mono, rectF(x, top, w + 4, p.cellH), fg,
                   taLeft, vaCenter, wrap = false, ellipsis = false)
      i = j

  # Block cursor.
  if p.rs.cursorVisible() and p.cursorOn:
    let (cx, cy) = p.rs.cursorPos()
    if cx < p.cols and cy < p.rows:
      c.fillRect(rectF(cx.float32 * p.cellW, cy.float32 * p.cellH,
                       p.cellW, p.cellH),
                 rgb(def.cursor.r.int, def.cursor.g.int, def.cursor.b.int))

proc newTermPane(parent: Container): TermPane =
  new result
  let p = result
  p.initPaintBox(parent)
  p.align = alClient
  p.mono = font(MonoFamily, 14)
  p.term = newTerminal(DefaultCols, DefaultRows)
  p.rs = newRenderState()
  p.cursorOn = true
  p.redraw = true

  when defined(posix):
    putEnv("TERM", "xterm-256color")
    var ws = Winsize(row: DefaultRows.uint16, col: DefaultCols.uint16)
    var master: cint
    let shell = getEnv("SHELL", "/bin/sh")
    let pid = forkpty(addr master, nil, nil, cast[pointer](addr ws))
    if pid < 0:
      raise newException(OSError, "forkpty failed")
    if pid == 0:
      # Child: stdin/out/err are already the PTY slave.
      var argv = [shell.cstring, nil.cstring]
      discard execv(shell.cstring, addr argv[0])
      quit(127)
    p.master = master

    p.term.onWritePty(proc(data: openArray[byte]) =
      if data.len > 0:
        discard writeFd(p.master,
          cast[pointer](unsafeAddr data[0]), data.len.csize_t))

    p.watch = watchFd(master, proc() =
      var buf = newSeq[uint8](65536)
      let n = readFd(p.master, addr buf[0], buf.len.csize_t)
      if n <= 0:
        # Shell exited: close the window.
        var c: Control = p
        while c != nil and c isnot Form: c = c.parent
        if c of Form: close(c.Form)
      else:
        p.term.write(buf.toOpenArray(0, n - 1))
        p.redraw = true
        p.invalidate())

    p.blink = newTimer(result, 500)
    p.blink.onTimer = proc(t: Timer) =
      p.cursorOn = not p.cursorOn
      p.invalidate()
    p.blink.enabled = true

  # Keyboard: printable text goes in as-is, control keys as VT sequences.
  p.onKeyPress = proc(sender: Control, text: var string) =
    if text.len > 0:
      p.feed(text)
      text = ""

  p.onKeyDown = proc(sender: Control, k: var Key, sh: ShiftState) =
    let kc = k.uint32
    var s = ""
    case kc
    of 0x0d'u32: s = "\r"          # Enter
    of 0x08'u32: s = "\x7f"        # Backspace
    of 0x09'u32: s = "\t"          # Tab
    of 0x7f'u32: s = "\x1b[3~"     # Delete
    of 0x1b'u32: s = "\x1b"        # Escape
    of keyUp.uint32: s = "\x1b[A"
    of keyDown.uint32: s = "\x1b[B"
    of keyRight.uint32: s = "\x1b[C"
    of keyLeft.uint32: s = "\x1b[D"
    of keyHome.uint32: s = "\x1b[H"
    of keyEnd.uint32: s = "\x1b[F"
    of keyPageUp.uint32: s = "\x1b[5~"
    of keyPageDown.uint32: s = "\x1b[6~"
    else:
      # Ctrl+letter -> control code
      if ssCtrl in sh and kc >= 97'u32 and kc <= 122'u32:
        s = $chr(int(kc) - 96)
    if s.len > 0:
      p.feed(s)
      k = Key(0)


proc main() =
  let f = newForm(nil, 960, 640)
  f.caption = "terminate - libghostty-vt + nimvcl"
  f.keyPreview = true
  let pane = newTermPane(f)
  f.onShow = proc(sender: Control) =
    pane.setFocus()
  Application.run(f)

main()