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
##   Ctrl+Shift+A      copy the WHOLE session (scrollback + screen) to the
##                     clipboard
##   Ctrl+Shift+L      copy just the visible screen to the clipboard
##   Ctrl+= / Ctrl+-   zoom the active terminal in/out (per terminal)
##   Ctrl+0            reset that terminal's font size
##   Ctrl+,            open the settings dialog
##   Ctrl+Space        rotate all tab groups clockwise (the next group takes
##                     this one's slot)
##   Ctrl+Shift+Space  rotate all tab groups anti-clockwise
##   Shift+Alt+arrows  swap the active tab group with the neighbouring one
##   F11               toggle the window's fullscreen
{.push warning[UnusedImport]: off.}
import std/[os, osproc, sequtils, strutils, times]
import nimvcl/prelude
import nimvcl/graphics/emoji
import nimvcl/dsl/formload
# nimrad: imports begin
import nimvcl/core/fdwatch
import nimvcl/controls/button
import nimvcl/controls/hint   ## tooltips: Control.hint popups on hover
import nimvcl/controls/docking
import nimvcl/controls/flowpanel
import nimvcl/controls/paintbox
import nimvcl/controls/statusbar
import nimghostty
import config
import settings
import themes
import highlights
{.pop.}

# GhosttyKey values that collide with nimvcl's Key constants (keyHome, ...):
# aliased so the SDL->ghostty mapping below stays unambiguous.
const
  gkBackspace = nimghostty.keyBackspace
  gkTab = nimghostty.keyTab
  gkEnter = nimghostty.keyEnter
  gkEscape = nimghostty.keyEscape
  gkSpace = nimghostty.keySpace
  gkDelete = nimghostty.keyDelete
  gkInsert = nimghostty.keyInsert
  gkHome = nimghostty.keyHome
  gkEnd = nimghostty.keyEnd
  gkPageUp = nimghostty.keyPageUp
  gkPageDown = nimghostty.keyPageDown
  gkUp = nimghostty.keyArrowUp
  gkDown = nimghostty.keyArrowDown
  gkLeft = nimghostty.keyArrowLeft
  gkRight = nimghostty.keyArrowRight
  gkF1 = nimghostty.keyF1
  gkF12 = nimghostty.keyF12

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
  proc killPid(pid: cint, sig: cint): cint {.importc: "kill",
      header: "<signal.h>".}

  let TIOCSWINSZ {.importc, header: "<sys/ioctl.h>".}: culong
  const SIGWINCH {.importc: "SIGWINCH", header: "<signal.h>".}: cint = 28

const
  DefaultCols = 80
  DefaultRows = 24

# --------------------------------------------------------------- TermPane

type
  MmSeg = object
    ## One highlight segment of a minimap row: columns [x0, x1) painted in
    ## the rule colour on top of the row's base mark.
    x0, x1: int16
    r, g, b: uint16

  MmRow = object
    ## One minimap cache entry: a screen row's content width and dominant
    ## colour ("thick line" in the strip, no text is rendered).
    len: int16        ## content width in columns, 0 = blank row
    r, g, b: uint16   ## line colour (0,0,0 = unset: paint dimmed fg)
    prompt: bool      ## shell prompt row (painted in the full fg colour)
    segs: seq[MmSeg]  ## regex-highlight segments painted over the base mark

  TermPane* = ref object of Container
    ## One terminal surface: libghostty-vt does the emulation, this paints
    ## it and forwards the keyboard to the shell. A custom class (formload
    ## accepts it via the `newTermPane` constructor) so it can take focus:
    ## text input is only delivered to the focused control. A Container
    ## (not a PaintBox) so the command button bar can live inside it.
    term: Terminal
    rs: RenderState
    enc: KeyEncoder    # libghostty-vt key encoder (legacy/Kitty protocols)
    pal: array[256, GhosttyColorRgb]
    master: cint       # PTY master fd (-1: none)
    watch: FdWatch     # wakes the UI thread when the PTY has data
    blink: Timer       # cursor blink
    startupT: Timer    # one-shot: types the startup command into the pane
    cursorOn: bool
    activeCaret: bool  # the focused pane's caret blinks; others stay solid
    redraw: bool
    swallowText: bool  # the last encoded key already carried its text
    monoFamily: string  # terminal font family picked once at startup
    mono: FontSpec
    monoBold: FontSpec  # same family/size with fsBold (synthesised if absent)
    monoItalic: FontSpec    # ... with fsItalic
    monoBoldItalic: FontSpec # ... with both
    fontSize*: int      # per-terminal zoom level (Ctrl+= / Ctrl+-)
    cellW: float32
    cellH: float32
    wheelFrac: float32  # fractional scrollback lines from small wheel deltas
    zoomAccum: float32  # fractional Ctrl+wheel notches
    cols: int
    rows: int
    winCols: int        # size last reported to the PTY (SIGWINCH bookkeeping)
    winRows: int
    childPid: cint      # child behind the PTY, for SIGWINCH on resize
    exited: bool
    sbDrag: bool        # dragging the scrollbar thumb
    mmDrag: bool        # dragging on the minimap (viewport jump)
    mmRows: seq[MmRow]  # minimap cache: one entry per screen row
    mmTotal: int        # scrollbar total the cache was built for
    mmCols: int         # column count the cache was built with
    mmDirty: bool       # the terminal got writes since the last build
    mmBuilt: float64    # epochTime() of the last cache build
    btnBar: FlowPanel   # command buttons pinned to the pane's bottom
    selG: SelectionGesture   # mouse-gesture state for text selection
    sel: GhosttySelection    # latest selection snapshot (kept for copying)
    hasSel: bool
    selDrag: bool        # dragging a text selection
    selRect: bool        # the drag is a rectangular (block) selection
    menc: MouseEncoder   # encodes pane mouse events for apps with tracking
    mBtnDown: bool       # a button was forwarded to the app on this press
    mBtn: GhosttyMouseButton  # which button is held while forwarding motion
    onCopy*: proc(self: TermPane, n: int)  # owner notes the copy (status bar)
    onHoverUri*: proc(self: TermPane, uri: string)  # hovered OSC 8 link
    hoverUri: string  # last URI reported to onHoverUri ("" = none)
    hoverRow: int = -1  # viewport row the hovered link sits on (-1 = none);
      # the link is underlined only while the pointer is on it
    ownerExit*: proc(self: TermPane)  # the shell died: owner closes the panel
    ownerHotkey*: proc(self: TermPane, id: string): bool
      ## A configurable hotkey fired while this pane had focus; the owner
      ## runs the action and answers whether it claimed the key (false =
      ## the pane keeps it, eg for the PTY).

method canFocus*(p: TermPane): bool = p.isVisible and p.isEnabled

method wantsTextInput*(p: TermPane): bool = true
  ## Without this the platform stops SDL text input while the pane has focus
  ## and no character ever arrives through `onKeyPress`.

proc terminalText*(self: TermPane): string =
  ## The screen contents as plain text (tests and the future copy action).
  if self.term == nil: "" else: self.term.plainText()

proc sendToPty*(self: TermPane, s: string) =
  ## Write raw bytes (encoded keystrokes) to the shell. The echo comes back
  ## through the PTY watch and is drawn from there — never write keystrokes
  ## into the terminal emulator itself.
  if s.len == 0 or self.master < 0: return
  discard writeFd(self.master,
    cast[pointer](unsafeAddr s[0]), s.len.csize_t)
  # Typing while scrolled back jumps to the live bottom (gnome-terminal
  # behaviour; you always see what you type).
  if not self.term.atBottom():
    self.term.scrollViewport(scrollViewportBottom)
    self.redraw = true
    self.invalidate()

proc scrolledBack*(self: TermPane): bool =
  ## True while the viewport is scrolled up into the scrollback.
  self.term != nil and not self.term.atBottom()

proc findUrls*(text: string): seq[tuple[a, b: int]] =
  ## Bare-URL detection for text the app echoed WITHOUT an OSC 8 link (e.g.
  ## `echo https://example.com`): http:// or https:// up to the next
  ## whitespace/control character (quotes, angle brackets and friends stop
  ## it too), with trailing punctuation trimmed like terminator does.
  const stops = {'"', '\'', '<', '>', '|', '\\', '^', '`', '{', '}'}
  var i = 0
  while i < text.len:
    if (text[i] == 'h' or text[i] == 'H') and i + 7 <= text.len:
      var k = i + 4
      if k < text.len and (text[k] == 's' or text[k] == 'S'): inc k
      if k + 2 < text.len and text[k] == ':' and text[k + 1] == '/' and
          text[k + 2] == '/':
        var j = k + 3
        while j < text.len and text[j] > ' ' and text[j] notin stops: inc j
        while j > k + 3 and text[j - 1] in {'.', ',', '!', '?', ':', ';',
                                             ')', ']'}:
          dec j
        if j > k + 3:
          result.add (i, j)
          i = j
          continue
    inc i

proc cellAt*(self: TermPane, x, y: float32): tuple[col, row: int] =
  ## Pane pixel position to the cell under it (viewport coordinates, clamped
  ## into the grid).
  (clamp(int(x / self.cellW), 0, self.cols - 1),
   clamp(int(y / self.cellH), 0, self.rows - 1))

proc urlAtCell*(self: TermPane, col, row: int): string =
  ## The bare (non-OSC 8) URL under viewport cell (col, row), "" when
  ## there is none. Rebuilds the row's text from the last render state and
  ## asks findUrls which match covers the cell.
  if self.term == nil or col < 0 or col >= self.cols: return ""
  for (y, cells) in self.rs.rows:
    if y.int != row: continue
    if col >= cells.len: return ""
    var text = ""
    var roff: seq[int] = @[]
    for k in 0 ..< cells.len:
      roff.add text.len
      let t = cells[k].text
      text.add(if t.len == 0: " " else: t)
    let sc = roff[col]
    for (a, b) in findUrls(text):
      if a <= sc and sc < b: return text[a ..< b]
    return ""
  ""

proc selApply(self: TermPane, sel: GhosttySelection) =
  ## Install a selection snapshot so the terminal marks the cells (and the
  ## renderer can highlight them) and remember it for Ctrl+Shift+C.
  self.sel = sel
  self.hasSel = true
  self.term.setSelection(addr self.sel)
  self.redraw = true
  self.invalidate()

proc clearSel(self: TermPane) =
  if not self.hasSel: return
  self.hasSel = false
  if self.term != nil: self.term.setSelection(nil)
  self.redraw = true
  self.invalidate()

proc copySel*(self: TermPane) =
  ## Selection to the system clipboard as plain text, with a note in the
  ## status bar (the copy is otherwise invisible feedback).
  if self.hasSel and self.term != nil:
    let text = self.term.selectionText(addr self.sel)
    Application.clipboard = text
    # The owner (a MainForm, wired at pane creation) shows the confirmation;
    # TermPane must not reference MainForm, which is declared later.
    if self.onCopy != nil:
      self.onCopy(self, text.len)

