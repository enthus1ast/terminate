## Headless interaction test: open the real MainForm offscreen, inject SDL
## events, and check that typed text reaches the shell through the PTY.
import std/[os, strutils]
import nimvcl
import unit1

putEnv("SDL_VIDEO_DRIVER", "offscreen")
putEnv("SDL_RENDER_DRIVER", "software")
Application.init()

let f = newMainForm()
f.show()
Application.processMessages()

proc paneOf(p: DockPanel): TermPane =
  if p.content of TermPane: TermPane(p.content) else: nil

let pane = paneOf(f.Shell1)
echo "pane: ", if pane == nil: "NIL" else: "ok"
proc nameOf(c: Control): string =
  if c == nil: return "nil"
  result = (if c == Control(pane): "TERM-PANE" else: "other") &
           " (vis=" & $c.isVisible & ", ena=" & $c.isEnabled & ")"
var failures = 0
proc check(label: string, ok: bool) =
  echo (if ok: "PASS" else: "FAIL: "), label
  if not ok: inc failures

echo "pane: vis=", pane.isVisible, " ena=", pane.isEnabled,
      " canFocus=", pane.canFocus(), " takeFocus=", canTakeFocus(pane)
echo "activePanel: ",
  (if f.Dock1.activePanel == nil: "nil" else: f.Dock1.activePanel.caption)
for panel in [f.Shell1]:
  let pc = panel.content
  echo "panel '", panel.caption, "' vis=", panel.visible,
       " group=", (if panel.group == nil: "nil" else: "yes"),
       " contentVis=", (if pc == nil: "-" else: $pc.isVisible)
echo "focused after show: ", nameOf(f.ui.focusedControl)
check("pane focused after show", f.ui.focusedControl == Control(pane))

# wait a moment for the shell prompt to appear
for i in 1 .. 20:
  Application.processMessages()
  sleep(50)

let before = pane.terminalText()
echo "screen before typing has a prompt: ", before.len > 0

# 1) plain text input, no click first
discard f.ui.handle(PlatformEvent(kind: ekTextInput, text: "zz-mark-one"))
for i in 1 .. 20:   # the echo comes back through the PTY, so allow a round trip
  Application.processMessages()
  sleep(50)
check("bare ekTextInput reaches the shell",
      "zz-mark-one" in pane.terminalText())

# 2) click into the pane, then type again
let pr = f.rectInAncestor(pane)
let cx = pr.x + pr.w / 2
let cy = pr.y + pr.h / 2
discard f.ui.handle(PlatformEvent(kind: ekMouseDown, x: cx, y: cy,
                                  button: mbLeft, clicks: 1))
discard f.ui.handle(PlatformEvent(kind: ekMouseUp, x: cx, y: cy, button: mbLeft))
Application.processMessages()
echo "focused after click: ", nameOf(f.ui.focusedControl)
check("pane focused after click", f.ui.focusedControl == Control(pane))
discard f.ui.handle(PlatformEvent(kind: ekTextInput, text: "zz-mark-two"))
discard f.ui.handle(PlatformEvent(kind: ekKeyDown, key: keyEnter, shift: {}))
for i in 1 .. 40:
  Application.processMessages()
  sleep(50)
check("click+typing reaches the shell", "zz-mark-two" in pane.terminalText())

proc pump(n = 30) =
  for i in 1 .. n:
    Application.processMessages()
    sleep(50)

proc typeText(s: string) =
  for ch in s:
    discard f.ui.handle(PlatformEvent(kind: ekTextInput, text: $ch))
    pump(1)

proc press(k: Key, shift: ShiftState = {}) =
  discard f.ui.handle(PlatformEvent(kind: ekKeyDown, key: k, shift: shift))
  pump(1)

# Enter really runs the command
pump()
typeText("echo zz-enter-99")
press(keyEnter)
pump()
let screen1 = pane.terminalText()
check("Enter runs the command (output on screen)",
      screen1.count("zz-enter-99") >= 2)

# Backspace erases instead of printing a square
pump()
typeText("abc")
press(keyBackspace)
press(keyBackspace)
press(keyBackspace)
typeText("z")
press(keyEnter)
pump()
let screen2 = pane.terminalText()
check("backspace erases (no 'abcz' on screen)", not screen2.contains("abcz"))
check("backspace keeps the typed 'z' command", screen2.contains("zz-enter-99"))

