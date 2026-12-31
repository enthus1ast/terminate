## highlights: regex rules that recolour matching text at paint time.
##
## The first use case is TODO/DOING/DONE markers in files edited in the
## terminal, but any regex -> colour rule works. Rules come from the
## `(highlight (rule <pattern> <#rrggbb>) ...)` group in config.nif; with
## no group the defaults below apply.
##
## Each rule can also carry style modifiers (bold, italic, underline,
## strikethrough, blink); they are
## OR-ed into the matching cells' style flags, so the run painter picks the
## face / blink phase up from there.
##
## Integration lives in TermPane's paint: the row's text is scanned once,
## matching cells get their style's fg (and flags) replaced in a per-row
## scratch copy, and the existing style-run painter splits and colours them
## from there.

import std/[re, strutils]
import nimghostty

type
  Rule* = object
    re*: Regex          ## the pattern
    lit*: string        ## cheap prefilter: the pattern when it has no
                        ## metacharacters, else "" (always scan)
    color*: GhosttyColorRgb
    bold*, italic*, underline*, strike*, blink*: bool ## style modifiers

proc hexDigit(ch: char): int =
  if ch in {'0' .. '9'}: ord(ch) - ord('0')
  elif ch in {'a' .. 'f'}: ord(ch) - ord('a') + 10
  elif ch in {'A' .. 'F'}: ord(ch) - ord('A') + 10
  else: raise newException(ValueError, "not a hex digit")

proc hex2(n: string): int = hexDigit(n[0]) * 16 + hexDigit(n[1])

proc parseHexColor*(s: string, c: var GhosttyColorRgb): bool =
  ## `#rgb` or `#rrggbb` (any case) into `c`.
  if s.len != 4 and s.len != 7: return false
  if s[0] != '#': return false
  try:
    if s.len == 4:
      c = GhosttyColorRgb(r: uint8(hexDigit(s[1]) * 17),
                          g: uint8(hexDigit(s[2]) * 17),
                          b: uint8(hexDigit(s[3]) * 17))
    else:
      c = GhosttyColorRgb(r: uint8(hex2(s[1 .. 2])),
                          g: uint8(hex2(s[3 .. 4])),
                          b: uint8(hex2(s[5 .. 6])))
    result = true
  except CatchableError:
    result = false

proc compile*(pattern: string, color: GhosttyColorRgb, bold, italic,
    underline, strike, blink: bool): Rule =
  ## One rule; `lit` is the pattern itself when it is regex-free (the common
  ## case) so painting can skip the regex behind a single `contains`.
  result.color = color
  result.bold = bold
  result.italic = italic
  result.underline = underline
  result.strike = strike
  result.blink = blink
  var meta = false
  for ch in pattern:
    if ch in {'.', '*', '+', '?', '(', ')', '[', ']', '{', '}', '|', '^',
        '$', '\\'}:
      meta = true
      break
  result.lit = (if meta: "" else: pattern)
  result.re = re(pattern)

var gRules: seq[Rule]

proc setRules*(defs: openArray[tuple[pattern, fg: string, bold, italic,
    underline, strike, blink: bool]]) =
  ## (Re)build the rule list; unparsable patterns/colors are skipped with a
  ## note on stderr instead of taking the app down.
  gRules.setLen(0)
  for (p, c, b, i, u, s, k) in defs:
    var col: GhosttyColorRgb
    if not parseHexColor(c, col):
      stderr.writeLine "terminate: bad highlight colour \"", c, "\" for \"",
        p, "\" (rule skipped)"
      continue
    try:
      gRules.add compile(p, col, b, i, u, s, k)
    except RegexError:
      stderr.writeLine "terminate: bad highlight regex \"", p,
        "\" (rule skipped)"

proc anyRules*(): bool = gRules.len > 0

type Span* = tuple[a, b: int, color: GhosttyColorRgb, bold, italic,
                  underline, strike, blink: bool]

proc spans*(text: string, sp: var seq[Span]) =
  ## The regex matches in `text`, appended into the caller's scratch `sp`
  ## (which is reset here); reused across rows and frames to keep painting
  ## allocation-free.
  sp.setLen(0)
  for rule in gRules:
    if rule.lit.len > 0 and not text.contains(rule.lit): continue
    # findBounds returns (first, last-INCLUSIVE); store [a, b+1).
    var pos = 0
    while pos <= text.len:
      let (a, b) = text.findBounds(rule.re, pos)
      if a < 0: break
      sp.add (a, b + 1, rule.color, rule.bold, rule.italic, rule.underline,
        rule.strike, rule.blink)
      if b + 1 == a: break # zero-width match: stop rather than spin
      pos = b + 1