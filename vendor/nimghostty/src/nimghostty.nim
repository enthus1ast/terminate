## nimghostty — a Nim wrapper around [libghostty-vt](https://ghostty.org),
## the terminal emulation library from the Ghostty terminal emulator.
##
## Feed PTY output into a `Terminal`, read the screen back with `plainText`
## or iterate the incremental `RenderState` frames to draw a grid yourself.
##
## See `../ghostty/example/c-vt-stream/src/main.c` for the C flow this
## mirrors. Requires `zig build -Demit-lib-vt` in the ghostty checkout
## (see `nimghostty.nimble` task `buildghostty`); the library location can
## be overridden with the `GHOSTTY_ROOT` environment variable.
##
## The raw bindings stay available via `nimghostty/capi`.

import std/tables
import std/options
import std/monotimes
import nimghostty/capi

export capi

type
  GhosttyError* = object of CatchableError
    ## Raised when a libghostty-vt call fails.

  TerminalObj = object
    ## A virtual terminal instance. Feed it VT bytes with `write`,
    ## read the state back with `plainText` or through a `RenderState`.
    h: GhosttyTerminal
  Terminal* = ref TerminalObj

  PtyWriteFn* = proc(data: openArray[byte]) {.closure.}
  ## Callback for data the terminal wants to send back to the PTY
  ## (device status replies, cursor position reports, ...).

  TitleChangedFn* = proc(title: string) {.closure.}
  ## Callback for the window title set by escape sequences (OSC 0/2).

  Cell* = object
    ## One rendered cell from a `RenderState` frame.
    text*: string          ## grapheme cluster ("" for empty cells)
    style*: GhosttyStyle   ## raw style; see styleFlag* and styleColor*

  RenderStateObj = object
    ## Incremental frame source: `update` after writes, then iterate
    ## `dirtyRows` (only rows that changed) or `rows` (everything).
    h: GhosttyRenderState
    iter: GhosttyRenderStateRowIterator
    cells: GhosttyRenderStateRowCells
  RenderState* = ref RenderStateObj

  KeyEncoderObj = object
    ## Encodes key events into the escape sequences the terminal expects
    ## (legacy or Kitty keyboard protocol, following the terminal's modes).
    h: GhosttyKeyEncoder
    ev: GhosttyKeyEvent
  KeyEncoder* = ref KeyEncoderObj

var ptyCallbacks = initTable[pointer, PtyWriteFn]()
var titleCallbacks = initTable[pointer, TitleChangedFn]()

proc `=destroy`*(t: var TerminalObj) =
  if t.h != nil:
    ptyCallbacks.del(t.h)
    titleCallbacks.del(t.h)
    ghostty_terminal_free(t.h)
    t.h = nil

proc `=destroy`*(ke: var KeyEncoderObj) =
  if ke.ev != nil:
    ghostty_key_event_free(ke.ev)
    ke.ev = nil
  if ke.h != nil:
    ghostty_key_encoder_free(ke.h)
    ke.h = nil

proc `=destroy`*(rs: var RenderStateObj) =
  if rs.cells != nil:
    ghostty_render_state_row_cells_free(rs.cells)
    rs.cells = nil
  if rs.iter != nil:
    ghostty_render_state_row_iterator_free(rs.iter)
    rs.iter = nil
  if rs.h != nil:
    ghostty_render_state_free(rs.h)
    rs.h = nil

# --------------------------------------------------------------- plumbing

proc check*(res: GhosttyResult, op = "libghostty-vt call") =
  ## Raises `GhosttyError` unless `res` is `ghosttySuccess`.
  if res != ghosttySuccess:
    raise newException(GhosttyError,
      op & " failed with code " & $res)

proc borrowStr(s: GhosttyString): string =
  ## A borrowed C string as a Nim string ("" when empty).
  if s.len == 0 or s.data == nil:
    return ""
  result = newString(int(s.len))
  copyMem(addr result[0], s.data, s.len)

proc cWritePty(terminal: GhosttyTerminal, userdata: pointer,
               data: ptr uint8, len: csize_t) {.cdecl.} =
  let cb = ptyCallbacks.getOrDefault(userdata)
  if cb != nil and data != nil and len > 0:
    cb(cast[ptr UncheckedArray[byte]](data).toOpenArray(0, int(len) - 1))

proc cTitleChanged(terminal: GhosttyTerminal, userdata: pointer) {.cdecl.} =
  # The C callback carries no string; the new title is read back from the
  # terminal itself (the borrowed pointer is only valid until the next
  # mutating call, which is exactly until the callback returns).
  let cb = titleCallbacks.getOrDefault(userdata)
  if cb != nil:
    var s: GhosttyString
    if ghostty_terminal_get(terminal, terminalDataTitle, addr s) ==
        ghosttySuccess:
      cb(borrowStr(s))

# ---------------------------------------------------------------- Terminal

const ScrollbackMaxLines* = 10_000 ## default scrollback history limit

