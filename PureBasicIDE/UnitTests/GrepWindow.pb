; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the 'Find in Files' window (GrepWindow.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; A relative directory is from the initial directory of the IDE, not from its current one (different on Windows)
; https://www.purebasic.fr/english/viewtopic.php?t=60430
ProcedureUnit GrepWindow_RelativeDirectory()
  Protected Event, Timeout.q, i, Found
  
  CurrentDirectory$ = UnitTestDirectory$ + "start" + #Separator
  CreateDirectoryRecursive(CurrentDirectory$ + "sub")
  WriteTestSource("Debug " + #DQUOTE$ + "needle" + #DQUOTE$, "start" + #Separator + "sub" + #Separator + "Found.pb")
  
  OpenWindow(#WINDOW_Main, 0, 0, 100, 100, "", #PB_Window_Invisible)
  OpenTestSource("^")
  OpenGrepWindow()
  SetGadgetText(#GADGET_Grep_Directory, "sub")
  SetGadgetText(#GADGET_Grep_FindWord, "needle")
  
  PostEvent(#PB_Event_Gadget, #WINDOW_Grep, #GADGET_Grep_Find)
  Timeout = ElapsedMilliseconds() + 10000
  Repeat
    Event = WaitWindowEvent(100)
    If Event = #PB_Event_Gadget And EventWindow() = #WINDOW_Grep And EventGadget() = #GADGET_Grep_Find
      GrepWindowEvents(Event)
      Break
    EndIf
  Until ElapsedMilliseconds() > Timeout
  
  Assert(IsGadget(#GADGET_GrepOutput_List), "search done")
  For i = 0 To CountGadgetItems(#GADGET_GrepOutput_List) - 1
    If FindString(GetGadgetItemText(#GADGET_GrepOutput_List, i), "Found.pb: 1 ")
      Found + 1
    EndIf
  Next i
  Assert(Found = 1, "found in the initial directory")
  
  CloseTestSource()
  CloseWindow(#WINDOW_GrepOutput)
  CloseWindow(#WINDOW_Grep)
  CloseWindow(#WINDOW_Main)
EndProcedureUnit
