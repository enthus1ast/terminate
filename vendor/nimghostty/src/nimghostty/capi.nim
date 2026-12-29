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
    renderDataCursorVisible = 11
    renderDataCursorBlinking = 12
    renderDataCursorViewportX = 15
    renderDataCursorViewportY = 16

  GhosttyRenderStateRowData* {.size: sizeof(cint).} = enum
    renderRowDataCells = 3

  GhosttyRenderStateRowCellsData* {.size: sizeof(cint).} = enum
    renderCellDataStyle = 2
    renderCellDataGraphemesUtf8 = 9

const
  terminalOptWritePty* = 2 ## GHOSTTY_TERMINAL_OPT_WRITE_PTY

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