proc newTerminal*(cols = 80, rows = 24): Terminal =
  ## Creates a terminal of `cols` x `rows` cells.
  var h: GhosttyTerminal
  check ghostty_terminal_new(nil, addr h, cols.uint16, rows.uint16),
    "ghostty_terminal_new"
  # The C trampoline (cWritePty) looks callbacks up by userdata, so the
  # terminal must know its own handle: without this NO terminal->pty reply
  # (DSR, DECRQM, OSC 11/12 color queries) is ever delivered.
  check ghostty_terminal_set(h, terminalOptUserdata,
    cast[pointer](h)), "ghostty_terminal_set(USERDATA)"
  # Declare the default fg/bg up front (matching the library's built-in
  # defaults). libghostty-vt answers `OSC 11 ; ?` background/foreground
  # queries from this state; without it the query is answered with nothing
  # and programs like nvim print E1568 ("Terminal did not respond to DSR
  # request for 'background' color") and lose their tty-fast startup.
  var fg = GhosttyColorRgb(r: 255, g: 255, b: 255)
  var bg = GhosttyColorRgb(r: 0, g: 0, b: 0)
  check ghostty_terminal_set(h, terminalOptColorForeground,
    addr fg), "ghostty_terminal_set(COLOR_FOREGROUND)"
  check ghostty_terminal_set(h, terminalOptColorBackground,
    addr bg), "ghostty_terminal_set(COLOR_BACKGROUND)"
  # Scrollback history: the library default is a ~10 KB BYTE cap that
  # silently drops the oldest lines (a single big write from `seq 1 2000`
  # kept only ~850 lines!). Ask for a generous line limit instead, and a
  # byte cap that never binds so the line limit is the only one that prunes
  # (the lib prunes in whole pages, so the real limit is a little above).
  var maxBytes = 1 shl 30 
  check ghostty_terminal_set(h, terminalOptScrollbackMaxBytes,
    addr maxBytes), "ghostty_terminal_set(SCROLLBACK_MAX_BYTES)"
  var maxLines = ScrollbackMaxLines.csize_t
  check ghostty_terminal_set(h, terminalOptScrollbackMaxLines,
    addr maxLines), "ghostty_terminal_set(SCROLLBACK_MAX_LINES)"
  new result
  result.h = h

proc setScrollbackLines*(t: Terminal, lines: int) =
  ## Scrollback history limit, in lines. `newTerminal` raises the byte cap to
  ## 1 GiB, so the line limit is the only one that prunes; changing it later
  ## is safe (the next prune pass applies the new limit).
  var maxLines = lines.csize_t
  check ghostty_terminal_set(t.h, terminalOptScrollbackMaxLines,
    addr maxLines), "ghostty_terminal_set(SCROLLBACK_MAX_LINES)"

proc setColors*(t: Terminal, fg, bg: GhosttyColorRgb) =
  ## Sets the terminal's default fg/bg. This is also what the library answers
  ## OSC 11/12 (background/foreground) colour queries from, so programs that
  ## probe the palette (nvim & co.) see the theme too.
  check ghostty_terminal_set(t.h, terminalOptColorForeground,
    addr fg), "ghostty_terminal_set(COLOR_FOREGROUND)"
  check ghostty_terminal_set(t.h, terminalOptColorBackground,
    addr bg), "ghostty_terminal_set(COLOR_BACKGROUND)"

proc setPalette*(t: Terminal, pal: array[256, GhosttyColorRgb]) =
  ## Sets the terminal's active 256-colour palette.
  check ghostty_terminal_set(t.h, terminalOptColorPalette,
    cast[pointer](addr pal[0])), "ghostty_terminal_set(COLOR_PALETTE)"

proc handle*(t: Terminal): GhosttyTerminal = t.h
## The raw C handle, for `capi` calls this wrapper does not cover.

proc write*(t: Terminal, s: string) =
  ## Feeds VT-encoded bytes (e.g. PTY output) into the terminal.
  if s.len == 0: return
  ghostty_terminal_vt_write(t.h, cast[ptr uint8](unsafeAddr s[0]), s.len.csize_t)

proc write*(t: Terminal, data: openArray[byte]) =
  if data.len == 0: return
  ghostty_terminal_vt_write(t.h,
    cast[ptr uint8](unsafeAddr data[0]), data.len.csize_t)

proc reset*(t: Terminal) =
  ## Full reset (RIS) of the terminal state.
  ghostty_terminal_reset(t.h)

proc resize*(t: Terminal, cols, rows: int,
             cellWidthPx = 0, cellHeightPx = 0) =
  ## Resizes the terminal grid. Cell pixel size is used for image
  ## protocols and size reports; 0 keeps the previous value.
  check ghostty_terminal_resize(t.h, cols.uint16, rows.uint16,
    cellWidthPx.uint32, cellHeightPx.uint32), "ghostty_terminal_resize"

proc scrollViewport*(t: Terminal, tag: GhosttyTerminalScrollViewportTag,
                     delta: int64 = 0, row = 0) =
  ## Moves the viewport through the scrollback. `delta` is rows (up is
  ## negative) for `scrollViewportDelta`; `row` is an absolute row from the
  ## top of the scrollback for `scrollViewportRow`.
  var b = GhosttyTerminalScrollViewport(tag: cint(tag))
  case tag
  of scrollViewportDelta: b.value.delta = delta
  of scrollViewportRow: b.value.row = row.csize_t
  else: discard
  check ghostty_terminal_scroll_viewport(t.h, b),
    "ghostty_terminal_scroll_viewport"

