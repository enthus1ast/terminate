## settings: the settings dialog (the gear button in the status bar).
##
## The layout lives in settings.nif; this module only glues the widgets to a
## `Config` value (see config.nim). MainForm shows the form modally; on OK it
## saves and applies the collected value.
##
## The dialog has two pages (a PageControl): "General" (the fixed controls,
## all in settings.nif) and "Highlights" (the regex rules). The highlight
## rules (regex -> #rrggbb + bold/italic/blink, TODO/DOING/DONE by default)
## have no fixed place in the layout: their rows are built in code from the
## config in `loadFrom` into the hlBox ScrollBox, which auto-sizes its content
## and shows a scrollbar once the rows overflow it. The dialog is a singleton,
## so the rows are rebuilt on every open.
import std/[sequtils, strutils]
import nimvcl/prelude
import nimvcl/controls/[button, checkbox, combobox, edit, label, pagecontrol,
                       scrollbox, spinedit]
import nimvcl/controls/colordialog
import nimvcl/dsl/formload
import nimvcl/graphics/color
import config

loadForm SettingsForm, "settings.nif"

const
  hlRowH = 34'f32    ## row height inside the hlBox (content coordinates)

type
  HlRow = ref object      ## one highlight rule: pattern edit, colour button,
                          ## style checkboxes (bold/italic/underline/strike/
                          ## blink), remove button
    edit: Edit
    btn: Button
    bold, ital, under, strike, blink: CheckBox
    delBtn: Button
    fg: string

var hlRows: seq[HlRow]    ## the live rows; the dialog is a singleton

type
  BtRow = ref object      ## one command button: caption edit, command
                          ## edit (with {enter}/... tokens) and remove button
    labelEdit: Edit
    cmdEdit: Edit
    delBtn: Button

var btRows: seq[BtRow]    ## the live button rows; the dialog is a singleton

type
  HkRow = ref object      ## one hotkey binding: the action's name, a chord
                          ## edit and a reset button back to the default
    name: Label
    edit: Edit
    resetBtn: Button

var hkRows: seq[HkRow]    ## the live hotkey rows; the dialog is a singleton

proc placeRow(row: HlRow) =
  ## Place the row's widgets at its index in `hlRows` (hlBox content coords).
  let i = hlRows.len - 1
  row.edit.top = hlRowH * i.float32
  row.btn.top = row.edit.top
  row.bold.top = row.edit.top
  row.ital.top = row.edit.top
  row.under.top = row.edit.top
  row.strike.top = row.edit.top
  row.blink.top = row.edit.top
  row.delBtn.top = row.edit.top

proc removeHlRow(self: SettingsForm, row: HlRow) =
  row.edit.free()
  row.btn.free()
  row.bold.free()
  row.ital.free()
  row.under.free()
  row.strike.free()
  row.blink.free()
  row.delBtn.free()
  var j = 0
  for k in 0 ..< hlRows.len:
    if hlRows[k] == row: continue
    hlRows[j] = hlRows[k]
    if j != k:  # the shifted row moved: re-place it
      placeRow(hlRows[j])
    inc j
  hlRows.setLen j

proc addHlRow(self: SettingsForm, pattern, fg: string, bold, italic,
    underline, strike, blink: bool) =
  ## A rule row inside the hlBox: pattern edit, a colour-swatch button (opens
  ## the colour picker), style checkboxes (bold, italic, underline, strike,
  ## blink) and a remove button. The row keeps its colour in `fg`; the box
  ## tracks the content height, so no manual relayout is needed.
  let row = HlRow(fg: fg)
  hlRows.add row
  row.edit = newEdit(self.hlBox, pattern, 0, 0, 170)
  row.btn = newButton(self.hlBox, fg, 176, 0, 90)
  try: row.btn.color = parseColor(fg) except ValueError: discard
  row.bold = newCheckBox(self.hlBox, "Bold", bold, 272, 0)
  row.ital = newCheckBox(self.hlBox, "Italic", italic, 340, 0)
  row.under = newCheckBox(self.hlBox, "Underline", underline, 412, 0)
  row.strike = newCheckBox(self.hlBox, "Strike", strike, 510, 0)
  row.blink = newCheckBox(self.hlBox, "Blink", blink, 582, 0)
  row.bold.hint = "Paint the match in bold"
  row.ital.hint = "Paint the match in italic"
  row.under.hint = "Underline the match"
  row.strike.hint = "Strike the match through"
  row.blink.hint = "Make the match blink (follows the caret blink phase)"
  row.delBtn = newButton(self.hlBox, "✕", 644, 0, 36)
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

