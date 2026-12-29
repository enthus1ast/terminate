## terminate: main program.
##
## A Terminator-style terminal emulator: libghostty-vt (via the nimghostty
## wrapper in vendor/nimghostty) does the VT emulation, nimvcl draws the form.
## libghostty-vt must be built once:
##   cd vendor/nimghostty && nimble buildghostty
import std/os
import nimvcl/prelude
# nimrad: imports begin
{.push warning[UnusedImport]: off.}
import unit1
{.pop.}
# nimrad: imports end
# nimrad: fonts begin
# nimrad: fonts end

const
  appTitle {.strdefine.} = ""            # Project > Options: Application title
  appVersion {.strdefine, used.} = ""    # Project > Options: Version

proc main() =
  Application.init()
  # nimrad: forms begin
  let mainForm = newMainForm()
  # nimrad: forms end
  when appTitle.len > 0:
    mainForm.caption = appTitle
  if "--smoke" in commandLineParams():
    # Hidden flag: show the form, paint one frame and exit (used by tests).
    mainForm.show()
    Application.processMessages()
    Application.shutdown()
  else:
    Application.run(mainForm)

main()