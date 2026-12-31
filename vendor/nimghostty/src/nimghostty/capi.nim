## Raw C bindings for [libghostty-vt](https://ghostty.org) — the portable
## terminal emulation library from the Ghostty project.
##
## These bindings map the subset of the libghostty-vt C ABI (include/ghostty/vt.h)
## that a terminal application needs: terminal creation, VT writes, the
## formatter and the incremental render state. Layouts were transcribed from
## the headers; the C headers are NOT included, so keep field order/sizes in
## sync when updating the ghostty checkout.
##
## The library is located via the `GHOSTTY_ROOT` environment variable, else
## assumed to be the sibling directory `../ghostty` of this package, with a
## `zig build -Demit-lib-vt` output in `$GHOSTTY_ROOT/zig-out/lib`.
## Define `-d:nimghosttyShared` to link the shared library instead of the
## static one.

import std/os

const
  ghosttyEnvRoot* = getEnv("GHOSTTY_ROOT", "")
  ## Root of the ghostty checkout (the directory containing build.zig).

  ghosttyRoot* =
    if ghosttyEnvRoot.len > 0: ghosttyEnvRoot
    else: currentSourcePath().parentDir.parentDir.parentDir.parentDir / "ghostty"
    ## Where libghostty-vt is built from.

  ghosttyLibDir* = ghosttyRoot / "zig-out" / "lib"

when defined(windows):
  {.passL: "-L" & ghosttyLibDir.}
  when defined(nimghosttyShared):
    {.passL: "-l:ghostty-vt.dll".}
  else:
    {.passL: "-l:ghostty-vt-static.lib".}
else:
  {.passL: "-L" & ghosttyLibDir.}
  when defined(nimghosttyShared):
    when defined(macosx):
      {.passL: "-l:libghostty-vt.dylib -Wl,-rpath," & ghosttyLibDir.}
    else:
      {.passL: "-l:libghostty-vt.so.1 -Wl,-rpath," & ghosttyLibDir.}
  else:
    {.passL: "-l:libghostty-vt.a".}

# --------------------------------------------------------------- result codes

type GhosttyResult* = cint
## Return code of libghostty-vt calls. 0 is success, every error is negative.

const
  ghosttySuccess* = 0'i32
  ghosttyOutOfMemory* = -1'i32
  ghosttyInvalidValue* = -2'i32
  ghosttyOutOfSpace* = -3'i32
  ghosttyNoValue* = -4'i32
  ghosttyIoError* = -5'i32
  ghosttyLimitExceeded* = -6'i32
  ghosttyRejected* = -7'i32
  ghosttyUnsupported* = -8'i32

# ------------------------------------------------------------------- handles

type
  GhosttyTerminalImpl {.incompleteStruct.} = object
  GhosttyTerminal* = ptr GhosttyTerminalImpl

  GhosttyFormatterImpl {.incompleteStruct.} = object
  GhosttyFormatter* = ptr GhosttyFormatterImpl

  GhosttyRenderStateImpl {.incompleteStruct.} = object
  GhosttyRenderState* = ptr GhosttyRenderStateImpl

  GhosttyRenderStateRowIteratorImpl {.incompleteStruct.} = object
  GhosttyRenderStateRowIterator* = ptr GhosttyRenderStateRowIteratorImpl

  GhosttyRenderStateRowCellsImpl {.incompleteStruct.} = object
  GhosttyRenderStateRowCells* = ptr GhosttyRenderStateRowCellsImpl

  GhosttyKeyEncoderImpl {.incompleteStruct.} = object
  GhosttyKeyEncoder* = ptr GhosttyKeyEncoderImpl

  GhosttyKeyEventImpl {.incompleteStruct.} = object
  GhosttyKeyEvent* = ptr GhosttyKeyEventImpl

# ------------------------------------------------------------------- structs

