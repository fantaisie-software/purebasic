; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Only one program runs at a time in the SpiderBasic IDE: the sources which keep the running program when they become the
; active one, the others stop it (WebView.pb).

#SpiderBasic = 1

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

Global NewList TestSources.i()

Procedure AddTestSource(FileName$, ID, IsInProject = #False)
  AddElement(FileList())
  FileList()\FileName$ = FileName$
  FileList()\ID        = ID
  FileList()\ProjectFile = IsInProject ; only tested for being set
  AddElement(TestSources())
  TestSources() = @FileList()
  ProcedureReturn @FileList()
EndProcedure

; The program is running, like after LiveReload_ProgramStarted(). Include$ = "-": not compiled by Compile/Run
Procedure StartProgram(ID, Include$)
  Protected *Program.LiveReloadProgram
  
  WebProgramID = ID
  If Include$ <> "-"
    *Program = AddMapElement(LiveReloadPrograms(), Str(ID))
    ClearList(*Program\Files$())
    If Include$
      AddElement(*Program\Files$())
      *Program\Files$() = Include$
    EndIf
  EndIf
EndProcedure

; Removes what the test has added
Procedure EndTest()
  ForEach TestSources()
    ChangeCurrentElement(FileList(), TestSources())
    DeleteElement(FileList())
  Next TestSources()
  ClearList(TestSources())
  ClearList(ProjectTargets())
  ClearMap(LiveReloadPrograms())
  *ActiveSource = 0
  WebProgramID  = 0
EndProcedure

ProcedureUnit WebProgram_Source()
  Protected *Main    = AddTestSource("/test/Main.sb", 101)
  Protected *Include = AddTestSource("/test/Include.sbi", 102)
  Protected *Other   = AddTestSource("/test/Other.sb", 103)
  Protected *New     = AddTestSource("", 104)

  StartProgram(101, "/test/Include.sbi")

  *ActiveSource = *Main
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Include
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Other
  Assert(WebProgram_IsActiveSource() = #False)
  *ActiveSource = *New
  Assert(WebProgram_IsActiveSource() = #False)

  ; A new source, not saved
  StartProgram(104, "")
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Main
  Assert(WebProgram_IsActiveSource() = #False)

  ; The source of the program has been closed
  StartProgram(199, "")
  Assert(WebProgram_IsActiveSource() = #False)
  
  ; Run without Compile/Run: its included files are unknown, so only its main file is part of it
  ClearMap(LiveReloadPrograms())
  StartProgram(101, "-")
  *ActiveSource = *Main
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Include
  Assert(WebProgram_IsActiveSource() = #False)
  *ActiveSource = *Other
  Assert(WebProgram_IsActiveSource() = #False)
  *ActiveSource = *New
  Assert(WebProgram_IsActiveSource() = #False)
  StartProgram(199, "-")
  *ActiveSource = *Other
  Assert(WebProgram_IsActiveSource() = #False)
  
  ; Its main file set in the compiler options: running Other.sb runs Main.sb
  ChangeCurrentElement(FileList(), *Other)
  FileList()\RunSourceFileName$ = "/test/Main.sb"
  StartProgram(103, "-")
  *ActiveSource = *Main
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Include
  Assert(WebProgram_IsActiveSource() = #False)
  
  EndTest()
EndProcedureUnit

ProcedureUnit WebProgram_Project()
  Protected *InProject = AddTestSource("/project/Window.sb", 201, #True)
  Protected *Include   = AddTestSource("/project/Include.sbi", 202)
  Protected *Other     = AddTestSource("/test/Other2.sb", 203)
  Protected *TargetB   = AddTestSource("/project/MainB.sb", 204, #True) ; main file of another target of the project
  Protected *Program.LiveReloadProgram

  AddElement(ProjectTargets())
  ProjectTargets()\ID        = 301
  ProjectTargets()\IsProject = #True
  ProjectTargets()\RunSourceFileName$ = "/project/MainA.sb"
  StartProgram(301, "/project/Include.sbi")
  *Program = FindMapElement(LiveReloadPrograms(), "301")
  AddElement(*Program\Files$())
  *Program\Files$() = "/project/Window.sb"
  
  *ActiveSource = *InProject
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Include
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *Other
  Assert(WebProgram_IsActiveSource() = #False)
  *ActiveSource = *TargetB ; in the project, but not in the running target
  Assert(WebProgram_IsActiveSource() = #False)
  
  ; Run without Compile/Run: only the target's main file
  ClearMap(LiveReloadPrograms())
  StartProgram(301, "-")
  Protected *MainA = AddTestSource("/project/MainA.sb", 205, #True)
  *ActiveSource = *MainA
  Assert(WebProgram_IsActiveSource())
  *ActiveSource = *InProject
  Assert(WebProgram_IsActiveSource() = #False)
  
  EndTest()
EndProcedureUnit