proc scrollbar*(t: Terminal): tuple[total, offset, len: int] =
  ## Geometry of the scrollable area, in rows.
  var sb: GhosttyTerminalScrollbar
  check ghostty_terminal_get(t.h, terminalDataScrollbar,
    addr sb), "ghostty_terminal_get(SCROLLBAR)"
  (total: int(sb.total), offset: int(sb.offset), len: int(sb.len))

proc altScreen*(t: Terminal): bool =
  ## True while the alternate screen buffer is active (vim, htop, less ...):
  ## there is no scrollback to overview, full-screen apps own the viewport.
  var s: GhosttyTerminalScreen
  check ghostty_terminal_get(t.h, terminalDataActiveScreen,
    addr s), "ghostty_terminal_get(ACTIVE_SCREEN)"
  s == screenAlternate

proc atBottom*(t: Terminal): bool =
  ## True when the viewport shows the active area (end of history).
  let sb = t.scrollbar
  sb.offset + sb.len >= sb.total

proc onWritePty*(t: Terminal, cb: PtyWriteFn) =
  ## Installs (or, with `nil`, removes) the callback that receives data
  ## the terminal wants written back to the PTY.
  if cb == nil:
    ptyCallbacks.del(t.h)
    check ghostty_terminal_set(t.h, terminalOptWritePty, nil),
      "ghostty_terminal_set(WRITE_PTY)"
  else:
    ptyCallbacks[t.h] = cb
    check ghostty_terminal_set(t.h, terminalOptWritePty,
      cast[pointer](cWritePty)), "ghostty_terminal_set(WRITE_PTY)"

proc title*(t: Terminal): string =
  ## The window title set by escape sequences (OSC 0/2); "" when unset.
  ## The returned string is a copy — the library's is borrowed.
  var s: GhosttyString
  check ghostty_terminal_get(t.h, terminalDataTitle, addr s),
    "ghostty_terminal_get(TITLE)"
  result = borrowStr(s)

proc onTitleChanged*(t: Terminal, cb: TitleChangedFn) =
  ## Installs (or, with `nil`, removes) the callback fired when a program
  ## changes the window title with escape sequences (OSC 0/1/2).
  if cb == nil:
    titleCallbacks.del(t.h)
    check ghostty_terminal_set(t.h, terminalOptTitleChanged, nil),
      "ghostty_terminal_set(TITLE_CHANGED)"
  else:
    titleCallbacks[t.h] = cb
    check ghostty_terminal_set(t.h, terminalOptTitleChanged,
      cast[pointer](cTitleChanged)), "ghostty_terminal_set(TITLE_CHANGED)"

proc plainText*(t: Terminal, trim = true): string =
  ## Renders the current screen as plain text through the formatter.
  var fmt: GhosttyFormatter
  check ghostty_formatter_terminal_new(nil, addr fmt, t.h),
    "ghostty_formatter_terminal_new"
  defer: ghostty_formatter_free(fmt)

  var trimmed = trim
  check ghostty_formatter_set(fmt, formatterOptTrim, addr trimmed),
    "ghostty_formatter_set(TRIM)"

  var outPtr: ptr uint8
  var outLen: csize_t
  check ghostty_formatter_format_alloc(fmt, nil, addr outPtr, addr outLen),
    "ghostty_formatter_format_alloc"
  if outLen == 0 or outPtr == nil: return ""
  result = newString(int(outLen))
  copyMem(addr result[0], outPtr, int(outLen))
  ghostty_free(nil, outPtr, outLen)

# ------------------------------------------------------------ RenderState

proc newRenderState*(): RenderState =
  ## Creates the reusable frame-capture objects (state, row iterator,
  ## row cells). Call `update` after every batch of terminal writes.
  new result
  check ghostty_render_state_new(nil, addr result.h), "ghostty_render_state_new"
  check ghostty_render_state_row_iterator_new(nil, addr result.iter),
    "ghostty_render_state_row_iterator_new"
  check ghostty_render_state_row_cells_new(nil, addr result.cells),
    "ghostty_render_state_row_cells_new"

proc update*(rs: RenderState, t: Terminal) =
  ## Captures the terminal state. After drawing the frame, call `clean`.
  check ghostty_render_state_update(rs.h, t.h), "ghostty_render_state_update"
  # Hand out the state's row iterator; a freshly created one is not yet
  # bound to the captured grid dimensions.
  check ghostty_render_state_get(rs.h, renderDataRowIterator, addr rs.iter),
    "ghostty_render_state_get(ROW_ITERATOR)"

proc clean*(rs: RenderState) =
  ## Marks the current frame as drawn so the next `update` only reports
  ## changes (used by `dirtyRows`).
  check ghostty_render_state_clean(rs.h), "ghostty_render_state_clean"


func cellText(buf: ptr GhosttyBuffer): string =
  if buf.len == 0 or buf.data == nil: return ""
  result = newString(int(buf.len))
  if result.len > 0:
    copyMem(addr result[0], buf.data, int(buf.len))