type
  GhosttyColorRgb* {.bycopy.} = object
    ## RGB color value (uint8_t r, g, b).
    r*, g*, b*: uint8

  GhosttyStyleColorValue* {.bycopy, union.} = object
    ## Color data of a GhosttyStyleColor; which field is valid depends on
    ## the containing color's tag.
    palette*: uint8         ## GhosttyColorPaletteIndex (uint8) when tag == palette
    rgb*: GhosttyColorRgb   ## valid when tag == rgb

  GhosttyStyleColor* {.bycopy.} = object
    ## A style color: unset, a palette index or a direct RGB value.
    tag*: uint8             ## one of GhosttyStyleColorTag
    value*: GhosttyStyleColorValue

  GhosttyStyle* {.bycopy.} = object
    ## Fixed 16-byte cell style. See GHOSTTY_STYLE_FLAG_* for `flags`.
    fgColor*: GhosttyStyleColor
    bgColor*: GhosttyStyleColor
    underlineColor*: GhosttyStyleColor
    flags*: uint16
    reserved*: uint16

  GhosttyBuffer* {.bycopy.} = object
    ## Caller-provided byte buffer. On ghosttyOutOfSpace `len` holds the
    ## required capacity.
    data*: ptr uint8        ## C field is named `ptr`
    cap*, len*: csize_t

  GhosttyString* {.bycopy.} = object
    ## Borrowed byte string (pointer + length); ghostty/vt/types.h. Built
    ## in Nim and passed by value, so only the layout has to match the C
    ## struct (whose field is named `ptr`).
    data*: ptr uint8
    len*: csize_t

const
  styleFlagBold* = 1'u16
  styleFlagItalic* = 1'u16 shl 1
  styleFlagFaint* = 1'u16 shl 2
  styleFlagBlink* = 1'u16 shl 3
  styleFlagInverse* = 1'u16 shl 4
  styleFlagInvisible* = 1'u16 shl 5
  styleFlagStrikethrough* = 1'u16 shl 6
  styleFlagOverline* = 1'u16 shl 7

# --------------------------------------------------------------------- enums