proc copyAll*(self: TermPane) =
  ## The WHOLE session -- scrollback plus the visible rows -- to the
  ## clipboard. selectionText(nil) formats all history (the formatter's
  ## "null for all"); trailing whitespace is trimmed per line.
  if self.term == nil: return
  let text = self.term.selectionText(nil)
  Application.clipboard = text
  if self.onCopy != nil:
    self.onCopy(self, text.len)

proc copyVisible*(self: TermPane) =
  ## Just what is on screen right now: a selection spanning the viewport
  ## (viewport-space refs, the same coordinate space the mouse gesture
  ## produces), formatted like copySel.
  if self.term == nil: return
  var sel = GhosttySelection(
    start: self.term.gridRef(0, 0),
    `end`: self.term.gridRef(self.cols - 1, self.rows - 1),
    rectangle: false)
  let text = self.term.selectionText(addr sel)
  Application.clipboard = text
  if self.onCopy != nil:
    self.onCopy(self, text.len)

const
  SbarW* = 10'f32  # scrollbar width in px (hit area and drawing)
  BarH* = 38'f32   # the command button bar's height in px (pinned bottom)

proc btnBarOn*(self: TermPane): bool =
  ## Whether the command bar is on screen right now.
  appConfig.buttonsEnabled and appConfig.buttonsVisible and
    self.btnBar != nil and self.btnBar.visible

