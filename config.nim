## Terminate's settings: an in-memory model persisted as a NIF document.
##
## The file lives in the user's config directory (`config.nif`) and is a tree
## of `(group (key value))` compounds:
##
##   (.nif27)
##   (config#Settings for terminate...# :TerminateConfig
##     (font
##       (size 14))
##     (cursor
##       (blink true))
##     (scrollback
##       (lines 10000))
##     (scroll
##       (speed 3))
##     (theme
##       (name "dark")))
##
## The highlight rules carry optional style words after the colour:
## `(highlight (rule "TODO" "#d75f5f" bold italic underline strike blink))`.
##
## The hotkey bindings ride along as `(hotkey (binding <id> <chords...>))`,
## a chord being `ctrl`, `shift`, `alt` and a key (`t`, `space`, `f11`, `plus`,
## `minus`, `0` ...); see the `defaultHotkeys` table in this module.
##
## The values are grouped so later areas (themes, keybindings, profiles, ...)
## can arrive as new groups without disturbing old files: unknown or missing
## keys fall back to their defaults. Parsing is openparser's NIF reader.
import std/[os, strutils]
import openparser/nif

type
  Config* = object
    fontSize*: int          ## font size of a terminal (Ctrl+= / Ctrl+- zooms)
    cursorBlink*: bool      ## the focused pane's caret blinks
    scrollbackLines*: int   ## scrollback history limit, in lines
    scrollSpeed*: int       ## scrollback lines per wheel notch (touchpads
      ## fire many small notches, so 1 can feel right where 3 used to)
    themeName*: string      ## "dark" or "light": app chrome + terminal palette
    minimapEnabled*: bool   ## the Kate-style overview strip on the right
      ## edge of every terminal pane (thick lines + viewport rectangle)
    minimapWidth*: int      ## the strip's width in px (6..200)
    buttonsEnabled*: bool   ## the command button bar at the pane's bottom
    buttonsVisible*: bool   ## ... currently shown (Ctrl+Shift+B toggles it)
    buttons*: seq[tuple[label, cmd: string]]
      ## the bar's buttons: a caption and the text sent to the terminal
      ## (with {enter}/{ctrl+c}/... key tokens, see expandCommand)
    startupCommand*: string
      ## typed into every NEW terminal right after its shell starts (eg
      ## "tmux new -A -s main{enter}"); empty means nothing is sent
    highlight*: seq[tuple[pattern, fg: string, bold, italic, underline,
      strike, blink: bool]]
      ## regex -> #rrggbb rules recoloured at paint time (TODO/DOING/DONE and
      ## friends); each rule can also add the bold/italic/underline/strike/
      ## blink style flags
    hexMode*: string       ## the built-in `#rgb`/`#rrggbb` colouring: "fg"
      ## paints the text in the colour it spells, "bg" paints the cell
      ## background, "off" disables it
    hotkeys*: seq[tuple[id, chords: string]]
      ## the key bindings: an action id and its chords, "ctrl+shift+c" style
      ## (+ separated). Empty = the compiled defaults (see `defaultHotkeys`;
      ## the settings dialog always fills this from them).

