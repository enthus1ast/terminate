- DONE Scrolling scrollback (10k lines, Shift+PageUp/PageDown, mouse wheel,
  snaps back to the bottom on typing)
- DONE Visible scrollbar: 10px track/thumb on the pane's right edge,
  click-to-jump and thumb dragging
- DONE Scrollback byte cap: libghostty-vt defaults to a 10 KB BYTE limit
  that silently pruned the oldest lines (one big `seq 1 2000` write kept
  only ~850 lines); newTerminal now raises it to 1 GiB so the 10k line
  limit is the only pruning rule
  (configurable, in settings)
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
- TODO triple-click selects the line (gesture supports it; needs click count 3)
- TODO shift+arrows / shift+click extend the selection (gnome-terminal style)
- DONE after copy say so in the status bar ("Copied N characters to the
  clipboard"; TermPane stays MainForm-agnostic via an onCopy hook)

- TODO Mouse clicks etc mouse in general
- TODO ctrl + click on paths opens in default app? Create content handling plugins?
- TODO ctrl + hover over paths eg on images shows a preview
- TODO Settings menu
    - Stored as nif files
    - Themes + fast theme switching (default + solarized) (use theme library, so we get access to all common ones) https://github.com/tinted-theming/tinted-terminal https://github.com/tinted-theming/home https://github.com/tinted-theming/schemes
    - Hotkeys
- DONE close terminate when the last terminal is closed (closing a panel now
  also moves focus to a remaining one instead of losing it)
- TODO create "omni bar" with all commands commands "ctrl + shift + p"
- TODO make a "minimap" scroll bar
- TODO ctrl up down left right should directly activate the given terminal, currently it just activate the tab
- DONE ctrl + scroll should zoom (per terminal, like Ctrl+= / Ctrl+-)