proc textH*(self: TermPane): float32 =
  ## The height the terminal text gets: the pane minus the button bar (the
  ## grid is sized to it, so the bar never covers a text row).
  self.height - (if self.btnBarOn(): BarH else: 0'f32)

proc sbThumb*(self: TermPane, total, offset, len: int):
              tuple[h, y: float32] =
  ## Thumb height/position for the scrollbar; shared by the painter and the
  ## drag handler so clicking maps back to the same rows.
  let track = self.textH()
  let th = max(24'f32, track * len.float32 / total.float32)
  let maxOff = (if total > len: total - len else: 0)
  let ty = if maxOff > 0:
    (track - th) * offset.float32 / maxOff.float32 else: 0'f32
  (th, ty)

proc sbSetOffset*(self: TermPane, offset: int) =
  ## Jump the viewport to an absolute scrollback row (the scrollbar's unit).
  if self.term == nil: return
  self.term.scrollViewport(scrollViewportRow, row = max(0, offset))
  self.redraw = true
  self.invalidate()

proc mmJumpTo*(self: TermPane, y: float32) =
  ## Minimap click/drag: centre the viewport on the row under the pointer.
  if self.term == nil or self.height <= 0: return
  let (sTotal, _, sLen) = self.term.scrollbar
  if sTotal <= 0: return
  let frac = clamp(y / max(1'f32, self.textH()), 0'f32, 1'f32)
  let top = clamp(int(frac * sTotal.float32 - sLen.float32 / 2),
                  0, max(0, sTotal - sLen))
  self.sbSetOffset(top)

proc mmScreenPt(x: uint16, y: uint32): GhosttyPoint =
  ## A "full screen including scrollback" point: y = 0 is the oldest
  ## scrollback row — the same row space as the scrollbar's offset.
  result.tag = pointTagScreen
  result.value.coordinate.x = x
  result.value.coordinate.y = y

proc mmRebuild(self: TermPane) =
  ## Rebuild the minimap's row cache: one entry per screen row (scrollback
  ## + active area), sampled over ~16 cells for the content width and a
  ## representative foreground colour. Runs from paint, THROTTLED (see
  ## paintMinimap); a full scan measures ~10 ms for 10k rows, so 4 Hz is
  ## cheap even with a long history.
  ##
  ## Blank rows are found by the samples themselves: libghostty-vt's
  ## GHOSTTY_ROW_DATA_GRAPHEME answers false for every row in this build,
  ## so the row query cannot say "has content" — the per-cell HAS_TEXT can.
  self.mmDirty = false
  self.mmBuilt = epochTime()
  self.mmCols = self.cols
  let (sTotal, _, _) = self.term.scrollbar
  self.mmTotal = sTotal
  self.mmRows.setLen(sTotal)
  if sTotal <= 0 or self.cols <= 0: return
  let cols = self.cols
  let step = max(1, cols div 16)
  var keys: array[2, cint] = [cellDataCodepoint.cint, cellDataHasText.cint]
  # Regex-highlight scratch, reused over all rows of one rebuild: the full
  # row text and the match spans. Only built when highlight rules exist, so
  # the no-rules case costs nothing.
  var mmText = ""
  var mmSpans: seq[Span] = @[]
  for y in 0 ..< sTotal:
    var gr: GhosttyGridRef
    if ghostty_terminal_grid_ref(self.term.handle,
        mmScreenPt(0, y.uint32), addr gr) != ghosttySuccess:
      continue
    # Semantic prompt state (OSC 133) for the prompt-coloured marks; the
    # sampling below decides whether the row has content at all.
    var rw: uint64 = 0
    var semantic = 0'i32
    if ghostty_grid_ref_row(addr gr, addr rw) == ghosttySuccess:
      discard ghostty_row_get(rw, rowDataSemanticPrompt, addr semantic)
    var lastX = -1
    var haveCol = false
    var cr, cg, cb = 0'u16
    var sx = 0
    while sx < cols:
      var g2: GhosttyGridRef
      var have = true
      if sx > 0:
        have = ghostty_terminal_grid_ref(self.term.handle,
            mmScreenPt(sx.uint16, y.uint32), addr g2) == ghosttySuccess
      if have:
        let refp = (if sx == 0: addr gr else: addr g2)
        var cell: uint64 = 0
        if ghostty_grid_ref_cell(refp, addr cell) == ghosttySuccess:
          var cp: uint32 = 0
          var ht = false
          var vals: array[2, pointer] = [cast[pointer](addr cp),
                                         cast[pointer](addr ht)]
          var written: csize_t = 0
          if ghostty_cell_get_multi(cell, 2, addr keys[0], addr vals[0],
              addr written) == ghosttySuccess and ht:
            lastX = sx
            if not haveCol:
              # First styled cell's fg wins as the row's colour; palette
              # entries go through the live palette snapshot.
              var st: GhosttyStyle
              if ghostty_grid_ref_style(refp, addr st) == ghosttySuccess:
                case GhosttyStyleColorTag(st.fgColor.tag)
                of styleColorRgb:
                  haveCol = true
                  cr = st.fgColor.value.rgb.r.uint16
                  cg = st.fgColor.value.rgb.g.uint16
                  cb = st.fgColor.value.rgb.b.uint16
                of styleColorPalette:
                  let e = self.pal[st.fgColor.value.palette.int]
                  haveCol = true
                  cr = e.r.uint16
                  cg = e.g.uint16
                  cb = e.b.uint16
                else: discard
      sx += step
    if lastX < 0: continue   # blank row: no mark
    let mr = addr self.mmRows[y]
    # Regex highlighting recolours matched cells at paint time, so the
    # cells' own fg never shows the rule colour; the minimap would stay
    # plain. Paint the matches as coloured SEGMENTS over the base mark --
    # only the matched columns take the rule colour. The 16-cell sampling
    # above skips letters, so the matches need a full-row codepoint pass
    # (only when rules exist, and only for rows that have content).
    if anyRules():
      mmText.setLen(0)
      for x in 0 ..< cols:
        var g3: GhosttyGridRef
        var cp: uint32 = 0
        if ghostty_terminal_grid_ref(self.term.handle,
            mmScreenPt(x.uint16, y.uint32), addr g3) == ghosttySuccess:
          var cell: uint64 = 0
          if ghostty_grid_ref_cell(addr g3, addr cell) == ghosttySuccess:
            var written: csize_t = 0
            var vals: array[1, pointer] = [cast[pointer](addr cp)]
            if ghostty_cell_get_multi(cell, 1, addr keys[0],
                addr vals[0], addr written) != ghosttySuccess:
              cp = 0
        # one character per column, so span indices ARE column indices
        mmText.add (if cp == 0: " " else: $Rune(cp))
      spans(mmText, mmSpans)
      mr.segs.setLen(0)
      for sp in mmSpans:
        if sp.a < sp.b:
          mr.segs.add MmSeg(x0: sp.a.int16, x1: sp.b.int16,
            r: sp.color.r.uint16, g: sp.color.g.uint16,
            b: sp.color.b.uint16)
    mr.len = int16(min(cols, lastX + step))
    mr.r = cr
    mr.g = cg
    mr.b = cb
    # An unstyled prompt row still gets a mark: shell prompts are the
    # structure the minimap is most useful for.
    mr.prompt = not haveCol and semantic != 0

proc scrollBy*(self: TermPane, rows: int) =
  ## Scroll the scrollback viewport by `rows` (negative = back into the
  ## history). The library clamps at the ends.
  if self.term == nil: return
  self.term.scrollViewport(scrollViewportDelta, rows.int64)
  self.redraw = true
  self.invalidate()

# ------------------------------------------------- key mapping (SDL -> ghostty)

var dbgWheelLastTs = 0.0 # debugWheel: timestamp of the previous wheel event

proc mapGhosttyKey(k: Key): tuple[gk: GhosttyKey, unshifted: uint32] =
  ## nimvcl key (the SDL3 keysym value) to the libghostty-vt key code plus
  ## the unshifted codepoint the Kitty protocol needs. Letters and digits
  ## are contiguous ranges in both enums; punctuation keysyms are ASCII.
  let v = uint32(k)
  const lo = uint32(key('a'))
  # The C enum has no holes inside these ranges (the Nim copy does).
  if v >= lo and v <= lo + 25:
    return (cast[GhosttyKey](int(keyA) + int(v - lo)), v)
  if v >= 0x30'u32 and v <= 0x39'u32:
    return (cast[GhosttyKey](int(keyDigit0) + int(v - 0x30'u32)), v)
  result = case v
  of 0x20'u32: (gkSpace, 0x20'u32)
  of 0x2d'u32: (keyMinus, 0x2d'u32)
  of 0x3d'u32: (keyEqual, 0x3d'u32)
  of 0x5b'u32: (keyBracketLeft, 0x5b'u32)
  of 0x5d'u32: (keyBracketRight, 0x5d'u32)
  of 0x5c'u32: (keyBackslash, 0x5c'u32)
  of 0x3b'u32: (keySemicolon, 0x3b'u32)
  of 0x27'u32: (keyQuote, 0x27'u32)
  of 0x2c'u32: (keyComma, 0x2c'u32)
  of 0x2e'u32: (keyPeriod, 0x2e'u32)
  of 0x2f'u32: (keySlash, 0x2f'u32)
  of 0x60'u32: (keyBackquote, 0x60'u32)
  of 0x08'u32: (gkBackspace, 0'u32)
  of 0x09'u32: (gkTab, 0'u32)
  of 0x0d'u32: (gkEnter, 0'u32)
  of 0x1b'u32: (gkEscape, 0'u32)
  of 0x7f'u32: (gkDelete, 0'u32)
  of 0x40000052'u32: (gkUp, 0'u32)    # SDL arrows
  of 0x40000051'u32: (gkDown, 0'u32)
  of 0x4000004f'u32: (gkRight, 0'u32)
  of 0x40000050'u32: (gkLeft, 0'u32)
  of 0x4000004a'u32: (gkHome, 0'u32)  # SDL home/end/pgup/pgdn/insert
  of 0x4000004d'u32: (gkEnd, 0'u32)
  of 0x4000004b'u32: (gkPageUp, 0'u32)
  of 0x4000004e'u32: (gkPageDown, 0'u32)
  of 0x40000049'u32: (gkInsert, 0'u32)
  of 0x4000003a'u32 .. 0x40000045'u32: # SDL F1..F12 (contiguous in C)
    (cast[GhosttyKey](int(gkF1) + int(v - 0x4000003a'u32)), 0'u32)
  else: (keyUnidentified, 0'u32)

proc modsOf(shift: ShiftState): uint16 =
  if ssShift in shift: result = result or modsShift
  if ssCtrl in shift: result = result or modsCtrl
  if ssAlt in shift: result = result or modsAlt
  if ssSuper in shift: result = result or modsSuper

proc termMonoFamily(): string =
  ## A monospace family that has a real bold face installed, so bold runs
  ## keep the regular advance width. The bundled "mono" falls back to
  ## synthesised bold, whose wider glyphs overlap the following run.
  let fams = systemFontFamilies()
  # Adwaita Mono first: besides real bold it covers the box drawing, block
  # elements (█▔) and braille (U+2800.., what ncurses ACS emits — nvtop's
  # graph axes are rows of ⣀) that the bundled mono lacks; those missing
  # glyphs rendered as tofu boxes (bugs/brokenRendering.png).
  for cand in ["Adwaita Mono", "DejaVu Sans Mono", "Liberation Mono",
               "Noto Sans Mono", "FreeMono", "Consolas", "Menlo"]:
    for f in fams:
      if cmpIgnoreCase(f, cand) == 0: return cand
  return MonoFamily

proc setFontSize*(self: TermPane, size: int) =
  ## Per-terminal zoom: every pane keeps its own font size.
  let s = max(6, min(48, size))
  if s == self.fontSize: return
  self.fontSize = s
  self.mono = font(self.monoFamily, s.float32)
  self.monoBold = self.mono.bold()
  self.monoItalic = self.mono.italic()
  self.monoBoldItalic = self.monoBold.italic()
  self.cellW = 0 # metrics change -> remeasure, resize the grid, redraw
  self.cellH = 0
  self.redraw = true
  self.invalidate()

proc forceRedraw*(self: TermPane) =
  ## Repaint from a fresh render-state update (used when settings that are
  ## not cell content change, e.g. the terminal's colours or palette).
  self.redraw = true
  self.invalidate()

proc zoomIn*(self: TermPane) = self.setFontSize(self.fontSize + 1)
proc zoomOut*(self: TermPane) = self.setFontSize(self.fontSize - 1)
proc zoomReset*(self: TermPane) = self.setFontSize(defaultFontSize)

proc syncWindowSize(self: TermPane) =
  when defined(posix):
    if self.master >= 0:
      var ws = Winsize(row: self.rows.uint16, col: self.cols.uint16)
      if self.winRows != self.rows or self.winCols != self.cols:
        self.winRows = self.rows
        self.winCols = self.cols
        discard ioctlWinSize(self.master, TIOCSWINSZ, addr ws)
        # ncurses apps (nvtop, htop) only re-query the grid on SIGWINCH,
        # so nudge the child the same way terminator/gnome-terminal do
        # (also after a zoom step, which changes cols/rows without a window
        # resize).
        if self.childPid > 0:
          discard killPid(self.childPid.cint, SIGWINCH)

proc shutdown*(self: TermPane) =
  ## Stop the PTY and the timers; safe to call more than once.
  if self.exited: return
  self.exited = true
  if self.watch != nil: self.watch.stop()
  if self.blink != nil: self.blink.enabled = false
  if self.startupT != nil: self.startupT.enabled = false
  if self.selG != nil and self.term != nil:
    # Free the gesture while the terminal is alive so any tracked refs it
    # owns are released against the terminal.
    freeSelectionGesture(self.selG, self.term)
    self.selG = nil
  if self.menc != nil:
    freeMouseEncoder(self.menc)
    self.menc = nil
  if self.btnBar != nil:
    self.btnBar.free()
    self.btnBar = nil
  self.hasSel = false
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
  self.term.setScrollbackLines(appConfig.scrollbackLines)
  applyTermTheme(self.term, termTheme(appConfig.themeName))
  self.rs = newRenderState()
  self.enc = newKeyEncoder()
  self.selG = newSelectionGesture()
  self.menc = newMouseEncoder()
  self.cursorOn = true
  self.redraw = true
  self.fontSize = appConfig.fontSize
  self.monoFamily = termMonoFamily()
  self.mono = font(self.monoFamily, self.fontSize.float32)
  self.monoBold = self.mono.bold()
  self.monoItalic = self.mono.italic()
  self.monoBoldItalic = self.monoBold.italic()
  self.cellW = 0 # metrics are measured on the first paint
  self.cellH = 0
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
    self.childPid = pid

    let self2 = self # the PTY callbacks run outside a method call
    self.term.onWritePty(proc(data: openArray[byte]) =
      if data.len > 0 and self2.master >= 0:
        discard writeFd(self2.master,
          cast[pointer](unsafeAddr data[0]), data.len.csize_t))
    # OSC 0/1/2 (xterm: `ESC ] 0|2 ; title BEL`): the shell or vim/vttest set
    # the title; the tab (the dock panel's caption) follows it.
    self.term.onTitleChanged(proc(title: string) =
      if title.len > 0:
        let panel = self2.panelOf()
        if panel != nil: panel.caption = title)

    self.watch = watchFd(master, proc() =
      var buf = newSeq[uint8](65536)
      let n = readFd(self2.master, addr buf[0], buf.len.csize_t)
      if n <= 0:
        # Shell exited: ask the owner (the form) to close the panel.
        if self2.ownerExit != nil:
          self2.ownerExit(self2)
        else:
          self2.shutdown()
          let panel = self2.panelOf()
          if panel != nil: discard panel.close()
      else:
        self2.term.write(buf.toOpenArray(0, n - 1))
        self2.redraw = true
        self2.mmDirty = true   # the minimap's row cache went stale
        self2.invalidate())
    # The owner wires ownerExit so a dead shell removes its panel through the
    # same path as Ctrl+W (close + removePanel), instead of merely detaching.

    self.blink = newTimer(self, 500)
    self.blink.onTimer = proc(t: Timer) =
      if self2.master < 0: return
      self2.cursorOn = not self2.cursorOn
      self2.invalidate()
    self.blink.enabled = appConfig.cursorBlink

proc startStartupCommand*(self: TermPane) =
  ## Type the configured startup command (settings: "Run command on new
  ## terminals") into this pane a moment after the shell spawns: a one-shot
  ## timer lets the shell initialise first, then the command lands as if
  ## typed ({enter} tokens expanded, Enter appended when missing).
  let cmd = appConfig.startupCommand
  if cmd.len == 0 or self.master < 0: return
  let self2 = self
  self.startupT = newTimer(self, 150)
  self.startupT.enabled = true   # timers start disabled (nimvcl default)
  self.startupT.onTimer = proc(t: Timer) =
    t.enabled = false
    if self2.master < 0 or self2.startupT != t: return
    var c = expandCommand(cmd)
    if c.len == 0 or c[^1] != '\r': c.add '\r'
    self2.sendToPty(c)

proc buttonHandler*(self2: TermPane, cmd: string): proc(s: Control) =
  ## The click handler of one button. A factory proc, not a loop closure:
  ## Nim closures made in a loop all capture the loop's LAST value.
  proc(s: Control) =
    var c = expandCommand(cmd)
    if c.len == 0 or c[^1] != '\r': c.add '\r'   # run it
    self2.sendToPty(c)
    self2.setFocus()   # the button must not keep the keyboard away

proc rebuildButtons*(self: TermPane) =
  ## (Re)build the command bar: real nimvcl Buttons in a FlowPanel pinned to
  ## the pane's bottom; each button sends its command (with {enter} tokens
  ## expanded, Enter appended unless the command ends on one) to THIS pane's
  ## PTY. Later this can become switchable belts (factorio-style): the
  ## definitions already live in the config, not in the widgets.
  if self.btnBar != nil:
    self.btnBar.free()
    self.btnBar = nil
  if appConfig.buttonsEnabled and appConfig.buttons.len > 0:
    let self2 = self
    self.btnBar = newFlowPanel(self, 0'f32, max(0'f32, self.height - BarH),
                               self.width, BarH)
    self.btnBar.hGap = 6
    for def in appConfig.buttons:
      let b = newButton(self.btnBar, def.label)
      b.autoSize = true
      b.tabStop = false   # the terminal keeps the Tab traversal to itself
      b.hint = def.cmd    # the whole command on hover (the label is a caption)
      b.onClick = buttonHandler(self2, def.cmd)
    self.btnBar.visible = appConfig.buttonsVisible
  self.invalidate()

method doResize*(self: TermPane) =
  procCall Control(self).doResize()
  if self.btnBar != nil:
    self.btnBar.setBounds(0, max(0'f32, self.height - BarH), self.width, BarH)

proc mmActive*(self: TermPane): bool =
  ## Whether the minimap strip is shown right now: enabled in settings, a
  ## live terminal, and NOT the alternate screen — vim/htop/less own the
  ## whole viewport there and have no scrollback to overview.
  appConfig.minimapEnabled and self.master >= 0 and
    self.term != nil and not self.term.altScreen

proc mmWidth*(): float32 =
  ## The minimap strip's width in px (settings: (minimap (width N))).
  max(6, min(200, appConfig.minimapWidth)).float32

proc paintMinimap(self: TermPane, c: Canvas, sTotal, sOff, sLen: int,
    fg, bg: GhosttyColorRgb) =
  ## The Kate-style overview strip on the pane's right edge: every screen
  ## row as a 1px mark (length = content width, colour = the row's dominant
  ## fg), plus a rectangle around the visible viewport. The row cache is
  ## rebuilt here, throttled to ~4 Hz (a full scrollback scan is far too
  ## heavy per frame); the viewport rectangle is drawn straight from the
  ## scrollbar, so scrolling stays smooth between rebuilds.
  if (self.mmRows.len != sTotal or self.mmCols != self.cols or
      self.mmDirty) and
      (self.mmBuilt == 0 or epochTime() - self.mmBuilt >= 0.25):
    self.mmRebuild()
  let mmX = self.width - mmWidth()
  # Strip background: the terminal bg darkened, with a hairline separator.
  let sbg = rgb(bg.r.int * 7 div 10, bg.g.int * 7 div 10, bg.b.int * 7 div 10)
  c.fillRect(rectF(mmX, 0, mmWidth(), self.height), sbg)
  c.fillRect(rectF(mmX, 0, 1, self.height), self.theme.borderStrong)
  if sTotal <= 0 or self.mmRows.len != sTotal or self.cols <= 0:
    return
  let h = self.textH()
  # Row i maps to pixel i * h / total -- the SAME proportional mapping the
  # viewport frame and mmJumpTo use, so marks, frame and clicks line up.
  # At most one mark per pixel: with more rows than pixels, every `step`
  # th row is drawn (ceil, so the step never undershoots the pixel budget).
  let step = max(1, (sTotal + max(1, int(h)) - 1) div max(1, int(h)))
  let markH = max(1'f32, h.float32 / sTotal.float32)
  # Default mark colour: the fg dimmed towards the strip bg.
  let dim = rgb((fg.r.int * 3 + sbg.r.int) div 4,
                (fg.g.int * 3 + sbg.g.int) div 4,
                (fg.b.int * 3 + sbg.b.int) div 4)
  for i in countup(0, sTotal - 1, step):
    let mr = self.mmRows[i]
    if mr.len <= 0: continue
    let col = if mr.prompt:
      rgb(fg.r.int, fg.g.int, fg.b.int)
    elif mr.r.uint32 + mr.g.uint32 + mr.b.uint32 > 0:
      rgb(mr.r.int, mr.g.int, mr.b.int)
    else:
      dim
    let my = i.float32 / sTotal.float32 * h
    let mw = (mmWidth() - 4).float32
    c.fillRect(rectF(mmX + 2, my, max(2'f32, mw * mr.len.float32 /
                       self.cols.float32), markH), col)
    # highlight segments over the base mark: only the matched columns take
    # the rule colour
    for seg in mr.segs:
      c.fillRect(rectF(mmX + 2 + mw * seg.x0.float32 /
                           self.cols.float32, my,
                       max(1'f32, mw * (seg.x1 - seg.x0).float32 /
                           self.cols.float32), markH),
                 rgb(seg.r.int, seg.g.int, seg.b.int))
  # Viewport rectangle: where the visible rows sit in the overview.
  let vy = sOff.float32 / sTotal.float32 * h
  let vh = max(3'f32, sLen.float32 / sTotal.float32 * h)
  c.frameRect(rectF(mmX + 1.5'f32, vy + 0.5'f32, mmWidth() - 3.5'f32,
                    min(vh, h - vy - 1'f32)),
              rgb(220, 220, 220), 1)

method paint(self: TermPane, c: Canvas) =
  if self.term == nil: return
  # Cell metrics from the font (remeasured after a zoom change).
  if self.cellW <= 0 or self.cellH <= 0:
    self.cellH = c.fontMetrics(self.mono).lineHeight
    # Measure the cell width from a LONG sample: measureText of a single
    # character under-reports the advance (8.0 instead of the real ~8.4),
    # and measureText rounds the total to whole pixels, so a short sample
    # leaves up to ±0.015px of error per cell — a few px of drift by column
    # 200, which showed up as nvtop's right frame border landing off-grid
    # at some zoom sizes. Over 256 characters the rounding error is
    # ±0.002px/cell, i.e. sub-pixel across a whole line.
    const sample = "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghijklmnopqrstuvwxyz" &
                   "0123456789abcdefghij"
    self.cellW = c.measureText(sample, self.mono).w / sample.len.float32
  if self.cellW <= 0 or self.cellH <= 0: return

  let cols = max(1, int(self.width / self.cellW))
  let rows = max(1, int(self.textH() / self.cellH))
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
  # NB: clearRect, not clear: clear ignores the clip and would wipe every
  # other pane from the whole window (only the last pane drawn would show).
  c.clearRect(rectF(0, 0, self.width, self.height),
              rgb(def.bg.r.int, def.bg.g.int, def.bg.b.int))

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
    # GhosttyStyle is a fixed 16-byte POD and the library guarantees every
    # reserved bit and padding byte is zero, so style.h itself says two
    # library styles may be compared with memcmp. That is one word-compare
    # per cell boundary instead of the per-field tag dispatch below (which
    # profiled at ~7% of a frame); comparing the full values also keeps the
    # htop "[Main]" case correct: the brackets and the label share a tag but
    # not a colour, and keying runs on the tag alone painted the label
    # background-on-background.
    sizeof(GhosttyStyle) == 16 and cmpMem(addr a, addr b, 16) == 0

  # Draw every row, grouping cells into runs of equal style. Runs are also
  # split at the selection's row-local range boundaries so the highlight is
  # painted under the text and cells keep their own fg colors.
  var selRanges: seq[tuple[y: uint16, x0, x1: uint16]] = @[]
  if self.hasSel: selRanges = self.rs.rowSelections()
  let selBg = rgb(40, 76, 120)

  # Frame-reusable scratch: allocating a seq[bool]x2 + seq[int] + string
  # PER ROW PER FRAME showed up in profiles during fast scrolling, so the
  # buffers live across rows and frames and are only reset in place.
  var wideArr: seq[bool] = @[]
  var linkArr: seq[bool] = @[]
  var roff: seq[int] = @[]
  var run = ""
  # Regex highlighting (TODO/DOING/DONE ...): the row's text with per-cell
  # start offsets, the match spans, and a per-row COPY of the cell styles
  # the match recolours (the render state's own cells stay untouched).
  var rowText = ""
  var colOff: seq[int] = @[]
  var hlSpans: seq[Span] = @[]
  var stArr: seq[GhosttyStyle] = @[]
  # Height of a text line in this font, so runs can be vertically centred
  # without measuring every one of them (see the drawText call below).
  let lineH = c.measureText("Mg", self.mono).h

  for (y, cells) in self.rs.rows:
    if y >= self.rows.uint16: break
    let top = y.float32 * self.cellH
    # Links are underlined only while hovered: on the hovered row a segment
    # is underlined when its own URI is the one under the pointer (a row may
    # hold several distinct links).
    let hoverHere = self.hoverUri.len > 0 and y.int == self.hoverRow
    var selX0 = -1
    var selX1 = -1
    for r in selRanges:
      if r.y == y:
        selX0 = r.x0.int
        selX1 = r.x1.int
        break
    let inSel = (if selX0 >= 0:
      proc(k: int): bool = k >= selX0 and k <= selX1
    else:
      proc(k: int): bool = false)
    # Per-cell GHOSTTY_CELL_WIDE / OSC 8 lookup. Only cells WITH text are
    # queried: blank cells cannot start a wide glyph or a link (the spacer
    # tail behind a wide glyph is consumed by the wide branch below).
    if wideArr.len < cells.len:
      wideArr.setLen(cells.len)
      linkArr.setLen(cells.len)
    rowText.setLen(0)
    colOff.setLen(cells.len)
    stArr.setLen(cells.len)
    # Cell carries a string too, so the styles cannot be copied as a block.
    for k in 0 ..< cells.len:
      stArr[k] = cells[k].style
    for k in 0 ..< cells.len:
      wideArr[k] = false
      linkArr[k] = false
      colOff[k] = rowText.len
      let t = cells[k].text
      rowText.add(if t.len == 0: " " else: t)
      if t.len > 0:
        let fl = self.term.cellWideLink(k, y.int)
        wideArr[k] = fl.wide
        linkArr[k] = fl.hasLink
    # Recolour matching cells in the style copy; the run painter below then
    # splits runs at the style changes and paints the new colour for free.
    if anyRules():
      spans(rowText, hlSpans)
      for sp in hlSpans:
        var k = 0
        while k < cells.len and colOff[k] < sp.a: inc k
        while k < cells.len and colOff[k] < sp.b:
          # The built-in hex colouring can paint the cell background instead
          # of the text (the "bg" mode); user rules always paint the fg.
          if sp.bg:
            stArr[k].bgColor.tag = 2.uint8
            stArr[k].bgColor.value.rgb = sp.color
          else:
            stArr[k].fgColor.tag = 2.uint8
            stArr[k].fgColor.value.rgb = sp.color
          # Style modifiers of the rule (BOLD / ITALIC / BLINK / underline /
          # strikethrough bits); the run painter below picks the face, the
          # underline and the blink phase up from the flags, so no further
          # painting changes are needed.
          if sp.bold: stArr[k].flags = stArr[k].flags or 1'u16
          if sp.italic: stArr[k].flags = stArr[k].flags or 2'u16
          if sp.blink: stArr[k].flags = stArr[k].flags or 8'u16
          if sp.strike: stArr[k].flags = stArr[k].flags or 64'u16
          if sp.underline:
            # Underline lives in flag bits 8..10 (1 single, 2 double, ...):
            # clear the field first so a pre-existing double/curly underline
            # does not merge with the single style.
            stArr[k].flags = (stArr[k].flags and not (7'u16 shl 8)) or
              (1'u16 shl 8)
          inc k
    var i = 0
    while i < cells.len:
      if wideArr[i]:
        # Width-2 glyph (emoji, CJK, ...): paint its background across the
        # two columns and centre the grapheme over them; the spacer-tail
        # cell behind it contributes nothing.
        let stw = stArr[i]
        var bgw = resolve(stw.bgColor, def.bg)
        var fgw = resolve(stw.fgColor, def.fg)
        if (stw.flags and 16'u16) != 0:
          swap(fgw, bgw)
        let xw = i.float32 * self.cellW
        let ww = 2 * self.cellW
        if inSel(i):
          c.fillRect(rectF(xw, top, ww, self.cellH), selBg)
        elif not (bgw.r == def.bg.r and bgw.g == def.bg.g and
            bgw.b == def.bg.b):
          c.fillRect(rectF(xw, top, ww, self.cellH), bgw)
        if (stw.flags and 32'u16) == 0 and
            not ((stw.flags and 8'u16) != 0 and not self.cursorOn):
          # Colour emoji: SDL_ttf cannot scale Noto's bitmaps, but nimvcl's
          # emoji module renders and caches them as scaled images (the same
          # path RichView uses). Anything else (CJK, symbols) stays text.
          let g = cells[i].text
          let img = (if isEmoji(g):
            emojiImage(g, max(1, int(round(self.cellH * c.scale)))) else: nil)
          if img != nil:
            let dh = self.cellH
            let dw = img.width.float32 * dh / img.height.float32
            c.drawImage(img,
              rectF(xw + (ww - dw) / 2, top + (self.cellH - dh) / 2, dw, dh))
          else:
            c.textRect(g, self.mono,
              rectF(xw, top, ww, self.cellH), fgw,
              taCenter, vaCenter, wrap = false, ellipsis = false)
        if linkArr[i] and hoverHere and
            self.term.hyperlinkURI(i, y.int) == self.hoverUri:
          c.fillRect(rectF(xw, top + self.cellH - 2, ww, 1), fgw)
        # The cell after a wide glyph is its spacer tail (empty) unless the
        # line wrapped mid-glyph; only skip it when it carries no text.
        if i + 1 < cells.len and cells[i + 1].text.len > 0:
          inc i
        else:
          i += 2
        continue
      var j = i + 1
      while j < cells.len and sameStyle(stArr[j], stArr[i]) and
          not wideArr[j]:
        inc j
      let st = stArr[i]
      var bg = resolve(st.bgColor, def.bg)
      var fg = resolve(st.fgColor, def.fg)
      # GHOSTTY_STYLE_FLAG_INVERSE (bit 4): swap the effective colours.
      if (st.flags and 16'u16) != 0:
        swap(fg, bg)
      # GHOSTTY_STYLE_FLAG_FAINT (bit 2): blend the fg halfway to the bg.
      if (st.flags and 4'u16) != 0:
        fg = rgb((fg.r.int + bg.r.int) div 2,
                 (fg.g.int + bg.g.int) div 2,
                 (fg.b.int + bg.b.int) div 2)
      let x = i.float32 * self.cellW
      # Background fill: the run is split into segments at the selection's
      # range boundaries so selected cells get the highlight. Only the FILL
      # is split — the text below is drawn once per whole run, because
      # re-anchoring a run fragment at a cell boundary would shift its
      # glyphs by the sub-pixel advance difference (the "wiggle" seen while
      # dragging a selection).
      var k = i
      while k < j:
        var m = k + 1
        while m < j and inSel(m) == inSel(k): inc m
        let bw = (m - k).float32 * self.cellW
        if inSel(k):
          c.fillRect(rectF(k.float32 * self.cellW, top, bw, self.cellH),
            selBg)
        elif not (bg.r == def.bg.r and bg.g == def.bg.g and bg.b == def.bg.b):
          c.fillRect(rectF(k.float32 * self.cellW, top, bw, self.cellH), bg)
        k = m
      run.setLen(0)
      roff.setLen(0)
      for k2 in i ..< j:
        # Blank cells carry an EMPTY text in libghostty-vt's render state,
        # not " ": concatenating them verbatim collapsed the run ("│" + 100
        # blanks + "│" drew both bars adjacent), so every blank cell has to
        # contribute its space to keep the run's glyphs on their columns.
        roff.add run.len
        let t = cells[k2].text
        run.add(if t.len == 0: " " else: t)
      # GHOSTTY_STYLE_FLAG_INVISIBLE (bit 5): the cell paints its background
      # but no glyph. BLINK (bit 3) toggles with the caret-blink phase.
      let invisible = (st.flags and 32'u16) != 0
      let blinkOff = (st.flags and 8'u16) != 0 and not self.cursorOn
      if run.len > 0 and not invisible and not blinkOff:
        # GHOSTTY_STYLE_FLAG_BOLD (bit 0) / ITALIC (bit 1): pick the face.
        let bold = (st.flags and 1'u16) != 0
        let ital = (st.flags and 2'u16) != 0
        let f = if bold and ital: self.monoBoldItalic
                elif bold: self.monoBold
                elif ital: self.monoItalic
                else: self.mono
        # drawText, not textRect: a left-aligned single line needs no
        # measure/fit pass, and TTF_GetTextSize per run profiled at ~10% of
        # a frame. Vertical centring uses the font's line height, which is
        # the same for every face here. No clip on purpose: synthesised
        # bold glyphs render wider than their advance and clipping cut the
        # tail off bold runs ("127.0.0.1" losing its "1"); the pane clips at
        # its own bounds anyway.
        c.drawText(run, f, x, top + (self.cellH - lineH) / 2, fg)
        # Underline: the style lives in flag bits 8..10 (1 single, 2 double,
        # 3 curly, 4 dotted, 5 dashed). SDL_ttf cannot draw it, so paint a
        # plain line (double = two) under the run's cells.
        let uStyle = int((st.flags and (7'u16 shl 8)) shr 8)
        if uStyle != 0:
          # Unset underline colour means "use the foreground".
          let uColor = (if GhosttyStyleColorTag(st.underlineColor.tag) ==
              styleColorNone: fg else: resolve(st.underlineColor, def.fg))
          let uw = (j - i).float32 * self.cellW
          c.fillRect(rectF(x, top + self.cellH - 3, uw, 1), uColor)
          if uStyle == 2: # double underline
            c.fillRect(rectF(x, top + self.cellH - 5, uw, 1), uColor)
        # GHOSTTY_STYLE_FLAG_STRIKETHROUGH (bit 6): a line through mid-height.
        if (st.flags and 64'u16) != 0:
          let sw = (j - i).float32 * self.cellW
          c.fillRect(rectF(x, top + self.cellH.float32 / 2, sw, 1), fg)
        # OSC 8 hyperlink: a 1px underline in the text colour under the
        # hovered link's cells of the run (consecutive ones merged into
        # segments); no underline otherwise.
        if hoverHere:
          var k3 = i
          while k3 < j:
            if linkArr[k3] and self.term.hyperlinkURI(k3, y.int) ==
                self.hoverUri:
              var m3 = k3 + 1
              while m3 < j and linkArr[m3] and self.term.hyperlinkURI(m3,
                  y.int) == self.hoverUri:
                inc m3
              c.fillRect(rectF(k3.float32 * self.cellW, top + self.cellH - 2,
                (m3 - k3).float32 * self.cellW, 1), fg)
              k3 = m3
            else:
              inc k3
          # Bare URLs the app echoed without OSC 8 get the underline the
          # same way — only for the URL under the pointer: map the match's
          # character range back onto the run's cells.
          let urls = findUrls(run)
          for (a, b) in urls:
            if run[a .. b - 1] != self.hoverUri: continue
            var ca = i
            while ca + 1 < j and roff[ca + 1 - i] <= a: inc ca
            var cb = i
            while cb + 1 < j and roff[cb + 1 - i] <= b - 1: inc cb
            c.fillRect(rectF(ca.float32 * self.cellW, top + self.cellH - 2,
              (cb + 1 - ca).float32 * self.cellW, 1), fg)
      i = j

  # Cursor: a block (or bar/underline/hollow) drawn as an inverted cell in
  # the foreground colour, unless the terminal set an explicit cursor colour.
  # Only the focused pane's caret blinks; unfocused panes draw a solid
  # block so a background terminal is still findable.
  if self.rs.cursorVisible() and (self.activeCaret and self.cursorOn or
      not self.activeCaret) and self.master >= 0:
    let (cx, cy) = self.rs.cursorPos()
    if cx.int < self.cols and cy.int < self.rows:
      let x = cx.float32 * self.cellW
      let y = cy.float32 * self.cellH
      let hasCol = self.rs.cursorHasColor()
      let curBg = if hasCol:
        rgb(def.cursor.r.int, def.cursor.g.int, def.cursor.b.int)
      else:
        rgb(def.fg.r.int, def.fg.g.int, def.fg.b.int)
      case self.rs.cursorStyle()
      of cursorStyleBar:
        let bw = max(2.0'f32, self.cellW / 6)
        c.fillRect(rectF(x, y, bw, self.cellH), curBg)
      of cursorStyleUnderline:
        c.fillRect(rectF(x, y + self.cellH - 2, self.cellW, 2), curBg)
      of cursorStyleBlockHollow:
        c.frameRect(rectF(x + 1, y + 1, self.cellW - 2, self.cellH - 2),
                    curBg, 1)
      else:
        c.fillRect(rectF(x, y, self.cellW, self.cellH), curBg)
        # Redraw the cell's character in the background colour (the usual
        # inverted look); a bare cell keeps the prompt readable.
        var ch = ""
        var chBold = false
        for (ry, cells) in self.rs.rows:
          if ry != cy.uint16: continue
          if cx < cells.len:
            ch = cells[cx].text
            chBold = (cells[cx].style.flags and 1'u16) != 0
          break
        if ch.len > 0:
          c.textRect(ch, (if chBold: self.monoBold else: self.mono),
                     rectF(x, y, self.width - x, self.cellH),
                     rgb(def.bg.r.int, def.bg.g.int, def.bg.b.int),
                     taLeft, vaCenter, wrap = false, ellipsis = false)

  # Scrollbar + minimap share the right edge: with the minimap enabled the
  # scrollbar moves to the left of the strip.
  let mmOn = self.mmActive
  let sbX = self.width - (if mmOn: mmWidth() else: 0'f32) - SbarW
  if self.term != nil and self.master >= 0:
    let (sTotal, sOff, sLen) = self.term.scrollbar
    if sTotal > sLen:
      let (th, ty) = self.sbThumb(sTotal, sOff, sLen)
      c.fillRect(rectF(sbX, 0, SbarW, self.textH()),
                 rgb(16, 18, 20))  # track
      c.fillRect(rectF(sbX + 1, ty + 1,
                       SbarW - 2, max(4'f32, th - 2)),
                 rgb(96, 100, 106))  # thumb
    if mmOn:
      self.paintMinimap(c, sTotal, sOff, sLen, def.fg, def.bg)

  # A subtle border so the extent of every pane is obvious next to the
  # split gaps.
  c.frameRect(rectF(0, 0, self.width, self.height),
              self.theme.borderStrong, 1)

func chordHas(h: string, chord: string): bool =
  ## True when the binding string `h` carries `chord`. A chord itself uses
  ## `+` between modifier and key (`ctrl+t`), so several chords of one
  ## binding are separated by whitespace instead.
  for tok in h.split({' ', ','}):
    if tok.len > 0 and tok == chord: return true
  false

proc hotkeyIdFor(key: uint32, shift: ShiftState): string =
  ## The action bound to a key event ("" when nothing is bound to it): the
  ## chord is built from the SDL key code and the shift state, modifiers
  ## included, in the config's canonical order (ctrl, shift, alt, key).
  var mods = 0
  if ssCtrl in shift: mods = mods or 1
  if ssShift in shift: mods = mods or 2
  if ssAlt in shift: mods = mods or 4
  var keyName = ""
  if key == 0x40000052'u32: keyName = "up"
  elif key == 0x40000051'u32: keyName = "down"
  elif key == 0x40000050'u32: keyName = "left"
  elif key == 0x4000004f'u32: keyName = "right"
  elif key == 0x40000048'u32: keyName = "home"
  elif key == 0x4000004d'u32: keyName = "delete"
  elif key == 0x4000004e'u32: keyName = "pagedown"
  elif key == 0x4000004b'u32: keyName = "pageup"
  elif key == 0x40000049'u32: keyName = "insert"
  elif key >= 0x4000003a'u32 and key <= 0x40000045'u32:
    keyName = "f" & $(key - 0x40000039'u32)   # SDL F1..F12, contiguous
  elif key == 0x20'u32: keyName = "space"
  elif key == 0x2c'u32: keyName = "comma"
  elif key == 0x3d'u32 or key == 0x2b'u32: keyName = "plus"
  elif key == 0x2d'u32: keyName = "minus"
  elif key >= 0x30'u32 and key <= 0x39'u32: keyName = $chr(key)
  elif key >= 97'u32 and key <= 122'u32: keyName = $chr(key)
  elif key >= 65'u32 and key <= 90'u32: keyName = $chr(int(key) + 32)  # letters arrive lowercased in nimvcl, fold just in case
  elif key == 0x40000057'u32: keyName = "plus"   # keypad +
  elif key == 0x40000056'u32: keyName = "minus"  # keypad -
  else: return ""
  var chord = ""
  if (mods and 1) != 0: chord.add "ctrl+"
  if (mods and 2) != 0: chord.add "shift+"
  if (mods and 4) != 0: chord.add "alt+"
  chord.add keyName
  # Exact match against the binding's chord list (whitespace separated; a
  # chord itself uses `+` between modifier and key).
  for h in appConfig.hotkeys:
    if h.chords.len == 0: continue
    if chordHas(h.chords, chord): return h.id
  ""

proc newTermPane*(parent: Container = nil): TermPane =
  ## The formload constructor for the custom `TermPaint`-style control.
  new result
  result.initContainer(parent)
  result.setBounds(0, 0, 100, 100)
  result.tabStop = true   # a Tab stop, so `DockPanel.activate(focus=true)` focuses it
  if parent != nil: parent.insertControl result

  let self = result # the handlers run outside a method call
  self.rebuildButtons()
  self.onKeyDown = proc(sender: Control, key: var Key, shift: ShiftState) =
    # A key event always precedes its text event: any text swallowed by the
    # previous combo is stale now.
    self.swallowText = false
    if self.term == nil: return
    # Configurable hotkeys: the owner looks the chord up in the binding list
    # (config.nif, `(hotkey (binding ...))`) and claims it when an action is
    # bound. Everything else stays with the pane (and, below, the shell).
    let kv = uint32(key)
    if self.ownerHotkey != nil and
        self.ownerHotkey(self, hotkeyIdFor(kv, shift)):
      key = Key(0)
      return
    let (gk, unshifted) = mapGhosttyKey(key)
    if gk == keyUnidentified: return   # modifiers and keys we do not send
    let mods = modsOf(shift)
    let printable = unshifted != 0
    if printable and (mods and (modsCtrl or modsAlt or modsSuper)) == 0'u16:
      # Plain printable key: the platform's text event types it (onKeyPress).
      key = Key(0)
      return
    # Ctrl/Alt/Super combos and special keys: let the encoder produce the
    # sequence (legacy or Kitty protocol, per the terminal's modes).
    var utf8 = ""
    var consumed = 0'u16
    if printable:
      utf8 = $chr(int(unshifted))
      if (mods and modsShift) != 0: consumed = modsShift
    let bytes = self.enc.encode(self.term, gk, keyActionPress,
      mods, consumed, unshifted, utf8)
    self.sendToPty(bytes)
    if utf8.len > 0: self.swallowText = true  # the combo already carries it
    key = Key(0)

  self.onKeyPress = proc(sender: Control, text: var string) =
    if self.swallowText:
      # The key event above already encoded this character into the PTY.
      self.swallowText = false
      text = ""
    elif text.len > 0:
      self.sendToPty(text)
      text = ""

  proc sbDragTo(self: TermPane, y: float32) =
    # Map a pointer y to a scrollback row and jump there (shared by the
    # press and the move so the thumb follows the cursor).
    if self.term == nil or self.height <= 0: return
    let (sTotal, _, sLen) = self.term.scrollbar
    if sTotal <= sLen: return
    let (th, _) = self.sbThumb(sTotal, 0, sLen)
    let track = self.textH()
    let frac = if track > th:
      clamp((y - th / 2) / (track - th), 0, 1) else: 0'f32
    self.sbSetOffset(int(frac * (sTotal - sLen).float32))

  # Map a nimvcl mouse button to the ghostty protocol button.
  proc gbtn(button: MouseButton): GhosttyMouseButton =
    case button
    of mbLeft: mouseButtonLeft
    of mbRight: mouseButtonRight
    of mbMiddle: mouseButtonMiddle
    else: mouseButtonUnknown

  # Forward one mouse event to the shell when the running app has mouse
  # tracking enabled; true when the app consumed it (a sequence was
  # produced). The terminal's tracking mode is refreshed per event, so an
  # app toggling it mid-drag is followed correctly.
  proc mouseSeq(self: TermPane, action: GhosttyMouseAction,
      button: GhosttyMouseButton, mods: uint16,
      x, y: float32): bool =
    if self.menc == nil or self.term == nil or self.cols <= 0 or
        self.cellW <= 0:
      return false
    let s = mouseToPty(self.term, self.menc, action, button, mods, x, y,
      self.width, self.height, self.cellW, self.cellH)
    if s.len == 0: return false
    self.sendToPty(s)
    return true

  self.onMouseDown = proc(sender: Control, button: MouseButton,
                          shift: ShiftState, x, y: float32) =
    # Apps with mouse tracking (htop, vim, less ...) get every press first;
    # only when nothing consumes it do the pane's own mouse behaviours
    # (scrollbar drag, text selection) apply. The press also starts the
    # pointer capture, so moves keep arriving.
    if self.term == nil: return
    if button != mbLeft and self.mouseSeq(
        mouseActionPress, gbtn(button), modsOf(shift), x, y):
      self.mBtnDown = true
      self.mBtn = gbtn(button)
      return
    if button != mbLeft: return
    # Minimap: the rightmost strip (when enabled) jumps the viewport.
    if self.mmActive and x >= self.width - mmWidth():
      self.mmDrag = true
      self.mmJumpTo(y)
      return
    let sbX = self.width - (if self.mmActive: mmWidth() else: 0'f32) - SbarW
    if x >= sbX:
      let (sTotal, _, sLen) = self.term.scrollbar
      if sTotal > sLen:
        self.sbDrag = true
        self.sbDragTo(y)
        return
    if self.selG == nil or self.cols <= 0 or self.cellW <= 0: return
    # A plain click clears the previous selection; a double-click selects
    # the word under the pointer (the gesture's deep-press behavior).
    let (col, row) = self.cellAt(x, y)
    # Ctrl+click opens the OSC 8 hyperlink under the pointer (same rule as
    # terminator/gnome-terminal: it wins over the app and over selection).
    if ssCtrl in shift:
      var uri = self.term.hyperlinkURI(col, row)
      if uri.len == 0: uri = self.urlAtCell(col, row)
      if uri.len > 0:
        discard startProcess("xdg-open", args = [uri],
          options = {poUsePath, poDaemon})
        return
    # Left press: mouse-tracking apps take it before selection starts.
    if self.mouseSeq(mouseActionPress, mouseButtonLeft, modsOf(shift),
        x, y):
      self.mBtnDown = true
      self.mBtn = mouseButtonLeft
      self.clearSel()
      return
    self.clearSel()
    # The gesture counts clicks itself (the wrapper hands it a timestamp and
    # the repeat window): press = cell, double = word, triple = line.
    let press = self.selG.selectionGesture(self.term, selPress, col, row,
      x, y, cellW = self.cellW)
    if press.ok: self.selApply(press.sel)
    # Ctrl+Shift+drag selects the rectangle spanned by anchor and pointer.
    self.selRect = ssCtrl in shift and ssShift in shift
    self.selDrag = true

  self.onMouseMove = proc(sender: Control, shift: ShiftState, x, y: float32) =
    if self.mmDrag:
      self.mmJumpTo(y)
    elif self.sbDrag:
      self.sbDragTo(y)
    elif self.mBtnDown:
      # A button we forwarded is held: keep reporting the drag to the app
      # (this is how htop/vim track drags) instead of selecting text.
      discard self.mouseSeq(mouseActionMotion, self.mBtn, modsOf(shift), x, y)
    elif self.selDrag and self.selG != nil and self.cols > 0:
      let (col, row) = self.cellAt(x, y)
      let drag = self.selG.selectionGesture(
        self.term, selDrag, col, row, x, y,
        cols = self.cols, cellW = self.cellW, screenH = self.height,
        rect = self.selRect)
      if drag.ok: self.selApply(drag.sel)
    elif not self.mBtnDown:
      # Hover motion: forwarded only when the app tracks any-event mode
      # (1003); otherwise the encoder produces nothing and we drop it.
      discard self.mouseSeq(mouseActionMotion, mouseButtonUnknown,
        modsOf(shift), x, y)
      # Show the URI under the pointer (OSC 8 or a bare URL) in the
      # owner's status bar, and underline it while hovered.
      let (col, row) = self.cellAt(x, y)
      var uri = self.term.hyperlinkURI(col, row)
      if uri.len == 0: uri = self.urlAtCell(col, row)
      let rowH = (if uri.len > 0: row else: -1)
      if uri != self.hoverUri or rowH != self.hoverRow:
        self.hoverUri = uri
        self.hoverRow = rowH
        self.invalidate()   # the underline moved on or off
        if self.onHoverUri != nil: self.onHoverUri(self, uri)

  self.onMouseLeave = proc(sender: Control) =
    # The pointer left the pane: no hover, no underline.
    if self.hoverUri.len > 0 or self.hoverRow >= 0:
      self.hoverUri = ""
      self.hoverRow = -1
      self.invalidate()
      if self.onHoverUri != nil: self.onHoverUri(self, "")

  self.onMouseUp = proc(sender: Control, button: MouseButton,
                        shift: ShiftState, x, y: float32) =
    self.sbDrag = false
    self.mmDrag = false
    if self.mBtnDown:
      self.mBtnDown = false
      discard self.mouseSeq(mouseActionRelease, self.mBtn, modsOf(shift), x, y)
      self.mBtn = mouseButtonUnknown
      return
    if self.selDrag:
      self.selDrag = false
      self.selRect = false
      if self.selG != nil and self.term != nil and self.cols > 0:
        # Release ends the click sequence; outside the pane it records "no
        # cell" instead of clamping to an edge cell.
        let inside = x >= 0 and x < self.width and y >= 0 and y < self.height
        let (col, row) = self.cellAt(x, y)
        discard self.selG.selectionGesture(self.term, selRelease,
          (if inside: col else: -1), (if inside: row else: -1), x, y)

  self.onMouseWheel = proc(sender: Control, shift: ShiftState,
                           dx, dy: float32, handled: var bool) =
    # Wheel towards the user (dy > 0) scrolls back into the history, three
    # lines per notch; Ctrl+wheel zooms this terminal (terminator style).
    when defined(debugWheel):
      # Full wheel trace (nim c -d:release -d:debugWheel ...): every event
      # with its classification, the ms-gap since the previous event and the
      # scrollback offset, so a touchpad stutter can be told apart from
      # events never arriving (gap jumps) or arriving without effect (offset
      # unchanged, e.g. clamped at a scrollback end).
      let dbgNow = epochTime()
      let dbgGap = (if dbgWheelLastTs > 0: int((dbgNow - dbgWheelLastTs) * 1000) else: -1)
      dbgWheelLastTs = dbgNow
      let (dbgTot, dbgOff, dbgLen) =
        (if self.term != nil: self.term.scrollbar else: (total: 0, offset: 0, len: 0))
      stderr.writeLine "WHEEL dy=" & $dy & " dx=" & $dx &
        " speed=" & $appConfig.scrollSpeed &
        (if dy == 0: " liftoff" elif abs(dy) <= 1.01: " small" else: " large") &
        " gap=" & $dbgGap & "ms sb=" & $dbgOff & "/" & $dbgTot &
        " len=" & $dbgLen & " t=" & $dbgNow
    if self.term == nil or dy == 0: return
    if ssCtrl in shift:
      # Ctrl+wheel zooms this terminal. Touchpads deliver many small deltas
      # per gesture, so zoom by accumulated notches instead of per event.
      self.zoomAccum += dy
      if abs(self.zoomAccum) >= 1:
        let steps = int(self.zoomAccum)
        self.zoomAccum -= steps.float32
        for _ in 1..abs(steps):
          if steps > 0: self.zoomIn() else: self.zoomOut()
      return
    # Scroll the scrollback unless the app tracks the wheel (htop etc. get
    # press+release per notch).
    let wb = (if dy > 0: mouseButtonFour else: mouseButtonFive)
    let down = self.mouseSeq(mouseActionPress, wb, modsOf(shift), x = 0, y = 0)
    discard self.mouseSeq(mouseActionRelease, wb, modsOf(shift), x = 0, y = 0)
    if not down:
      # No wheel tracking: dy is in "notch equivalents" (a mouse wheel notch
      # is exactly +/-1; SDL 3.4's X11 touchpad path divides the XInput2
      # valuator delta by the device increment, giving small fractional
      # deltas at ~100+ Hz whose magnitude overlaps the notches, so the two
      # cannot be told apart by size). One unit scrolls `speed` lines; a
      # fractional accumulator keeps slow touchpad motion (0.1 units per
      # event) from truncating to zero lines -- that dead zone was the
      # touchpad stutter.
      self.wheelFrac += -dy * appConfig.scrollSpeed.float32
      let lines = int(self.wheelFrac)
      self.wheelFrac -= lines.float32
      when defined(debugWheel):
        stderr.writeLine "  -> " & $lines & " lines (frac left: " &
          $self.wheelFrac & ")"
      if lines != 0: self.scrollBy(lines)

# ------------------------------------------------------------------ MainForm

loadForm MainForm, "unit1.nif":
  var shellNo: int
  var panels: seq[DockPanel]
  var Status1: StatusPanel     # the status text panel (left of the gear)
  var gearPanel: StatusPanel   # the settings button, pinned to the bar's right
  var settingsDlg: SettingsForm # the dialog, built once and reused

proc syncStatusLayout(self: MainForm) =
  ## Keep the gear panel pinned to the status bar's right edge: the status
  ## text panel takes the remaining width (the gear panel is the last one and
  ## so stretches; this sets where it starts).
  if self.StatusBar1 == nil or self.Status1 == nil or self.gearPanel == nil:
    return
  self.Status1.width = max(60'f32, self.StatusBar1.width - self.gearPanel.width)

proc setStatus(self: MainForm, text: string) =
  if self.Status1 == nil: return
  self.Status1.text = text
  self.syncStatusLayout()

method doResize(self: MainForm) =
  procCall Control(self).doResize()
  self.syncStatusLayout()

proc applyConfig(self: MainForm) =
  ## Push the saved settings into the open terminals (new ones read
  ## `appConfig` when they start).
  for p in self.panels:
    if p.content of TermPane:
      let tp = TermPane(p.content)
      tp.setFontSize(appConfig.fontSize)
      tp.term.setScrollbackLines(appConfig.scrollbackLines)
      applyTermTheme(tp.term, termTheme(appConfig.themeName))
      if tp.blink != nil: tp.blink.enabled = appConfig.cursorBlink
      tp.rebuildButtons()
      tp.cursorOn = true
      tp.invalidate()
      # A repaint alone would reuse the old render state (old fg/bg/palette);
      # the pane only re-reads the terminal when its redraw flag is set.
      tp.forceRedraw()

proc openSettings(self: MainForm) =
  ## The gear button in the status bar: change, save and apply the settings.
  # One dialog instance, reused: a closed form only hides, so creating a
  # new one per click would leak its window.
  if self.settingsDlg == nil: self.settingsDlg = newSettingsForm()
  # Load from DISK, not the in-memory copy: another running instance may
  # have saved since this one started, and saving must not clobber that --
  # the dialog (and thus the save) is based on the newest config.
  self.settingsDlg.loadFrom(loadConfig())
  if self.settingsDlg.showModal() == mrOk:
    var cfg = self.settingsDlg.collect()
    cfg.buttonsVisible = appConfig.buttonsVisible
    appConfig = cfg
    discard saveConfig(appConfig)
    # The chrome follows the theme first (it repaints every form), then the
    # terminals pick up their new palette/fg/bg.
    applyAppTheme(appConfig.themeName)
    setRules(appConfig.highlight)
    setHexMode(appConfig.hexMode)
    self.applyConfig()
    self.setStatus("Settings saved to " & configPath())

proc refreshCaret(self: MainForm) =
  ## The focused pane's caret blinks; every other pane's stays solid.
  let act = self.Dock1.activePanel
  for p in self.panels:
    if p.content of TermPane:
      TermPane(p.content).activeCaret = (p == act)

proc maybeQuitLast(self: MainForm) =
  ## When the last terminal closes, the app closes with it.
  if self.panels.len == 0: Application.terminate()

proc closePanel(self: MainForm, panel: DockPanel) =
  if panel == nil: return
  if panel.content of TermPane: TermPane(panel.content).shutdown()
  self.panels.keepItIf(it != panel)
  # close() asks the site's onClose (a veto point) and detaches; removePanel
  # then frees it for good, so a closed terminal never lingers hidden.
  discard panel.close()
  self.Dock1.removePanel(panel)
  # The dock does not pick a successor when the active panel goes away
  # (terminator focuses a neighbour); activate a remaining panel ourselves.
  if self.panels.len > 0 and self.Dock1.activePanel == nil:
    for p in self.panels:
      if p.group != nil:
        p.activate(focus = true)
        break
  self.refreshCaret()
  self.maybeQuitLast()

proc copyNote(self: MainForm, p: TermPane, n: int) =
  ## Confirm a copy in the status bar (copying is otherwise invisible).
  self.setStatus("Copied " & $n &
    (if n == 1: " character" else: " characters") & " to the clipboard")

proc linkNote(self: MainForm, p: TermPane, uri: string) =
  ## Show (or clear) the hovered OSC 8 hyperlink in the status bar.
  self.setStatus(uri)

proc siteGroups(self: MainForm): seq[DockTabs] =
  ## Every group of the layout in tree (reading) order — the ring that
  ## Ctrl+Space rotates.
  var acc: seq[DockTabs] = @[]
  proc walk(n: Control) =
    if n == nil: return
    if n of DockTabs: acc.add DockTabs(n)
    elif n of DockSplit:
      for c in DockSplit(n).children: walk(c)
  walk(self.Dock1.rootNode)
  acc

proc rotateTabs(self: MainForm, backward: bool) =
  ## Ctrl+Space (Ctrl+Shift+Space the other way): rotate ALL groups of the
  ## layout one slot clockwise (or anti-clockwise) — every group takes the
  ## slot of the next one, sizes and focus included. A chain of node swaps
  ## does the cycle: clockwise ends the ring at the first group and walks
  ## the others down; anti-clockwise anchors the first group and swaps it
  ## with each following one.
  let gs = self.siteGroups()
  if gs.len < 2: return
  if not backward:
    self.Dock1.swapNodes(gs[gs.high], gs[0])
    for i in 0 ..< gs.len - 2:
      self.Dock1.swapNodes(gs[i], gs[i + 1])
  else:
    for i in 1 ..< gs.len:
      self.Dock1.swapNodes(gs[0], gs[i])
  self.Dock1.relayout()
  self.Dock1.invalidate()

proc neighborGroup(self: MainForm, g: DockTabs, dx, dy: int): DockTabs =
  ## The group that lies in direction (dx, dy) of g and overlaps it on the
  ## perpendicular axis (the nearest one wins); nil when there is none.
  let site = self.Dock1
  let gr = site.groupRect(g)
  if gr.isEmpty(): return nil
  let gcx = gr.x + gr.w / 2
  let gcy = gr.y + gr.h / 2
  var bestDist = float32.high
  for other in site.groups:
    if other == g: continue
    let r = site.groupRect(other)
    if r.isEmpty(): continue
    let ocx = r.x + r.w / 2
    let ocy = r.y + r.h / 2
    let along = (ocx - gcx) * dx.float32 + (ocy - gcy) * dy.float32
    if along <= 0: continue
    # overlap on the PERPENDICULAR axis (side-by-side groups do not overlap
    # on the axis of travel, so intersect() cannot be used here)
    let overlap =
      if dx != 0: min(gr.y + gr.h, r.y + r.h) - max(gr.y, r.y)
      else: min(gr.x + gr.w, r.x + r.w) - max(gr.x, r.x)
    if overlap <= 0: continue
    if along < bestDist:
      bestDist = along
      result = other

proc swapActiveGroup(self: MainForm, kv: uint32) =
  ## Shift+Alt+arrows: the active tab GROUP swaps places with the group that
  ## lies in that direction (the nearest one with an overlap); nothing happens
  ## when there is no neighbour that way.
  let g = self.Dock1.activePanel
  if g == nil: return
  let grp = g.group
  if grp == nil: return
  let (dx, dy) = case kv
    of 0x40000050'u32: (-1, 0)  # left
    of 0x4000004f'u32: (1, 0)   # right
    of 0x40000052'u32: (0, -1)  # up
    of 0x40000051'u32: (0, 1)   # down
    else: return
  let target = self.neighborGroup(grp, dx, dy)
  if target == nil: return
  self.Dock1.swapNodes(grp, target)
  self.Dock1.relayout()
  self.Dock1.invalidate()
  g.activate()

proc runHotkey(self: MainForm, id: string, p: TermPane = nil): bool
  ## fwd: runs the action a configurable hotkey stands for (defined below
  ## next to FormKeyDown); `p` is the pane the key came from when the pane
  ## asked (nil = act on the active pane)

proc newShellPane(self: MainForm, site: DockSite): TermPane =
  ## A new terminal panel, docked as a tab of the site's first group.
  inc self.shellNo
  let panel = newDockPanel(site, "shell" & $self.shellNo)
  let pane = newTermPane()
  panel.content = pane
  pane.onCopy = proc(p: TermPane, n: int) = self.copyNote(p, n)
  pane.onHoverUri = proc(p: TermPane, uri: string) = self.linkNote(p, uri)
  pane.ownerExit = proc(p: TermPane) =
    let pn = p.panelOf()
    if pn != nil: self.closePanel(pn)
    else: p.shutdown()
  pane.ownerHotkey = proc(p: TermPane, id: string): bool = self.runHotkey(id, p)
  pane.startShell()
  pane.startStartupCommand()
  self.panels.add panel
  result = pane

proc activePane(self: MainForm): TermPane =
  ## The terminal of the currently active dock panel.
  let g = self.Dock1.activePanel
  if g != nil and g.content of TermPane:
    return TermPane(g.content)

proc paneAtPoint(self: MainForm, pt: PointF): TermPane =
  ## The terminal under a point in form coordinates (nil when none is there).
  var c = self.controlAtPoint(pt)
  while c != nil:
    if c of TermPane: return TermPane(c)
    c = c.parent
  nil

proc shellQuotePath(p: string): string =
  ## Quote a path for the shell: single-quoted when it holds anything the
  ## shell would treat specially (spaces, globs, $, ...), so a dropped path
  ## lands verbatim at the prompt.
  const special = {' ', '\t', '\n', '\'', '"', '\\', '$', '`', '!', '&', ';',
                   '|', '<', '>', '(', ')', '*', '?', '[', ']', '{', '}',
                   '#', '~', '^'}
  if p.len > 0 and not p.anyIt(it in special): return p
  result = "'"
  for ch in p:
    if ch == '\'': result.add "'\\''"   # end quote, escaped quote, reopen
    else: result.add ch
  result.add "'"

proc focusNeighbor(self: MainForm, dirX, dirY: int) = 
  ## Terminator-style Alt+arrow: activate the nearest visible panel in that
  ## direction, preferring the one best aligned with the current pane.
  let cur = self.Dock1.activePanel
  if cur == nil or cur.group == nil: return
  let cr = self.Dock1.groupRect(cur.group)
  var best: DockPanel = nil
  var bestScore = high(float32)
  for p in self.Dock1.panels():
    if p == cur or p.group == nil or not p.isVisible: continue
    let r = self.Dock1.groupRect(p.group)
    let dxc = (r.x + r.w / 2) - (cr.x + cr.w / 2)
    let dyc = (r.y + r.h / 2) - (cr.y + cr.h / 2)
    if dirX > 0 and dxc <= 0: continue
    if dirX < 0 and dxc >= 0: continue
    if dirY > 0 and dyc <= 0: continue
    if dirY < 0 and dyc >= 0: continue
    let score = abs(dyc) * 2 + abs(dxc)
    if score < bestScore:
      bestScore = score
      best = p
  if best != nil: best.activate(focus = true)

proc runHotkey(self: MainForm, id: string, p: TermPane = nil): bool =
  ## Run the action bound to `id`; false when there is no action (the chord
  ## stays with the terminal). `p` is the pane the key came from when the
  ## pane asked; the pane-level actions fall back to the active pane.
  var tp = p
  if tp == nil: tp = self.activePane()
  case id
  of "newTerminal":
    # a split to the right (this app is split-only)
    let target = self.Dock1.activePanel
    if target != nil:
      discard self.newShellPane(self.Dock1)
      let panel = self.panels[^1]
      self.Dock1.dock(panel, target, dsRight, 0.5)
      panel.activate(focus = true)
    else:
      discard self.newShellPane(self.Dock1)
  of "closeTerminal":
    let g = self.Dock1.activePanel
    if g == nil: return false
    self.closePanel(g)
  of "splitVertical":   # side by side, like terminator
    let target = self.Dock1.activePanel
    if target == nil: return false
    discard self.newShellPane(self.Dock1)
    let panel = self.panels[^1]
    self.Dock1.dock(panel, target, dsRight, 0.5)
    panel.activate(focus = true)
  of "splitHorizontal": # top/bottom
    let target = self.Dock1.activePanel
    if target == nil: return false
    discard self.newShellPane(self.Dock1)
    let panel = self.panels[^1]
    self.Dock1.dock(panel, target, dsBottom, 0.5)
    panel.activate(focus = true)
  of "zoomIn":
    if tp != nil: tp.zoomIn()
  of "zoomOut":
    if tp != nil: tp.zoomOut()
  of "zoomReset":
    if tp != nil: tp.zoomReset()
  of "settings":
    self.openSettings()
  of "fullscreen":
    self.fullScreen = not self.fullScreen
  of "toggleButtons":
    # Reload from disk first: another running instance may have saved since
    # this one started, and the save below must not clobber that.
    appConfig = loadConfig()
    appConfig.buttonsVisible = not appConfig.buttonsVisible
    discard saveConfig(appConfig)
    for p in self.panels:
      if p.content of TermPane:
        let tp = TermPane(p.content)
        if tp.btnBar != nil: tp.btnBar.visible = appConfig.buttonsVisible
        tp.invalidate()
  of "rotateGroupsCW": self.rotateTabs(false)
  of "rotateGroupsCCW": self.rotateTabs(true)
  # Pane-level actions (the pane's key event passes itself along; with no
  # pane they act on the active one).
  of "scrollBack":
    if tp == nil: return false
    tp.scrollBy(-tp.rows)
  of "scrollForward":
    if tp == nil: return false
    tp.scrollBy(tp.rows)
  of "copySelection":
    if tp == nil: return false
    tp.copySel()
  of "pasteClipboard":
    if tp == nil: return false
    let text = Application.clipboard
    if text.len > 0: tp.sendToPty(text)
  of "copyAll":
    if tp == nil: return false
    tp.copyAll()
  of "copyVisible":
    if tp == nil: return false
    tp.copyVisible()
  of "swapGroupUp": self.swapActiveGroup(0x40000052'u32)
  of "swapGroupDown": self.swapActiveGroup(0x40000051'u32)
  of "swapGroupLeft": self.swapActiveGroup(0x40000050'u32)
  of "swapGroupRight": self.swapActiveGroup(0x4000004f'u32)
  of "focusUp": self.focusNeighbor(0, -1)
  of "focusDown": self.focusNeighbor(0, 1)
  of "focusLeft": self.focusNeighbor(-1, 0)
  of "focusRight": self.focusNeighbor(1, 0)
  else: return false
  true


proc hotkeyId(self: MainForm, key: uint32, shift: ShiftState): string =
  ## The action bound to a key event ("" when nothing is bound to it).
  hotkeyIdFor(key, shift)

proc FormCreate(self: MainForm, sender: Control) =
  # App shortcuts (Ctrl+W, Ctrl+T, Ctrl+=, Alt+arrows, ...) must run before
  # the focused terminal swallows every key into the PTY, so let the form
  # preview key events first.
  self.keyPreview = true
  # Settings (config.nif) before the first terminal reads them.
  appConfig = loadConfig()
  applyAppTheme(appConfig.themeName)
  setRules(appConfig.highlight)
  setHexMode(appConfig.hexMode)
  # The settings button: a panel pinned to the status bar's right corner.
  self.StatusBar1.simplePanel = false
  self.StatusBar1.sizeGrip = false
  self.Status1 = self.StatusBar1.addPanel("", 600)
  self.gearPanel = self.StatusBar1.addPanel("⚙", 36)
  self.StatusBar1.onPanelClick = proc(sb: StatusBar, p: StatusPanel) =
    if p == self.gearPanel: self.openSettings()
  self.setStatus(self.Shell1.caption)
  self.syncStatusLayout()
  # The panel the form file declares; give it a shell.
  let pane = newTermPane()
  self.Shell1.content = pane
  pane.onCopy = proc(p: TermPane, n: int) = self.copyNote(p, n)
  pane.onHoverUri = proc(p: TermPane, uri: string) = self.linkNote(p, uri)
  pane.ownerExit = proc(p: TermPane) =
    let pn = p.panelOf()
    if pn != nil: self.closePanel(pn)
    else: p.shutdown()
  pane.ownerHotkey = proc(p: TermPane, id: string): bool = self.runHotkey(id, p)
  pane.startShell()
  pane.startStartupCommand()   # same as newShellPane: the form-file shell too
  self.panels.add self.Shell1
  inc self.shellNo

  # Drag & drop of files: the paths go to the terminal under the pointer as
  # if typed (quoted when the shell would split them), like other terminal
  # emulators; dropped on chrome, they go to the active pane.
  self.onDropFiles = proc(f: Form, files: seq[string]) =
    var pane = self.paneAtPoint(self.dropPos)
    if pane == nil: pane = self.activePane()
    if pane == nil: return
    var quoted: seq[string] = @[]
    for pth in files: quoted.add shellQuotePath(pth)
    pane.sendToPty(quoted.join(" "))

  self.Dock1.onActivate = proc(site: DockSite, panel: DockPanel) =
    self.setStatus(panel.caption)
    self.refreshCaret()

  self.Dock1.onClose = proc(site: DockSite, panel: DockPanel,
                            allow: var bool) =
    # Kill the shell when its terminal panel closes.
    if panel.content of TermPane: TermPane(panel.content).shutdown()
    self.panels.keepItIf(it != panel)
    self.refreshCaret()
    self.maybeQuitLast()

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
  ## The bindings live in the config (`(hotkey (binding ...))`, see
  ## `defaultHotkeys` in config.nim): a chord is looked up by id and the
  ## matching action runs; an unbound chord stays with the shell.
  let id = self.hotkeyId(key.uint32, shift)
  if id.len == 0: return
  if self.runHotkey(id): key = Key(0)
