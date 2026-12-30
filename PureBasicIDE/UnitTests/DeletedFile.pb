; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of a file deleted while it is opened in the IDE (SourceManagement.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Closing the file asked a second time to save it
; https://www.purebasic.fr/english/viewtopic.php?t=82157
ProcedureUnit DeletedFile_Choices()
  EditorWindowWidth = 800
  EditorWindowHeight = 600
  LoadTheme()
  AddTools_Init()
  AddHelpFiles_Init()
  CreateGUI()
  
  NewSource("", #True)
  Protected *First = *ActiveSource
  NewSource("", #True)
  Protected Count = ListSize(FileList())
  
  Assert(DeletedSourceChoice(#PB_MessageRequester_Cancel) = #False)
  Assert(ListSize(FileList()) = Count, "still open")
  Assert(GetSourceModified(*ActiveSource), "marked as modified")
  
  Assert(DeletedSourceChoice(#PB_MessageRequester_No) = #True)
  Assert(ListSize(FileList()) = Count - 1, "closed without another question")
  Assert(*ActiveSource = *First)
EndProcedureUnit
