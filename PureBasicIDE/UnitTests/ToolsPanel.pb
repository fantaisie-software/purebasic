; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the tools panel (ToolsPanel.pb)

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
    HideWindow(#WINDOW_Main, #False)
    NewSource("", #True)
  EndIf
  ToolsPanel_Show()
EndProcedure

; Gives the focus to a gadget, returns #False when it's not possible (no active window in this session)
Procedure FocusTestGadget(Gadget)
  Protected Timeout.q = ElapsedMilliseconds() + 3000
  
  Repeat
    SetActiveWindow(#WINDOW_Main)
    SetActiveGadget(Gadget)
    While WindowEvent() : Wend
    If GetActiveWindow() = #WINDOW_Main And GetActiveGadget() = Gadget
      ProcedureReturn #True
    EndIf
    Delay(20)
  Until ElapsedMilliseconds() > Timeout
  
  Debug "The window can't be activated: test skipped"
  ProcedureReturn #False
EndProcedure

; The gadgets of the panel, and the ones around it
ProcedureUnit ToolsPanel_IsToolsPanelGadget()
  OpenTestGUI()
  
  Assert(IsToolsPanelGadget(#GADGET_ToolsPanel))
  Assert(IsToolsPanelGadget(#GADGET_ProcedureBrowser), "a tool")
  Assert(IsToolsPanelGadget(#GADGET_ErrorLog) = #False)
  Assert(IsToolsPanelGadget(#GADGET_FilesPanel) = #False)
  Assert(IsToolsPanelGadget(*ActiveSource\EditorGadget) = #False)
  Assert(IsToolsPanelGadget(-1) = #False, "no gadget")
EndProcedureUnit

; The focus once the panel is hidden
; https://www.purebasic.fr/english/viewtopic.php?t=88458
ProcedureUnit ToolsPanel_HideFocus()
  OpenTestGUI()
  
  If FocusTestGadget(*ActiveSource\EditorGadget)
    ToolsPanel_Hide()
    Assert(GetActiveGadget() = *ActiveSource\EditorGadget, "it was in the editor")
  EndIf
  
  ToolsPanel_Show()
  If FocusTestGadget(#GADGET_ProcedureBrowser)
    ToolsPanel_Hide()
    Assert(GetActiveGadget() = *ActiveSource\EditorGadget, "it was in the panel")
  EndIf
  
  ToolsPanel_Show()
  If FocusTestGadget(#GADGET_ErrorLog)
    ToolsPanel_Hide()
    Assert(GetActiveGadget() = #GADGET_ErrorLog, "it was in the error log")
  EndIf
EndProcedureUnit

; The panel must stay open while a text is typed in it
; https://github.com/fantaisie-software/purebasic/pull/650
ProcedureUnit ToolsPanel_TextFieldActive()
  Protected Filter, OldGadgetList
  
  OpenTestGUI()
  
  ; Not all the tools have a text field with the default settings
  OldGadgetList = UseGadgetList(WindowID(#WINDOW_Main))
  OpenGadgetList(#GADGET_ToolsPanel, GetGadgetState(#GADGET_ToolsPanel))
  Filter = StringGadget(#PB_Any, 0, 0, 100, 25, "")
  CloseGadgetList()
  UseGadgetList(OldGadgetList)
  
  If FocusTestGadget(Filter)
    Assert(IsToolsPanelTextFieldActive())
  EndIf
  If FocusTestGadget(*ActiveSource\EditorGadget)
    Assert(IsToolsPanelTextFieldActive() = #False, "in the editor")
  EndIf
  If FocusTestGadget(#GADGET_ProcedureBrowser)
    Assert(IsToolsPanelTextFieldActive() = #False, "in a list of the panel")
  EndIf
  
  FreeGadget(Filter)
EndProcedureUnit