type
  GhosttyStyleColorTag* {.size: sizeof(cint).} = enum
    styleColorNone = 0
    styleColorPalette = 1
    styleColorRgb = 2

  GhosttyFormatterFormat* {.size: sizeof(cint).} = enum
    formatterFormatPlain = 0
    formatterFormatVt = 1
    formatterFormatHtml = 2

  GhosttyFormatterOption* {.size: sizeof(cint).} = enum
    formatterOptEmit = 1      ## value: GhosttyFormatterFormat
    formatterOptUnwrap = 2    ## value: bool
    formatterOptTrim = 3      ## value: bool
    formatterOptSelection = 4 ## value: GhosttySelection (whole screen if unset)

  # Only the values this wrapper uses are listed. Backed by int (cint).
  GhosttyRenderStateData* {.size: sizeof(cint).} = enum
    renderDataRowIterator = 4
    renderDataColorBackground = 5
    renderDataColorForeground = 6
    renderDataColorCursor = 7
    renderDataColorCursorHasValue = 8
    renderDataColorPalette = 9
    renderDataCursorVisualStyle = 10
    renderDataCursorVisible = 11
    renderDataCursorBlinking = 12
    renderDataCursorViewportX = 15
    renderDataCursorViewportY = 16

  GhosttyRenderStateRowData* {.size: sizeof(cint).} = enum
    renderRowDataCells = 3
    renderRowDataSelection = 4 ## GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION

  # ghostty/vt/render.h: sized struct for renderRowDataSelection. Set size
  # before querying; NO_VALUE when the row does not intersect the selection.
  GhosttyRenderStateRowSelection* {.bycopy.} = object
    size*: csize_t
    startX*: uint16   ## C: start_x, inclusive column
    endX*: uint16     ## C: end_x, inclusive column

  GhosttyRenderStateRowCellsData* {.size: sizeof(cint).} = enum
    renderCellDataStyle = 2
    renderCellDataBgColor = 5 ## GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR
    renderCellDataFgColor = 6 ## GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR
    renderCellDataGraphemesUtf8 = 9

  # ghostty/vt/types.h (GHOSTTY_CURSOR_STYLE_*).
  GhosttyCursorStyle* {.size: sizeof(cint).} = enum
    cursorStyleBar = 0
    cursorStyleBlock = 1
    cursorStyleUnderline = 2
    cursorStyleBlockHollow = 3

  # ghostty/vt/key/event.h. Only the values this wrapper uses are listed;
  # the C enum is backed by int.
  GhosttyKeyAction* {.size: sizeof(cint).} = enum
    keyActionRelease = 0
    keyActionPress = 1
    keyActionRepeat = 2

  GhosttyKey* {.size: sizeof(cint).} = enum
    keyUnidentified = 0
    keyBackquote = 1
    keyBackslash = 2
    keyBracketLeft = 3
    keyBracketRight = 4
    keyComma = 5
    keyDigit0 = 6
    keyDigit1 = 7
    keyDigit2 = 8
    keyDigit3 = 9
    keyDigit4 = 10
    keyDigit5 = 11
    keyDigit6 = 12
    keyDigit7 = 13
    keyDigit8 = 14
    keyDigit9 = 15
    keyEqual = 16
    keyIntlBackslash = 17
    keyIntlRo = 18
    keyIntlYen = 19
    keyA = 20
    keyB = 21
    keyC = 22
    keyD = 23
    keyE = 24
    keyF = 25
    keyG = 26
    keyH = 27
    keyI = 28
    keyJ = 29
    keyK = 30
    keyL = 31
    keyM = 32
    keyN = 33
    keyO = 34
    keyP = 35
    keyQ = 36
    keyR = 37
    keyS = 38
    keyT = 39
    keyU = 40
    keyV = 41
    keyW = 42
    keyX = 43
    keyY = 44
    keyZ = 45
    keyMinus = 46
    keyPeriod = 47
    keyQuote = 48
    keySemicolon = 49
    keySlash = 50
    keyAltLeft = 51
    keyAltRight = 52
    keyBackspace = 53
    keyCapsLock = 54
    keyContextMenu = 55
    keyControlLeft = 56
    keyControlRight = 57
    keyEnter = 58
    keyMetaLeft = 59
    keyMetaRight = 60
    keyShiftLeft = 61
    keyShiftRight = 62
    keySpace = 63
    keyTab = 64
    keyConvert = 65
    keyKanaMode = 66
    keyNonConvert = 67
    keyDelete = 68
    keyEnd = 69
    keyHelp = 70
    keyHome = 71
    keyInsert = 72
    keyPageDown = 73
    keyPageUp = 74
    keyArrowDown = 75
    keyArrowLeft = 76
    keyArrowRight = 77
    keyArrowUp = 78
    keyNumpad0 = 80
    keyNumpad1 = 81
    keyNumpad2 = 82
    keyNumpad3 = 83
    keyNumpad4 = 84
    keyNumpad5 = 85
    keyNumpad6 = 86
    keyNumpad7 = 87
    keyNumpad8 = 88
    keyNumpad9 = 89
    keyNumpadAdd = 90
    keyNumpadDecimal = 95
    keyNumpadDivide = 96
    keyNumpadEnter = 97
    keyNumpadEqual = 98
    keyNumpadMultiply = 102
    keyNumpadSubtract = 109
    keyEscape = 120
    keyF1 = 121
    keyF2 = 122
    keyF3 = 123
    keyF4 = 124
    keyF5 = 125
    keyF6 = 126
    keyF7 = 127
    keyF8 = 128
    keyF9 = 129
    keyF10 = 130
    keyF11 = 131
    keyF12 = 132
    keyF13 = 133
    keyF14 = 134
    keyF15 = 135
    keyPrintScreen = 148
    keyScrollLock = 149
    keyPause = 150

const
  # GHOSTTY_MODS_* (ghostty/vt/key/event.h): a uint16 bitmask.
  modsShift* = 1'u16
  modsCtrl* = 1'u16 shl 1
  modsAlt* = 1'u16 shl 2
  modsSuper* = 1'u16 shl 3
  modsCapsLock* = 1'u16 shl 4
  modsNumLock* = 1'u16 shl 5

const
  terminalOptUserdata* = 1 ## GHOSTTY_TERMINAL_OPT_USERDATA
  terminalOptWritePty* = 2 ## GHOSTTY_TERMINAL_OPT_WRITE_PTY
  terminalOptTitleChanged* = 6 ## GHOSTTY_TERMINAL_OPT_TITLE_CHANGED
  terminalDataTitle* = 12 ## GHOSTTY_TERMINAL_DATA_TITLE
  terminalOptColorForeground* = 12 ## GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND
  terminalOptColorBackground* = 13 ## GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND
  terminalOptColorPalette* = 15 ## GHOSTTY_TERMINAL_OPT_COLOR_PALETTE

