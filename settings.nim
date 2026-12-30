## settings: the settings dialog (the gear button in the status bar).
##
## The layout lives in settings.nif; this module only glues the widgets to a
## `Config` value (see config.nim). MainForm shows the form modally; on OK it
## saves and applies the collected value.
import nimvcl/prelude
import nimvcl/controls/[button, checkbox, label, spinedit]
import nimvcl/dsl/formload
import config

loadForm SettingsForm, "settings.nif"

proc loadFrom*(self: SettingsForm, c: Config) =
  ## Fill the widgets from a config value.
  self.fontSizeEdit.value = c.fontSize
  self.blinkCheck.checked = c.cursorBlink
  self.scrollbackEdit.value = c.scrollbackLines
  self.speedEdit.value = c.scrollSpeed

proc collect*(self: SettingsForm): Config =
  ## The widget values as a config value (the caller saves and applies it).
  Config(fontSize: self.fontSizeEdit.value,
         cursorBlink: self.blinkCheck.checked,
         scrollbackLines: self.scrollbackEdit.value,
         scrollSpeed: self.speedEdit.value)

proc okClick(self: SettingsForm, sender: Control) =
  self.modalResult = mrOk

proc cancelClick(self: SettingsForm, sender: Control) =
  self.close()