## terminate — a terminator-style terminal emulator
## Entry point: opens a retroui window with a right-click context menu

import retroui

# ──────────────────────────────────────────────
# App state
# ──────────────────────────────────────────────
var
  showScrollbars = true       # Shift+Ctrl+S toggled
  readMode       = false      # ☐ read-only toggle
  winTitle       = "terminate"
  currentPane    = 0
  paneCount      = 1
  tabCount       = 1

# ──────────────────────────────────────────────
# Context-menu action callback type
# ──────────────────────────────────────────────
type
  ContextAction = proc ()

# ──────────────────────────────────────────────
# Context-menu builder
#
# Called every frame when the menu is opened.
# Each menuItem returns true in the frame it is chosen.
# ──────────────────────────────────────────────
proc buildContextMenu*(): ContextAction =
  proc () =
    contextMenu:
      discard menuItem("Copy", "Ctrl+Shift+C")
      discard menuItem("Paste", "Ctrl+Shift+V")
      menuSeparator()
      discard menuItem("Set Window Title", "Ctrl+Alt+W")
      menuSeparator()
      discard menuItem("Split Auto", "Ctrl+Shift+A")
      discard menuItem("Split Horizontally", "Ctrl+Shift+O")
      discard menuItem("Split Vertically", "Ctrl+Shift+E")
      menuSeparator()
      discard menuItem("Open Tab", "Ctrl+Shift+T")
      discard menuItem("Close", "Ctrl+Shift+W")
      menuSeparator()
      discard menuItem("Zoom Terminal")
      discard menuItem("Maximize Terminal")
      menuSeparator()
      discard menuItem("☐ Read only")
      discard menuItem("☑ Show scrollbar", checked = showScrollbars)
      menuSeparator()
      discard menuItem("Preferences")
      submenu("Profiles"):
        discard menuItem("Default")
        discard menuItem("Dark")
      discard menuItem("Layouts...", "Alt+L")

# ──────────────────────────────────────────────
# Menu bar
# ──────────────────────────────────────────────
proc buildMenuBar*(): ContextAction =
  proc () =
    menubar:
      menu "&File":
        discard menuItem("New", "Ctrl+Shift+T")
        discard menuItem("Open Tab", "Ctrl+Shift+T")
        menuSeparator()
        discard menuItem("Preferences", "Ctrl+Shift+K")
        menuSeparator()
        discard menuItem("Close Tab", "Ctrl+Shift+W")
        discard menuItem("Close Window", "Ctrl+Shift+Q")
        discard menuItem("E&xit", "Ctrl+Shift+Q")
      menu "&Edit":
        discard menuItem("Copy", "Ctrl+Shift+C")
        discard menuItem("Paste", "Ctrl+Shift+V")
        menuSeparator()
        discard menuItem("Search", "Ctrl+Shift+F")
      menu "&View":
        submenu("Split"):
          discard menuItem("Auto", "Ctrl+Shift+A")
          discard menuItem("Horizontally", "Ctrl+Shift+O")
          discard menuItem("Vertically", "Ctrl+Shift+E")
        menuSeparator()
        discard menuItem("Split Auto", "Ctrl+Shift+A")
        discard menuItem("Zoom Terminal")
        discard menuItem("Maximize Pane", "Ctrl+Shift+Z")
        menuSeparator()
        discard menuItem("Toggle Scrollbar", "Ctrl+Shift+S")
      menu "&Help":
        discard menuItem("About")

# ──────────────────────────────────────────────
# Main entry — openApp frame loop
# ──────────────────────────────────────────────
when isMainModule:
  openApp("terminate", 900, 600,
          theme = Dark,
          look = "terminate",
          font = ufMono)

  while beginFrame():
    # Menu bar at the top
    buildMenuBar()()

    # Tab bar
    #   (skeleton: placeholder for tab management)
    if tabCount <= 0:
      tabCount = 1
    for i in 1 .. tabCount:
      label("Tab " & $i)
    # endTabBar placeholder

    # Terminal canvas area
    #   (skeleton: split/pane layout with libghostty rendering)
    scrollPanel(-1):
      row([1, -1]):
        label("[ Terminal pane ]")
      row([1, -1]):
        label("[ Terminal pane ]")

    # Status bar
    statusbar("Ready — " & $paneCount & " pane(s)")

    # Right-click context menu on the terminal canvas
    contextMenu:
      discard menuItem("Copy", "Ctrl+Shift+C")
      discard menuItem("Paste", "Ctrl+Shift+V")
      menuSeparator()
      discard menuItem("Set Window Title", "Ctrl+Alt+W")
      menuSeparator()
      discard menuItem("Split Auto", "Ctrl+Shift+A")
      discard menuItem("Split Horizontally", "Ctrl+Shift+O")
      discard menuItem("Split Vertically", "Ctrl+Shift+E")
      menuSeparator()
      discard menuItem("Open Tab", "Ctrl+Shift+T")
      discard menuItem("Close", "Ctrl+Shift+W")
      menuSeparator()
      discard menuItem("Zoom Terminal")
      discard menuItem("Maximize Terminal")
      menuSeparator()
      discard menuItem("☐ Read only")
      discard menuItem("☑ Show scrollbar", checked = showScrollbars)
      menuSeparator()
      discard menuItem("Preferences")
      submenu("Profiles"):
        discard menuItem("Default")
        discard menuItem("Dark")
      discard menuItem("Layouts...", "Alt+L")

    # Keybindings (using hotkeyPressed from the desktop module)
    if hotkeyPressed("Ctrl+Shift+K"):
      discard  # open Preferences dialog
    if hotkeyPressed("Ctrl+Shift+T"):
      inc tabCount
    if hotkeyPressed("Ctrl+Shift+W") and tabCount > 0:
      dec tabCount
    if hotkeyPressed("Ctrl+Shift+Q"):
      break  # quit
    if hotkeyPressed("Ctrl+Shift+C"):
      discard  # copy selected text
    if hotkeyPressed("Ctrl+Shift+V"):
      discard  # paste clipboard
    if hotkeyPressed("Ctrl+Shift+A"):
      discard  # split auto
    if hotkeyPressed("Ctrl+Shift+O"):
      inc paneCount
    if hotkeyPressed("Ctrl+Shift+E"):
      inc paneCount
    if hotkeyPressed("Ctrl+Shift+S"):
      showScrollbars = not showScrollbars

    endFrame()

  closeApp()
