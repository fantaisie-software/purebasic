; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the debugger communication with a SpiderBasic page (PureBasicDebugger/Communication_Http.pb), with the IDE
; compiled as the SpiderBasic IDE: the messages of the page (debug.js) converted into the native commands, the HTTP
; requests, and the debugger of a page which ends, reloads or is killed.

#SpiderBasic = 1

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Passes the messages of a JSON array to the communication, like the body of a request of the page
Procedure Feed(*Http.HttpDebug_Communication, Messages$)
  Protected JSON = ParseJSON(#PB_Any, Messages$), i

  Assert(JSON, "invalid JSON in the test: " + Messages$)
  For i = 0 To JSONArraySize(JSONValue(JSON)) - 1
    HttpDebug_AddIncoming(*Http, GetJSONElement(JSONValue(JSON), i))
  Next i
  FreeJSON(JSON)
EndProcedure

Global Received.CommandInfo, *ReceivedData

; The next command for the debugger, in Received and *ReceivedData (freed by the next call)
Procedure ReceiveCommand(*Http.HttpDebug_Communication)
  If *ReceivedData
    FreeMemory(*ReceivedData)
    *ReceivedData = 0
  EndIf
  ProcedureReturn HttpDebug_Receive(*Http, @Received, @*ReceivedData)
EndProcedure

Procedure NewCommunication()
  Protected *Http.HttpDebug_Communication = CreateHttpCommunication()
  Assert(*Http, "no port for the HTTP server")
  ProcedureReturn *Http
EndProcedure

; The SpiderBasic runtime has these numbers in its JavaScript code (debug.js)
ProcedureUnit Http_CommandNumbers()
  Assert(#COMMAND_Init = 0)
  Assert(#COMMAND_End = 1)
  Assert(#COMMAND_Debug = 5)
  Assert(#COMMAND_GlobalNames = 13)
  Assert(#COMMAND_Globals = 14)
  Assert(#COMMAND_ProfilerOffsets = 34)
  Assert(#COMMAND_ProfilerData = 35)
  Assert(#COMMAND_Kill = 37)
EndProcedureUnit

; Init: the source path, the main file and the included files, null terminated UTF-8 strings
ProcedureUnit Http_Init()
  Protected *Http.HttpDebug_Communication = NewCommunication()

  Feed(*Http, ~"[{\"c\":0,\"v1\":1,\"files\":[\"/src/\",\"Test.sb\",\"Café.sbi\"],\"s\":\"a1\"}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_Init)
  Assert(Received\Value1 = 1)
  Assert(Received\Value2 = #DEBUGGER_Version)
  AssertString(PeekS(*ReceivedData, -1, #PB_UTF8), "/src/")
  AssertString(PeekS(*ReceivedData + 6, -1, #PB_UTF8), "Test.sb")
  AssertString(PeekS(*ReceivedData + 14, -1, #PB_UTF8), "Café.sbi")
  Assert(Received\DataSize = 6 + 8 + 10)

  HttpDebug_Close(*Http)
EndProcedureUnit

; Debug and ControlDebugOutput: a string in the IDE format, DataSize in characters
ProcedureUnit Http_Debug()
  Protected *Http.HttpDebug_Communication = NewCommunication()

  Feed(*Http, ~"[{\"c\":5,\"d\":\"héllo\"},{\"c\":" + Str(#COMMAND_ControlDebugOutput) + ~",\"v1\":3,\"d\":\"/tmp/out.txt\"}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_Debug)
  AssertString(PeekS(*ReceivedData), "héllo")
  Assert(Received\DataSize = 5)

  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_ControlDebugOutput)
  Assert(Received\Value1 = 3)
  AssertString(PeekS(*ReceivedData), "/tmp/out.txt")

  Assert(ReceiveCommand(*Http) = #False)
  HttpDebug_Close(*Http)
EndProcedureUnit

; GlobalNames (layout tbbLaa): a wrong entry is written as a zeroed one, and the number of entries (Value2) is the one
; written, whatever the page said: the variable viewer reads Value2 entries
ProcedureUnit Http_GlobalNames()
  Protected *Http.HttpDebug_Communication = NewCommunication(), *Pointer

  Feed(*Http, "[{" + ~"\"c\":13,\"v2\":10,\"e\":[[" + Str(#TYPE_LONG) + ~",0,0,0,\"a\",\"\"],\"bad\",[" + Str(#TYPE_STRING) + ~",0,0,0,\"b\",\"Mod\"]]}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_GlobalNames)
  Assert(Received\Value2 = 3, "number of entries: " + Str(Received\Value2))

  *Pointer = *ReceivedData
  Assert(PeekB(*Pointer) = #TYPE_LONG) : *Pointer + 1 + 1 + 1 + 4
  AssertString(PeekS(*Pointer, -1, #PB_Ascii), "a") : *Pointer + 2
  AssertString(PeekS(*Pointer, -1, #PB_Ascii), "")  : *Pointer + 1

  Assert(PeekB(*Pointer) = #TYPE_LONG, "a zeroed entry has a valid type") : *Pointer + 1 + 1 + 1 + 4
  AssertString(PeekS(*Pointer, -1, #PB_Ascii), "") : *Pointer + 1
  AssertString(PeekS(*Pointer, -1, #PB_Ascii), "") : *Pointer + 1

  Assert(PeekB(*Pointer) = #TYPE_STRING) : *Pointer + 1 + 1 + 1 + 4
  AssertString(PeekS(*Pointer, -1, #PB_Ascii), "b")   : *Pointer + 2
  AssertString(PeekS(*Pointer, -1, #PB_Ascii), "Mod") : *Pointer + 4
  Assert(*Pointer - *ReceivedData = Received\DataSize)

  ; no 'e' at all: no entries, not 10 entries without data
  Feed(*Http, ~"[{\"c\":13,\"v2\":10}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Value2 = 0)
  Assert(*ReceivedData = 0)

  HttpDebug_Close(*Http)
EndProcedureUnit

; Globals (layout tv): the value in the size of its type
ProcedureUnit Http_Globals()
  Protected *Http.HttpDebug_Communication = NewCommunication(), *Pointer

  Feed(*Http, "[{" + ~"\"c\":14,\"v2\":3,\"e\":[[" + Str(#TYPE_LONG) + ",-5],[" + Str(#TYPE_DOUBLE) + ",1.5],[" + Str(#TYPE_STRING) + ~",\"é\"]]}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Value2 = 3)

  *Pointer = *ReceivedData
  Assert(PeekB(*Pointer) = #TYPE_LONG)   : Assert(PeekL(*Pointer + 1) = -5)  : *Pointer + 5
  Assert(PeekB(*Pointer) = #TYPE_DOUBLE) : Assert(PeekD(*Pointer + 1) = 1.5) : *Pointer + 9
  Assert(PeekB(*Pointer) = #TYPE_STRING) : AssertString(PeekS(*Pointer + 1), "é") : *Pointer + 1 + 2 * SizeOf(Character)
  Assert(*Pointer - *ReceivedData = Received\DataSize)

  HttpDebug_Close(*Http)
EndProcedureUnit

; Locals (layout tbbLav) and ProcedureStats (layout L, the number in Value1)
ProcedureUnit Http_LocalsAndStats()
  Protected *Http.HttpDebug_Communication = NewCommunication()

  Feed(*Http, "[{" + ~"\"c\":" + Str(#COMMAND_Locals) + ~",\"v1\":2,\"v2\":1,\"e\":[[" + Str(#TYPE_QUAD) + ~",0,1,0,\"q\",123456789012]]},{\"c\":" + Str(#COMMAND_ProcedureStats) + ~",\"v1\":7,\"e\":[[1],[2]]}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_Locals)
  Assert(Received\Value1 = 2, "Value1 (the procedure) is kept")
  Assert(Received\Value2 = 1)
  Assert(PeekB(*ReceivedData) = #TYPE_QUAD)
  AssertString(PeekS(*ReceivedData + 7, -1, #PB_Ascii), "q")
  Assert(PeekQ(*ReceivedData + 9) = 123456789012)
  Assert(Received\DataSize = 17)

  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_ProcedureStats)
  Assert(Received\Value1 = 2)

  HttpDebug_Close(*Http)
EndProcedureUnit

; The ProfilerData is read up to the size given by the ProfilerOffsets (their Value2): a shorter one is padded
ProcedureUnit Http_ProfilerData()
  Protected *Http.HttpDebug_Communication = NewCommunication()

  Feed(*Http, ~"[{\"c\":34,\"v1\":5,\"v2\":4,\"e\":[[0],[2]]},{\"c\":35,\"e\":[[7]]}]")
  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_ProfilerOffsets)
  Assert(Received\Value1 = 2, "the number of files is the number of offsets")
  Assert(Received\Value2 = 4)

  Assert(ReceiveCommand(*Http))
  Assert(Received\Command = #COMMAND_ProfilerData)
  Assert(Received\DataSize = 4 * SizeOf(Long))
  Assert(PeekL(*ReceivedData) = 7)
  Assert(PeekL(*ReceivedData + 12) = 0)

  HttpDebug_Close(*Http)
EndProcedureUnit

; On a reload, the End of the old page (a beacon) can arrive after the Init of the new one: it's ignored
ProcedureUnit Http_StaleEnd()
  Protected *Http.HttpDebug_Communication = NewCommunication()

  Feed(*Http, ~"[{\"c\":0,\"v1\":0,\"files\":[\"/\",\"A.sb\"],\"s\":\"new\"},{\"c\":1,\"s\":\"old\"}]")
  Assert(ReceiveCommand(*Http) And Received\Command = #COMMAND_Init)
  Assert(ReceiveCommand(*Http) = #False, "the End of the old page is dropped")
  Assert(*Http\PageEnded = #False)

  Feed(*Http, ~"[{\"c\":1,\"s\":\"new\"}]")
  Assert(ReceiveCommand(*Http) And Received\Command = #COMMAND_End)
  Assert(*Http\PageEnded)

  ; a page without session id (older debug.js) still ends
  Feed(*Http, ~"[{\"c\":0,\"v1\":0,\"files\":[\"/\",\"A.sb\"]},{\"c\":1}]")
  Assert(ReceiveCommand(*Http) And Received\Command = #COMMAND_Init)
  Assert(ReceiveCommand(*Http) And Received\Command = #COMMAND_End)

  HttpDebug_Close(*Http)
EndProcedureUnit

;- Requests over HTTP: the page side runs in a thread

Structure HttpClient
  Port.i
  Request$
  Response$
EndStructure

Procedure HttpClientThread(*Client.HttpClient)
  Protected Connection, *Buffer, Size, EndTime.q

  Connection = OpenNetworkConnection("127.0.0.1", *Client\Port, #PB_Network_TCP | #PB_Network_IPv4, 5000)
  If Connection
    SendNetworkString(Connection, *Client\Request$, #PB_UTF8)
    *Buffer = AllocateMemory(65536)
    EndTime = ElapsedMilliseconds() + 10000
    While ElapsedMilliseconds() < EndTime
      Select NetworkClientEvent(Connection)
        Case #PB_NetworkEvent_Data
          Size = ReceiveNetworkData(Connection, *Buffer, 65536)
          If Size > 0
            *Client\Response$ + PeekS(*Buffer, Size, #PB_UTF8 | #PB_ByteLength)
          EndIf
        Case #PB_NetworkEvent_Disconnect
          Break
        Default
          Delay(5)
      EndSelect
    Wend
    FreeMemory(*Buffer)
    CloseNetworkConnection(Connection)
  EndIf
EndProcedure

; Sends the request from a thread while the server runs here, and returns the response
Procedure.s SendTestRequest(*Http.HttpDebug_Communication, Request$)
  Protected Client.HttpClient, Thread

  Client\Port = *Http\Port
  Client\Request$ = Request$
  Thread = CreateThread(@HttpClientThread(), @Client)
  While IsThread(Thread)
    HttpDebug_Update(*Http)
    Delay(5)
  Wend
  ProcedureReturn Client\Response$
EndProcedure

Procedure.s Post(*Http.HttpDebug_Communication, Path$, Body$)
  ProcedureReturn "POST " + Path$ + ~" HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: " + Str(StringByteLength(Body$, #PB_UTF8)) + ~"\r\n\r\n" + Body$
EndProcedure

ProcedureUnit Http_Requests()
  Protected *Http.HttpDebug_Communication = NewCommunication(), Response$

  Response$ = SendTestRequest(*Http, Post(*Http, "/" + *Http\Token$ + "/poll", ~"[{\"c\":5,\"d\":\"x\"}]"))
  Assert(Left(Response$, 15) = "HTTP/1.1 200 OK", Response$)
  Assert(ReceiveCommand(*Http) And Received\Command = #COMMAND_Debug)

  ; without the token: refused, and the message isn't taken
  Response$ = SendTestRequest(*Http, Post(*Http, "/0000/poll", ~"[{\"c\":5,\"d\":\"x\"}]"))
  Assert(FindString(Response$, "403 Forbidden"), Response$)
  Assert(ReceiveCommand(*Http) = #False)

  ; refused once the request line is there, without waiting for the rest
  Response$ = SendTestRequest(*Http, ~"POST /0000/poll HTTP/1.1\r\nContent-Length: 4000000000\r\n")
  Assert(FindString(Response$, "403 Forbidden"), Response$)

  ; a body too large for the debugger
  Response$ = SendTestRequest(*Http, "POST /" + *Http\Token$ + ~"/poll HTTP/1.1\r\nContent-Length: 4000000000\r\n\r\n[")
  Assert(FindString(Response$, "413"), Response$)

  HttpDebug_Close(*Http)
EndProcedureUnit

; Closing the communication sends a Kill to a page waiting in /sync (closing the IDE while the page is paused): else
; the page resumes without a debugger once its requests fail
ProcedureUnit Http_CloseKillsPausedPage()
  Protected *Http.HttpDebug_Communication = NewCommunication(), Client.HttpClient, Thread

  Client\Port = *Http\Port
  Client\Request$ = Post(*Http, "/" + *Http\Token$ + "/sync", "[]")
  Thread = CreateThread(@HttpClientThread(), @Client)
  While IsThread(Thread) And *Http\SyncClient = 0
    HttpDebug_Update(*Http)
    Delay(5)
  Wend
  Assert(*Http\SyncClient, "the page waits in /sync")

  HttpDebug_Close(*Http)
  WaitThread(Thread, 5000)
  Assert(FindString(Client\Response$, ~"\"c\":" + Str(#COMMAND_Kill)), Client\Response$)
EndProcedureUnit

; No Kill for a page which already ended (no wait in Close() either)
ProcedureUnit Http_CloseAfterEnd()
  Protected *Http.HttpDebug_Communication = NewCommunication(), Start.q

  Feed(*Http, ~"[{\"c\":0,\"v1\":0,\"files\":[\"/\",\"A.sb\"],\"s\":\"a\"},{\"c\":1,\"s\":\"a\"}]")
  *Http\LastRequest = ElapsedMilliseconds()
  Start = ElapsedMilliseconds()
  HttpDebug_Close(*Http)
  Assert(ElapsedMilliseconds() - Start < 500, "Close() waited for a page which ended")
EndProcedureUnit

;- The debugger of the page

Procedure NewWebDebugger()
  *WebViewDebugger = Debugger_ExecuteWebProgram()
  Assert(*WebViewDebugger)
  ProcedureReturn *WebViewDebugger
EndProcedure

Procedure FeedDebugger(*Debugger.DebuggerData, Messages$)
  Feed(*Debugger\Communication, Messages$)
  While Debugger_ProcessIncomingCommands()
  Wend
EndProcedure

; The End of a page (closed or reloaded) keeps its debugger, even with no window open: the reloaded page connects to it
; again. A new run, Kill or Debugger_ForceDestroy() removes it.
ProcedureUnit Http_EndKeepsDebugger()
  Protected *Debugger.DebuggerData = NewWebDebugger()

  FeedDebugger(*Debugger, ~"[{\"c\":0,\"v1\":0,\"files\":[\"/\",\"A.sb\"],\"s\":\"a\"},{\"c\":1,\"s\":\"a\"}]")
  Assert(IsDebuggerValid(*Debugger), "the debugger is kept for a reload")
  Assert(*Debugger\CanDestroy)

  FeedDebugger(*Debugger, ~"[{\"c\":0,\"v1\":0,\"files\":[\"/\",\"A.sb\"],\"s\":\"b\"}]")
  Assert(IsDebuggerValid(*Debugger))
  Assert(*Debugger\CanDestroy = 0, "the reloaded page runs")

  Debugger_ForceDestroy(*Debugger)
  Assert(IsDebuggerValid(*Debugger) = 0)
  Assert(*WebViewDebugger = 0)
EndProcedureUnit

; A reload which changes the program: the data of the previous run goes (here the included files and the data
; breakpoints, which the new page doesn't have)
ProcedureUnit Http_ReloadResetsRun()
  Protected *Debugger.DebuggerData = NewWebDebugger(), *Point.DataBreakPoint

  FeedDebugger(*Debugger, ~"[{\"c\":0,\"v1\":2,\"files\":[\"/\",\"A.sb\",\"B.sbi\",\"C.sbi\"],\"s\":\"a\"}]")
  Assert(*Debugger\NbIncludedFiles = 2)

  *Point = AllocateMemory(SizeOf(DataBreakPoint)) ; like BreakPoint_AddItem()
  InitializeStructure(*Point, DataBreakPoint)
  *Point\Condition$ = "x = 1"
  *Debugger\FirstDataBreakPoint = *Point

  AssertString(GetDebuggerFile(*Debugger, MakeDebuggerLine(2, 1)), "C.sbi")

  FeedDebugger(*Debugger, ~"[{\"c\":1,\"s\":\"a\"},{\"c\":0,\"v1\":1,\"files\":[\"/\",\"A.sb\",\"D.sbi\"],\"s\":\"b\"}]")
  Assert(*Debugger\NbIncludedFiles = 1)
  AssertString(GetDebuggerFile(*Debugger, MakeDebuggerLine(1, 1)), "D.sbi")
  Assert(*Debugger\FirstDataBreakPoint = 0, "the data breakpoints of the previous run are removed")

  Debugger_ForceDestroy(*Debugger)
EndProcedureUnit
