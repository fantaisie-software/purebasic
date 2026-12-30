; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the diff window (DiffWindow.pb), without opening it

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The buffers given to SetDiffBuffer() belong to the diff window, which has to free them
ProcedureUnit DiffWindow_SetDiffBuffer()
  Protected *Left = AllocateMemory(8), *Right = AllocateMemory(8)
  PokeA(*Right, $EF): PokeA(*Right+1, $BB): PokeA(*Right+2, $BF) ; UTF-8 BOM
  
  SetDiffBuffer(#True, *Left, 4, "left", #False)
  SetDiffBuffer(#False, *Right, 4, "right", #False)
  
  Assert(*DiffA_Buffer = *Left, "kept to be freed")
  Assert(*DiffA_Start = *Left)
  Assert(*DiffB_Buffer = *Right, "the buffer to free includes the BOM")
  Assert(*DiffB_Start = *Right + 3)
  Assert(DiffB_Size = 1)
  
  SetDiffBuffer(#True, 0, 0, "", #False) ; frees the previous buffers
  SetDiffBuffer(#False, 0, 0, "", #False)
  Assert(*DiffA_Buffer = 0 And *DiffB_Buffer = 0)
EndProcedureUnit

; Relative paths are from the initial directory of the IDE, not from its current one (different on Windows)
; https://www.purebasic.fr/english/viewtopic.php?t=60430
ProcedureUnit DiffWindow_RelativePaths()
  Protected Event, Timeout.q, Image
  
  CurrentDirectory$ = UnitTestDirectory$ + "start" + #Separator
  CreateDirectoryRecursive(CurrentDirectory$)
  WriteTestSource("Debug 1", "start" + #Separator + "old.pb")
  WriteTestSource("Debug 2", "start" + #Separator + "new.pb")
  
  ; the images of the toolbar come from the theme, which isn't loaded in the tests
  For Image = #IMAGE_Diff_Open1 To #IMAGE_Diff_Modify
    CreateImage(Image, 16, 16)
  Next Image
  
  OpenWindow(#WINDOW_Main, 0, 0, 100, 100, "", #PB_Window_Invisible)
  OpenDiffDialogWindow()
  SetGadgetText(#GADGET_DiffDialog_File1, "old.pb")
  SetGadgetText(#GADGET_DiffDialog_File2, "new.pb")
  
  PostEvent(#PB_Event_Gadget, #WINDOW_DiffDialog, #GADGET_DiffDialog_CompareFiles)
  Timeout = ElapsedMilliseconds() + 10000
  Repeat
    Event = WaitWindowEvent(100)
    If Event = #PB_Event_Gadget And EventWindow() = #WINDOW_DiffDialog And EventGadget() = #GADGET_DiffDialog_CompareFiles
      DiffDialogWindowEvents(Event) ; a file not found opens a MessageRequester(), so the test fails
      Break
    EndIf
  Until ElapsedMilliseconds() > Timeout
  
  AssertString(DiffA_File$, CurrentDirectory$ + "old.pb")
  AssertString(DiffB_File$, CurrentDirectory$ + "new.pb")
  Assert(IsWindow(#WINDOW_Diff), "files compared")
  
  CloseWindow(#WINDOW_Diff)
  CloseWindow(#WINDOW_Main)
EndProcedureUnit