const
  defaultFontSize* = 14
  defaultCursorBlink* = true
  defaultScrollbackLines* = 10_000
  defaultScrollSpeed* = 3
  defaultThemeName* = "dark"
  defaultMinimap* = true
  defaultMinimapWidth* = 14
  defaultButtonsEnabled* = true
  defaultButtonsVisible* = true
  defaultStartupCommand* = ""
  defaultButtons*: seq[tuple[label, cmd: string]] = @[
    (label: "ls", cmd: "ls -la"),
    (label: "git st", cmd: "git status"),
    (label: "git lg", cmd: "git --no-pager log --oneline -15"),
    (label: "top", cmd: "htop{enter}"),
    (label: "clear", cmd: "{ctrl+l}")]
  defaultHighlightRules*: seq[tuple[pattern, fg: string, bold, italic,
      underline, strike, blink: bool]] = @[
    (pattern: "TODO", fg: "#d75f5f", bold: false, italic: false,
      underline: false, strike: false, blink: false),  # soft red
    (pattern: "DOING", fg: "#d7af5f", bold: false, italic: false,
      underline: false, strike: false, blink: false), # soft amber
    (pattern: "DONE", fg: "#5faf87", bold: false, italic: false,
      underline: false, strike: false, blink: false)] # soft green
  defaultHexMode* = "fg"
  defaultHotkeys*: seq[tuple[id, chords: string]] = @[
    (id: "newTerminal", chords: "ctrl+t"),
    (id: "closeTerminal", chords: "ctrl+w"),
    (id: "splitVertical", chords: "ctrl+shift+e"),   # side by side
    (id: "splitHorizontal", chords: "ctrl+shift+o"), # top/bottom
    (id: "zoomIn", chords: "ctrl+plus ctrl+shift+plus"),
    (id: "zoomOut", chords: "ctrl+minus"),
    (id: "zoomReset", chords: "ctrl+0"),
    (id: "settings", chords: "ctrl+comma"),
    (id: "fullscreen", chords: "f11"),
    (id: "toggleButtons", chords: "ctrl+shift+b"),
    (id: "copySelection", chords: "ctrl+shift+c"),
    (id: "pasteClipboard", chords: "ctrl+shift+v"),
    (id: "copyAll", chords: "ctrl+shift+a"),
    (id: "copyVisible", chords: "ctrl+shift+l"),
    (id: "scrollBack", chords: "shift+pageup"),
    (id: "scrollForward", chords: "shift+pagedown"),
    (id: "rotateGroupsCW", chords: "ctrl+space"),
    (id: "rotateGroupsCCW", chords: "ctrl+shift+space"),
    (id: "swapGroupUp", chords: "shift+alt+up"),
    (id: "swapGroupDown", chords: "shift+alt+down"),
    (id: "swapGroupLeft", chords: "shift+alt+left"),
    (id: "swapGroupRight", chords: "shift+alt+right"),
    (id: "focusUp", chords: "alt+up"),
    (id: "focusDown", chords: "alt+down"),
    (id: "focusLeft", chords: "alt+left"),
    (id: "focusRight", chords: "alt+right")]

proc defaultConfig*(): Config =
  Config(fontSize: defaultFontSize, cursorBlink: defaultCursorBlink,
         scrollbackLines: defaultScrollbackLines,
         scrollSpeed: defaultScrollSpeed,
         themeName: defaultThemeName,
         minimapEnabled: defaultMinimap,
         minimapWidth: defaultMinimapWidth,
         buttonsEnabled: defaultButtonsEnabled,
         buttonsVisible: defaultButtonsVisible,
         buttons: defaultButtons,
         startupCommand: defaultStartupCommand,
         highlight: defaultHighlightRules,
         hexMode: defaultHexMode,
         hotkeys: defaultHotkeys)

var appConfig* = defaultConfig()
  ## The live settings: loaded once at startup, replaced when the settings
  ## dialog saves. Terminals read it when they start.

func configPath*(): string =
  ## `$XDG_CONFIG_HOME/terminate/config.nif` (or `~/.config/...`).
  let base = getEnv("XDG_CONFIG_HOME", getEnv("HOME") / ".config")
  base / "terminate" / "config.nif"

# ------------------------------------------------------------------ reading

func child(n: NifNode, tag: string): NifNode =
  ## The first compound child of `n` tagged `tag` (nil when absent).
  if n == nil: return
  for ch in n.items:
    if ch.kind == nkCompound and ch.tag == tag: return ch

func at(root: NifNode, path: openArray[string]): NifNode =
  ## Walk a group path from `root`; nil when any level is missing.
  result = root
  for p in path:
    result = result.child(p)
    if result == nil: return

func num(n: NifNode, default: int): int =
  ## The first numeric atom of `n` (else `default`).
  if n == nil: return default
  for ch in n.items:
    case ch.kind
    of nkInt: return int(ch.intVal)
    of nkUInt: return int(ch.uintVal)
    of nkFloat: return int(ch.floatVal)
    else: discard
  default

func str(n: NifNode, default: string): string =
  ## The first string atom of `n` (else `default`).
  if n == nil: return default
  for ch in n.items:
    if ch.kind == nkStrLit: return ch.strVal
  default

func flag(n: NifNode, default: bool): bool =
  ## A bare `true`/`false` identifier atom (else `default`).
  if n == nil: return default
  for ch in n.items:
    if ch.kind == nkIdent:
      return ch.ident notin ["false", "no", "0"]
  default