proc placeBtRow(row: BtRow, i: int) =
  row.labelEdit.top = hlRowH * i.float32
  row.cmdEdit.top = row.labelEdit.top
  row.delBtn.top = row.labelEdit.top

proc removeBtRow(self: SettingsForm, row: BtRow) =
  row.labelEdit.free()
  row.cmdEdit.free()
  row.delBtn.free()
  var j = 0
  for k in 0 ..< btRows.len:
    if btRows[k] == row: continue
    btRows[j] = btRows[k]
    if j != k: placeBtRow(btRows[j], j)
    inc j
  btRows.setLen j

proc addBtRow(self: SettingsForm, label, cmd: string) =
  ## A button row inside btnBox: caption edit, command edit, remove button.
  let row = BtRow()
  btRows.add row
  row.labelEdit = newEdit(self.btnBox, label, 0, 0, 150)
  row.cmdEdit = newEdit(self.btnBox, cmd, 158, 0, 470)
  row.cmdEdit.hint = "Sent to the terminal; {enter}, {ctrl+c}, {up} ... send key sequences"
  row.delBtn = newButton(self.btnBox, "✕", 640, 0, 36)
  placeBtRow(row, btRows.len - 1)
  let r = row
  row.delBtn.onClick = proc(s: Control) = self.removeBtRow(r)
  # Keep the new row in view when the list already overflows the box.
  self.btnBox.scrollTo(self.btnBox.scrollPosX, self.btnBox.maxScrollY)

proc btnAddClick(self: SettingsForm, sender: Control) =
  self.addBtRow("", "")

proc hkResetClick(self: SettingsForm, sender: Control) =
  # Every chord back to its compiled default; OK still saves the result.
  for i in 0 ..< hkRows.len:
    let d = defaultHotkeys.filterIt(it.id == hkRows[i].edit.text)
    if d.len > 0: hkRows[i].edit.text = d[0].chords

proc placeHkRow(row: HkRow, i: int) =
  row.name.top = hlRowH * i.float32
  row.edit.top = row.name.top
  row.resetBtn.top = row.name.top

proc addHkRow(self: SettingsForm, id, chords: string) =
  ## A binding row inside hkBox: the action's name, a chord edit and a reset
  ## button. The row keeps its id in the edit's text; the box tracks the
  ## content height, so no manual relayout is needed.
  let row = HkRow()
  hkRows.add row
  row.name = newLabel(self.hkBox, id, 0, 0, 220)
  row.edit = newEdit(self.hkBox, chords, 228, 0, 330)
  row.edit.hint = "Chord like ctrl+shift+c: ctrl/shift/alt plus a key; " &
    "empty frees the keys for the terminal"
  row.resetBtn = newButton(self.hkBox, "Reset", 568, 0, 76)
  let d = defaultHotkeys.filterIt(it.id == id)
  let def = if d.len > 0: d[0].chords else: ""
  if def.len == 0:
    row.resetBtn.enabled = false
  else:
    let r = row
    row.resetBtn.onClick = proc(s: Control) = r.edit.text = def
  placeHkRow(row, hkRows.len - 1)
  # Keep the new row in view when the list already overflows the box.
  self.hkBox.scrollTo(self.hkBox.scrollPosX, self.hkBox.maxScrollY)

