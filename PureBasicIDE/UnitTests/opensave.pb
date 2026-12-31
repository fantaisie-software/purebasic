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

; A keyword ends at the first character which can't be in a name
ProcedureUnit OpenReadIsKeyword_End()
  Assert(OpenReadIsKeyword("Default", "Default"))
  Assert(OpenReadIsKeyword("Default:", "Default"))
  Assert(OpenReadIsKeyword("Default ; comment", "Default"))
  Assert(OpenReadIsKeyword("EndSelect:", "EndSelect"))
  Assert(OpenReadIsKeyword("Case#Button_0", "Case"))
  Assert(OpenReadIsKeyword("Case" + #TAB$ + "Button_0", "Case"))
  
  Assert(OpenReadIsKeyword("CaseName()", "Case") = #False)
  Assert(OpenReadIsKeyword("Case_0()", "Case") = #False)
  Assert(OpenReadIsKeyword("Case0()", "Case") = #False)
  Assert(OpenReadIsKeyword("Case$", "Case") = #False)
  Assert(OpenReadIsKeyword("RestoreDefault()", "Default") = #False)
  Assert(OpenReadIsKeyword("", "Case") = #False)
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

; The keywords can be directly followed by a '#' or a ':', and the lines typed in the code view of the
; form end with CRLF on Windows
ProcedureUnit OpenForm_UpdateFromCode()
  Protected Code$, Events$, Pass
  
  Code$ = "; Form Designer for PureBasic - 6.50" + #LF$ +
          "Global Window_0" + #LF$ +
          "Enumeration FormGadget" + #LF$ +
          "  #Button_0" + #LF$ +
          "  #Button_1" + #LF$ +
          "EndEnumeration" + #LF$ +
          "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
          "  ButtonGadget(#Button_0, 10, 10, 100, 25, " + #DQUOTE$ + "A" + #DQUOTE$ + ")" + #LF$ +
          "  ButtonGadget(#Button_1, 10, 40, 100, 25, " + #DQUOTE$ + "B" + #DQUOTE$ + ")" + #LF$ +
          "EndProcedure" + #LF$ +
          "Procedure Window_0_Events(event)" + #LF$ +
          "  Select event" + #LF$ +
          "    Case #PB_Event_Menu" + #LF$ +
          "      Select EventMenu()" + #LF$ +
          "      EndSelect:" + #LF$ +
          "    Case #PB_Event_Gadget" + #LF$ +
          "      Select EventGadget()" + #LF$ +
          "        Case#Button_0" + #LF$ +
          "          OnClick(EventType())" + #LF$ +
          "        Case #Button_1" + #LF$ +
          "          LowerCaseName(EventType())" + #LF$ +
          "      EndSelect" + #LF$ +
          "    Default:" + #LF$ +
          "      WindowCase(event, Window_0)" + #LF$ +
          "  EndSelect" + #LF$ +
          "EndProcedure" + #LF$
  
  OpenWindow(#WINDOW_Main, 0, 0, 200, 200, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100) : ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1) : ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  
  For Pass = 1 To 2
    If Pass = 2
      Code$ = ReplaceString(ReplaceString(Code$, "Default:", "Default"), "EndSelect:", "EndSelect")
      Code$ = ReplaceString(Code$, #LF$, #CRLF$)
    EndIf
    
    OpenTestSource(Code$)
    AddElement(FormWindows())
    FD_Open("", 1)
    
    AssertString(FormWindows()\event_proc, "WindowCase", "pass " + Pass)
    Events$ = ""
    ForEach FormWindows()\FormGadgets()
      Events$ + FormWindows()\FormGadgets()\variable + "=" + FormWindows()\FormGadgets()\event_proc + " "
    Next
    AssertString(Events$, "Button_0=OnClick Button_1=LowerCaseName ", "pass " + Pass)
    
    DeleteElement(FormWindows())
    CloseTestSource()
  Next
EndProcedureUnit

; A form saved with real tabs can't be read by the versions before 6.60: opening an older form must warn
; https://www.purebasic.fr/english/viewtopic.php?t=56552
ProcedureUnit OpenForm_UpgradeMayBreak()
  Protected OldRealTab = RealTab
  
  RealTab = #False
  Assert(FD_UpgradeMayBreak(620), "older than the flags of 6.21")
  Assert(FD_UpgradeMayBreak(650) = #False, "spaces: same output as before")
  
  RealTab = #True
  Assert(FD_UpgradeMayBreak(650), "tabs can't be read by 6.50")
  Assert(FD_UpgradeMayBreak(660) = #False, "tabs can be read by 6.60")
  
  RealTab = OldRealTab
EndProcedureUnit

; The flags of a gadget which are not in its properties were lost, or replaced by the flag of the gadget having the same
; value (#PB_Text_Center on a StringGadget() became #PB_String_Numeric)
; https://www.purebasic.fr/english/viewtopic.php?t=59948
ProcedureUnit OpenForm_GadgetFlags()
  Protected Code$, Result$
  
  Code$ = "; Form Designer for PureBasic - 6.60" + #LF$ +
          "Global Window_0" + #LF$ +
          "Global String_0, Editor_0, Text_0, Canvas_0, Button_0" + #LF$ +
          "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ", #PB_Window_SystemMenu | #PB_Window_NoActivate)" + #LF$ +
          "  String_0 = StringGadget(#PB_Any, 10, 10, 100, 25, " + #DQUOTE$ + "A" + #DQUOTE$ + ", #PB_Text_Center)" + #LF$ +
          "  Editor_0 = EditorGadget(#PB_Any, 10, 40, 100, 25, #PB_Editor_Centered | #PB_Editor_ReadOnly | MyFlag)" + #LF$ +
          "  Text_0 = TextGadget(#PB_Any, 10, 70, 100, 25, " + #DQUOTE$ + "C" + #DQUOTE$ + ", #pb_text_center)" + #LF$ +
          "  Canvas_0 = CanvasGadget(#PB_Any, 10, 100, 100, 25, #PB_Canvas_Container | #PB_Canvas_Border)" + #LF$ +
          "  CloseGadgetList()" + #LF$ +
          "  Button_0 = ButtonGadget(#PB_Any, 10, 130, 100, 25, " + #DQUOTE$ + "D" + #DQUOTE$ + ", 0)" + #LF$ +
          "EndProcedure" + #LF$ +
          "Procedure Window_0_Events(event)" + #LF$ +
          "EndProcedure" + #LF$
  
  OpenWindow(#WINDOW_Main, 0, 0, 200, 200, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100) : ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1) : ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  AddElement(FormWindows())
  FD_Open(WriteTestSource(Code$, "Flags.pbf"))
  Result$ = FD_SelectCode(1)
  
  Assert(FindString(Result$, "#PB_Window_SystemMenu | #PB_Window_NoActivate)"), "window")
  Assert(FindString(Result$, #DQUOTE$ + "A" + #DQUOTE$ + ", #PB_Text_Center)"), "flag of another gadget")
  Assert(FindString(Result$, "25, #PB_Editor_ReadOnly | #PB_Editor_Centered | MyFlag)"), "unknown flags")
  Assert(FindString(Result$, #DQUOTE$ + "C" + #DQUOTE$ + ", #PB_Text_Center)"), "not case sensitive")
  Assert(FindString(Result$, "25, #PB_Canvas_Border)"), "container not handled")
  Assert(FindString(Result$, #DQUOTE$ + "D" + #DQUOTE$ + ")"), "no flag")
  
  ClearList(ObjList())
  DeleteElement(FormWindows())
EndProcedureUnit

; The parameters with nested calls or strings, and the calls without flags
ProcedureUnit OpenForm_ParameterEnd()
  Protected Line$
  
  Line$ = "f(a(Str(1), 2), ~" + #DQUOTE$ + "\" + #DQUOTE$ + "),(" + #DQUOTE$ + ", b)"
  Assert(OpenReadNextParam(Line$, 3) = FindString(Line$, ", ~"), "nested call")
  Assert(OpenReadNextParam(Line$, FindString(Line$, "~")) = FindString(Line$, ", b"), "escaped string")
  Assert(OpenReadCallEnd(Line$) = Len(Line$), "end")
  Assert(OpenReadCallEnd(Line$ + " ; a, (b)") = Len(Line$), "end before a comment")
  
  ; Invalid lines must not hang
  Assert(OpenReadCallEnd("f(a,") = 4)
  Assert(OpenReadCallEnd("f(a, " + #DQUOTE$ + "b") = 7)
  Assert(OpenReadCallEnd("f(a, (b") = 7)
EndProcedureUnit

; Loads a form with this gadget (its variable must be G_0), and returns the generated line
Procedure.s LoadGadgetLine(Gadget$)
  Protected Code$, Result$, i, Line$
  
  Code$ = "; Form Designer for PureBasic - 6.60" + #LF$ +
          "Global Window_0" + #LF$ +
          "Global G_0" + #LF$ +
          "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
          "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
          "  G_0 = " + Gadget$ + #LF$ +
          "EndProcedure" + #LF$
  
  AddElement(FormWindows())
  FD_Open(WriteTestSource(Code$, "GadgetLine.pbf"))
  Result$ = FD_SelectCode(1)
  ClearList(ObjList())
  DeleteElement(FormWindows())
  
  For i = 1 To CountString(Result$, #LF$) + 1
    Line$ = Trim(RemoveString(StringField(Result$, i, #LF$), #CR$))
    If Left(Line$, 6) = "G_0 = "
      ProcedureReturn Mid(Line$, 7)
    EndIf
  Next
EndProcedure

ProcedureUnit OpenForm_GadgetFlagsSyntax()
  Protected Pos$ = "(#PB_Any, 10, 10, 100, 25"
  Protected Button$ = "ButtonGadget" + Pos$ + ", " + #DQUOTE$ + "D" + #DQUOTE$
  Protected Text$ = "TextGadget" + Pos$ + ", " + #DQUOTE$ + "D" + #DQUOTE$
  Protected Frame$ = "FrameGadget" + Pos$ + ", " + #DQUOTE$ + "D" + #DQUOTE$
  Protected Canvas$ = "CanvasGadget" + Pos$
  Protected Editor$ = "EditorGadget" + Pos$
  
  OpenWindow(#WINDOW_Main, 0, 0, 200, 200, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100) : ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1) : ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  
  ; The text after a call without flags isn't a flag
  AssertString(LoadGadgetLine(Button$ + ") ; my button"), Button$ + ")")
  AssertString(LoadGadgetLine(Button$ + ") ; my, (big), button"), Button$ + ")")
  AssertString(LoadGadgetLine(Button$ + ", MyFlag) ; my, button"), Button$ + ", MyFlag)")
  AssertString(LoadGadgetLine(Editor$ + ") : DisableGadget(G_0, 1)"), Editor$ + ")")
  Assert(FindString(LoadGadgetLine("CalendarGadget" + Pos$ + ") ; a, b"), "b") = 0, "optional parameter before the flags")
  Assert(FindString(LoadGadgetLine("ButtonImageGadget" + Pos$ + ", 0) ; a (b), note"), "note") = 0, "image")
  
  ; Old names of the flags of the frame
  AssertString(LoadGadgetLine(ReplaceString(Frame$, "Frame", "Frame3D") + ", #PB_Frame3D_Single)"), Frame$ + ", #PB_Frame_Single)")
  AssertString(LoadGadgetLine(ReplaceString(Frame$, "Frame", "Frame3D") + ", #PB_Frame3D_Flat | MyFlag)"), Frame$ + ", #PB_Frame_Flat | MyFlag)")
  
  ; Parentheses and '+'
  AssertString(LoadGadgetLine(Canvas$ + ", (#PB_Canvas_Container | #PB_Canvas_Border))"), Canvas$ + ", #PB_Canvas_Border)")
  AssertString(LoadGadgetLine(Canvas$ + ", #PB_Canvas_Container + #PB_Canvas_Border)"), Canvas$ + ", #PB_Canvas_Border)")
  AssertString(LoadGadgetLine(Canvas$ + ", (#PB_Canvas_Container) | (#PB_Canvas_Border | MyFlag))"), Canvas$ + ", #PB_Canvas_Border | MyFlag)")
  AssertString(LoadGadgetLine(Canvas$ + ", #PB_Canvas_Container | MyFlag + 1)"), Canvas$ + ")")
  AssertString(LoadGadgetLine(Text$ + ", MyFlag + 1 | #PB_Text_Center)"), Text$ + ", (MyFlag + 1 | #PB_Text_Center))", "not split")
  AssertString(LoadGadgetLine(Text$ + ", (MyFlag + 1))"), Text$ + ", (MyFlag + 1))", "same text when loaded again")
  
  ; Nested calls
  AssertString(LoadGadgetLine(Text$ + ", MyFlags(Str(1), 2))"), Text$ + ", MyFlags(Str(1), 2))")
  AssertString(LoadGadgetLine(Text$ + ", MyFlags(1 | 2) | #PB_Text_Center)"), Text$ + ", #PB_Text_Center | MyFlags(1 | 2))")
EndProcedureUnit
