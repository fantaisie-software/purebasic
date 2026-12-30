; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the menu, toolbar and status bar numbers in the code of the form designer

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Creates what the form designer needs, once for all the tests
Procedure InitFormDesigner()
  If IsWindow(#WINDOW_Main)
    ProcedureReturn
  EndIf
  
  OpenWindow(#WINDOW_Main, 0, 0, 200, 200, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100)
  ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1)
  ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  FormSkin = #PB_OS_Windows ; the only skin where the toolbar shifts the gadgets
EndProcedure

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
  
  InitFormDesigner()
  New$ = RegenerateForm(Code$, "Bars.pbf")
  
  Assert(FindString(New$, "Enumeration FormToolBar"), "toolbar enumeration")
  Assert(FindString(New$, "CreateToolbar(#FormToolBar_Window_0, "), "toolbar")
  Assert(FindString(New$, "CreateStatusBar(#FormStatusBar_Window_0, "), "status bar")
  Assert(FindString(New$, "StatusBarText(#FormStatusBar_Window_0, 0, "), "status bar text")
  Assert(FindString(New$, "Menu(#FormMenu_Window_0, "), "menu")
  Assert(FindString(New$, "ToolBarHeight(#FormToolBar_Window_0)"), "toolbar height")
  Assert(FindString(New$, "StatusBarHeight(#FormStatusBar_Window_0)"), "status bar height")
  
  ; the new code is read back the same way
  AssertString(RegenerateForm(New$, "Bars.pbf"), New$)
EndProcedureUnit

; The user can already have a constant like #Main_ToolBar: the constants of the bars must have another name
; https://github.com/fantaisie-software/purebasic/pull/632
ProcedureUnit FormBars_UserConstants()
  Protected Code$, New$
  
  Code$ = "; Form Designer for PureBasic - 6.60" + #LF$ +
          "Enumeration FormWindow" + #LF$ +
          "  #Main" + #LF$ +
          "EndEnumeration" + #LF$ +
          "Enumeration FormGadget" + #LF$ +
          "  #Button_0" + #LF$ +
          "  #Main_Toolbar" + #LF$ +
          "EndEnumeration" + #LF$ +
          "Enumeration FormMenu" + #LF$ +
          "  #Toolbar_0" + #LF$ +
          "EndEnumeration" + #LF$ +
          "Procedure OpenMain(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  OpenWindow(#Main, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
          "  CreateToolbar(0, WindowID(#Main))" + #LF$ +
          "  ToolBarImageButton(#Toolbar_0,0)" + #LF$ +
          "  ButtonGadget(#Button_0, 10, 40, 100, 20, " + #DQUOTE$ + "A" + #DQUOTE$ + ")" + #LF$ +
          "  ButtonGadget(#Main_Toolbar, 10, 80, 100, 20, " + #DQUOTE$ + "B" + #DQUOTE$ + ")" + #LF$ +
          "EndProcedure" + #LF$
  
  InitFormDesigner()
  New$ = RegenerateForm(Code$, "UserConstants.pbf")
  
  Assert(FindString(New$, "CreateToolbar(#FormToolBar_Main, "), "toolbar")
  Assert(CountString(LCase(New$), "  #main_toolbar") = 1, "the constant of the gadget is only declared once")
EndProcedureUnit

; A toolbar button without image was written as 'ImageID()', which doesn't compile
; https://github.com/fantaisie-software/purebasic/pull/632
ProcedureUnit FormBars_ButtonWithoutImage()
  Protected Code$, New$
  
  Code$ = "; Form Designer for PureBasic - 6.60" + #LF$ +
          "Global Window_0" + #LF$ +
          "Enumeration FormMenu" + #LF$ +
          "  #Toolbar_0" + #LF$ +
          "  #Toolbar_1" + #LF$ +
          "  #Toolbar_2" + #LF$ +
          "EndEnumeration" + #LF$ +
          "Enumeration FormImage" + #LF$ +
          "  #Img_Window_0_0" + #LF$ +
          "EndEnumeration" + #LF$ +
          "LoadImage(#Img_Window_0_0," + #DQUOTE$ + "Open.bmp" + #DQUOTE$ + ")" + #LF$ +
          "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
          "  CreateToolbar(0, WindowID(Window_0))" + #LF$ +
          "  ToolBarImageButton(#Toolbar_0,ImageID())" + #LF$ + ; written by the older versions
          "  ToolBarImageButton(#Toolbar_1,ImageID(), #PB_ToolBar_Toggle)" + #LF$ +
          "  ToolBarImageButton(#Toolbar_2,ImageID(#Img_Window_0_0), #PB_ToolBar_Toggle)" + #LF$ +
          "EndProcedure" + #LF$
  
  InitFormDesigner()
  New$ = RegenerateForm(Code$, "NoImage.pbf")
  
  Assert(FindString(New$, "ToolBarImageButton(#Toolbar_0,0)"), "no image")
  Assert(FindString(New$, "ToolBarImageButton(#Toolbar_1,0, #PB_ToolBar_Toggle)"), "no image, toggle")
  Assert(FindString(New$, "ToolBarImageButton(#Toolbar_2,ImageID(#Img_Window_0_0), #PB_ToolBar_Toggle)"), "image, toggle")
  
  ; the new code is read back the same way
  AssertString(RegenerateForm(New$, "NoImage.pbf"), New$)
EndProcedureUnit
