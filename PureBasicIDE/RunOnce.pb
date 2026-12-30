; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; "Run only one Instance" on Linux and OS X: a second instance writes its files to RunOnceFile$ and quits, and the
; running one (its PID is in RunningFile$) opens them.
;
; The OS specific file must set RunOnceFile$ and RunningFile$ in OSStartupCode(), and have the procedures declared below

CompilerIf #CompileLinux | #CompileMacCocoa
  
  Declare IsRunningIDEInstance(PID)
  Declare EmitRunOnceSignal(RunningPID)
  
  CompilerIf #CompileMacCocoa
    Declare ReceiveOpenDocumentEvent()
  CompilerEndIf
  
  Procedure RunOnceSignalReceived()
    Static HandledContent$ ; content of a RunOnce file which couldn't be deleted
    Protected NewList ReceivedFiles.s()
    Protected Content$, IsNew
    
    If ReadFile(#FILE_RunOnce, RunOnceFile$)
      
      While Eof(#FILE_RunOnce) = 0
        AddElement(ReceivedFiles())
        ReceivedFiles() = ReadString(#FILE_RunOnce)
        Content$ + ReceivedFiles() + #LF$
        
        ;If Left(FileName$, 7) = "--LINE "
        ;  ; apply the current line commandline option
        ;  InitialSourceLine = Val(Right(FileName$, Len(FileName$)-7))
        ;  If InitialSourceLine > 0 And InitialSourceLine < GetLinesCount(*ActiveSource) ; apply the -l option
        ;    ChangeActiveLine(InitialSourceLine, -5)
        ;  EndIf
        ;ElseIf FileName$ <> ""
        ;  LoadSourceFile(FileName$)
        ;EndIf
        
        ; NOTE: Trying to open the files from here will cause the IDE to lock up on Linux x64,
        ;   so we add the names to this list (which is empty after startup), and the main loop
        ;   checks for the size of this list and opens it from there (see PureBasic.pb)
        ;
        ;   We still have the file reading in here, as all this could happen multiple times in succession
        ;   when PB files are opened by a file explorer etc.
        ;
      Wend
      CloseFile(#FILE_RunOnce)
      
      ; If the RunOnce file can't be deleted, RunOnce_Timer() finds it again at every check: only open its files once
      ;
      If DeleteFile(RunOnceFile$)
        HandledContent$ = ""
        IsNew = #True
      ElseIf Content$ <> HandledContent$
        HandledContent$ = Content$
        IsNew = #True
      EndIf
      
      If IsNew
        ForEach ReceivedFiles()
          AddElement(OpenFilesCommandLine())
          OpenFilesCommandLine() = ReceivedFiles()
        Next ReceivedFiles()
        
        ; Still need the SetWindowForeground here, as apparently it has no effect if we delay it until after the X message
        SetWindowForeground(#WINDOW_Main)
        ;ResizeMainWindow()
      EndIf
    EndIf
  EndProcedure
  
  Procedure RunOnce_Timer()
    If Editor_RunOnce And FileSize(RunOnceFile$) >= 0
      RunOnceSignalReceived()
    EndIf
  EndProcedure
  
  ; Check regularly if another instance has written the RunOnce file. Only call it once the IDE is ready: a file sent
  ; during the startup waits until then.
  Procedure RunOnce_StartTimer()
    AddWindowTimer(#WINDOW_Main, #TIMER_RunOnce, 500)
    BindEvent(#PB_Event_Timer, @RunOnce_Timer(), #WINDOW_Main, #TIMER_RunOnce)
  EndProcedure
  
  ; Returns the PID of the running instance, or 0 (this one is then the running instance)
  Procedure IsEditorRunning()
    Protected IsRunning, PID
    
    IsRunning = 0
    
    If ReadFile(#FILE_RunOnce, RunningFile$)
      PID = Val(ReadString(#FILE_RunOnce))
      CloseFile(#FILE_RunOnce)
      IsRunning = IsRunningIDEInstance(PID)
      
      If IsRunning = 0
        DeleteFile(RunningFile$) ; this was the file of a dead instance so delete it.
      EndIf
    EndIf
    
    If IsRunning = 0
      DeleteFile(RunOnceFile$) ; it can be left over from a previous session
      
      If CreateFile(#FILE_RunOnce, RunningFile$)
        WriteString(#FILE_RunOnce, Str(getpid_()))
        CloseFile(#FILE_RunOnce)
      EndIf
    EndIf
    
    If IsRunning
      ProcedureReturn PID
    EndIf
    
    ProcedureReturn 0
  EndProcedure
  
  Procedure RunOnce_Startup(InitialSourceLine)
    Protected Result, TempFile$, RunningPID
    
    Result = #False ; do not close IDE
    
    RunningPID = IsEditorRunning()
    If RunningPID
      CompilerIf #CompileMacCocoa
        ; 'open -n -a PureBasic.app File.pb --args -l 10' gives the file with an "open document" event, not on the commandline
        If ListSize(OpenFilesCommandLine()) = 0
          ReceiveOpenDocumentEvent()
        EndIf
      CompilerEndIf
      
      ; Write to a temporary file first, so the running instance never reads it half written (it checks for the file with a timer on GTK3)
      TempFile$ = RunOnceFile$ + "." + Str(getpid_())
      If CreateFile(#FILE_RunOnce, TempFile$)
        ForEach OpenFilesCommandline()
          WriteStringN(#FILE_RunOnce, OpenFilesCommandline())
        Next OpenFilesCommandline()
        If InitialSourceLine <> -1
          WriteStringN(#FILE_RunOnce, "--LINE "+Str(InitialSourceLine)) ; send this option on to the opened IDE (always as last one!)
        EndIf
        CloseFile(#FILE_RunOnce)
        
        If RenameFile(TempFile$, RunOnceFile$)
          EmitRunOnceSignal(RunningPID)
          Result = #True ; close IDE
        Else
          DeleteFile(TempFile$) ; the running instance can't get the files, so open them in this one
        EndIf
      EndIf
    EndIf
    
    ProcedureReturn Result
  EndProcedure
  
  Procedure RunOnce_UpdateSetting()
    
    If Editor_RunOnce
      If CreateFile(#FILE_RunOnce, RunningFile$)
        WriteString(#FILE_RunOnce, Str(getpid_()))
        CloseFile(#FILE_RunOnce)
      EndIf
    Else
      DeleteFile(RunningFile$)
    EndIf
    
  EndProcedure
  
  ; Only delete our own file: another instance can be the running one (ie: this one only did a commandline build)
  Procedure RunOnce_End()
    Protected PID
    
    If ReadFile(#FILE_RunOnce, RunningFile$)
      PID = Val(ReadString(#FILE_RunOnce))
      CloseFile(#FILE_RunOnce)
      
      If PID = getpid_()
        DeleteFile(RunningFile$)
      EndIf
    EndIf
  EndProcedure
  
CompilerEndIf
