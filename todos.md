- DONE Scrolling scrollback (10k lines, Shift+PageUp/PageDown, mouse wheel,
  snaps back to the bottom on typing)
- DONE Visible scrollbar: 10px track/thumb on the pane's right edge,
  click-to-jump and thumb dragging
- DONE Scrollback byte cap: libghostty-vt defaults to a 10 KB BYTE limit
  that silently pruned the oldest lines (one big `seq 1 2000` write kept
  only ~850 lines); newTerminal now raises it to 1 GiB so the 10k line
  limit is the only pruning rule
  (configurable, in settings)
- DONE full text-attribute rendering: italic (fsItalic face), faint (fg
  blended 50% toward bg), underline + double underline (flags bits 8..10,
  painted by hand since SDL_ttf cannot draw them, underline colour honoured),
  strikethrough (bit 6), inverse (bit 4: effective fg/bg swap), invisible
  (bit 5: no glyph), blink (bit 3: toggles with the caret-blink phase, like
  xterm/vte use one rate for slow and rapid)
- DONE OSC 8 hyperlinks: underlined only while hovered, Ctrl+click opens them
  (xdg-open), hovering shows the URI in the status bar (cleared when the
  pointer leaves the link)
- DONE bare URLs echoed WITHOUT OSC 8 (`echo https://example.com`) are
  auto-detected the same way: underlined only while hovered, Ctrl+click opens, hover shows the
  URL in the status bar (findUrls: http(s):// up to whitespace/quotes,
  trailing punctuation trimmed; click/hover resolve via the last render
  state)
- DONE wide glyphs (emoji, CJK, ...): two-column cells are painted as one
  grapheme centred over both columns and the spacer tail is skipped, so
  nothing drifts any more; colour emoji render through nimvcl's emoji module
  (scaled Noto Color Emoji bitmaps — SDL_ttf cannot scale them itself).
  CJK stays tofu until a CJK font is installed (none on this system)
- DONE tests/vtshowcase.nim: a self-contained tour of the commonly used
  terminal features (styles, 16/256/true colour, cursor shapes, OSC 8 links,
  unicode, scroll region, alternate screen, mouse tracking); `--all` for
  headless runs
