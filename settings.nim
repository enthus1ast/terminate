## settings: the settings dialog (the gear button in the status bar).
##
## The layout lives in settings.nif; this module only glues the widgets to a
## `Config` value (see config.nim). MainForm shows the form modally; on OK it
## saves and applies the collected value.
import nimvcl/prelude
import nimvcl/controls/[button, checkbox, combobox, label, spinedit]
import nimvcl/dsl/formload
import config

loadForm SettingsForm, "settings.nif"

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

proc collect*(self: SettingsForm): Config =
  ## The widget values as a config value (the caller saves and applies it).
  Config(fontSize: self.fontSizeEdit.value,
         cursorBlink: self.blinkCheck.checked,
         scrollbackLines: self.scrollbackEdit.value,
         scrollSpeed: self.speedEdit.value,
         themeName: (if self.themeCombo.text == "Light": "light"
                     else: "dark"))

proc okClick(self: SettingsForm, sender: Control) =
  self.modalResult = mrOk

proc cancelClick(self: SettingsForm, sender: Control) =
  self.close()