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
    highlight*: seq[tuple[pattern, fg: string, bold, italic, underline,
      strike, blink: bool]]
      ## regex -> #rrggbb rules recoloured at paint time (TODO/DOING/DONE and
      ## friends); each rule can also add the bold/italic/underline/strike/
      ## blink style flags

const
  defaultFontSize* = 14
  defaultCursorBlink* = true
  defaultScrollbackLines* = 10_000
  defaultScrollSpeed* = 3
  defaultThemeName* = "dark"
  defaultMinimap* = true
  defaultMinimapWidth* = 14
  defaultHighlightRules*: seq[tuple[pattern, fg: string, bold, italic,
      underline, strike, blink: bool]] = @[
    (pattern: "TODO", fg: "#d75f5f", bold: false, italic: false,
      underline: false, strike: false, blink: false),  # soft red
    (pattern: "DOING", fg: "#d7af5f", bold: false, italic: false,
      underline: false, strike: false, blink: false), # soft amber
    (pattern: "DONE", fg: "#5faf87", bold: false, italic: false,
      underline: false, strike: false, blink: false)] # soft green

proc defaultConfig*(): Config =
  Config(fontSize: defaultFontSize, cursorBlink: defaultCursorBlink,
         scrollbackLines: defaultScrollbackLines,
         scrollSpeed: defaultScrollSpeed,
         themeName: defaultThemeName,
         minimapEnabled: defaultMinimap,
         minimapWidth: defaultMinimapWidth,
         highlight: defaultHighlightRules)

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
    outp.add "  (minimap\n    (enabled " &
      (if c.minimapEnabled: "true" else: "false") & ")\n"
    outp.add "    (width " & $c.minimapWidth & "))\n"
    if c.highlight.len > 0:
      outp.add "  (highlight#Regex patterns recoloured at paint time, " &
        "plus optional bold/italic/underline/strike/blink style words.#\n"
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