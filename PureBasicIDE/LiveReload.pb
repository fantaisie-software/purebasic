; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Live reload (Compiler menu -> Run on Save): when a source of the running program is saved, the program is compiled
; and run again, while the cursor stays in the editor. SpiderBasic only.
;
; The compilation is silent (LiveReloading is set): the compiler window is created but not shown, so the editor keeps
; the focus, and no event is processed until the compiler is done (what is typed meanwhile waits). If it takes too
; long, LiveReload_ShowCompilerWindow() goes back to the usual window, which can abort.
;
; During the compilation, *ActiveSource is the compiled target, which isn't always the displayed source. When events
; are processed (the window is shown), the displayed one is put back meanwhile (LiveReload_BeginEvents(), around the
; WindowEvent() calls, as the callbacks of the gadgets are called from there too).

#LiveReload_ShowWindowDelay = 3000 ; ms

; How a target was last compiled by Compile/Run, by target ID: a Run (without compilation) runs that program again
;
Structure LiveReloadProgram
  Debugger.i      ; ForceDebugger and ForceNoDebugger
  NoDebugger.i
  List Files$()   ; its sources
EndStructure

Global LiveReloadID          ; ID of the running target, 0 if none
Global NewMap LiveReloadPrograms.LiveReloadProgram()
Global *LiveReloadProgram.LiveReloadProgram ; the running one, 0 if none
Global LiveReloadStart.q     ; of the compilation
Global *LiveReloadDisplayedSource.SourceFile ; the source which is displayed during the compilation, it's not always *ActiveSource
Global *LiveReloadTargetSource.SourceFile    ; the compiled one, while it's *ActiveSource
Global LiveReloadEventDepth  ; an event can process the events again (FlushEvents())
Global LiveReloadIgnoredSaves ; > 0 while the saves don't compile again
Global NewList LiveReloadSaved$()  ; saved files, not yet checked


