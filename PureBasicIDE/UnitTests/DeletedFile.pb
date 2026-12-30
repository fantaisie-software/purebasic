; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of a file deleted while it is opened in the IDE (SourceManagement.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

Procedure OpenTestGUI()
  If IsWindow(#WINDOW_Main) = 0
    EditorWindowWidth = 800
    EditorWindowHeight = 600
    LoadTheme()
    AddTools_Init()
    AddHelpFiles_Init()
    CreateGUI()
  EndIf
EndProcedure

; Closing the file asked a second time to save it
; https://www.purebasic.fr/english/viewtopic.php?t=82157
ProcedureUnit DeletedFile_Choices()
  OpenTestGUI()
  
  NewSource("", #True)
  Protected *First = *ActiveSource
  NewSource("", #True)
  Protected *Second = *ActiveSource
  Protected Count = ListSize(FileList())
  
  DeletedSourceChoice(*Second, #PB_MessageRequester_Cancel)
  Assert(ListSize(FileList()) = Count, "still open")
  Assert(GetSourceModified(*Second), "marked as modified")
  
  DeletedSourceChoice(*Second, #PB_MessageRequester_No)
  Assert(ListSize(FileList()) = Count - 1, "closed without another question")
  Assert(*ActiveSource = *First)
EndProcedureUnit

; "No" closed the active source, even if it wasn't the deleted one anymore
; https://github.com/fantaisie-software/purebasic/pull/628
ProcedureUnit DeletedFile_ClosesTheDeletedSource()
  OpenTestGUI()
  
  NewSource("", #True)
  Protected *Deleted = *ActiveSource
  NewSource("", #True)
  Protected *Other = *ActiveSource
  Protected Count = ListSize(FileList())
  
  Assert(ShowDeletedSource(*Deleted))
  Assert(*ActiveSource = *Deleted, "displayed")
  
  ChangeCurrentElement(FileList(), *Other)
  ChangeActiveSourceCode()
  DeletedSourceChoice(*Deleted, #PB_MessageRequester_No)
  
  Assert(ListSize(FileList()) = Count - 1)
  Assert(*ActiveSource = *Other, "still displayed")
  ForEach FileList()
    Assert(@FileList() <> *Deleted, "closed")
  Next FileList()
  ChangeCurrentElement(FileList(), *ActiveSource)
EndProcedureUnit

; The files are only checked by the main loop: FlushEvents() can be called while a source is in use, and the check
; can close it
; https://github.com/fantaisie-software/purebasic/pull/628
ProcedureUnit DeletedFile_CheckDeferred()
  OpenTestGUI()
  MonitorFileChanges = #True
  
  Protected File$ = WriteTestSource("Debug 1", "Deleted.pb")
  Assert(LoadSourceFile(File$))
  Protected *Source.SourceFile = *ActiveSource
  Protected Count = ListSize(FileList()), EndTime.q = ElapsedMilliseconds() + 5000
  Assert(*Source\ExistsOnDisk)
  Assert(DeleteFile(File$))
  
  AddWindowTimer(#WINDOW_Main, #TIMER_FileMonitor, 10)
  FileMonitorPending = #False
  Repeat
    SetActiveWindow(#WINDOW_Main)
    Delay(20)
    FlushEvents() ; a requester makes the test fail
  Until FileMonitorPending Or ElapsedMilliseconds() > EndTime
  RemoveWindowTimer(#WINDOW_Main, #TIMER_FileMonitor)
  
  Assert(FileMonitorPending, "only flagged")
  Assert(*Source\ExistsOnDisk, "not checked yet")
  Assert(ListSize(FileList()) = Count)
  FileMonitorPending = #False
  *Source\ExistsOnDisk = #False
EndProcedureUnit