var graphemesStor: seq[uint8]
  ## Scratch buffer for `graphemes`, reused across calls. Paint decodes
  ## every visible cell EVERY frame (thousands of calls); a fresh
  ## newSeq[uint8](64) per cell showed up as ~40% of the frame in profiles.
  ## Single-threaded: only the paint path reads render-state cells.

proc graphemes(cells: GhosttyRenderStateRowCells): string =
  ## Reads the current cell's graphemes into a string, growing the scratch
  ## buffer when the library reports it is too small.
  if graphemesStor.len == 0:
    graphemesStor = newSeq[uint8](64)
  var buf = GhosttyBuffer(data: addr graphemesStor[0],
    cap: graphemesStor.len.csize_t)
  var res = ghostty_render_state_row_cells_get(cells,
    renderCellDataGraphemesUtf8, addr buf)
  if res == ghosttyOutOfSpace:
    graphemesStor = newSeq[uint8](int(buf.len) + 8)
    buf = GhosttyBuffer(data: addr graphemesStor[0],
      cap: graphemesStor.len.csize_t)
    res = ghostty_render_state_row_cells_get(cells,
      renderCellDataGraphemesUtf8, addr buf)
  check res, "row_cells_get(GRAPHEMES_UTF8)"
  if buf.len == 0: return ""
  result = newString(int(buf.len))
  copyMem(addr result[0], buf.data, int(buf.len))

proc readCell*(rs: RenderState): Cell =
  ## Reads the current cell (graphemes + style) from the row-cells
  ## iterator. The STYLE query only reflects cells with a non-default
  ## style id; background-only cells (erase-to-end keeping the current
  ## background, as ncurses apps such as htop rely on) carry their color
  ## in the cell's content tag instead. Query the flattened BG/FG colors
  ## — which resolve content-tag bgs through the palette — and merge any
  ## color the style did not carry.
  var st: GhosttyStyle
  check ghostty_render_state_row_cells_get(rs.cells, renderCellDataStyle,
    addr st), "row_cells_get(STYLE)"
  var bg: GhosttyColorRgb
  if ghostty_render_state_row_cells_get(rs.cells, renderCellDataBgColor,
      addr bg) == ghosttySuccess and
      GhosttyStyleColorTag(st.bgColor.tag) == styleColorNone:
    st.bgColor.tag = uint8(styleColorRgb)
    st.bgColor.value.rgb = bg
  let text = rs.cells.graphemes
  # Blank cells never paint a foreground colour (the cursor is drawn from
  # the render state's cursor query, not per-cell), so skip the FFI call
  # for them — a full screen of text-heavy content still saves on the
  # trailing blank columns of every row.
  var st2 = st
  if text.len > 0:
    var fg: GhosttyColorRgb
    if ghostty_render_state_row_cells_get(rs.cells, renderCellDataFgColor,
        addr fg) == ghosttySuccess and
        GhosttyStyleColorTag(st.fgColor.tag) == styleColorNone:
      st2.fgColor.tag = uint8(styleColorRgb)
      st2.fgColor.value.rgb = fg
  Cell(text: text, style: st2)

iterator rows*(rs: RenderState): tuple[y: uint16, cells: seq[Cell]] =
  ## All rows of the last `update`, in order. Safe to call repeatedly: the
  ## iterator is rewound to the captured rows at the start of each pass.
  check ghostty_render_state_get(rs.h, renderDataRowIterator, addr rs.iter)
  var y = 0'u16
  while ghostty_render_state_row_iterator_next(rs.iter):
    var cells: pointer
    check ghostty_render_state_row_get(rs.iter, renderRowDataCells,
      addr rs.cells), "ghostty_render_state_row_get"
    var row: seq[Cell] = @[]
    while ghostty_render_state_row_cells_next(rs.cells):
      row.add rs.readCell
    yield (y, row)
    inc y

proc rowSelections*(rs: RenderState):
    seq[tuple[y: uint16, x0, x1: uint16]] =
  ## Row-local selection ranges of the last `update` (inclusive columns;
  ## rows that do not intersect the selection are skipped). Empty when
  ## there is no selection.
  check ghostty_render_state_get(rs.h, renderDataRowIterator, addr rs.iter)
  var y = 0'u16
  while ghostty_render_state_row_iterator_next(rs.iter):
    var sel: GhosttyRenderStateRowSelection
    sel.size = sizeof(GhosttyRenderStateRowSelection).csize_t
    let r = ghostty_render_state_row_get(rs.iter, renderRowDataSelection,
      addr sel)
    if r == ghosttySuccess:
      result.add (y, sel.startX, sel.endX)
    inc y

iterator dirtyRows*(rs: RenderState): tuple[y: uint16, cells: seq[Cell]] =
  ## Only the rows that changed since the last `clean`. Safe to call
  ## repeatedly: the iterator is rewound at the start of each pass.
  check ghostty_render_state_get(rs.h, renderDataRowIterator, addr rs.iter)
  var y = 0'u16
  while ghostty_render_state_row_iterator_next_dirty(rs.iter, addr y):
    check ghostty_render_state_row_get(rs.iter, renderRowDataCells,
      addr rs.cells), "ghostty_render_state_row_get"
    var row: seq[Cell] = @[]
    while ghostty_render_state_row_cells_next(rs.cells):
      row.add rs.readCell
    yield (y, row)