# Up-arrow recalls the last command (encoder path, not text events)
pump()
typeText("echo zz-history")
press(keyEnter)
pump(10)
press(keyUp)
press(keyEnter)
pump()
check("up-arrow recalls history (command runs twice)",
      pane.terminalText().count("zz-history") >= 3)

# Ctrl+C interrupts a running command (encoder emits 0x03)
pump()
typeText("sleep 30")
press(keyEnter)
pump(5)
press(key('c'), {ssCtrl})
pump(10)
typeText("echo zz-interrupted")
press(keyEnter)
pump()
let screen3 = pane.terminalText()
check("Ctrl+C interrupts the shell", screen3.contains("zz-interrupted"))
check("shell still alive after Ctrl+C", screen3.contains("sleep 30"))

# Ctrl+Shift+E splits and the new side is a real, running terminal
let nBefore = f.Dock1.panels.len
press(Key(101'u32), {ssCtrl, ssShift})
pump(20)
check("split adds a panel", f.Dock1.panels.len == nBefore + 1)
let splitPanel = f.Dock1.panels[^1]
let splitPane = paneOf(splitPanel)
check("split panel has a terminal pane", splitPane != nil)
check("split panel is visible", splitPanel != nil and splitPanel.visible)
check("split terminal runs a shell", splitPane != nil and
      splitPane.terminalText.strip().len > 0)
check("split makes a new group beside (not a tab)",
      splitPanel != nil and splitPanel.group != nil and pane.panelOf() != nil and
      splitPanel.group != pane.panelOf().group)
check("original pane survives the split",
      pane.terminalText().contains("zz-interrupted"))

# ------------------------------------------------------------ scrollback

let focusedPane = paneOf(f.Dock1.activePanel)
check("split panel is focused", focusedPane != nil)
typeText("seq 1 200")
press(Key(13'u32))
pump(60)
check("history visible at the bottom", focusedPane.terminalText().contains("200"))
press(Key(0x4000004b'u32), {ssShift}) # Shift+PageUp
pump(20)
check("Shift+PageUp scrolls into the scrollback", focusedPane.scrolledBack)
typeText("echo x")
pump(40)
check("typing snaps back to the bottom", not focusedPane.scrolledBack)
check("snapped view shows the typed text",
      focusedPane.terminalText().contains("echo x"))

# ------------------------------------------------------- wheel: scroll & zoom

let wheel = focusedPane
let wr = f.rectInAncestor(wheel)
let wcx = wr.x + wr.w / 2
let wcy = wr.y + wr.h / 2
typeText("seq 1 200")
press(Key(13'u32))
pump(60)
discard f.ui.handle(PlatformEvent(kind: ekMouseWheel, x: wcx, y: wcy,
                                  dy: 1, shift: {}))
pump(10)
check("wheel up scrolls into the scrollback", wheel.scrolledBack)
typeText("echo w")
pump(40)
let fs0 = wheel.fontSize
discard f.ui.handle(PlatformEvent(kind: ekMouseWheel, x: wcx, y: wcy,
                                  dy: 1, shift: {ssCtrl}))
pump(10)
check("Ctrl+wheel up zooms in", wheel.fontSize == fs0 + 1)
discard f.ui.handle(PlatformEvent(kind: ekMouseWheel, x: wcx, y: wcy,
                                  dy: -1, shift: {ssCtrl}))
pump(10)
check("Ctrl+wheel down zooms back out", wheel.fontSize == fs0)

# ------------------------------------------- closing the last terminal quits

var guard = 0
while f.Dock1.panels.len > 1 and guard < 4:
  press(Key(119'u32), {ssCtrl}) # Ctrl+W
  pump(40)
  inc guard
check("Ctrl+W closed panes down to one", f.Dock1.panels.len == 1)
press(Key(119'u32), {ssCtrl})
pump(40)
check("closing the last terminal ends the app", Application.terminated())

f.close()
Application.shutdown()
if failures > 0:
  quit(1)
echo "uitest OK"
