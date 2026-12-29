## unit1: the code of MainForm. The form itself is described in unit1.nif.
##
## Terminator-style layout on nimvcl's docking system: a DockSite fills the
## form; every DockPanel holds one TermPane — a focusable PaintBox subclass
## running its own shell in a PTY, emulated by libghostty-vt (through the
## nimghostty wrapper) and drawn cell-by-cell with per-cell styles.
##
## Shortcuts:
##   Ctrl+T            new terminal (tab of the active group)
##   Ctrl+W            close the active terminal
##   Ctrl+Shift+E      split the active terminal vertically (side by side)
##   Ctrl+Shift+O      split the active terminal horizontally (top/bottom)
##   Ctrl+Tab          next tab, Ctrl+F4 close the active panel (docking)
{.push warning[UnusedImport]: off.}
import std/[os, sequtils, strutils]
import nimvcl/prelude
import nimvcl/dsl/formload
# nimrad: imports begin
import nimvcl/core/fdwatch
import nimvcl/controls/docking
import nimvcl/controls/paintbox
import nimvcl/controls/statusbar
import nimghostty
{.pop.}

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
  proc closeFd(fd: cint): cint {.importc: "close", header: "<unistd.h>".}
  proc execv(path: cstring, argv: ptr cstring): cint {.
    importc, header: "<unistd.h>".}

  let TIOCSWINSZ {.importc, header: "<sys/ioctl.h>".}: culong

const
  DefaultCols = 80
  DefaultRows = 24

# --------------------------------------------------------------- TermPane

type
  TermPane* = ref object of PaintBox
    ## One terminal surface: libghostty-vt does the emulation, this paints
    ## it and forwards the keyboard to the shell. A custom class (formload
    ## accepts it via the `newTermPane` constructor) so it can take focus:
    ## text input is only delivered to the focused control.
    term: Terminal
    rs: RenderState
    pal: array[256, GhosttyColorRgb]
    master: cint       # PTY master fd (-1: none)
    watch: FdWatch     # wakes the UI thread when the PTY has data
    blink: Timer       # cursor blink
    cursorOn: bool
    redraw: bool
    mono: FontSpec
    cellW: float32
    cellH: float32
    cols: int
    rows: int
    exited: bool

method canFocus*(p: TermPane): bool = p.isVisible and p.isEnabled

method wantsTextInput*(p: TermPane): bool = true
  ## Without this the platform stops SDL text input while the pane has focus
  ## and no character ever arrives through `onKeyPress`.

proc terminalText*(self: TermPane): string =
  ## The screen contents as plain text (tests and the future copy action).
  if self.term == nil: "" else: self.term.plainText()

proc feed(self: TermPane, s: string) =
  ## Write to the terminal and schedule a repaint.
  if s.len == 0 or self.term == nil: return
  self.term.write(s)
  self.redraw = true
  self.invalidate()

proc syncWindowSize(self: TermPane) =
  when defined(posix):
    if self.master >= 0:
      var ws = Winsize(row: self.rows.uint16, col: self.cols.uint16)
      discard ioctlWinSize(self.master, TIOCSWINSZ, addr ws)

proc shutdown*(self: TermPane) =
  ## Stop the PTY and the timers; safe to call more than once.
  if self.exited: return
  self.exited = true
  if self.watch != nil: self.watch.stop()
  if self.blink != nil: self.blink.enabled = false
  if self.master >= 0:
    discard closeFd(self.master)
    self.master = -1

proc panelOf*(self: TermPane): DockPanel =
  ## The dock panel whose content is this pane (nil when not docked).
  var c: Control = self
  while c != nil:
    if c of DockPanel and DockPanel(c).content of TermPane and
        TermPane(DockPanel(c).content) == self:
      return DockPanel(c)
    c = c.parent

