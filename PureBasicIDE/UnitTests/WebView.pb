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

Procedure SendInit()
  SendMessage(#COMMAND_Init, ~"\"filename\":\"Test.sb\",\"sourcePath\":\"/\",\"includes\":[]")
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
