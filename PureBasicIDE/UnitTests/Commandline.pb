; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the command line parsing (Commandline.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The IDE doesn't keep its initial directory in use on Windows, so it can be deleted while the IDE runs
; https://www.purebasic.fr/english/viewtopic.php?t=60430
ProcedureUnit Commandline_GetInitialDirectory()
  Protected OldSourcePath$ = SourcePath$, Base$ = UnitTestDirectory$ + "initial" + #Separator
  
  CurrentDirectory$ = Base$ + "start" + #Separator
  SourcePath$       = Base$ + "sources" ; can be without separator, it's set in the preferences
  Assert(CreateDirectoryRecursive(CurrentDirectory$))
  Assert(CreateDirectoryRecursive(SourcePath$))
  
  AssertString(GetInitialDirectory(), CurrentDirectory$)
  
  DeleteDirectory(CurrentDirectory$, "")
  AssertString(GetInitialDirectory(), SourcePath$ + #Separator, "initial directory deleted")
  
  DeleteDirectory(SourcePath$, "")
  AssertString(GetInitialDirectory(), PureBasicPath$, "source directory deleted as well")
  
  DeleteDirectory(Base$, "")
  SourcePath$ = OldSourcePath$
EndProcedureUnit