type
  GhosttyTerminalWritePtyFn* = proc(terminal: GhosttyTerminal,
                                    userdata: pointer,
                                    data: ptr uint8,
                                    len: csize_t) {.cdecl.}
  # The title callback carries no string: read it back inside the callback
  # with ghostty_terminal_get(terminal, terminalDataTitle, ...).
  GhosttyTerminalTitleChangedFn* = proc(terminal: GhosttyTerminal,
                                        userdata: pointer) {.cdecl.}

# ---------------------------------------------------------------- functions

proc ghostty_terminal_new*(allocator: pointer,
                           terminal: ptr GhosttyTerminal,
                           cols: uint16,
                           rows: uint16): GhosttyResult {.importc.}

proc ghostty_terminal_free*(terminal: GhosttyTerminal) {.importc.}

proc ghostty_terminal_reset*(terminal: GhosttyTerminal) {.importc.}

proc ghostty_terminal_resize*(terminal: GhosttyTerminal,
                              cols: uint16,
                              rows: uint16,
                              cellWidthPx: uint32,
                              cellHeightPx: uint32): GhosttyResult {.importc.}

proc ghostty_terminal_set*(terminal: GhosttyTerminal,
                           option: cint,
                           value: pointer): GhosttyResult {.importc.}

proc ghostty_terminal_vt_write*(terminal: GhosttyTerminal,
                                data: ptr uint8,
                                len: csize_t) {.importc.}

proc ghostty_free*(allocator: pointer, buf: ptr uint8, len: csize_t) {.importc.}

proc ghostty_formatter_terminal_new*(allocator: pointer,
                                     formatter: ptr GhosttyFormatter,
                                     terminal: GhosttyTerminal): GhosttyResult {.importc.}

proc ghostty_formatter_set*(formatter: GhosttyFormatter,
                            option: GhosttyFormatterOption,
                            value: pointer): GhosttyResult {.importc.}

proc ghostty_formatter_format_alloc*(formatter: GhosttyFormatter,
                                     allocator: pointer,
                                     outPtr: ptr ptr uint8,
                                     outLen: ptr csize_t): GhosttyResult {.importc.}

proc ghostty_formatter_free*(formatter: GhosttyFormatter) {.importc.}

proc ghostty_render_state_new*(allocator: pointer,
                               state: ptr GhosttyRenderState): GhosttyResult {.importc.}

proc ghostty_render_state_free*(renderState: GhosttyRenderState) {.importc.}

proc ghostty_render_state_update*(renderState: GhosttyRenderState,
                                  terminal: GhosttyTerminal): GhosttyResult {.importc.}

proc ghostty_render_state_clean*(renderState: GhosttyRenderState): GhosttyResult {.importc.}

proc ghostty_render_state_get*(renderState: GhosttyRenderState,
                               data: GhosttyRenderStateData,
                               outVal: pointer): GhosttyResult {.importc.}

# ---------------------------------------------------------------- viewport

const
  terminalOptScrollbackMaxBytes* = 28 ## GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES
  terminalOptScrollbackMaxLines* = 29 ## GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES
  terminalDataScrollbar* = 9 ## GHOSTTY_TERMINAL_DATA_SCROLLBAR
  terminalDataActiveScreen* = 6 ## GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN

type
  GhosttyTerminalScrollbar* {.bycopy.} = object
    total*: culonglong
    offset*: culonglong
    len*: culonglong

  GhosttyTerminalScreen* {.size: sizeof(cint).} = enum
    screenPrimary = 0     ## GHOSTTY_TERMINAL_SCREEN_PRIMARY
    screenAlternate = 1   ## GHOSTTY_TERMINAL_SCREEN_ALTERNATE

  GhosttyTerminalScrollViewportTag* {.size: sizeof(cint).} = enum
    scrollViewportTop = 0
    scrollViewportBottom = 1
    scrollViewportDelta = 2
    scrollViewportRow = 3

  GhosttyTerminalScrollViewportValue* {.union.} = object
    delta*: int64
    row*: csize_t
    # The C union also declares `uint64 _padding[2]`, which makes it 16
    # bytes wide; mirror that so the enclosing struct matches the ABI
    # (a too-small struct is passed with a truncated tail and the library
    # reads garbage).
    padding2*: array[2, culonglong]

  GhosttyTerminalScrollViewport* {.bycopy.} = object
    tag*: cint
    value*: GhosttyTerminalScrollViewportValue