- TODO fix bad performance (and huge cpu usage) on resize. Also flickering on resize
- DONE set assets/terminate.jpeg as the apps icon (via the form file: (icon "assets/terminate.jpeg"))
- DONE Only the active terminal's caret blinks; others draw a solid rectangle
- DONE Mouse text selection: left-drag selects (highlight painted under the
  text from libghostty-vt's row-local selection ranges), double-click selects
  the word under the pointer (gesture deep-press), single click clears
    DONE ctrl + shift + c  == COPY selection (plain text to the system clipboard)
    DONE ctrl + shift + v  == PASTE selection (clipboard text into the PTY)
- DONE block (rectangular) selection with Ctrl+Shift+drag; the copied block
  keeps its column alignment (libghostty-vt pads per line)
- TODO triple-click selects the line (libghostty-vt's gesture supports it:
  default behaviours are {.cell, word, line.}, but nimvcl drops the click
  count, so a third press is indistinguishable from a double — BLOCKED on
  the nimvcl issue below; workaround after the fix: onMouseDown sees
  ssTriple -> send a press gesture with LINE behaviour via the event's
  BEHAVIORS option)

  ----- copy-paste for a nimvcl incident report -----
  Title: Mouse click count is dropped: a triple click is reported exactly
  like a double click

  nimvcl's mouse dispatch only distinguishes clicks 1 and 2 and discards
  anything higher:

  - nimvcl/core/input.nim line ~512 (design path):
      if clicks == 2 and button == mbLeft: sh.incl ssDouble
  - nimvcl/core/input.nim line ~533 (normal path):
      let dbl = clicks == 2 and button == mbLeft

  The SDL3 platform layer already delivers the real count in
  PlatformMouseEvent.clicks (nimvcl/platform/events.nim, from
  SDL_MOUSEBUTTONDOWN's click count), so clicks == 3 (triple click) and
  more arrives at nimvcl and is then ignored. ShiftState (core/types.nim)
  has ssDouble but no ssTriple, and the handler signature
  onMouseDown(button, shift, x, y) carries no click count.

  Use case: a terminal emulator wants xterm-style multi-click behaviour
  (double click selects a word, triple click selects the whole line) using
  libghostty-vt's selection gesture, whose behaviours are
  {.cell, word, line.} per click count. Without the count, a triple click
  can never select a line.

  Proposed fix (any of):
  1. Add `ssTriple` to ShiftState and set it when clicks >= 3 (mirrors the
     existing ssDouble handling, minimal change).
  2. Add the click count as a parameter to onMouseDown/doMouseDown
     (cleaner, but touches every handler).
  ----------------------------------------------------
- TODO shift+arrows / shift+click extend the selection (gnome-terminal style)
- DONE after copy say so in the status bar ("Copied N characters to the
  clipboard"; TermPane stays MainForm-agnostic via an onCopy hook)

- DONE Mouse support: pane events are forwarded to apps with mouse tracking
  (libghostty-vt's mouse encoder, refreshed from the terminal per event) —
  htop clicks/wheel/sorting work, vim/less will too; without tracking the
  pane keeps its own behaviour (scrollbar drag, selection, wheel scrollback)
- TODO ctrl + click on paths opens in default app? Create content handling plugins?
- TODO ctrl + hover over paths eg on images shows a preview
- DONE Settings dialog (gear button, bottom-right of the status bar):
  font size, cursor blink, scrollback lines; persisted as a NIF document
  (~/.config/terminate/config.nif, parsed with openparser's NIF reader),
  grouped as (font (size ..)) / (cursor (blink ..)) / (scrollback (lines
  ..)) so themes/hotkeys/profiles can be added as new groups later.
  Applied live to open terminals and at startup; Cancel discards
- DONE Themes: dark (default) and light; the settings dialog switches both
  the window chrome (nimvcl themeLight/themeDark) and the terminal
  (fg/bg + a base16-light ANSI palette via GHOSTTY_TERMINAL_OPT_COLOR_
  PALETTE, 256-ramp untouched), instantly and persisted as (theme (name
  "dark")) in config.nif
  TODO LATER: tinted-theming schemes (https://github.com/tinted-theming/
  tinted-terminal) as (theme (name ...)) values
- DONE Scroll speed configurable (Wheel speed in the settings dialog,
  (scroll (speed N)) in config.nif, 1..20 lines per notch)
- TODO Settings menu / more settings
    - Hotkeys (stored in config.nif)
- DONE close terminate when the last terminal is closed (closing a panel now
  also moves focus to a remaining one instead of losing it)
- TODO create "omni bar" with all commands commands "ctrl + shift + p"
- DONE Kate-style "minimap": a strip on the pane's right edge showing every
  scrollback row as a 1px mark (length = content width, colour = the row's
  dominant foreground, shell-prompt rows highlighted) plus a rectangle around
  the visible viewport; click or drag it to jump. Toggle in the settings
  dialog ("Show minimap", (minimap (enabled ...)) in config.nif) and width
  configurable 6..200 px ("Minimap width", (minimap (width N)), default 14)
  NOTE: libghostty-vt's GHOSTTY_ROW_DATA_GRAPHEME answers false for every row
  in this build, so "row has content" is decided by per-cell HAS_TEXT sampling
- DONE ctrl up down left right should directly activate the given terminal, currently it just activate the tab
- DONE ctrl + scroll should zoom (per terminal, like Ctrl+= / Ctrl+-)
- DONE on selection the characters "wiggle" (rounding): painting split the
  text runs at the selection boundaries, so a re-anchored fragment shifted
  its glyphs by the sub-pixel advance difference; now only the background
  FILL is split and each run's text is drawn once
- DONE Drag and drop files into the terminal: the path(s) are inserted at
  the terminal under the pointer (shell-quoted when they hold special
  characters), as if typed
- DONE TODO/DOING/DONE colouring via regex rules (highlights.nim): regex ->
  #rrggbb, applied at paint time, rules from (highlight (rule ...)) in
  config.nif, defaults TODO red / DOING amber / DONE green
- TODO a general plugin mechanism (the regex colouring is built in now; a
  real plugin API - e.g. for ctrl+click content handlers - is still open)
- TODO (later) make a client server architecture and define a network protocol.
    We basically want tmux like functionallity but just with terminate 
- TODO hooks for "terminal idle" and "terminal has generated output" so the user can set this and get informed or a custom application is run etc
- DONE add shortcut F11 for fullscreen
- TODO Create buttons via nif to eg write something in the terminal
    
- DONE built-in #rgb/#rrggbb colouring: the matched literal paints in the
    colour it spells (token-bounded, so #12345678 and x#abc stay plain).
    Settings > Highlights > "Hex colours" switches Foreground (text) /
    Background (cell) / Off; saved as (highlight (hex fg|bg|off))
- DONE add to #settings: run command on every new terminal (eg tmux) —
  "Run command on new terminals" on the General page, typed into each new
  pane ~150 ms after its shell starts ({enter}/{ctrl+c}/... tokens, Enter
  appended when missing), persisted as (startup (command ...)) in config.nif
- DONE the minimap shows the regex highlight colors: rows with a match get
    the rule colour painted as SEGMENTS over the base mark (only the matched
    columns, mirroring the text). The 16-cell sampling skips letters, so the
    match needs a full-row codepoint pass -- only when rules exist, only for
    rows with content, still throttled to 4 Hz
- DONE copy the whole session into the clipboard (Ctrl+Shift+A):
  selectionText(nil) formats all history (scrollback + screen), trailing
  whitespace trimmed per line
- DONE copy the visible terminal into the clipboard (Ctrl+Shift+L): a
  selection spanning the viewport rows (viewport-space refs), same formatter