proc loadConfig*(path = configPath()): Config =
  ## Read the config file; a missing or broken one falls back to defaults.
  result = defaultConfig()
  if not fileExists(path): return
  try:
    var root: NifNode
    for n in fromNifFile(path):
      if n.kind == nkCompound:
        root = n
        break
    if root == nil: return
    result.fontSize = root.at(["font", "size"]).num(result.fontSize)
    result.cursorBlink = root.at(["cursor", "blink"]).flag(result.cursorBlink)
    result.scrollbackLines =
      root.at(["scrollback", "lines"]).num(result.scrollbackLines)
    result.scrollSpeed =
      max(1, min(20, root.at(["scroll", "speed"]).num(result.scrollSpeed)))
    let theme = root.at(["theme", "name"]).str(result.themeName)
    result.themeName = if theme == "light": "light" else: "dark"
    result.minimapEnabled =
      root.at(["minimap", "enabled"]).flag(result.minimapEnabled)
    result.minimapWidth =
      max(6, min(200, root.at(["minimap", "width"]).num(result.minimapWidth)))
    result.buttonsEnabled =
      root.at(["buttons", "enabled"]).flag(result.buttonsEnabled)
    result.buttonsVisible =
      root.at(["buttons", "visible"]).flag(result.buttonsVisible)
    result.startupCommand =
      root.at(["startup", "command"]).str(result.startupCommand)
    let hm = root.at(["highlight", "hex"]).str(result.hexMode)
    result.hexMode =
      if hm in ["fg", "bg", "off"]: hm else: defaultHexMode
    # (buttons (item "Caption" "command with {enter} tokens") ...); a missing
    # group keeps the defaults, an empty one clears the bar.
    let bg = root.child("buttons")
    if bg != nil:
      var items: seq[tuple[label, cmd: string]] = @[]
      var found = false
      for ch in bg.items:
        if ch.kind != nkCompound or ch.tag != "item": continue
        found = true
        var label = ""; var cmd = ""
        var first = true
        for v in ch.items:
          if v.kind != nkStrLit: continue
          if first: label = v.strVal; first = false
          else: cmd = v.strVal
        if cmd.len > 0:
          if label.len == 0: label = cmd
          items.add (label: label, cmd: cmd)
      if found: result.buttons = items
    # (hotkey (binding <id> <chords...>)); a missing group keeps the defaults,
    # an empty one (or a binding with an id we do not know) disables it.
    let kg = root.child("hotkey")
    if kg != nil:
      result.hotkeys = @[]
      for ch in kg.items:
        if ch.kind != nkCompound or ch.tag != "binding": continue
        var id = ""; var chords = ""; var first = true
        for v in ch.items:
          if v.kind != nkStrLit: continue
          if first: id = v.strVal; first = false
          else: chords = v.strVal
        if id.len > 0 and chords.len > 0:
          result.hotkeys.add (id: id, chords: chords)
    # (highlight (rule <pattern> <#rrggbb> [bold] [italic] [underline]
    #   [strike] [blink]) ...);
    # no group means the defaults; old files without the style words keep
    # working (no modifier set).
    let hg = root.child("highlight")
    if hg != nil:
      result.highlight = @[]
      for ch in hg.items:
        if ch.kind != nkCompound or ch.tag != "rule": continue
        var pat = ""; var col = ""
        var rule = (pattern: "", fg: "", bold: false, italic: false,
          underline: false, strike: false, blink: false)
        for v in ch.items:
          case v.kind
          of nkStrLit:
            if pat.len == 0: pat = v.strVal
            elif col.len == 0: col = v.strVal
          of nkIdent:
            case v.ident
            of "bold": rule.bold = true
            of "italic": rule.italic = true
            of "underline": rule.underline = true
            of "strike": rule.strike = true
            of "blink": rule.blink = true
            else: discard
          else: discard
        if pat.len > 0 and col.len > 0:
          rule.pattern = pat
          rule.fg = col
          result.highlight.add rule
  except CatchableError as e:
    # A broken settings file must not stop the app; keep the defaults.
    stderr.writeLine "terminate: ", path, ": ", e.msg, " (using defaults)"

# ------------------------------------------------------------------ writing

func nifHex(ch: char): string =
  ## The reader's hex escape is BARE two upper-hex digits (`\5B`, despite the
  ## error message hinting at `\xNN`).
  "\\" & toHex(ord(ch), 2)