proc addRowClick(self: SettingsForm, sender: Control) =
  self.addHlRow("", "#ff5f5f", false, false, false, false, false)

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
  if self.hexCombo.count == 0:
    self.hexCombo.add "Off"
    self.hexCombo.add "Foreground"
    self.hexCombo.add "Background"
  self.hexCombo.text =
    case c.hexMode
    of "fg": "Foreground"
    of "bg": "Background"
    else: "Off"
  self.miniCheck.checked = c.minimapEnabled
  self.mmWidthEdit.value = c.minimapWidth
  self.startupEdit.text = c.startupCommand
  self.btnEnableCheck.checked = c.buttonsEnabled
  # The command-button rows are dynamic: rebuild them from the config.
  for r in btRows:
    r.labelEdit.free()
    r.cmdEdit.free()
    r.delBtn.free()
  btRows.setLen 0
  for b in c.buttons:
    self.addBtRow(b.label, b.cmd)
  # The hotkey rows are dynamic: one per known action, filled from the
  # config (missing entries keep the compiled default).
  for r in hkRows:
    r.name.free()
    r.edit.free()
    r.resetBtn.free()
  hkRows.setLen 0
  for id in hotkeyChords:
    let d = defaultHotkeys.filterIt(it.id == id)
    var chords = if d.len > 0: d[0].chords else: ""
    let h = c.hotkeys.filterIt(it.id == id)
    if h.len > 0: chords = h[0].chords
    self.addHkRow(id, chords)
  # The highlight rows are dynamic: rebuild them from the config.
  for r in hlRows:
    r.edit.free()
    r.btn.free()
    r.bold.free()
    r.ital.free()
    r.under.free()
    r.strike.free()
    r.blink.free()
    r.delBtn.free()
  hlRows.setLen 0
  for rule in c.highlight:
    self.addHlRow(rule.pattern, rule.fg, rule.bold, rule.italic,
      rule.underline, rule.strike, rule.blink)

proc collect*(self: SettingsForm): Config =
  ## The widget values as a config value (the caller saves and applies it).
  result = Config(fontSize: self.fontSizeEdit.value,
         cursorBlink: self.blinkCheck.checked,
         scrollbackLines: self.scrollbackEdit.value,
         scrollSpeed: self.speedEdit.value,
         themeName: (if self.themeCombo.text == "Light": "light"
                     else: "dark"),
         minimapEnabled: self.miniCheck.checked,
         minimapWidth: self.mmWidthEdit.value,
         startupCommand: self.startupEdit.text.strip(),
         buttonsEnabled: self.btnEnableCheck.checked,
         hexMode: (case self.hexCombo.text
                   of "Foreground": "fg"
                   of "Background": "bg"
                   else: "off"))
  result.buttons = @[]   # the rows below ARE the definition (empty = no bar)
  for r in btRows:
    let cmd = r.cmdEdit.text.strip()
    if cmd.len == 0: continue
    var label = r.labelEdit.text.strip()
    if label.len == 0: label = cmd
    result.buttons.add (label: label, cmd: cmd)
  for r in hlRows:
    let pat = r.edit.text.strip()
    if pat.len > 0 and not result.highlight.anyIt(it.pattern == pat):
      result.highlight.add (pattern: pat, fg: r.fg, bold: r.bold.checked,
        italic: r.ital.checked, underline: r.under.checked,
        strike: r.strike.checked, blink: r.blink.checked)
  # The hotkey rows ARE the binding list: one entry per known action, the
  # chord normalised (empty = unbound, the keys go to the terminal).
  result.hotkeys = @[]
  for r in hkRows:
    let id = r.name.caption
    let chords = normalizeChords(r.edit.text)
    if chords.len > 0 and not result.hotkeys.anyIt(it.id == id):
      result.hotkeys.add (id: id, chords: chords)

proc okClick(self: SettingsForm, sender: Control) =
  self.modalResult = mrOk

proc cancelClick(self: SettingsForm, sender: Control) =
  self.close()
