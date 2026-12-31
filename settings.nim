## settings: the settings dialog (the gear button in the status bar).
##
## The layout lives in settings.nif; this module only glues the widgets to a
## `Config` value (see config.nim). MainForm shows the form modally; on OK it
## saves and applies the collected value.
##
## The highlight rules (regex -> #rrggbb, TODO/DOING/DONE by default) have no
## fixed place in the layout: their rows are built in code from the config in
## `loadFrom` into the hlBox ScrollBox, which auto-sizes its content and shows
## a scrollbar once the rows overflow it. The dialog is a singleton, so the
## rows are rebuilt on every open.
import std/[sequtils, strutils]
import nimvcl/prelude
import nimvcl/controls/[button, checkbox, combobox, edit, label, scrollbox, spinedit]
import nimvcl/controls/colordialog
import nimvcl/dsl/formload
import nimvcl/graphics/color
import config

loadForm SettingsForm, "settings.nif"

const
  hlRowH = 34'f32    ## row height inside the hlBox (content coordinates)

type
  HlRow = ref object      ## one highlight rule: pattern edit + colour button
    edit: Edit
    btn: Button
    delBtn: Button
    fg: string

var hlRows: seq[HlRow]    ## the live rows; the dialog is a singleton

proc placeRow(row: HlRow) =
  ## Place the row's widgets at its index in `hlRows` (hlBox content coords).
  let i = hlRows.len - 1
  row.edit.top = hlRowH * i.float32
  row.btn.top = row.edit.top
  row.delBtn.top = row.edit.top

proc removeHlRow(self: SettingsForm, row: HlRow) =
  row.edit.free()
  row.btn.free()
  row.delBtn.free()
  var j = 0
  for k in 0 ..< hlRows.len:
    if hlRows[k] == row: continue
    hlRows[j] = hlRows[k]
    if j != k:  # the shifted row moved: re-place it
      placeRow(hlRows[j])
    inc j
  hlRows.setLen j

proc addHlRow(self: SettingsForm, pattern, fg: string) =
  ## A rule row inside the hlBox: pattern edit, a colour-swatch button (opens
  ## the colour picker) and a remove button. The row keeps its colour in
  ## `fg`; the box tracks the content height, so no manual relayout is needed.
  let row = HlRow(fg: fg)
  hlRows.add row
  row.edit = newEdit(self.hlBox, pattern, 0, 0, 180)
  row.btn = newButton(self.hlBox, fg, 188, 0, 96)
  try: row.btn.color = parseColor(fg) except ValueError: discard
  row.delBtn = newButton(self.hlBox, "✕", 292, 0, 60)
  placeRow(row)
  let r = row
  row.btn.onClick = proc(s: Control) =
    var c = clBlack
    try: c = parseColor(r.fg) except ValueError: discard
    if pickColor(c, "Highlight colour"):
      r.fg = c.toHex()
      r.btn.caption = r.fg
      r.btn.color = c
  row.delBtn.onClick = proc(s: Control) = self.removeHlRow(r)

proc addRowClick(self: SettingsForm, sender: Control) =
  self.addHlRow("", "#ff5f5f")

proc loadFrom*(self: SettingsForm, c: Config) =
  ## Fill the widgets from a config value.
  self.fontSizeEdit.value = c.fontSize
  self.blinkCheck.checked = c.cursorBlink
  self.scrollbackEdit.value = c.scrollbackLines
  self.speedEdit.value = c.scrollSpeed
  # The items are fixed, so they go in code rather than the form file.
  if self.themeCombo.count == 0:
    self.themeCombo.add "Dark"
    self.themeCombo.add "Light"
  self.themeCombo.text = if c.themeName == "light": "Light" else: "Dark"
  # The highlight rows are dynamic: rebuild them from the config.
  for r in hlRows:
    r.edit.free()
    r.btn.free()
    r.delBtn.free()
  hlRows.setLen 0
  for rule in c.highlight:
    self.addHlRow(rule.pattern, rule.fg)

proc collect*(self: SettingsForm): Config =
  ## The widget values as a config value (the caller saves and applies it).
  result = Config(fontSize: self.fontSizeEdit.value,
         cursorBlink: self.blinkCheck.checked,
         scrollbackLines: self.scrollbackEdit.value,
         scrollSpeed: self.speedEdit.value,
         themeName: (if self.themeCombo.text == "Light": "light"
                     else: "dark"))
  for r in hlRows:
    let pat = r.edit.text.strip()
    if pat.len > 0 and not result.highlight.anyIt(it.pattern == pat):
      result.highlight.add (pattern: pat, fg: r.fg)

proc okClick(self: SettingsForm, sender: Control) =
  self.modalResult = mrOk

proc cancelClick(self: SettingsForm, sender: Control) =
  self.close()