func nifStrLit(s: string): string =
  ## A NIF string literal for any text. openparser's NIF reader has no
  ## `\\`/`\"` escapes: a backslash is `\|`, a double quote `\^`, `\n`/`\t`/
  ## `\r` are the control characters, and the remaining NIF control characters
  ## (`'"()[]{}~`) plus every other non-printable go as `\NN` (bare upper hex) —
  ## so regex patterns like `"- \[\]"` survive the round-trip.
  result = "\""
  for ch in s:
    case ch
    of '\\': result.add "\\|"
    of '"': result.add "\\^"
    of '\'': result.add nifHex(ch)
    of '(': result.add nifHex(ch)
    of ')': result.add nifHex(ch)
    of '[': result.add nifHex(ch)
    of ']': result.add nifHex(ch)
    of '{': result.add nifHex(ch)
    of '}': result.add nifHex(ch)
    of '~': result.add nifHex(ch)
    of '\n': result.add "\\n"
    of '\t': result.add "\\t"
    of '\r': result.add "\\r"
    else:
      # '#' and ':' may sit raw in a string; everything else non-printable
      # must be escaped.
      if ch < ' ' or ch == '\x7F':
        result.add nifHex(ch)
      else:
        result.add ch
  result.add "\""

const
  cmdKeyTokens* = ["enter", "ret", "tab", "esc", "bs", "backspace",
    "space", "up", "down", "left", "right", "home", "end", "pgup",
    "pageup", "pgdn", "pgdown", "pagedown", "ins", "insert", "del",
    "delete", "shift+tab"]

const
  hotkeyChords* = ["newTerminal", "closeTerminal", "splitVertical",
    "splitHorizontal", "zoomIn", "zoomOut", "zoomReset", "settings",
    "fullscreen", "toggleButtons", "copySelection", "pasteClipboard",
    "copyAll", "copyVisible", "scrollBack", "scrollForward",
    "rotateGroupsCW", "rotateGroupsCCW", "swapGroupUp", "swapGroupDown",
    "swapGroupLeft", "swapGroupRight", "focusUp", "focusDown", "focusLeft",
    "focusRight"]
    ## The action ids a `(hotkey (binding ...))` may carry, in settings-dialog
    ## order; every id starts at its compiled default (`defaultHotkeys`) and
    ## an empty binding clears it.
  hotkeyChordTokens* = ["ctrl", "shift", "alt"]
    ## The modifier words a chord may carry (plus the key names below).

proc normalizeChords*(s: string): string =
  ## A chord string in canonical form: lower case, `+`-separated tokens in a
  ## fixed order (ctrl, shift, alt, key), unknown tokens dropped, aliases
  ## folded (`equal`/`plus` -> `plus`, `zero` -> `0`, `return` -> `enter`).
  ## "" when nothing valid is left.
  var mods: array[3, bool]
  var key = ""
  for tok in s.toLowerAscii().split('+'):
    let t = tok.strip()
    case t
    of "ctrl", "control": mods[0] = true
    of "shift": mods[1] = true
    of "alt", "opt", "option", "meta": mods[2] = true
    of "equal": key = "plus"
    of "zero": key = "0"
    of "return": key = "enter"
    else:
      if t.len > 0: key = t
  if key.len == 0: return
  for i in 0 ..< 3:
    if mods[i]: result.add hotkeyChordTokens[i] & "+"
  result.add key

func isCtrlTok(tok: string): bool =
  ## A `{ctrl+<letter>}` token: the control byte is letter AND 31.
  tok.len == 6 and tok[0] == 'c' and tok[1] == 't' and tok[2] == 'r' and
    tok[3] == 'l' and tok[4] == '+' and tok[5] in {'a' .. 'z'}

proc expandCommand*(cmd: string): string =
  ## Replace `{token}` markers with the byte sequence they stand for, so a
  ## button can send keys as well as text: `{enter}` CR, `{tab}`, `{esc}`,
  ## `{bs}`, `{space}`, arrows/home/end/pgup/pgdn/ins/del, `{shift+tab}` and
  ## `{ctrl+<a-z>}`. Tokens are case-insensitive; an unknown `{...}` (or an
  ## unclosed brace) stays literal text.
  result = newStringOfCap(cmd.len)
  var i = 0
  while i < cmd.len:
    if cmd[i] == '{':
      let close = cmd.find('}', i + 1)
      if close > i:
        let tok = cmd[i + 1 ..< close].toLowerAscii()
        if tok in cmdKeyTokens:
          case tok
          of "enter", "ret": result.add '\r'
          of "tab": result.add '\t'
          of "esc": result.add '\x1b'
          of "bs", "backspace": result.add '\x7f'
          of "space": result.add ' '
          of "up": result.add "\x1b[A"
          of "down": result.add "\x1b[B"
          of "right": result.add "\x1b[C"
          of "left": result.add "\x1b[D"
          of "home": result.add "\x1b[H"
          of "end": result.add "\x1b[F"
          of "pgup", "pageup": result.add "\x1b[5~"
          of "pgdn", "pgdown", "pagedown": result.add "\x1b[6~"
          of "ins", "insert": result.add "\x1b[2~"
          of "del", "delete": result.add "\x1b[3~"
          of "shift+tab": result.add "\x1b[Z"
          else: discard
        elif isCtrlTok(tok):
          result.add chr(int(tok[5]) and 31)
        else:
          result.add cmd[i ..< close + 1]   # unknown token: literal
        i = close + 1
        continue
    result.add cmd[i]
    inc i