proc rgbColor*(c: GhosttyStyleColor, fallback: GhosttyColorRgb): GhosttyColorRgb =
  ## Resolves a style color to RGB; unset colors fall back to `fallback`.
  case GhosttyStyleColorTag(c.tag)
  of styleColorRgb: c.value.rgb
  else: fallback

proc cursorPos*(rs: RenderState): tuple[x, y: int] =
  ## Cursor position in viewport cells (from the last `update`).
  var x, y: cint
  discard ghostty_render_state_get(rs.h, renderDataCursorViewportX, addr x)
  discard ghostty_render_state_get(rs.h, renderDataCursorViewportY, addr y)
  (x: int(x), y: int(y))

proc cursorVisible*(rs: RenderState): bool =
  var v = false
  discard ghostty_render_state_get(rs.h, renderDataCursorVisible, addr v)
  v

proc cursorHasColor*(rs: RenderState): bool =
  ## False when the terminal has no explicit cursor colour: the usual case
  ## for a plain prompt, where the cursor is drawn as an inverted cell in
  ## the foreground colour instead.
  var v = false
  discard ghostty_render_state_get(rs.h, renderDataColorCursorHasValue, addr v)
  v

proc cursorStyle*(rs: RenderState): GhosttyCursorStyle =
  ## The cursor shape the terminal asked for.
  var s = cursorStyleBlock
  discard ghostty_render_state_get(rs.h, renderDataCursorVisualStyle, addr s)
  result = s

proc palette*(rs: RenderState): array[256, GhosttyColorRgb] =
  ## The terminal's active 256-color palette (from the last `update`).
  discard ghostty_render_state_get(rs.h, renderDataColorPalette, addr result)

# ------------------------------------------------------------ KeyEncoder

proc newKeyEncoder*(): KeyEncoder =
  ## Creates the reusable key encoder/event pair for `encode`.
  new result
  check ghostty_key_encoder_new(nil, addr result.h), "ghostty_key_encoder_new"
  check ghostty_key_event_new(nil, addr result.ev), "ghostty_key_event_new"

proc syncFromTerminal*(ke: KeyEncoder, t: Terminal) =
  ## Syncs the encoder options (cursor key mode, Kitty protocol, ...) from
  ## the terminal. Call before every `encode`; mode changes are the shell's
  ## doing and can happen at any time.
  check ghostty_key_encoder_set_from_terminal(ke.h, t.h),
    "ghostty_key_encoder_set_from_terminal"

proc encode*(ke: KeyEncoder, t: Terminal,
             key: GhosttyKey,
             action = keyActionPress,
             mods = 0'u16,
             consumedMods = 0'u16,
             unshifted = 0'u32,
             utf8 = ""): string =
  ## Encodes one key event into the bytes to write to the PTY ("" when the
  ## terminal wants nothing, e.g. a bare modifier press). The encoder
  ## options are synced from `t` first.
  if key == keyUnidentified: return ""
  ke.syncFromTerminal(t)
  check ghostty_key_event_set_key(ke.ev, key), "key_event_set_key"
  check ghostty_key_event_set_action(ke.ev, action), "key_event_set_action"
  check ghostty_key_event_set_mods(ke.ev, mods), "key_event_set_mods"
  check ghostty_key_event_set_consumed_mods(ke.ev, consumedMods),
    "key_event_set_consumed_mods"
  check ghostty_key_event_set_unshifted_codepoint(ke.ev, unshifted),
    "key_event_set_unshifted_codepoint"
  var s: GhosttyString
  if utf8.len > 0:
    s.data = cast[ptr uint8](unsafeAddr utf8[0])
    s.len = utf8.len.csize_t
  check ghostty_key_event_set_utf8(ke.ev, s), "key_event_set_utf8"

  # The encoder grows the buffer itself: ask for the size, then fill.
  # Size query: real event, NULL buffer. Success with 0 written means the
  # event produces no output; out_of_space reports the needed size.
  var need: csize_t
  let q = ghostty_key_encoder_encode(ke.h, ke.ev, nil, 0, addr need)
  if q == ghosttyOutOfSpace:
    if need == 0: return ""
  elif q != ghosttySuccess:
    raise newException(GhosttyError, "ghostty_key_encoder_encode(size): " &
      $int(q))
  else:
    return ""
  if need == 0: return ""
  var stor = newSeq[uint8](need)
  var written: csize_t
  check ghostty_key_encoder_encode(ke.h, ke.ev,
    cast[ptr uint8](addr stor[0]), need, addr written),
    "ghostty_key_encoder_encode"
  if written == 0: return ""
  result = newString(int(written))
  copyMem(addr result[0], addr stor[0], int(written))

proc colors*(rs: RenderState): tuple[fg, bg, cursor: GhosttyColorRgb] =
  ## Default foreground, background and cursor colors.
  result = (GhosttyColorRgb(), GhosttyColorRgb(), GhosttyColorRgb())
  discard ghostty_render_state_get(rs.h, renderDataColorForeground,
    addr result.fg)
  discard ghostty_render_state_get(rs.h, renderDataColorBackground,
    addr result.bg)
  discard ghostty_render_state_get(rs.h, renderDataColorCursor,
    addr result.cursor)
