; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the form loading (FormDesigner/opensave.pb)

PureUnitOptions(MainCode, ThreadOnly, Debugger)
XIncludeFile "TestEnvironment.pbi"

; A form indented with tabs must give the same variable names
; https://www.purebasic.fr/english/viewtopic.php?t=90049
ProcedureUnit OpenForm_TabIndent()
  AssertString(OpenReadTrim(#TAB$ + " " + #TAB$ + "Window_0 " + #TAB$), "Window_0")
  AssertString(OpenReadTrim("  a" + #TAB$ + "b  "), "a" + #TAB$ + "b", "inner tabs are kept")
  AssertString(OpenReadTrim(" " + #TAB$ + " "), "")
EndProcedureUnit

; Same, with the procedures which read the lines of a form
ProcedureUnit OpenForm_TabInsideLine()
  AssertString(OpenReadProcName("Window_0 =" + #TAB$ + "OpenWindow(#PB_Any, 0, 0, 100, 100)"), "OpenWindow")
  AssertString(OpenReadProcName("ButtonGadget" + #TAB$ + "(#Button_0, 0, 0, 100, 25)"), "ButtonGadget")
  
  AddElement(FormWindows())
  
  AddElement(FormWindows()\FormGadgets())
  OpenReadGadgetParams("Button_0" + #TAB$ + "= ButtonGadget(#PB_Any, 10, 20, 100, 25, " + Chr(34) + "Test" + Chr(34) + ")")
  AssertString(FormWindows()\FormGadgets()\variable, "Button_0")
  
  AddElement(FormWindows()\FormGadgets())
  OpenReadGadgetParams("ButtonGadget(" + #TAB$ + "#Button_1" + #TAB$ + "=" + #TAB$ + "5, 10, 20, 100, 25, " + Chr(34) + "Test" + Chr(34) + ")")
  AssertString(FormWindows()\FormGadgets()\variable, "Button_1")
  Assert(FormWindows()\FormGadgets()\explicitId = 5)
  
  DeleteElement(FormWindows())
EndProcedureUnit

; The events loop is read with 'Case' and 'Default' at the start of a line only: an event procedure with
; one of these words in its name must not be lost or moved to the window
; https://www.purebasic.fr/english/viewtopic.php?t=90089
ProcedureUnit OpenForm_EventProcedureNames()
  Protected Code$, File$, Events$
  
  Code$ = "; Form Designer for PureBasic - 6.50" + #LF$ +
          "Global Window_0" + #LF$ +
          "Global Button_0, Button_1, Button_2" + #LF$ +
          "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
          "  Button_0 = ButtonGadget(#PB_Any, 10, 10, 100, 25, " + #DQUOTE$ + "A" + #DQUOTE$ + ")" + #LF$ +
          "  Button_1 = ButtonGadget(#PB_Any, 10, 40, 100, 25, " + #DQUOTE$ + "B" + #DQUOTE$ + ")" + #LF$ +
          "  Button_2 = ButtonGadget(#PB_Any, 10, 70, 100, 25, " + #DQUOTE$ + "C" + #DQUOTE$ + ")" + #LF$ +
          "EndProcedure" + #LF$ +
          "Procedure Window_0_Events(event)" + #LF$ +
          "  Select event" + #LF$ +
          "    Case #PB_Event_Gadget" + #LF$ +
          "      Select EventGadget()" + #LF$ +
          "        Case Button_0" + #LF$ +
          "          RestoreDefaults(EventType())" + #LF$ +
          "        Case" + #TAB$ + "Button_1" + #LF$ +
          "          LowerCaseName(EventType())" + #LF$ +
          "        Case Button_2" + #LF$ +
          "          OnEndSelection(EventType())" + #LF$ +
          "      EndSelect" + #LF$ +
          "    Default" + #LF$ +
          "      WindowCase(event, Window_0)" + #LF$ +
          "  EndSelect" + #LF$ +
          "EndProcedure" + #LF$
  File$ = WriteTestSource(Code$, "EventNames.pbf")
  
  OpenWindow(#WINDOW_Main, 0, 0, 200, 200, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100) : ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1) : ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  AddElement(FormWindows())
  FD_Open(File$)
  
  AssertString(FormWindows()\event_proc, "WindowCase")
  ForEach FormWindows()\FormGadgets()
    Events$ + FormWindows()\FormGadgets()\variable + "=" + FormWindows()\FormGadgets()\event_proc + " "
  Next
  AssertString(Events$, "Button_0=RestoreDefaults Button_1=LowerCaseName Button_2=OnEndSelection ")
EndProcedureUnit