proc saveConfig*(c: Config, path = configPath()): bool =
  ## Write the settings as a NIF document, creating the directory if needed.
  try:
    createDir parentDir(path)
    var outp = "(.nif27)\n"
    # NIF 2027 has no stand-alone comments: they are suffixes of an atom or
    # tag, `#text#`, on a single line.
    outp.add "(config#Settings for terminate; written by the app, but safe to " &
      "edit by hand - unknown keys are ignored.# :TerminateConfig\n"
    outp.add "  (font\n    (size " & $c.fontSize & "))\n"
    outp.add "  (cursor\n    (blink " &
      (if c.cursorBlink: "true" else: "false") & "))\n"
    outp.add "  (scrollback\n    (lines " & $c.scrollbackLines & "))\n"
    outp.add "  (scroll\n    (speed " & $c.scrollSpeed & "))\n"
    outp.add "  (theme\n    (name \"" & c.themeName & "\"))\n"
    # NB: the comment must be a suffix of the TAG (openparser's NIF lexer
    # rejects '#' after a list's closing paren), is a single `#text#` pair
    # (a second '#' would start a new token, which the lexer rejects) and
    # must not carry the control characters , ; : ( ) [ ] { } ~ @ ' " \ —
    # the comment lexer rejects them outright.
    outp.add "  (hotkey#Key bindings - one binding per line - each naming an "#
    outp.add "    action and its chord. Empty chords free the keys for the "#
    outp.add "    terminal#\n"
    for h in c.hotkeys:
      outp.add "    (binding " & nifStrLit(h.id) & " " &
        nifStrLit(h.chords) & ")\n"
    outp.add "  )\n"
    outp.add "  (minimap\n    (enabled " &
      (if c.minimapEnabled: "true" else: "false") & ")\n"
    outp.add "    (width " & $c.minimapWidth & "))\n"
    outp.add "  (startup#Command typed into every new terminal after its "#
    outp.add " shell starts; empty disables it.#\n"
    outp.add "    (command " & nifStrLit(c.startupCommand) & "))\n"
    # NB: the comment must not contain parens/braces/colons — openparser's
    # NIF comment lexer rejects them.
    outp.add "  (buttons#Command bar buttons, one item per line - a caption "#
    outp.add " and a command; key tokens like enter or ctrl-c send keys.#\n" &
    "    (enabled " & (if c.buttonsEnabled: "true" else: "false") & ")\n" &
    "    (visible " & (if c.buttonsVisible: "true" else: "false") & ")\n"
    for b in c.buttons:
      outp.add "    (item " & nifStrLit(b.label) & " " &
        nifStrLit(b.cmd) & ")\n"
    outp.add "  )\n"
    if c.highlight.len > 0 or c.hexMode != "off":
      outp.add "  (highlight#Regex patterns recoloured at paint time, " &
        "plus optional bold/italic/underline/strike/blink style words.#\n"
      # NB: the comment must be a suffix of the TAG (openparser's NIF lexer
      # rejects '#' after a list's closing paren) and must not contain '#'
      # itself - it would close the comment suffix early.
      outp.add "    (hex#fg/bg paints hex colour literals in their colour or " &
        "as cell background; off disables# " & c.hexMode & ")\n"
      for r in c.highlight:
        outp.add "    (rule " & nifStrLit(r.pattern) & " " &
          nifStrLit(r.fg)
        if r.bold: outp.add " bold"
        if r.italic: outp.add " italic"
        if r.underline: outp.add " underline"
        if r.strike: outp.add " strike"
        if r.blink: outp.add " blink"
        outp.add ")\n"
      outp.add "  )\n"   # close the highlight group
    outp.add ")\n"       # close the config compound
    writeFile(path, outp)
    result = true
  except CatchableError as e:
    stderr.writeLine "terminate: cannot write ", path, ": ", e.msg
    result = false