# ----------------------------------------------------------------- selection

type
  SelectionGestureObj = object
    ## Per-terminal mouse-gesture state for text selection: press records
    ## the click anchor, drag produces selection snapshots, release ends
    ## the click sequence. Create with `newSelectionGesture`, drive with
    ## `selectionGesture`, free with `freeSelectionGesture` while the
    ## terminal is still alive.
    g: GhosttySelectionGesture
    evPress, evDrag, evRelease, evDeepPress: GhosttySelectionGestureEvent
  SelectionGesture* = ref SelectionGestureObj

  SelectionKind* = enum
    ## Mirrors GhosttySelectionGestureEventType; only the event kinds the
    ## app uses are listed. The ordinals must match the C enum exactly.
    selPress = 0
    selRelease = 1
    selDrag = 2
    selDeepPress = 4

proc `=destroy`(sg: var SelectionGestureObj) =
  # Safety net; `freeSelectionGesture` should already have run while the
  # terminal was alive. free(g, nil) is documented as safe afterwards.
  for ev in [sg.evPress, sg.evDrag, sg.evRelease, sg.evDeepPress]:
    if ev != nil: ghostty_selection_gesture_event_free(ev)
  sg.evPress = nil
  sg.evDrag = nil
  sg.evRelease = nil
  sg.evDeepPress = nil
  if sg.g != nil:
    ghostty_selection_gesture_free(sg.g, nil)
    sg.g = nil

proc newSelectionGesture*(): SelectionGesture =
  new result
  check ghostty_selection_gesture_new(nil, addr result.g),
    "ghostty_selection_gesture_new"
  check ghostty_selection_gesture_event_new(nil, addr result.evPress,
    cint(selPress)), "gesture_event_new(press)"
  check ghostty_selection_gesture_event_new(nil, addr result.evDrag,
    cint(selDrag)), "gesture_event_new(drag)"
  check ghostty_selection_gesture_event_new(nil, addr result.evRelease,
    cint(selRelease)), "gesture_event_new(release)"
  check ghostty_selection_gesture_event_new(nil, addr result.evDeepPress,
    cint(selDeepPress)), "gesture_event_new(deep_press)"

proc freeSelectionGesture*(sg: SelectionGesture, t: Terminal) =
  ## Frees the gesture and its events while `t` is still alive, so any
  ## tracked refs the gesture owns are released against the terminal.
  if sg.g == nil: return
  if sg.evPress != nil: ghostty_selection_gesture_event_free(sg.evPress)
  if sg.evDrag != nil: ghostty_selection_gesture_event_free(sg.evDrag)
  if sg.evRelease != nil: ghostty_selection_gesture_event_free(sg.evRelease)
  if sg.evDeepPress != nil:
    ghostty_selection_gesture_event_free(sg.evDeepPress)
  sg.evPress = nil
  sg.evDrag = nil
  sg.evRelease = nil
  sg.evDeepPress = nil
  ghostty_selection_gesture_free(sg.g, t.h)
  sg.g = nil

proc mkViewportPoint*(x, y: int): GhosttyPoint =
  ## Viewport-relative point (relative to the top of what is on screen).
  result.tag = pointTagViewport
  result.value.coordinate.x = uint16(x)
  result.value.coordinate.y = uint32(y)

proc gridRef*(t: Terminal, x, y: int): GhosttyGridRef =
  ## Grid reference for the cell at viewport coordinates (column `x`,
  ## row `y`), i.e. relative to what is currently on screen.
  check ghostty_terminal_grid_ref(t.h, mkViewportPoint(x, y), addr result),
    "ghostty_terminal_grid_ref"

proc cellWideLink*(t: Terminal, x, y: int): tuple[wide: bool, hasLink: bool] =
  ## The cell's GHOSTTY_CELL_WIDE (is it a two-column glyph?) and whether
  ## it carries an OSC 8 hyperlink. One C call for both via cell_get_multi.
  var gr = t.gridRef(x, y)
  var cell: uint64 = 0
  check ghostty_grid_ref_cell(addr gr, addr cell), "ghostty_grid_ref_cell"
  var w: cint = 0
  var link = false
  var keys: array[2, cint] = [cellDataWide.cint, cellDataHasHyperlink.cint]
  var vals: array[2, pointer] = [cast[pointer](addr w),
                                 cast[pointer](addr link)]
  var written: csize_t = 0
  check ghostty_cell_get_multi(cell, 2, addr keys[0], addr vals[0],
    addr written), "cell_get_multi(WIDE,HAS_HYPERLINK)"
  (w == 1, link)

proc hyperlinkURI*(t: Terminal, x, y: int): string =
  ## The OSC 8 hyperlink URI of the cell at viewport (x, y); "" if none.
  var gr = t.gridRef(x, y)
  var len: csize_t = 0
  # The size query answers GHOSTTY_OUT_OF_SPACE (with the length) whenever
  # the cell HAS a link; only len 0 means "no hyperlink".
  discard ghostty_grid_ref_hyperlink_uri(addr gr, nil, 0, addr len)
  if len == 0:
    return ""
  var buf = newString(len.int)
  let r = ghostty_grid_ref_hyperlink_uri(addr gr, addr buf[0], len, addr len)
  if r != ghosttySuccess: "" else: buf[0 ..< len.int]

