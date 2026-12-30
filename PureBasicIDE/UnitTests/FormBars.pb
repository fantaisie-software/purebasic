; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the menu, toolbar and status bar numbers in the code of the form designer

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Loads the form and returns its generated code
Procedure.s RegenerateForm(Code$, Name$)
  AddElement(FormWindows())
  FD_Open(WriteTestSource(Code$, Name$))
  Protected Result$ = FD_SelectCode(1)
  
  ClearList(ObjList())
  DeleteElement(FormWindows())
  ProcedureReturn Result$
EndProcedure

; All the forms used the number 0, so the bars of a window replaced the ones of another window
; https://www.purebasic.fr/english/viewtopic.php?t=56967
; https://www.purebasic.fr/english/viewtopic.php?t=71489
ProcedureUnit FormBars_Numbers()
  Protected Code$, New$
  
  Code$ = "; Form Designer for PureBasic - 6.60" + #LF$ +
          "Global Window_0" + #LF$ +
          "Global Button_0" + #LF$ +
          "Enumeration FormMenu" + #LF$ +
          "  #Toolbar_0" + #LF$ +
          "  #MenuItem_1" + #LF$ +
          "EndEnumeration" + #LF$ +
          "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
          "  CreateToolbar(0, WindowID(Window_0))" + #LF$ +
          "  ToolBarImageButton(#Toolbar_0,0)" + #LF$ +
          "  CreateStatusBar(0, WindowID(Window_0))" + #LF$ +
          "  AddStatusBarField(100)" + #LF$ +
          "  StatusBarText(0, 0, " + #DQUOTE$ + "Ready" + #DQUOTE$ + ")" + #LF$ +
          "  CreateMenu(0, WindowID(Window_0))" + #LF$ +
          "  MenuTitle(" + #DQUOTE$ + "File" + #DQUOTE$ + ")" + #LF$ +
          "  MenuItem(#MenuItem_1, " + #DQUOTE$ + "Open" + #DQUOTE$ + ")" + #LF$ +
          "  Button_0 = ButtonGadget(#PB_Any, 10, ToolBarHeight(0) + 10, 100, WindowHeight(Window_0) - ToolBarHeight(0) - MenuHeight() - StatusBarHeight(0) - 20, " + #DQUOTE$ + "A" + #DQUOTE$ + ")" + #LF$ +
          "EndProcedure" + #LF$
  
  OpenWindow(#WINDOW_Main, 0, 0, 200, 200, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100)
  ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1)
  ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  
  FormSkin = #PB_OS_Windows ; the only skin where the toolbar shifts the gadgets
  New$ = RegenerateForm(Code$, "Bars.pbf")
  
  Assert(FindString(New$, "Enumeration FormToolBar"), "toolbar enumeration")
  Assert(FindString(New$, "CreateToolbar(#Window_0_ToolBar, "), "toolbar")
  Assert(FindString(New$, "CreateStatusBar(#Window_0_StatusBar, "), "status bar")
  Assert(FindString(New$, "StatusBarText(#Window_0_StatusBar, 0, "), "status bar text")
  Assert(FindString(New$, "Menu(#Window_0_Menu, "), "menu")
  Assert(FindString(New$, "ToolBarHeight(#Window_0_ToolBar)"), "toolbar height")
  Assert(FindString(New$, "StatusBarHeight(#Window_0_StatusBar)"), "status bar height")
  
  ; the new code is read back the same way
  AssertString(RegenerateForm(New$, "Bars.pbf"), New$)
EndProcedureUnit
