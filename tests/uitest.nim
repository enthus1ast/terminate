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

# the visible panel is the one the user actually sees and types into
let visiblePanel = (if f.Shell2.visible: f.Shell2 else: f.Shell1)
let pane = paneOf(visiblePanel)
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
for panel in [f.Shell1, f.Shell2]:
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
Application.processMessages()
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
for i in 1 .. 20:
  Application.processMessages()
  sleep(50)
check("click+typing reaches the shell", "zz-mark-two" in pane.terminalText())

# keys via ekKeyDown (Enter, letters with Ctrl)
discard f.ui.handle(PlatformEvent(kind: ekKeyDown, key: keyEnter, shift: {}))
for i in 1 .. 20:
  Application.processMessages()
  sleep(50)
check("Enter key reaches the shell (fresh prompt)",
      pane.terminalText().contains("$") or pane.terminalText().contains(">") or
      pane.terminalText().contains(":"))

f.close()
Application.shutdown()
if failures > 0:
  quit(1)