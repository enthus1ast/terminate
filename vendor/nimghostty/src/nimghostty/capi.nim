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
    formatterOptEmit = 1    ## value: GhosttyFormatterFormat
    formatterOptUnwrap = 2  ## value: bool
    formatterOptTrim = 3    ## value: bool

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
  terminalOptColorForeground* = 12 ## GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND
  terminalOptColorBackground* = 13 ## GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND

type
  GhosttyTerminalWritePtyFn* = proc(terminal: GhosttyTerminal,
                                    userdata: pointer,
                                    data: ptr uint8,
                                    len: csize_t) {.cdecl.}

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

type
  GhosttyTerminalScrollbar* {.bycopy.} = object
    total*: culonglong
    offset*: culonglong
    len*: culonglong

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