proc ghostty_terminal_scroll_viewport*(terminal: GhosttyTerminal,
                                       behavior: GhosttyTerminalScrollViewport): GhosttyResult {.importc.}

proc ghostty_terminal_get*(terminal: GhosttyTerminal,
                           data: cint,
                           outVal: pointer): GhosttyResult {.importc.}

proc ghostty_render_state_row_iterator_new*(allocator: pointer,
                                            outVal: ptr GhosttyRenderStateRowIterator): GhosttyResult {.importc.}

proc ghostty_render_state_row_iterator_free*(rowIter: GhosttyRenderStateRowIterator) {.importc.}

proc ghostty_render_state_row_iterator_next*(rowIter: GhosttyRenderStateRowIterator): bool {.importc.}

proc ghostty_render_state_row_iterator_next_dirty*(rowIter: GhosttyRenderStateRowIterator,
                                                   outY: ptr uint16): bool {.importc.}

proc ghostty_render_state_row_get*(rowIter: GhosttyRenderStateRowIterator,
                                   data: GhosttyRenderStateRowData,
                                   outVal: pointer): GhosttyResult {.importc.}

proc ghostty_render_state_row_cells_new*(allocator: pointer,
                                         outVal: ptr GhosttyRenderStateRowCells): GhosttyResult {.importc.}

proc ghostty_render_state_row_cells_next*(rowCells: GhosttyRenderStateRowCells): bool {.importc.}

proc ghostty_render_state_row_cells_get*(rowCells: GhosttyRenderStateRowCells,
                                         data: GhosttyRenderStateRowCellsData,
                                         outVal: pointer): GhosttyResult {.importc.}

proc ghostty_render_state_row_cells_free*(rowCells: GhosttyRenderStateRowCells) {.importc.}

# ------------------------------------------------- key encoding (key/*.h)

proc ghostty_key_encoder_new*(allocator: pointer,
                              encoder: ptr GhosttyKeyEncoder): GhosttyResult {.importc.}

proc ghostty_key_encoder_free*(encoder: GhosttyKeyEncoder) {.importc.}

proc ghostty_key_encoder_set_from_terminal*(encoder: GhosttyKeyEncoder,
                                            terminal: GhosttyTerminal): GhosttyResult {.importc.}

proc ghostty_key_encoder_encode*(encoder: GhosttyKeyEncoder,
                                 event: GhosttyKeyEvent,
                                 buf: ptr uint8,
                                 bufLen: csize_t,
                                 outWritten: ptr csize_t): GhosttyResult {.importc.}

proc ghostty_key_event_new*(allocator: pointer,
                            event: ptr GhosttyKeyEvent): GhosttyResult {.importc.}

proc ghostty_key_event_free*(event: GhosttyKeyEvent) {.importc.}

proc ghostty_key_event_set_key*(event: GhosttyKeyEvent,
                                key: GhosttyKey): GhosttyResult {.importc.}

proc ghostty_key_event_set_action*(event: GhosttyKeyEvent,
                                   action: GhosttyKeyAction): GhosttyResult {.importc.}

proc ghostty_key_event_set_mods*(event: GhosttyKeyEvent,
                                 mods: uint16): GhosttyResult {.importc.}

proc ghostty_key_event_set_consumed_mods*(event: GhosttyKeyEvent,
                                          consumedMods: uint16): GhosttyResult {.importc.}

proc ghostty_key_event_set_unshifted_codepoint*(event: GhosttyKeyEvent,
                                                codepoint: uint32): GhosttyResult {.importc.}

proc ghostty_key_event_set_utf8*(event: GhosttyKeyEvent,
                                 utf8: GhosttyString): GhosttyResult {.importc.}
# ----------------------------------------------------------------- selection

const
  terminalOptSelection* = 22 ## GHOSTTY_TERMINAL_OPT_SELECTION
  ## value: GhosttySelection*. The terminal copies the selection into
  ## terminal-owned tracked state; NULL clears it.