proc setSelection*(t: Terminal, sel: ptr GhosttySelection) =
  ## Installs `sel` as the terminal's active selection (render state marks
  ## the cells). Passing nil clears it.
  check ghostty_terminal_set(t.h, terminalOptSelection, sel),
    "ghostty_terminal_set(SELECTION)"

proc selectionText*(t: Terminal, sel: ptr GhosttySelection): string =
  ## The selection as plain text (trailing whitespace trimmed per line).
  ## `sel` nil formats the whole screen.
  var fmt: GhosttyFormatter
  check ghostty_formatter_terminal_new(nil, addr fmt, t.h),
    "ghostty_formatter_terminal_new"
  defer: ghostty_formatter_free(fmt)
  var emit = formatterFormatPlain
  check ghostty_formatter_set(fmt, formatterOptEmit, addr emit),
    "formatter_set(EMIT)"
  var trim = true
  check ghostty_formatter_set(fmt, formatterOptTrim, addr trim),
    "formatter_set(TRIM)"
  if sel != nil:
    check ghostty_formatter_set(fmt, formatterOptSelection, sel),
      "formatter_set(SELECTION)"
  var buf: ptr uint8
  var len: csize_t = 0
  check ghostty_formatter_format_alloc(fmt, nil, addr buf, addr len),
    "ghostty_formatter_format_alloc"
  defer: ghostty_free(nil, buf, len)
  if len == 0: return ""
  result = newString(int(len))
  copyMem(addr result[0], buf, int(len))

proc selectionGesture*(sg: SelectionGesture, t: Terminal,
                       kind: SelectionKind,
                       x, y: int, px, py: float32,
                       cols = 0, cellW = 0.0'f32,
                       screenH = 0.0'f32,
                       rect = false): tuple[ok: bool,
                       sel: GhosttySelection] =
  ## Applies one gesture event and reports whether it produced a selection.
  ## For `selDrag`, `cols`, `cellW` and `screenH` describe the display
  ## geometry (required by the library for drags); `rect` selects the
  ## rectangle spanned by anchor and pointer instead of a text selection.
  let ev = case kind
           of selPress: sg.evPress
           of selDrag: sg.evDrag
           of selRelease: sg.evRelease
           of selDeepPress: sg.evDeepPress
  # Multi-click counting (double/triple) needs a timestamp and a repeat
  # window on the press events: without them the library only ever sees
  # single clicks (SelectionGesture.zig: a null click time supports single
  # clicks only). 500 ms is ghostty's own click-repeat default; the repeat
  # distance is the cell width, the library's own suggestion.
  if kind in {selPress, selDeepPress}:
    var nowNs = uint64(getMonoTime().ticks())
    check ghostty_selection_gesture_event_set(ev,
      cint(selGestureOptTimeNs), addr nowNs), "event_set(TIME_NS)"
    var interval = uint64(500_000_000)
    check ghostty_selection_gesture_event_set(ev,
      cint(selGestureOptRepeatIntervalNs), addr interval),
      "event_set(REPEAT_INTERVAL)"
    if cellW > 0:
      var dist = cellW.float64
      check ghostty_selection_gesture_event_set(ev,
        cint(selGestureOptRepeatDistance), addr dist),
        "event_set(REPEAT_DISTANCE)"
  if kind == selDeepPress:
    # Deep press events only accept word-boundary codepoints: the selection
    # anchor comes from the press event that precedes it (the library keeps
    # the active click pin). Send the event as-is.
    var sel: GhosttySelection
    let res = ghostty_selection_gesture_event(sg.g, t.h, ev, addr sel)
    if res == ghosttySuccess: return (ok: true, sel: sel)
    if res == ghosttyNoValue: return (ok: false, sel: sel)
    check(res, "ghostty_selection_gesture_event")

  var r = GhosttyGridRef()
  var haveRef = false
  if x >= 0 and y >= 0:
    # A release outside the grid is legal (the library records "pointer did
    # not map to a cell", signalled by a NULL ref value); press/drag callers
    # clamp their coordinates.
    if kind == selRelease:
      haveRef = ghostty_terminal_grid_ref(t.h, mkViewportPoint(x, y),
        addr r) == ghosttySuccess
    else:
      r = t.gridRef(x, y)
      haveRef = true
  check ghostty_selection_gesture_event_set(ev,
    cint(selGestureOptRef),
    (if haveRef: cast[pointer](addr r) else: nil)), "gesture_event_set(REF)"
  var pos = GhosttySurfacePosition(x: cdouble(px), y: cdouble(py))
  discard ghostty_selection_gesture_event_set(ev,
    cint(selGestureOptPosition), addr pos)
  if cols > 0 and cellW > 0.0'f32:
    var geo = GhosttySelectionGestureGeometry(
      columns: uint32(cols), cellWidth: uint32(cellW),
      paddingLeft: 0, screenHeight: uint32(screenH))
    check ghostty_selection_gesture_event_set(ev,
      cint(selGestureOptGeometry), addr geo), "gesture_event_set(GEOMETRY)"
  if kind == selDrag:
    # The rectangle flag is drag-only (press/release reject it).
    var isRect = rect
    check ghostty_selection_gesture_event_set(ev,
      cint(selGestureOptRectangle), addr isRect),
      "gesture_event_set(RECTANGLE)"
  var sel: GhosttySelection
  let res = ghostty_selection_gesture_event(sg.g, t.h, ev, addr sel)
  if res == ghosttySuccess:
    result = (ok: true, sel: sel)
  elif res == ghosttyNoValue:
    result = (ok: false, sel: sel)
  else:
    check(res, "ghostty_selection_gesture_event")

