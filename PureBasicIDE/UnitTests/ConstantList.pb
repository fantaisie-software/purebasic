; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the constant list of the structure viewer (StructureViewer.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; A backslash was displayed twice
; https://www.purebasic.fr/english/viewtopic.php?t=81961
ProcedureUnit ConstantList_Backslash()
  AssertString(ConstantDisplayValue("2", "\\"), "\")
  AssertString(ConstantDisplayValue("2", "C:\\new"), "C:\new")
  AssertString(ConstantDisplayValue("2", "a\nb\r"), "a\nb\r", "new lines stay visible")
  AssertString(ConstantDisplayValue("0", "12"), "12")
EndProcedureUnit