type
  # ghostty/vt/point.h
  GhosttyPointTag* {.size: sizeof(cint).} = enum
    pointTagActive = 0
    pointTagViewport = 1 ## visible viewport; y is relative to the view top
    pointTagScreen = 2
    pointTagHistory = 3

  GhosttyPointCoordinate* {.bycopy.} = object
    x*: uint16     ## column
    y*: uint32     ## row (may exceed the page size for screen/history tags)

  GhosttyPointValue* {.bycopy, union.} = object
    coordinate*: GhosttyPointCoordinate
    pad2*: array[2, culonglong] ## C field is named `_padding`; unions overlap

  GhosttyPoint* {.bycopy.} = object
    tag*: GhosttyPointTag
    value*: GhosttyPointValue

  # ghostty/vt/grid_ref.h (16 bytes on 64-bit)
  GhosttyGridRef* {.bycopy.} = object
    node*: pointer  ## opaque page storage; do not dereference
    x*, y*: uint16  ## cell column/row within the page

  # ghostty/vt/selection.h (40 bytes on 64-bit)
  GhosttySelection* {.bycopy.} = object
    start*: GhosttyGridRef
    `end`*: GhosttyGridRef
    rectangle*: bool

  # ghostty/vt/types.h
  GhosttySurfacePosition* {.bycopy.} = object
    x*, y*: cdouble ## pointer position in surface pixels

  GhosttySelectionGestureImpl {.incompleteStruct.} = object
  GhosttySelectionGesture* = ptr GhosttySelectionGestureImpl

  GhosttySelectionGestureEventImpl {.incompleteStruct.} = object
  GhosttySelectionGestureEvent* = ptr GhosttySelectionGestureEventImpl

  GhosttySelectionGestureGeometry* {.bycopy.} = object
    columns*: uint32
    cellWidth*: uint32    ## C: cell_width, surface pixels (non-zero)
    paddingLeft*: uint32  ## C: padding_left
    screenHeight*: uint32 ## C: screen_height (non-zero)

  GhosttySelectionGestureEventType* {.size: sizeof(cint).} = enum
    selGesturePress = 0
    selGestureRelease = 1
    selGestureDrag = 2
    selGestureAutoscrollTick = 3
    selGestureDeepPress = 4

  GhosttySelectionGestureEventOption* {.size: sizeof(cint).} = enum
    selGestureOptRef = 1            ## GhosttyGridRef*, required for press/drag
    selGestureOptPosition = 2       ## GhosttySurfacePosition*
    selGestureOptRepeatDistance = 3 ## double*
    selGestureOptTimeNs = 4         ## uint64_t*
    selGestureOptRepeatIntervalNs = 5 ## uint64_t*
    selGestureOptWordBoundaries = 6 ## GhosttyCodepoints*
    selGestureOptBehaviors = 7      ## GhosttySelectionGestureBehaviors*
    selGestureOptRectangle = 8      ## bool*
    selGestureOptGeometry = 9       ## geometry*, required for drag
    selGestureOptViewport = 10      ## GhosttyPointCoordinate*, autoscroll

  GhosttySelectionGestureData* {.size: sizeof(cint).} = enum
    selGestureDataInvalid = 0
    selGestureDataClickCount = 1    ## uint8_t*
    selGestureDataDragged = 2       ## bool*
    selGestureDataAutoscroll = 3    ## GhosttySelectionGestureAutoscroll*
    selGestureDataBehavior = 4      ## GhosttySelectionGestureBehavior*
    selGestureDataAnchor = 5        ## GhosttyGridRef*

proc ghostty_terminal_grid_ref*(terminal: GhosttyTerminal,
                                point: GhosttyPoint,
                                outRef: ptr GhosttyGridRef): GhosttyResult {.importc.}

proc ghostty_grid_ref_cell*(gref: ptr GhosttyGridRef,
                            outCell: ptr uint64): GhosttyResult {.importc.}

proc ghostty_grid_ref_row*(gref: ptr GhosttyGridRef,
                           outRow: ptr uint64): GhosttyResult {.importc.}

proc ghostty_grid_ref_style*(gref: ptr GhosttyGridRef,
    outStyle: ptr GhosttyStyle): GhosttyResult {.importc.}

