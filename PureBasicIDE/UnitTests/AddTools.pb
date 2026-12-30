; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the external tools (AddTools.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Runs a tool which writes its working directory to a file, and returns this directory
Procedure.s RunDirectoryTool(WorkingDir$)
  Protected Output$ = UnitTestDirectory$ + "ToolDirectory.txt", Result$, Target.CompileTarget
  
  AddElement(ToolsList())
  CompilerIf #CompileWindows
    ToolsList()\CommandLine$ = GetEnvironmentVariable("ComSpec")
    ToolsList()\Arguments$   = "/C cd > " + #DQUOTE$ + Output$ + #DQUOTE$
  CompilerElse
    ToolsList()\CommandLine$ = "/bin/sh"
    ToolsList()\Arguments$   = "-c " + #DQUOTE$ + "pwd > '" + Output$ + "'" + #DQUOTE$
  CompilerEndIf
  ToolsList()\WorkingDir$ = WorkingDir$
  ToolsList()\Flags       = 1 | 2 ; wait, hidden
  
  OpenWindow(#WINDOW_Main, 0, 0, 100, 100, "", #PB_Window_Invisible)
  CommandlineBuild = 1 ; the main window isn't disabled while waiting
  QuietBuild = 1
  AddTools_ExecuteCurrent(#TRIGGER_Menu, @Target) ; an unsaved source
  QuietBuild = 0
  CommandlineBuild = 0
  CloseWindow(#WINDOW_Main)
  DeleteElement(ToolsList())
  
  If ReadFile(0, Output$)
    Result$ = Trim(ReadString(0))
    CloseFile(0)
    DeleteFile(Output$)
  EndIf
  ProcedureReturn GetFilePart(Result$) ; the temporary directory can be a link, or a short name
EndProcedure

; The current directory of the IDE isn't its initial one on Windows: a tool must not be run there
; https://www.purebasic.fr/english/viewtopic.php?t=60430
ProcedureUnit AddTools_WorkingDirectory()
  CurrentDirectory$ = UnitTestDirectory$ + "start" + #Separator
  CreateDirectoryRecursive(CurrentDirectory$ + "sub")
  CreateDirectoryRecursive(UnitTestDirectory$ + "full")
  
  AssertString(RunDirectoryTool(""), "start", "unsaved source, no working directory")
  AssertString(RunDirectoryTool("sub"), "sub", "relative working directory")
  AssertString(RunDirectoryTool(UnitTestDirectory$ + "full"), "full", "full path")
EndProcedureUnit
