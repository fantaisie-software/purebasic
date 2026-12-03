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