## ghostty/vt/screen.h: GHOSTTY_CELL_DATA_* keys for ghostty_cell_get.
const
  cellDataCodepoint* = 1'i32       ## output: uint32 (0 when empty)
  cellDataWide* = 3'i32            ## output: cint holding a GhosttyCellWide
  cellDataHasText* = 4'i32         ## output: bool
  cellDataHasHyperlink* = 7'i32    ## output: bool

## ghostty/vt/screen.h: GHOSTTY_ROW_DATA_* keys for ghostty_row_get.
const
  rowDataWrap* = 1'i32             ## output: bool (soft-wrapped)
    ## NOTE: rowDataGrapheme (3) exists but answers false for every row in
    ## this build — do not use it to detect content; use per-cell HAS_TEXT.
  rowDataStyled* = 4'i32           ## output: bool (may false-positive)
  rowDataSemanticPrompt* = 6'i32   ## output: cint (0 none, 1 prompt,
    ## 2 continuation)

proc ghostty_row_get*(row: uint64, data: cint,
                      outValue: pointer): GhosttyResult {.importc.}

proc ghostty_cell_get*(cell: uint64, data: cint,
                       outValue: pointer): GhosttyResult {.importc.}

proc ghostty_cell_get_multi*(cell: uint64, count: csize_t, keys: ptr cint,
    values: ptr pointer, outWritten: ptr csize_t): GhosttyResult {.importc.}

## ghostty_grid_ref_hyperlink_uri: pass buf=nil to learn the URI length,
## then allocate and call again. No hyperlink: GHOSTTY_SUCCESS, len 0.
proc ghostty_grid_ref_hyperlink_uri*(gref: ptr GhosttyGridRef, buf: pointer,
    bufLen: csize_t, outWritten: ptr csize_t): GhosttyResult {.importc.}

proc ghostty_selection_gesture_new*(allocator: pointer,
                                    outGesture: ptr GhosttySelectionGesture): GhosttyResult {.importc.}

proc ghostty_selection_gesture_free*(gesture: GhosttySelectionGesture,
                                     terminal: GhosttyTerminal) {.importc.}

proc ghostty_selection_gesture_reset*(gesture: GhosttySelectionGesture,
                                      terminal: GhosttyTerminal) {.importc.}

proc ghostty_selection_gesture_event_new*(
    allocator: pointer,
    outEvent: ptr GhosttySelectionGestureEvent,
    eventType: cint): GhosttyResult {.importc.}

proc ghostty_selection_gesture_event_free*(
    event: GhosttySelectionGestureEvent) {.importc.}

proc ghostty_selection_gesture_event_set*(
    event: GhosttySelectionGestureEvent,
    option: cint,
    value: pointer): GhosttyResult {.importc.}

proc ghostty_selection_gesture_event*(
    gesture: GhosttySelectionGesture,
    terminal: GhosttyTerminal,
    event: GhosttySelectionGestureEvent,
    outSelection: ptr GhosttySelection): GhosttyResult {.importc.}

proc ghostty_selection_gesture_get*(
    gesture: GhosttySelectionGesture,
    terminal: GhosttyTerminal,
    data: cint,
    value: pointer): GhosttyResult {.importc.}

# ------------------------------------------------------------- mouse events
# ghostty/vt/mouse/event.h and mouse/encoder.h: forward pane mouse events
# to the shell when the running app enabled mouse tracking.

