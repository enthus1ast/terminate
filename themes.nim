## Themes: the app chrome (nimvcl `Theme`) plus the terminal colours
## (default fg/bg and the 16 ANSI colours; the 256-colour ramp stays the
## library's built-in one). Two themes ship: "dark" (the terminal's classic
## black-on-white look) and "light" (white background, dark text, and a
## light-friendly ANSI palette so `ls --color` & co. stay readable).
##
## More themes (tinted-theming schemes, user themes from config.nif) can be
## added as new entries in `termTheme`/`appTheme` without touching the panes.

import nimghostty
import nimvcl/core/[application, theme]

type TermTheme* = object
  name*: string
  fg*, bg*: GhosttyColorRgb
  ansi16*: array[16, GhosttyColorRgb]
  useDefaultPal*: bool ## keep the library's palette entirely (dark theme)

func c(r, g, b: uint8): GhosttyColorRgb = GhosttyColorRgb(r: r, g: g, b: b)

proc termTheme*(name: string): TermTheme =
  ## The terminal theme for a config name; unknown names mean dark.
  if name == "light":
    # base16 "default light" for the ANSI colours, near-black on white.
    result = TermTheme(name: "light", fg: c(28, 28, 28), bg: c(255, 255, 255))
    result.ansi16 = [
      c(0x18, 0x18, 0x18), c(0xab, 0x46, 0x42), c(0xa1, 0xb5, 0x6c),
      c(0xf7, 0xca, 0x88), c(0x7c, 0xaf, 0xc2), c(0xba, 0x8b, 0xaf),
      c(0x86, 0xc1, 0xb9), c(0xd8, 0xd8, 0xd8),
      c(0x58, 0x58, 0x58), c(0xab, 0x46, 0x42), c(0xa1, 0xb5, 0x6c),
      c(0xf7, 0xca, 0x88), c(0x7c, 0xaf, 0xc2), c(0xba, 0x8b, 0xaf),
      c(0x86, 0xc1, 0xb9), c(0xf8, 0xf8, 0xf8)]
  else:
    # The library's built-in palette; just declare the classic fg/bg.
    result = TermTheme(name: "dark", fg: c(255, 255, 255),
                       bg: c(0, 0, 0), useDefaultPal: true)

proc applyTermTheme*(t: Terminal, th: TermTheme) =
  t.setColors(th.fg, th.bg)
  if not th.useDefaultPal:
    var pal = defaultPalette()
    for i in 0 ..< 16: pal[i] = th.ansi16[i]
    t.setPalette(pal)

proc applyAppTheme*(name: string) =
  ## Switches the whole window's chrome (nimvcl repaints every form).
  Application.theme = if name == "light": themeLight() else: themeDark()