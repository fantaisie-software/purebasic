; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the messages sent by the SpiderBasic programs (WebView.pb), with the IDE compiled as the SpiderBasic IDE

CompilerIf Subsystem("Gtk2") = 0 ; no WebViewGadget() on GTK2, see PureBasicIncludes.pb
  #SpiderBasic = 1
CompilerEndIf

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

CompilerIf #SpiderBasic

; Send a message like the debugger of a SpiderBasic program does: an array with one object
Procedure SendMessage(Command, Parameters$)
  Protected *Result = WebView_Callback(~"[{\"command\":" + Str(Command) + "," + Parameters$ + "}]")
  FreeMemory(*Result)
EndProcedure

Procedure SendInit(Includes$ = "")
  SendMessage(#COMMAND_Init, ~"\"filename\":\"Test.sb\",\"sourcePath\":\"/\",\"includes\":[" + Includes$ + "]")
EndProcedure

Procedure SendDebug(Text$)
  SendMessage(#COMMAND_Debug, ~"\"text\":\"" + Text$ + ~"\"")
EndProcedure

Procedure StartWebViewDebugger()
  If *WebViewDebugger = 0 ; like when a program is run
    AddElement(RunningDebuggers())
    *WebViewDebugger = @RunningDebuggers()
  EndIf
  SendInit()
EndProcedure

Procedure.s DebugWindowText()
  ProcedureReturn ReplaceString(ReplaceString(GetGadgetText(*WebViewDebugger\Gadgets[#DEBUGGER_GADGET_Debug_List]), #CR$, ""), #LF$, "|")
EndProcedure

; The SpiderBasic runtime has these numbers in its JavaScript code (debug.js, DebuggerFunctions.js, JavaScript/Debugger.c)
ProcedureUnit WebView_CommandNumbers()
  Assert(#COMMAND_Init = 0)
  Assert(#COMMAND_Debug = 5)
  Assert(#COMMAND_Error = 8)
  Assert(#COMMAND_ControlDebugOutput = 41)
EndProcedureUnit

ProcedureUnit WebView_Init()
  StartWebViewDebugger()
  SendInit(~"\"/sources/First.sbi\",\"/sources/Café.sbi\"")
  
  AssertString(*WebViewDebugger\FileName$, "Test.sb")
  Assert(*WebViewDebugger\NbIncludedFiles = 2)
  AssertString(GetDebuggerFile(*WebViewDebugger, MakeDebuggerLine(0, 10)), "Test.sb")
  AssertString(GetDebuggerFile(*WebViewDebugger, MakeDebuggerLine(1, 10)), "/sources/First.sbi")
  AssertString(GetDebuggerFile(*WebViewDebugger, MakeDebuggerLine(2, 10)), "/sources/Café.sbi")
EndProcedureUnit

ProcedureUnit WebView_RunAgain()
  StartWebViewDebugger()
  SendDebug("old program")
  SendInit()
  AssertString(DebugWindowText(), "", "a new program starts with an empty debug window")
EndProcedureUnit

ProcedureUnit WebView_DebugOrder()
  StartWebViewDebugger()
  SendDebug("1")
  SendDebug("2")
  SendDebug("3")
  AssertString(RTrim(DebugWindowText(), "|"), "1|2|3")
EndProcedureUnit

; The memory of the message is freed, and the time is the one of its arrival
ProcedureUnit WebView_CommandData()
  StartWebViewDebugger()
  SendMessage(#COMMAND_ControlDebugOutput, ~"\"value\":2,\"filename\":\"\"") ; ClearDebugOutput()
  Assert(*WebViewDebugger\CommandData = 0)
  
  WebView_ProcessMessage(~"[{\"command\":" + Str(#COMMAND_Debug) + ~",\"text\":\"\"}]", 1234)
  Assert(*WebViewDebugger\Command\TimeStamp = 1234)
EndProcedureUnit

; ShowDebugOutput(), ClearDebugOutput(), SaveDebugOutput() and CloseDebugOutput(). CopyDebugOutput() isn't tested, as it
; changes the clipboard of the user
ProcedureUnit WebView_ControlDebugOutput()
  Protected File$ = UnitTestDirectory$ + "DebugOutput é.txt", File, Text$
  
  StartWebViewDebugger()
  SendMessage(#COMMAND_ControlDebugOutput, ~"\"value\":1")
  Assert(*WebViewDebugger\IsDebugOutputVisible, "ShowDebugOutput()")
  
  SendDebug("saved")
  SendMessage(#COMMAND_ControlDebugOutput, ~"\"value\":3,\"filename\":\"" + EscapeString(File$) + ~"\"")
  File = ReadFile(#PB_Any, File$)
  Assert(File, "SaveDebugOutput()")
  Text$ = ReadString(File, #PB_UTF8)
  CloseFile(File)
  AssertString(Text$, "saved")
  
  SendMessage(#COMMAND_ControlDebugOutput, ~"\"value\":2")
  AssertString(DebugWindowText(), "", "ClearDebugOutput()")
  
  SendMessage(#COMMAND_ControlDebugOutput, ~"\"value\":5")
  Assert(IsWindow(*WebViewDebugger\Windows[#DEBUGGER_WINDOW_Debug]), "CloseDebugOutput() only hides the window")
  SendDebug("still works")
  AssertString(RTrim(DebugWindowText(), "|"), "still works")
EndProcedureUnit

; The parts of the main window used for the errors and the warnings, with a 3 lines source
Procedure CreateTestSource()
  If *ActiveSource = 0
    OpenWindow(#WINDOW_Main, 0, 0, 400, 300, "Test", #PB_Window_Invisible)
    CreateStatusBar(#STATUSBAR, WindowID(#WINDOW_Main))
    AddStatusBarField(100)
    AddStatusBarField(300)
    ListViewGadget(#GADGET_ErrorLog, 0, 200, 400, 50)
    
    AddElement(FileList())
    *ActiveSource = @FileList()
    *ActiveSource\FileName$ = "Test.sb"
    *ActiveSource\IsCode = #True
    *ActiveSource\EditorGadget = ScintillaGadget(#PB_Any, 0, 0, 400, 200, 0)
    ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_SETTEXT, 0, UTF8(~"1\n2\n3"))
  EndIf
EndProcedure

Procedure HasMarker(LineNumber, Marker)
  ProcedureReturn Bool(ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_MARKERGET, LineNumber-1) & (1 << Marker))
EndProcedure

Procedure.s LastLogLine()
  ProcedureReturn GetGadgetItemText(#GADGET_ErrorLog, CountGadgetItems(#GADGET_ErrorLog)-1)
EndProcedure

ProcedureUnit WebView_Error()
  CreateTestSource()
  StartWebViewDebugger()
  SendMessage(#COMMAND_Error, ~"\"lineId\":" + Str(MakeDebuggerLine(0, 1)) + ~",\"text\":\"Erreur é\"")
  
  Assert(HasMarker(2, #MARKER_Error))
  Assert(FindString(LastLogLine(), "Erreur é"), LastLogLine())
  Assert(*WebViewDebugger\CommandData = 0)
EndProcedureUnit

ProcedureUnit WebView_Warning()
  CreateTestSource()
  StartWebViewDebugger()
  SendMessage(#COMMAND_Warning, ~"\"lineId\":" + Str(MakeDebuggerLine(0, 2)) + ~",\"text\":\"Attention é\"")
  
  Assert(HasMarker(3, #MARKER_Warning))
  Assert(FindString(LastLogLine(), "Attention é"), LastLogLine())
  Assert(*WebViewDebugger\CommandData = 0)
EndProcedureUnit

Procedure ProcessEventsFor(Milliseconds)
  Protected EndTime.q = ElapsedMilliseconds() + Milliseconds, Event
  While ElapsedMilliseconds() < EndTime
    Event = WaitWindowEvent(10)
    If Event
      Debugger_ProcessShortcuts(EventWindow(), Event) ; like the main loop of the IDE
    EndIf
  Wend
EndProcedure

Procedure WaitDebugText(Text$)
  Protected EndTime.q = ElapsedMilliseconds() + 20000
  While ElapsedMilliseconds() < EndTime And FindString(DebugWindowText(), Text$) = 0
    ProcessEventsFor(20)
  Wend
  ProcedureReturn FindString(DebugWindowText(), Text$)
EndProcedure

; A page loaded in the WebView tool, which prints with spiderDebug() like a SpiderBasic program, then stopped with the
; Kill shortcut of the debug window (it destroyed the debugger while the program was still running)
ProcedureUnit WebView_RealPage()
  Protected File$, Text$
  
  ToolsPanelMode = 0 ; the tool opens in its own window
  CreateImage(#IMAGE_WebView_OpenBrowser, 16, 16)
  ActivateTool("WebView")
  Assert(WebViewOpen)
  
  StartWebViewDebugger()
  File$ = WriteTestSource(~"<html><body><script>\n" +
                          ~"var count = 0;\n" +
                          ~"window.spiderDebug({ \"command\": 0, \"filename\": \"Page.sb\", \"sourcePath\": \"/\", \"includes\": [] });\n" +
                          ~"window.spiderDebug({ \"command\": 5, \"text\": \"first é\" });\n" +
                          ~"setInterval(function() { count++; window.spiderDebug({ \"command\": 5, \"text\": \"tick \" + count }); }, 20);\n" +
                          ~"</script></body></html>", "Page.html")
  SetWebViewUrl("file://" + ReplaceString("/" + LTrim(File$, "/"), "\", "/"))
  
  Assert(WaitDebugText("tick 5|"), "no message from the page: " + DebugWindowText())
  AssertString(*WebViewDebugger\FileName$, "Page.sb")
  Text$ = DebugWindowText()
  Assert(Left(Text$, 29) = "first é|tick 1|tick 2|tick 3|", Text$)
  
  PostEvent(#PB_Event_Menu, *WebViewDebugger\Windows[#DEBUGGER_WINDOW_Debug], #MENU_Debugger_Kill)
  ProcessEventsFor(1000)
  Assert(IsDebuggerValid(*WebViewDebugger), "the debugger is kept for the next run")
  
  Text$ = DebugWindowText()
  ProcessEventsFor(500)
  AssertString(DebugWindowText(), Text$, "the program is stopped")
EndProcedureUnit

CompilerIf #CompileLinuxGtk
  Global DebugSentDuringInit
  
  ProcedureC SendDebugDuringInit(*UserData)
    DebugSentDuringInit = #True
    SendDebug("new program 1")
    SendDebug("new program 2")
    ProcedureReturn #False ; only once
  EndProcedure
  
  ; A 'Debug' received while the debug window of the previous program is closed crashed the IDE: CloseWindow()
  ; processes the pending events on Linux, so the callback was called again
  ; https://github.com/fantaisie-software/purebasic/pull/602
  ProcedureUnit WebView_DebugWhileClosingWindow()
    StartWebViewDebugger()
    SendDebug("old program")
    
    g_idle_add_(@SendDebugDuringInit(), 0)
    SendInit() ; closes the window of the previous program
    
    Assert(DebugSentDuringInit, "CloseWindow() processes the events")
    AssertString(RTrim(DebugWindowText(), "|"), "new program 1|new program 2")
  EndProcedureUnit
CompilerEndIf

CompilerEndIf ; #SpiderBasic