type
  GhosttyMouseAction* {.size: sizeof(cint).} = enum
    mouseActionPress = 0
    mouseActionRelease = 1
    mouseActionMotion = 2

  GhosttyMouseButton* {.size: sizeof(cint).} = enum
    mouseButtonUnknown = 0
    mouseButtonLeft = 1
    mouseButtonRight = 2
    mouseButtonMiddle = 3
    mouseButtonFour = 4   # wheel up in the apps' convention
    mouseButtonFive = 5   # wheel down
    mouseButtonSix = 6
    mouseButtonSeven = 7
    mouseButtonEight = 8

  # ghostty/vt/mouse/event.h: surface-space position in pixels.
  GhosttyMousePosition* {.bycopy.} = object
    x*: cfloat
    y*: cfloat

  # Opaque C handles, same incompleteStruct pattern as the other handles.
  GhosttyMouseEventImpl {.incompleteStruct.} = object
  GhosttyMouseEvent* = ptr GhosttyMouseEventImpl

  GhosttyMouseEncoderImpl {.incompleteStruct.} = object
  GhosttyMouseEncoder* = ptr GhosttyMouseEncoderImpl

  # ghostty/vt/mouse/encoder.h: tracking modes the encoder can emit.
  GhosttyMouseTrackingMode* {.size: sizeof(cint).} = enum
    mouseTrackingNone = 0
    mouseTrackingX10 = 1
    mouseTrackingNormal = 2
    mouseTrackingButton = 3
    mouseTrackingAny = 4

  # ghostty/vt/mouse/encoder.h: sized struct; set size before OPT_SIZE.
  GhosttyMouseEncoderSize* {.bycopy.} = object
    size*: csize_t
    screenWidth*: uint32   ## C: screen_width, full width in pixels
    screenHeight*: uint32  ## C: screen_height
    cellWidth*: uint32     ## C: cell_width, must be non-zero
    cellHeight*: uint32    ## C: cell_height, must be non-zero
    paddingTop*: uint32    ## C: padding_top
    paddingBottom*: uint32 ## C: padding_bottom
    paddingRight*: uint32  ## C: padding_right
    paddingLeft*: uint32   ## C: padding_left

  GhosttyMouseEncoderOption* {.size: sizeof(cint).} = enum
    mouseEncoderOptEvent = 1   ## GhosttyMouseTrackingMode*
    mouseEncoderOptFormat = 2  ## GhosttyMouseFormat* (X10=0..SGR_PIXELS=4)
    mouseEncoderOptSize = 3    ## GhosttyMouseEncoderSize*
    mouseEncoderOptAnyButtonPressed = 4 ## bool*
    mouseEncoderOptTrackLastCell = 5    ## bool*

proc ghostty_mouse_event_new*(allocator: pointer,
    event: ptr GhosttyMouseEvent): GhosttyResult {.
    importc: "ghostty_mouse_event_new".}
proc ghostty_mouse_event_free*(event: GhosttyMouseEvent) {.
    importc: "ghostty_mouse_event_free".}
proc ghostty_mouse_event_set_action*(event: GhosttyMouseEvent,
    action: GhosttyMouseAction): GhosttyResult {.
    importc: "ghostty_mouse_event_set_action".}
proc ghostty_mouse_event_set_button*(event: GhosttyMouseEvent,
    button: GhosttyMouseButton): GhosttyResult {.
    importc: "ghostty_mouse_event_set_button".}
proc ghostty_mouse_event_set_mods*(event: GhosttyMouseEvent,
    mods: uint16): GhosttyResult {.importc: "ghostty_mouse_event_set_mods".}
proc ghostty_mouse_event_set_position*(event: GhosttyMouseEvent,
    pos: GhosttyMousePosition): GhosttyResult {.
    importc: "ghostty_mouse_event_set_position".}

proc ghostty_mouse_encoder_new*(allocator: pointer,
    encoder: ptr GhosttyMouseEncoder): GhosttyResult {.
    importc: "ghostty_mouse_encoder_new".}
proc ghostty_mouse_encoder_free*(encoder: GhosttyMouseEncoder) {.
    importc: "ghostty_mouse_encoder_free".}
proc ghostty_mouse_encoder_set*(encoder: GhosttyMouseEncoder,
    option: GhosttyMouseEncoderOption, value: pointer): GhosttyResult {.
    importc: "ghostty_mouse_encoder_set".}
proc ghostty_mouse_encoder_set_from_terminal*(encoder: GhosttyMouseEncoder,
    terminal: GhosttyTerminal): GhosttyResult {.
    importc: "ghostty_mouse_encoder_set_from_terminal".}
proc ghostty_mouse_encoder_encode*(encoder: GhosttyMouseEncoder,
    event: GhosttyMouseEvent, buf: pointer, bufLen: csize_t,
    outWritten: ptr csize_t): GhosttyResult {.
    importc: "ghostty_mouse_encoder_encode".}
proc ghostty_mouse_event_clear_button*(event: GhosttyMouseEvent): GhosttyResult {.
    importc: "ghostty_mouse_event_clear_button".}