proc startShell*(self: TermPane) =
  ## Fork `$SHELL` in a PTY and wire its output into the terminal.
  self.term = newTerminal(DefaultCols, DefaultRows)
  self.rs = newRenderState()
  self.cursorOn = true
  self.redraw = true
  self.mono = font(MonoFamily, 14)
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
    self.master = master

    let self2 = self # the PTY callbacks run outside a method call
    self.term.onWritePty(proc(data: openArray[byte]) =
      if data.len > 0 and self2.master >= 0:
        discard writeFd(self2.master,
          cast[pointer](unsafeAddr data[0]), data.len.csize_t))

    self.watch = watchFd(master, proc() =
      var buf = newSeq[uint8](65536)
      let n = readFd(self2.master, addr buf[0], buf.len.csize_t)
      if n <= 0:
        # Shell exited: ask the owner (the form) to close the panel.
        self2.shutdown()
        let panel = self2.panelOf()
        if panel != nil: discard panel.close()
      else:
        self2.term.write(buf.toOpenArray(0, n - 1))
        self2.redraw = true
        self2.invalidate())

    self.blink = newTimer(self, 500)
    self.blink.onTimer = proc(t: Timer) =
      if self2.master < 0: return
      self2.cursorOn = not self2.cursorOn
      self2.invalidate()
    self.blink.enabled = true

method paint(self: TermPane, c: Canvas) =
  if self.term == nil: return
  # Cell metrics from the font.
  let fm = c.fontMetrics(self.mono)
  self.cellH = fm.lineHeight
  self.cellW = c.measureText("M", self.mono).w
  if self.cellW <= 0 or self.cellH <= 0: return

  let cols = max(1, int(self.width / self.cellW))
  let rows = max(1, int(self.height / self.cellH))
  if cols != self.cols or rows != self.rows:
    self.cols = cols
    self.rows = rows
    self.term.resize(cols, rows, self.cellW.int32, self.cellH.int32)
    self.syncWindowSize()
    self.redraw = true

  if self.redraw:
    self.rs.update(self.term)
    self.pal = self.rs.palette()
    self.redraw = false

  let def = self.rs.colors()
  c.clear(rgb(def.bg.r.int, def.bg.g.int, def.bg.b.int))

  proc resolve(col: GhosttyStyleColor, fallback: GhosttyColorRgb): Color =
    case GhosttyStyleColorTag(col.tag)
    of styleColorRgb:
      rgb(col.value.rgb.r.int, col.value.rgb.g.int, col.value.rgb.b.int)
    of styleColorPalette:
      let e = self.pal[col.value.palette.int]
      rgb(e.r.int, e.g.int, e.b.int)
    of styleColorNone:
      rgb(fallback.r.int, fallback.g.int, fallback.b.int)

  proc sameStyle(a, b: GhosttyStyle): bool =
    a.flags == b.flags and
    a.fgColor.tag == b.fgColor.tag and
    a.bgColor.tag == b.bgColor.tag

  # Draw every row, grouping cells into runs of equal style.
  for (y, cells) in self.rs.rows:
    if y >= self.rows.uint16: break
    let top = y.float32 * self.cellH
    var i = 0
    while i < cells.len:
      var j = i + 1
      while j < cells.len and sameStyle(cells[j].style, cells[i].style):
        inc j
      let st = cells[i].style
      let bg = resolve(st.bgColor, def.bg)
      let fg = resolve(st.fgColor, def.fg)
      let x = i.float32 * self.cellW
      let w = (j - i).float32 * self.cellW
      if not (bg.r == def.bg.r and bg.g == def.bg.g and bg.b == def.bg.b):
        c.fillRect(rectF(x, top, w, self.cellH), bg)
      var run = ""
      for k in i ..< j: run.add cells[k].text
      if run.len > 0:
        c.textRect(run, self.mono,
                   rectF(x, top, w + 4, self.cellH), fg,
                   taLeft, vaCenter, wrap = false, ellipsis = false)
      i = j

  # Block cursor.
  if self.rs.cursorVisible() and self.cursorOn and self.master >= 0:
    let (cx, cy) = self.rs.cursorPos()
    if cx < self.cols and cy < self.rows:
      c.fillRect(rectF(cx.float32 * self.cellW, cy.float32 * self.cellH,
                       self.cellW, self.cellH),
                 rgb(def.cursor.r.int, def.cursor.g.int, def.cursor.b.int))

