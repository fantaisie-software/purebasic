; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the temporary source file given to the compiler (CompilerInterface.pb), see README.md.

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; https://www.purebasic.fr/english/viewtopic.php?t=87617
ProcedureUnit CompilerInterface_TempSourceFile()
  Protected File$, Previous$, Source$
  
  TempPath$ = UnitTestDirectory$
  Source$ = WriteTestSource("Debug 1", "Source.pb")
  
  File$ = NewTempSourceFile()
  Assert(File$ <> "")
  AssertString(File$, TempSourceFile$)
  Assert(CopyFile(Source$, File$))
  
  CompilerIf #CompileWindows = 0
    Assert(GetFileAttributes(RTrim(GetPathPart(File$), "/")) & $1FF = $1C0, "only the user can open the directory")
    
    ; a read-only source gives a read-only copy: it must not block the next compilation
    SetFileAttributes(File$, #PB_FileSystem_ReadUser)
    Previous$ = File$
    File$ = NewTempSourceFile()
    Assert(File$ <> Previous$, "the name can't be guessed")
    Assert(FileSize(GetPathPart(Previous$)) = -1, "the previous directory is deleted")
    Assert(CopyFile(Source$, File$))
  CompilerEndIf
  
  DeleteTempSourceFile()
  Assert(FileSize(File$) = -1)
  AssertString(TempSourceFile$, "")
  CompilerIf #CompileWindows = 0
    Assert(FileSize(GetPathPart(File$)) = -1, "the directory is deleted")
    
    TempPath$ = UnitTestDirectory$ + "Missing/"
    AssertString(NewTempSourceFile(), "", "no predictable name when the directory can't be created")
  CompilerEndIf
EndProcedureUnit
