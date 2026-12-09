; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the form loading (FormDesigner/opensave.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; A form indented with tabs must give the same variable names
; https://www.purebasic.fr/english/viewtopic.php?t=90049
ProcedureUnit OpenForm_TabIndent()
  AssertString(OpenReadTrim(#TAB$ + " " + #TAB$ + "Window_0 " + #TAB$), "Window_0")
  AssertString(OpenReadTrim("  a" + #TAB$ + "b  "), "a" + #TAB$ + "b", "inner tabs are kept")
  AssertString(OpenReadTrim(" " + #TAB$ + " "), "")
EndProcedureUnit

; Same, with the procedures which read the lines of a form
ProcedureUnit OpenForm_TabInsideLine()
  AssertString(OpenReadProcName("Window_0 =" + #TAB$ + "OpenWindow(#PB_Any, 0, 0, 100, 100)"), "OpenWindow")
  AssertString(OpenReadProcName("ButtonGadget" + #TAB$ + "(#Button_0, 0, 0, 100, 25)"), "ButtonGadget")
  
  AddElement(FormWindows())
  
  AddElement(FormWindows()\FormGadgets())
  OpenReadGadgetParams("Button_0" + #TAB$ + "= ButtonGadget(#PB_Any, 10, 20, 100, 25, " + Chr(34) + "Test" + Chr(34) + ")")
  AssertString(FormWindows()\FormGadgets()\variable, "Button_0")
  
  AddElement(FormWindows()\FormGadgets())
  OpenReadGadgetParams("ButtonGadget(" + #TAB$ + "#Button_1" + #TAB$ + "=" + #TAB$ + "5, 10, 20, 100, 25, " + Chr(34) + "Test" + Chr(34) + ")")
  AssertString(FormWindows()\FormGadgets()\variable, "Button_1")
  Assert(FormWindows()\FormGadgets()\explicitId = 5)
  
  DeleteElement(FormWindows())
EndProcedureUnit
