; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Unit tests for the files of "Run only one Instance" on Linux and OS X (RunOnce.pb)
; https://www.purebasic.fr/english/viewtopic.php?t=83921

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

CompilerIf #CompileLinux | #CompileMacCocoa
  
  Procedure WriteRunOnceTestFile(FileName$, Content$)
    If CreateFile(0, FileName$)
      WriteString(0, Content$)
      CloseFile(0)
    EndIf
  EndProcedure
  
  Procedure.s ReadRunOnceTestFile(FileName$)
    Protected Content$
    
    If ReadFile(0, FileName$)
      Content$ = ReadString(0, #PB_File_IgnoreEOL)
      CloseFile(0)
    EndIf
    
    ProcedureReturn Content$
  EndProcedure
  
  Procedure InitRunOnceTestFiles()
    RunOnceFile$ = UnitTestDirectory$ + "runonce.txt"
    RunningFile$ = RunOnceFile$ + ".running"
    DeleteFile(RunOnceFile$)
    DeleteFile(RunningFile$)
  EndProcedure
  
  ; No instance is running: this one becomes the running one, and a file left over from a previous session is ignored
  ProcedureUnit RunOnceFirstInstance()
    InitRunOnceTestFiles()
    WriteRunOnceTestFile(RunOnceFile$, "/old.pb" + #LF$)
    WriteRunOnceTestFile(RunningFile$, "0")
    
    Assert(RunOnce_Startup(10) = #False)
    AssertString(ReadRunOnceTestFile(RunningFile$), Str(getpid_()))
    Assert(FileSize(RunOnceFile$) = -1)
    
    RunOnce_End()
    Assert(FileSize(RunningFile$) = -1)
  EndProcedureUnit
  
  ; An instance which isn't the running one (ie: a commandline build) must keep the file of the running one
  ProcedureUnit RunOnceEndKeepsOtherInstance()
    InitRunOnceTestFiles()
    WriteRunOnceTestFile(RunningFile$, Str(getpid_() + 1))
    
    RunOnce_End()
    AssertString(ReadRunOnceTestFile(RunningFile$), Str(getpid_() + 1))
    DeleteFile(RunningFile$)
  EndProcedureUnit
  
CompilerEndIf
