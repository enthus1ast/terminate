# terminate

- Terminator style terminal emulator
- written in nim
- with nimvcl + NimRAD 
- with libghostty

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

### Right-Click Context Menu

Right-click on any terminal pane to open a context menu with the following entries:

| Entry | Shortcut | Description |
|-------|----------|-------------|
| Copy | Shift+Ctrl+C | Copy selected text |
| Paste | Shift+Ctrl+V | Paste clipboard content |
| Set Window Title | Ctrl+Alt+W | Change current window title |
| Split Auto | Shift+Ctrl+A | Automatically split into 4-way layout |
| Split Horizontally | Shift+Ctrl+O | Create horizontal split |
| Split Vertically | Shift+Ctrl+E | Create vertical split |
| Open Tab | Shift+Ctrl+T | Open a new terminal tab |
| Close | Shift+Ctrl+W | Close the current pane/tab |
| Zoom Terminal | — | Zoom in on terminal text |
| Maximize Terminal | — | Maximize the current pane |
| ☐ Read only | — | Toggle read-only mode |
| ☑ Show scrollbar | Shift+Ctrl+S | Toggle scrollbar visibility |
| Preferences | — | Open preferences dialog |
| Profiles | → | Select a terminal profile |
| Layouts... | Alt+L | Manage window layout settings |

### App Appearance

**Terminal Layout:**
- Multiple terminal panes can be arranged in a tiled window layout
- Panes are separated by thin resize handles
- Vertical resize bars and horizontal resize bars control pane sizes
- Drag resize handles to reposition panes dynamically
- Split Auto creates an optimal 4-way layout when needed

**Window Management:**
- Tab bar at the top of the window displays all open tabs
- Each tab shows: username, hostname, and window size (e.g., "david@gaxxl: ~ 38x24")
- Click a tab to switch to that terminal window
- Tabs can be reordered with Ctrl+Shift+PageUp/Down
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

**Layout Management:**
- Drag and drop to rearrange panes
- Split panels horizontally or vertically
- Automatic layout optimization with Split Auto
- Custom layouts managed through "Layouts..." menu item


references ~/projects/ghostling — minimal C terminal demo using libghostty (single file)
references ~/projects/netty — Nim terminal emulator reference
references ~/projects/libghostty — main terminal parsing / VT emulation library
references ~/projects/terminator — UX reference (multi-pane, profiles, tab bar)

# terminate's keybindings

| Action | Shortcut |
|--------|----------|
| Open Preferences (Keybindings) | `<Ctrl><Shift>k` |
| New Tab | `<Ctrl><Shift>t` |
| Close Tab | `<Ctrl><Shift>w` |
| Close Window | `<Ctrl><Shift>q` |
| Cycle Next Tab | `<Ctrl>Tab` |
| Cycle Prev Tab | `<Ctrl><Shift>Tab` |
| Next Tab | `<Ctrl>Page_Down` |
| Prev Tab | `<Ctrl>Page_Up` |
| Go to Pane (up) | `<Alt>Up` |
| Go to Pane (down) | `<Alt>Down` |
| Go to Pane (left) | `<Alt>Left` |
| Go to Pane (right) | `<Alt>Right` |
| Split Auto (horiz/vert) | `<Ctrl><Shift>a` |
| Split Horizontally | `<Ctrl><Shift>o` |
| Split Vertically | `<Ctrl><Shift>e` |
| Copy | `<Ctrl><Shift>c` |
| Paste | `<Ctrl><Shift>v` |
| Send Newline | `<Shift>Return` |
| Zoom In | `<Ctrl>plus` |
| Zoom Out | `<Ctrl>minus` |
| Zoom Normal | `<Ctrl>0` |
| Toggle Zoom | `<Ctrl><Shift>x` |
| Maximize panel | `<Ctrl><Shift>z` |
| Toggle Scrollbar | `<Ctrl><Shift>s` |
| Search | `<Ctrl><Shift>f` |
| Resize pane up | `<Ctrl><Shift>Up` |
| Resize pane down | `<Ctrl><Shift>Down` |
| Resize pane left | `<Ctrl><Shift>Left` |
| Resize pane right | `<Ctrl><Shift>Right` |
| Move tab left | `<Ctrl><Shift>Page_Up` |
| Move tab right | `<Ctrl><Shift>Page_Down` |
| Page up/down | handled by terminal renderer