Procedure LiveReload_ClearSaves()
  ClearList(LiveReloadSaved$())
  RemoveWindowTimer(#WINDOW_Main, #TIMER_LiveReload)
EndProcedure


; A program has been started with Compile/Run (IsFirstRun) or Run
;
Procedure LiveReload_ProgramStarted(*Target.CompileTarget, IsFirstRun)
  Protected Key$ = Str(*Target\ID)

  If IsFirstRun ; CompiledIncludes$() and Force*Debugger are the ones of this compilation
    *LiveReloadProgram = AddMapElement(LiveReloadPrograms(), Key$)
    *LiveReloadProgram\Debugger   = ForceDebugger
    *LiveReloadProgram\NoDebugger = ForceNoDebugger
    CopyList(CompiledIncludes$(), *LiveReloadProgram\Files$())
    AddElement(*LiveReloadProgram\Files$())
    *LiveReloadProgram\Files$() = *Target\RunSourceFileName$
    LiveReload_ClearSaves() ; they are in this program
  Else
    *LiveReloadProgram = FindMapElement(LiveReloadPrograms(), Key$)
  EndIf

  If *LiveReloadProgram
    LiveReloadID = *Target\ID
  Else
    LiveReloadID = 0 ; not compiled by Compile/Run: unknown sources
  EndIf
EndProcedure


Procedure LiveReload_ProgramKilled()
  LiveReloadID = 0
EndProcedure


Procedure LiveReload_IsCompilerWindowHidden()
  ProcedureReturn Bool(LiveReloading And LiveReloadWindowShown = #False)
EndProcedure


; Goes back to the usual compilation: the main window is disabled, and the events are processed
;
Procedure LiveReload_ShowCompilerWindow()
  LiveReloadWindowShown = #True
  LiveReload_BeginEvents() ; showing the window can process the waiting events (what was typed meanwhile)
  HideWindow(#WINDOW_Compiler, #False, #PB_Window_WindowCentered)
  DisableWindow(#WINDOW_Main, 1)
  LiveReload_EndEvents()
EndProcedure


; To call while waiting for the compiler
;
Procedure LiveReload_CheckCompileTime()
  If ElapsedMilliseconds() - LiveReloadStart > #LiveReload_ShowWindowDelay
    LiveReload_ShowCompilerWindow()
  EndIf
EndProcedure


; Compilation error: no requester, and the cursor doesn't move. The running program stays.
;
Procedure LiveReload_Error(ErrorFile$, ErrorLine, Message$)
  Protected *Source.SourceFile, i, Line$

  Message$ = ReplaceString(Message$, #NewLine, Chr(10))
  If ErrorFile$ <> "" And (*LiveReloadDisplayedSource = *ProjectInfo Or IsEqualFile(ErrorFile$, *LiveReloadDisplayedSource\FileName$) = 0)
    Message$ = GetFilePart(ErrorFile$) + ": " + Message$
  EndIf

  For i = 1 To CountString(Message$, Chr(10)) + 1
    Line$ = StringField(Message$, i, Chr(10))
    If Line$
      Debugger_AddLog_BySource(*LiveReloadDisplayedSource, "[COMPILER] " + Line$, Date())
    EndIf
  Next i

  ChangeStatus(ReplaceString(Message$, Chr(10), " "), 15000)

  PushListPosition(FileList())
  ForEach FileList()
    If @FileList() <> *ProjectInfo
      ClearErrorLines(@FileList())
    EndIf
  Next FileList()

  If ErrorFile$ And ErrorLine > 0
    *Source = FindSourceFile(ErrorFile$)
    If *Source
      ScintillaSendMessage(*Source\EditorGadget, #SCI_MARKERADD, ErrorLine - 1, #MARKER_Error)
      ScintillaSendMessage(*Source\EditorGadget, #SCI_MARKERADD, ErrorLine - 1, #MARKER_ErrorSymbol)
    EndIf
  EndIf
  PopListPosition(FileList())
EndProcedure


Procedure LiveReload_IsProgramFile(FileName$)
  If *LiveReloadProgram
    ForEach *LiveReloadProgram\Files$()
      If IsEqualFile(*LiveReloadProgram\Files$(), FileName$)
        ProcedureReturn #True
      EndIf
    Next *LiveReloadProgram\Files$()
  EndIf

  ProcedureReturn #False
EndProcedure


; To call around the processing of the events during a compilation: they are processed with the displayed source as
; *ActiveSource, like during a normal compilation
;
Procedure LiveReload_BeginEvents()
  If *LiveReloadTargetSource And LiveReloadEventDepth = 0
    *ActiveSource = *LiveReloadDisplayedSource
    ChangeCurrentElement(FileList(), *ActiveSource)
  EndIf
  LiveReloadEventDepth + 1
EndProcedure


Procedure LiveReload_EndEvents()
  LiveReloadEventDepth - 1
  If *LiveReloadTargetSource And LiveReloadEventDepth = 0
    *LiveReloadDisplayedSource = *ActiveSource ; if the event has changed it
    *ActiveSource = *LiveReloadTargetSource
    ChangeCurrentElement(FileList(), *ActiveSource)
  EndIf
EndProcedure


; A Compile/Run starts: the files saved before are in it. Its own saves (compile count...) don't compile again.
;
Procedure LiveReload_CompileStarted(*Target.CompileTarget)
  If LiveReloading = #False And *Target\ID = LiveReloadID
    LiveReload_ClearSaves()
  EndIf
EndProcedure


Procedure LiveReload_IgnoreSaves(State)
  If State
    LiveReloadIgnoredSaves + 1
  Else
    LiveReloadIgnoredSaves - 1
  EndIf
EndProcedure


; Compiles and runs the program again
;
Procedure LiveReload_Compile(*Target.CompileTarget)
  Protected Gadget = GetActiveGadget()

  *LiveReloadDisplayedSource = *ActiveSource

  If *Target\IsProject
    If *Target <> *DefaultTarget ; CompileRunProject() only runs this one
      ProcedureReturn
    EndIf
    *ActiveSource = *ProjectInfo ; for the log
  Else
    *ActiveSource = *Target ; the saved source can be an included one
  EndIf
  ChangeCurrentElement(FileList(), *ActiveSource)
  *LiveReloadTargetSource = *ActiveSource

  ForceDebugger         = *LiveReloadProgram\Debugger
  ForceNoDebugger       = *LiveReloadProgram\NoDebugger
  LiveReloadStart       = ElapsedMilliseconds()
  LiveReloadWindowShown = #False
  LiveReloading         = #True

  If *Target\IsProject
    CompileRunProject(#False)
  Else
    CompileRun(#False)
  EndIf

  LiveReloading = #False
  *LiveReloadTargetSource = 0

  ; If it failed, the error can be in a new included file: saving it must compile again
  ;
  If *LiveReloadProgram
    ForEach CompiledIncludes$()
      If LiveReload_IsProgramFile(CompiledIncludes$()) = #False
        AddElement(*LiveReloadProgram\Files$())
        *LiveReloadProgram\Files$() = CompiledIncludes$()
      EndIf
    Next CompiledIncludes$()
  EndIf

  *ActiveSource = *LiveReloadDisplayedSource
  ChangeCurrentElement(FileList(), *ActiveSource)
  ErrorLog_Refresh()
  If *ActiveSource <> *ProjectInfo
    UpdateCursorPosition()
  EndIf
  SetDebuggerMenuStates()

  If LiveReloadWindowShown
    ActivateMainWindow()
  ElseIf IsGadget(Gadget)
    SetActiveGadget(Gadget) ; in case the compilation has changed it
  EndIf
EndProcedure


; Called by a timer after a save, until the compiler is ready
;
Procedure LiveReload_Timer()
  Protected *Target.CompileTarget, IsProgramFile

  If CompilerReady = 0 Or CompilerBusy
    ProcedureReturn
  EndIf

  RemoveWindowTimer(#WINDOW_Main, #TIMER_LiveReload)

  If LiveReloadID And *LiveReloadProgram
    *Target = FindTargetFromID(LiveReloadID) ; 0 if the source has been closed
    If *Target And *Target\IsForm = 0
      ForEach LiveReloadSaved$()
        If LiveReload_IsProgramFile(LiveReloadSaved$()) Or (*Target\IsProject = 0 And IsEqualFile(LiveReloadSaved$(), *Target\FileName$)) ; a new source, saved since
          IsProgramFile = #True
          Break
        EndIf
      Next LiveReloadSaved$()

      If IsProgramFile
        LiveReload_Compile(*Target)
      EndIf
    EndIf
  EndIf

  ClearList(LiveReloadSaved$())
EndProcedure


; A file has been saved (called by SaveSourceFile(), for every save)
;
Procedure LiveReload_FileSaved(FileName$)
  If OptionLiveReload And LiveReloadID And FileName$ <> "" And LiveReloading = #False And LiveReloadIgnoredSaves = 0
    AddElement(LiveReloadSaved$())
    LiveReloadSaved$() = FileName$
    AddWindowTimer(#WINDOW_Main, #TIMER_LiveReload, 10)
  EndIf
EndProcedure


; The option is in the Compiler menu, and it has a button in the toolbar and in the WebView tool
;
Procedure LiveReload_UpdateButtons()
  CompilerIf #SpiderBasic
    If IsMenu(#MENU)
      SetMenuItemState(#MENU, #MENU_LiveReload, OptionLiveReload)
    EndIf

    If IsToolBar(#TOOLBAR)
      SetToolBarButtonState(#TOOLBAR, #MENU_LiveReload, OptionLiveReload)
    EndIf

    If IsGadget(#GADGET_WebView_LiveReload)
      SetGadgetState(#GADGET_WebView_LiveReload, OptionLiveReload)
    EndIf
  CompilerEndIf
EndProcedure


Procedure LiveReload_Toggle()
  OptionLiveReload = 1 - OptionLiveReload
  LiveReload_UpdateButtons()
EndProcedure
