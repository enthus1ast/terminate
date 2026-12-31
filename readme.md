# terminate

![terminate](assets/terminate.jpeg)

- Terminator style terminal emulator
- written in nim
- with nimvcl + NimRAD 
- with libghostty
- not a SINGLE human revied the code!

### Screenshots

![terminate screenshot 1](screenshots/Screenshot%202026-12-31%2013-10-37.160.png)
![terminate screenshot 2](screenshots/Screenshot%202026-12-31%2013-12-27.934.png)
![terminate screenshot 3](screenshots/Screenshot%202026-12-31%2013-13-35.838.png)

## Project structure

- `terminate.nimproj` — NimRAD project; open it in the NimRAD IDE to design and build
- `terminate.nim` — main program (NimRAD-managed markers)
- `unit1.nif` / `unit1.nim` — `MainForm`: layout as designer data, terminal logic in code
- `nim.cfg` — compiler flags (orc GC, threads, wrapper path, SDL link on macOS)
- `vendor/nimghostty/` — Nim wrapper for libghostty-vt: raw C bindings
  (`src/nimghostty/capi.nim`) + RAII layer (`src/nimghostty.nim`), unittest suite
  in `tests/`. Build the library once: `cd vendor/nimghostty && nimble buildghostty`
- `examples/ghostty_nimvcl.nim` — standalone terminal window without the designer
- `vendor/ghostty/` — ghostty checkout (external, own git repo; builds libghostty-vt)
- `vendor/ghostling/` — C reference implementation showing libghostty usage

## Terminal Emulator Interface

### Keyboard Shortcuts

Global (handled by the main window before the terminal sees the key):

| Action | Shortcut |
|--------|----------|
| New terminal (split right of the active pane) | `Ctrl+T` |
| Close the active terminal/panel | `Ctrl+W` |
| Split vertically (side by side) | `Ctrl+Shift+E` |
| Split horizontally (top/bottom) | `Ctrl+Shift+O` |
| Zoom in | `Ctrl+=` / `Ctrl++` |
| Zoom out | `Ctrl+-` |
| Reset zoom | `Ctrl+0` |
| Open the settings dialog | `Ctrl+,` |
| Toggle fullscreen | `F11` |
| Focus pane above | `Alt+Up` |
| Focus pane below | `Alt+Down` |
| Focus pane left | `Alt+Left` |
| Focus pane right | `Alt+Right` |

Per-terminal (only when a terminal pane has focus):

| Action | Shortcut |
|--------|----------|
| Copy selection | `Ctrl+Shift+C` |
| Paste clipboard | `Ctrl+Shift+V` |
| Scrollback up / down | `Shift+PageUp` / `Shift+PageDown` |
| Open the OSC 8 hyperlink under the pointer | `Ctrl+click` |
| Rectangle (box) selection | `Ctrl+Shift+drag` |
| Zoom in / out | `Ctrl+wheel` |

Dropping files onto a terminal inserts their paths at the pane under the
pointer, shell-quoted when they contain special characters, as if typed.

Everything else is forwarded to the shell in the focused terminal.
Settings — font size, cursor blink, scrollback, scroll speed, theme, minimap
(toggle + width), the "General" page) and the highlight rules (the "Highlights" page: TODO/DOING/
DONE recoloured by regex, each rule with a colour picker and bold/italic/
underline/strike/blink checkboxes) — are edited in the settings dialog, opened with `Ctrl+,`
or the ⚙ button at the right of the status bar.

### App Appearance

**Terminal Layout:**
- Multiple terminal panes can be arranged in a tiled window layout
- Panes are separated by thin resize handles
- Vertical resize bars and horizontal resize bars control pane sizes
- Drag resize handles to reposition panes dynamically
- TODO Split Auto creates an optimal 4-way layout when needed

**Window Management:**
- Tab bar at the top of the window displays all open tabs
- Each tab shows: username, hostname
- Click a tab to switch to that terminal window
- TODO Tabs can be reordered with Ctrl+Shift+PageUp/Down 
- Close tabs to remove them from the tab bar

**Styling:**
- Dark theme background (black) with green terminal text
- Red highlight for active pane or focused areas
- Thin gray borders between split panes
- Scrollbars appear when toggled (default off, can be shown with Shift+Ctrl+S)

**Scrollbar Behavior:**
- Scrollbar toggles on/off (checked by default in UI)
- Visible when showing scrollbar is enabled
- Scrollbar can be resized to adjust its width

**Minimap:**
- Kate-style overview strip on the right edge of each terminal pane
- Every scrollback row is drawn as a 1px mark: length = content width,
  colour = the row's dominant foreground colour, shell-prompt rows highlighted
- A rectangle marks the visible viewport; click or drag the strip to jump
- Can be turned off in Settings → General ("Show minimap") and its width
  configured there too ("Minimap width", 6–200 px, default 14);
  persisted as `(minimap (enabled ...) (width N))` in config.nif

**Layout Management:**
- Drag and drop to rearrange panes
- Split panels horizontally or vertically
- TODO Automatic layout optimization with Split Auto 
- TODO Custom layouts managed through "Layouts..." menu item 


references ~/projects/ghostling — minimal C terminal demo using libghostty (single file)
references ~/projects/netty — Nim terminal emulator reference
references ~/projects/libghostty — main terminal parsing / VT emulation library
references ~/projects/terminator — UX reference (multi-pane, profiles, tab bar)