proc newTermPane*(parent: Container = nil): TermPane =
  ## The formload constructor for the custom `TermPaint`-style control.
  new result
  result.initPaintBox(parent)
  result.tabStop = true   # a Tab stop, so `DockPanel.activate(focus=true)` focuses it
  if parent != nil: parent.insertControl result

  let self = result # the handlers run outside a method call
  self.onKeyDown = proc(sender: Control, key: var Key, shift: ShiftState) =
    let kc = key.uint32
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
      # Ctrl+letter -> control code (Ctrl+D: EOF for the shell, etc.)
      if ssCtrl in shift and ssShift notin shift and
          kc >= 97'u32 and kc <= 122'u32:
        s = $chr(int(kc) - 96)
    if s.len > 0:
      self.feed(s)
      key = Key(0)

  self.onKeyPress = proc(sender: Control, text: var string) =
    if text.len > 0:
      self.feed(text)
      text = ""

# ------------------------------------------------------------------ MainForm

loadForm MainForm, "unit1.nif":
  var shellNo: int
  var panels: seq[DockPanel]

proc newShellPane(self: MainForm, site: DockSite): TermPane =
  ## A new terminal panel, docked as a tab of the site's first group.
  inc self.shellNo
  let panel = newDockPanel(site, "shell" & $self.shellNo,
                           "shell " & $self.shellNo)
  let pane = newTermPane()
  panel.content = pane
  pane.startShell()
  self.panels.add panel
  result = pane

proc activePane(self: MainForm): TermPane =
  ## The terminal of the currently active dock panel.
  let g = self.Dock1.activePanel
  if g != nil and g.content of TermPane:
    return TermPane(g.content)

proc closePanel(self: MainForm, panel: DockPanel) =
  if panel == nil: return
  if panel.content of TermPane: TermPane(panel.content).shutdown()
  self.panels.keepItIf(it != panel)
  discard panel.close()

proc FormCreate(self: MainForm, sender: Control) =
  # The two panels the form file declares; give each its own shell.
  for panel in [self.Shell1, self.Shell2]:
    let pane = newTermPane()
    panel.content = pane
    pane.startShell()
    self.panels.add panel
    inc self.shellNo

  self.Dock1.onActivate = proc(site: DockSite, panel: DockPanel) =
    self.StatusBar1.simpleText = panel.caption

  self.Dock1.onClose = proc(site: DockSite, panel: DockPanel,
                            allow: var bool) =
    # Kill the shell when its terminal panel closes.
    if panel.content of TermPane: TermPane(panel.content).shutdown()
    self.panels.keepItIf(it != panel)

proc FormShow(self: MainForm, sender: Control) =
  # Text input goes only to the focused control, and a hidden DockPanel
  # refuses focus: activate a panel (this shows its tab and focuses its
  # first tab stop, the TermPane) instead of focusing a panel directly.
  var target = self.Dock1.activePanel
  if target == nil or target.group == nil:
    for panel in self.panels:
      if panel.group != nil:
        target = panel
        break
  if target != nil:
    target.activate(focus = true)
  else:
    let p = self.activePane()
    if p != nil: p.setFocus()

proc FormKeyDown(self: MainForm, sender: Control, key: var Key,
                 shift: ShiftState) =
  ## Application shortcuts; everything else is forwarded to the focused pane.
  let kc = key.uint32
  let ctrl = ssCtrl in shift
  proc paneShortcut(kc: uint32): bool =
    # Ctrl+Shift+letter for the letter keys (no Ctrl modifier needed)
    ssShift in shift and kc >= 97'u32 and kc <= 122'u32
  if ctrl and ssShift in shift:
    case kc
    of 101'u32: # e — split vertically (side by side)
      let target = self.activePane()
      if target != nil:
        let pane = self.newShellPane(self.Dock1)
        let panel = pane.panelOf()
        self.Dock1.dock(panel, target, dsRight)
        panel.caption = "shell " & $self.shellNo
        key = Key(0)
        return
    of 111'u32: # o — split horizontally (top/bottom)
      let target = self.activePane()
      if target != nil:
        let pane = self.newShellPane(self.Dock1)
        let panel = pane.panelOf()
        self.Dock1.dock(panel, target, dsBottom)
        panel.caption = "shell " & $self.shellNo
        key = Key(0)
        return
    else: discard
  elif ctrl:
    case kc
    of 116'u32: # t — new terminal as a tab
      discard self.newShellPane(self.Dock1)
      key = Key(0)
      return
    of 119'u32: # w — close the active terminal
      let g = self.Dock1.activePanel
      if g != nil:
        self.closePanel(g)
        key = Key(0)
        return
    else: discard
  elif paneShortcut(kc): discard # reserved; no bindings yet