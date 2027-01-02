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

Global, continued:

| Action | Shortcut |
|--------|----------|
| Toggle the command button bar | `Ctrl+Shift+B` |
| Copy the whole session (scrollback + screen) | `Ctrl+Shift+A` |
| Copy just the visible screen | `Ctrl+Shift+L` |
| Rotate all tab groups clockwise (each takes the next one's slot) | `Ctrl+Space` |
| Rotate all tab groups anti-clockwise | `Ctrl+Shift+Space` |
| Swap the active tab group with the neighbouring one | `Shift+Alt+arrows` |

Dropping files onto a terminal inserts their paths at the pane under the
pointer, shell-quoted when they contain special characters, as if typed.

Every shortcut above is configurable: Settings → Hotkeys lists all the
actions with an editable chord (`ctrl`/`shift`/`alt` plus a key, joined with
`+`, eg `ctrl+shift+c`), persisted as `(hotkey (binding <id> "chords"))` in
config.nif; an empty chord frees the keys for the shell, and "Reset all to
defaults" restores the table above.

Everything else is forwarded to the shell in the focused terminal.
Settings — font size, cursor blink, scrollback, scroll speed, theme, minimap
(toggle + width), command buttons (enable + per-row label/command with
`{enter}`, `{ctrl+c}`, ... key tokens), the "General" page) and the highlight
rules (the "Highlights" page: TODO/DOING/DONE recoloured by regex, each rule
with a colour picker and bold/italic/underline/strike/blink checkboxes), the startup command (typed into every new
terminal after its shell starts, eg tmux) — are edited in the settings
dialog, opened with `Ctrl+,` or the ⚙ button at the right of the status bar.

### App Appearance

**Terminal Layout:**
- Multiple terminal panes arranged in a tiled layout via nimvcl's docking
  system (this app is split-only; there is no tab bar)
- Panes are separated by thin resize handles; drag them to resize/reposition
- Panes can be docked side by side or top/bottom (Ctrl+Shift+E / Ctrl+Shift+O)
- Closing the last terminal closes the app; closing the active one focuses a
  remaining pane
- TODO Split Auto creates an optimal 4-way layout when needed

**Styling:**
- Dark theme (default): black background, white text, the library's built-in
  ANSI palette; Light theme: white background, dark text, base16 light palette
- Both switch instantly and are persisted in config.nif
- `assets/config.example.nif` is a complete example of the config.nif format
  (font, cursor, scrollback, scroll, theme, minimap, startup, buttons and
  highlight rules); the live file lives in the user's config directory
- Each pane is framed with a subtle border so splits stay visible

**Scrollbar Behavior:**
- A 10px scrollbar is drawn at the pane's right edge whenever there is
  scrollback beyond the viewport (no toggle)
- Click-to-jump and thumb dragging; it moves left of the minimap when the
  minimap is enabled
- Scrollback limit: 10000 lines (default, configurable)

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


references vendor/ghostty — ghostty checkout (external, own git repo); builds libghostty-vt, the terminal parsing / VT emulation library
references vendor/ghostling — minimal C reference implementation showing libghostty usage (single file)
references ~/projects/nimvcl — the GUI toolkit this app is built on
references ~/projects/NimRAD — the form designer / project system
references ~/projects/openparser — NIF reader used to parse config.nif