# ------------------------------------------------------------- mouse forward

type
  MouseEncoderObj = object of RootObj
    e*: GhosttyMouseEncoder
    ev*: GhosttyMouseEvent
  MouseEncoder* = ref MouseEncoderObj

proc `=destroy`(me: var MouseEncoderObj) =
  # Safety net; freeMouseEncoder normally runs first while the terminal
  # lives. Freeing a NULL handle is safe, so the fields being nil is fine.
  if me.ev != nil:
    ghostty_mouse_event_free(me.ev)
    me.ev = nil
  if me.e != nil:
    ghostty_mouse_encoder_free(me.e)
    me.e = nil

proc newMouseEncoder*(): MouseEncoder =
  new result
  check ghostty_mouse_event_new(nil, addr result.ev), "mouse_event_new"
  check ghostty_mouse_encoder_new(nil, addr result.e), "mouse_encoder_new"

proc freeMouseEncoder*(me: MouseEncoder) =
  ## Release the C handles. Safe when the fields were never initialised.
  if me == nil: return
  if me.ev != nil:
    ghostty_mouse_event_free(me.ev)
    me.ev = nil
  if me.e != nil:
    ghostty_mouse_encoder_free(me.e)
    me.e = nil

proc mouseToPty*(t: Terminal, me: MouseEncoder, action: GhosttyMouseAction,
    button: GhosttyMouseButton, mods: uint16, x, y: float32,
    screenW, screenH, cellW, cellH: float32,
    trackLastCell = false): string =
  ## Encode one pane mouse event into the escape sequence the shell's mouse
  ## protocol wants. Returns "" when the running app has no mouse tracking
  ## enabled (or the event is suppressed, e.g. a motion repeat in normal
  ## mode), so the caller can fall back to its own mouse behaviour.
  ## Note: the tracking mode is refreshed from the terminal on every call
  ## (the app may enable/disable it at any time), which also resets the
  ## encoder's motion dedup state, so `trackLastCell` is off by default.
  check ghostty_mouse_encoder_set_from_terminal(me.e, t.h),
    "mouse_encoder_set_from_terminal"
  var size = GhosttyMouseEncoderSize()
  size.size = sizeof(GhosttyMouseEncoderSize).csize_t
  size.screenWidth = uint32(max(1.0'f32, screenW))
  size.screenHeight = uint32(max(1.0'f32, screenH))
  size.cellWidth = uint32(max(1.0'f32, cellW))
  size.cellHeight = uint32(max(1.0'f32, cellH))
  size.paddingLeft = 0
  check ghostty_mouse_encoder_set(me.e, mouseEncoderOptSize, addr size),
    "mouse_encoder_set(SIZE)"
  var track = trackLastCell
  check ghostty_mouse_encoder_set(me.e, mouseEncoderOptTrackLastCell,
    addr track), "mouse_encoder_set(TRACK_LAST_CELL)"
  var anyDown = action == mouseActionPress
  check ghostty_mouse_encoder_set(me.e, mouseEncoderOptAnyButtonPressed,
    addr anyDown), "mouse_encoder_set(ANY_BUTTON_PRESSED)"

  check ghostty_mouse_event_set_action(me.ev, action), "mouse_set_action"
  if button != mouseButtonUnknown:
    check ghostty_mouse_event_set_button(me.ev, button), "mouse_set_button"
  else:
    # Bare motion (hover): the event handle is reused, so a button left
    # over from an earlier press would otherwise ride along.
    check ghostty_mouse_event_clear_button(me.ev), "mouse_clear_button"
  check ghostty_mouse_event_set_mods(me.ev, mods), "mouse_set_mods"
  var pos = GhosttyMousePosition(x: cfloat(x), y: cfloat(y))
  check ghostty_mouse_event_set_position(me.ev, pos),
    "mouse_set_position"

  var buf = newString(128)
  var written = 0.csize_t
  let res = ghostty_mouse_encoder_encode(me.e, me.ev, addr buf[0],
    buf.len.csize_t, addr written)
  if res != ghosttySuccess:
    raise newException(GhosttyError,
      "mouse_encoder_encode failed with code " & $res)
  result = buf[0 ..< written.int]

var gDefaultPalette: Option[array[256, GhosttyColorRgb]]

proc defaultPalette*(): array[256, GhosttyColorRgb] =
  ## The library's built-in palette, snapshotted once via a throwaway
  ## terminal so themes can override parts of it (e.g. the 16 ANSI colours)
  ## while keeping the 256-colour ramp.
  if gDefaultPalette.isNone:
    let t = newTerminal(1, 1)
    let rs = newRenderState()
    rs.update(t)
    gDefaultPalette = some(rs.palette())
  result = gDefaultPalette.get
