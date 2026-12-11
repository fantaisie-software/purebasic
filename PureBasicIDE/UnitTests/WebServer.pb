; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the web server which serves the SpiderBasic programs (WebServer.pb)

PureUnitOptions(MainCode, ThreadOnly)

IncludePath "../"
XIncludeFile "WebServer.pb"

#Port = 19741

Global Root$, Server

Procedure WriteTestFile(Name$, Text$)
  Protected File = CreateFile(#PB_Any, Root$ + Name$)
  WriteString(File, Text$, #PB_UTF8)
  CloseFile(File)
  SetFileDate(Root$ + Name$, #PB_Date_Modified, Date() - 3600) ; no ETag for a file which just changed
EndProcedure

; The whole reply (header and content), or "" if the server doesn't end the connection. Not the Http library, which
; changes the path ('..'). BodySize: bytes sent after the header, while the reply is read.
Procedure.s Request(Path$, Headers$ = "", Method$ = "GET", BodySize = 0)
  Protected Connection, Result$, *Buffer, *Body, BodySent, Size, Event, Start = ElapsedMilliseconds()

  Connection = OpenNetworkConnection("127.0.0.1", #Port)
  If Connection
    If BodySize
      Headers$ + "Content-Length: " + Str(BodySize) + #CRLF$
      *Body = AllocateMemory(BodySize)
    EndIf

    SendNetworkString(Connection, Method$ + " " + Path$ + " HTTP/1.1" + #CRLF$ + "Host: localhost" + #CRLF$ + Headers$ + #CRLF$, #PB_Ascii)

    *Buffer = AllocateMemory(65536)
    Repeat
      If BodySent < BodySize
        Size = SendNetworkData(Connection, *Body + BodySent, BodySize - BodySent)
        If Size > 0
          BodySent + Size
        EndIf
      EndIf

      Event = NetworkClientEvent(Connection)
      If Event = #PB_NetworkEvent_Data
        Size = ReceiveNetworkData(Connection, *Buffer, 65536)
        If Size > 0
          Result$ + PeekS(*Buffer, Size, #PB_Ascii)
        EndIf
      ElseIf Event = #PB_NetworkEvent_None
        Delay(1)
      EndIf
    Until Event = #PB_NetworkEvent_Disconnect Or ElapsedMilliseconds() - Start > 5000
    FreeMemory(*Buffer)

    If *Body
      FreeMemory(*Body)
    EndIf

    If Event <> #PB_NetworkEvent_Disconnect
      Result$ = ""
    EndIf

    CloseNetworkConnection(Connection) ; also after a Disconnect: the library doesn't close it
  EndIf

  ProcedureReturn Result$
EndProcedure

Procedure.s Status(Path$, Headers$ = "", Method$ = "GET")
  ProcedureReturn StringField(Request(Path$, Headers$, Method$), 2, " ")
EndProcedure

Procedure.s Content(Path$, Headers$ = "", Method$ = "GET")
  Protected Reply$ = Request(Path$, Headers$, Method$)
  ProcedureReturn Mid(Reply$, FindString(Reply$, #CRLF$ + #CRLF$) + 4)
EndProcedure

ProcedureUnitStartup Startup()
  Root$ = GetTemporaryDirectory() + "WebServerTest" + Str(Random(999999)) + "/"
  CreateDirectory(Root$)
  CreateDirectory(Root$ + "www")
  CreateDirectory(Root$ + "www/data")
  CreateDirectory(Root$ + "www/data/sub")
  CreateDirectory(Root$ + "lib")
  WriteTestFile("secret.txt", "secret")
  WriteTestFile("www/index.html", "<p>index")
  WriteTestFile("www/file.txt", "0123456789")
  WriteTestFile("www/app.wasm", "wasm")
  WriteTestFile("www/data/a #é+%.txt", "special")
  WriteTestFile("lib/main.js", "lib")

  WebServer::AddFolder("/spiderbasic/", Root$ + "lib/")
  Server = WebServer::Start("127.0.0.1", #Port, Root$ + "www/")
EndProcedureUnit

ProcedureUnitShutdown Cleanup()
  WebServer::StopAll()
  DeleteDirectory(Root$, "", #PB_FileSystem_Recursive)
EndProcedureUnit

ProcedureUnit WebServer_Files()
  Assert(Server <> 0)
  AssertString(Content("/file.txt"), "0123456789")
  AssertString(Content("/file.txt?t=1"), "0123456789")
  AssertString(Content("/"), "<p>index")
  AssertString(Content("/spiderbasic/main.js"), "lib")
  AssertString(Content("/file.txt", "", "HEAD"), "")
  AssertString(Status("/none.txt"), "404")
  AssertString(Status("/file.txt", "", "POST"), "405")
  Assert(FindString(Request("/app.wasm"), "Content-Type: application/wasm") > 0)
  Assert(FindString(Request("/data"), "Location: /data/" + #CRLF$) > 0)
EndProcedureUnit

; Add3DArchive() reads the directory listing
ProcedureUnit WebServer_Directory()
  Protected Html$ = Content("/data/")
  Assert(FindString(Html$, "href='./sub/'") > 0)
  Assert(FindString(Html$, "href='./a%20%23%C3%A9%2B%25.txt'") > 0)
  AssertString(Content("/data/a%20%23%C3%A9%2B%25.txt"), "special")
EndProcedureUnit

ProcedureUnit WebServer_Range()
  AssertString(Content("/file.txt", "Range: bytes=2-4" + #CRLF$), "234")
  AssertString(Content("/file.txt", "Range: bytes=7-" + #CRLF$), "789")
  AssertString(Content("/file.txt", "Range: bytes=-2" + #CRLF$), "89")
  AssertString(Status("/file.txt", "Range: bytes=2-4" + #CRLF$), "206")
  AssertString(Status("/file.txt", "Range: bytes=10-" + #CRLF$), "416")
  AssertString(Status("/file.txt", "Range: bytes=-0" + #CRLF$), "416")
  AssertString(Content("/file.txt", "Range: bytes=8-100" + #CRLF$), "89")
EndProcedureUnit

; A range which doesn't parse, or ends before it starts, is ignored (RFC 9110): the whole file
ProcedureUnit WebServer_InvalidRange()
  AssertString(Status("/file.txt", "Range: bytes=5-2" + #CRLF$), "200")
  AssertString(Content("/file.txt", "Range: bytes=5-2" + #CRLF$), "0123456789")
  AssertString(Status("/file.txt", "Range: bytes=abc-" + #CRLF$), "200")
  AssertString(Content("/file.txt", "Range: bytes=abc-" + #CRLF$), "0123456789")
  AssertString(Content("/file.txt", "Range: bytes=2-x" + #CRLF$), "0123456789")
  AssertString(Content("/file.txt", "Range: bytes=-" + #CRLF$), "0123456789")
  AssertString(Content("/file.txt", "Range: items=2-4" + #CRLF$), "0123456789")
EndProcedureUnit

ProcedureUnit WebServer_UnknownType()
  Assert(FindString(Request("/data/a%20%23%C3%A9%2B%25.txt"), "Content-Type: text/plain") > 0)
  WriteTestFile("www/file.unknown", "x")
  Assert(FindString(Request("/file.unknown"), "Content-Type: application/octet-stream") > 0)
EndProcedureUnit

; The reply must arrive whole when the client sends more than the header (closing the connection with unread data
; sends a reset, which can drop the end of the reply)
ProcedureUnit WebServer_RequestBody()
  Protected Reply$ = Request("/file.txt", "", "POST", 8 << 20)
  AssertString(StringField(Reply$, 2, " "), "405")
  AssertString(Mid(Reply$, FindString(Reply$, #CRLF$ + #CRLF$) + 4), "405 Method Not Allowed")
EndProcedureUnit

; Windows opens a device for these names, in any directory
ProcedureUnit WebServer_DeviceNames()
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    AssertString(Status("/NUL"), "403")
    AssertString(Status("/data/com1"), "403")
    AssertString(Status("/data/Aux.txt"), "403")
    AssertString(Status("/con%20.txt"), "403")
    AssertString(Status("/LPT%C2%B9"), "403")
    AssertString(Status("/conin$"), "403")
  CompilerEndIf
  AssertString(Status("/console.txt"), "404")
  AssertString(Status("/com10"), "404")
EndProcedureUnit

ProcedureUnit WebServer_NotModified()
  Protected Reply$ = Request("/file.txt"), Position = FindString(Reply$, "ETag: ")
  Assert(Position > 0)
  AssertString(Status("/file.txt", "If-None-Match: " + StringField(Mid(Reply$, Position + 6), 1, #CRLF$) + #CRLF$), "304")
EndProcedureUnit

ProcedureUnit WebServer_Outside()
  AssertString(Status("/../secret.txt"), "403")
  AssertString(Status("/%2e%2e/secret.txt"), "403")
  AssertString(Status("/data/..%2f..%2fsecret.txt"), "403")
  AssertString(Status("/spiderbasic/../secret.txt"), "403")
  AssertString(Status("/..%5csecret.txt"), "403")
EndProcedureUnit

; Asks for a reload like a page does, and returns the connection. WaitReload() gives the reply
Procedure AskReload(PageID$)
  Protected Connection = OpenNetworkConnection("127.0.0.1", #Port)
  SendNetworkString(Connection, "GET /spiderbasic_reload?page=" + PageID$ + " HTTP/1.1" + #CRLF$ + "X-SpiderBasic: 1" + #CRLF$ + #CRLF$, #PB_Ascii)
  Delay(200)
  ProcedureReturn Connection
EndProcedure

Procedure.s WaitReload(Connection, Timeout = 2000)
  Protected *Buffer = AllocateMemory(65536), Result$, Size, Event, Start = ElapsedMilliseconds()

  Repeat
    Event = NetworkClientEvent(Connection)
    If Event = #PB_NetworkEvent_Data
      Size = ReceiveNetworkData(Connection, *Buffer, 65536)
      If Size > 0
        Result$ + PeekS(*Buffer, Size, #PB_Ascii)
      EndIf
    ElseIf Event = #PB_NetworkEvent_None
      Delay(1)
    EndIf
  Until Event = #PB_NetworkEvent_Disconnect Or ElapsedMilliseconds() - Start > Timeout
  FreeMemory(*Buffer)

  If Event <> #PB_NetworkEvent_Disconnect
    CloseNetworkConnection(Connection)
    Delay(200)
    ProcedureReturn "timeout"
  EndIf

  ProcedureReturn Mid(Result$, FindString(Result$, #CRLF$ + #CRLF$) + 4)
EndProcedure

Procedure.s PageID()
  Protected Html$ = Content("/SpiderBasic_Compilation0.html"), Position = FindString(Html$, "var page = '")
  If Position
    ProcedureReturn StringField(Mid(Html$, Position + 12), 1, "'")
  EndIf
EndProcedure

ProcedureUnit WebServer_Reload()
  Protected First, Second, ID$
  WriteTestFile("www/SpiderBasic_Compilation0.html", "<html><head><title>é</title></head></html>")

  ; No live reload: the page is sent as is
  AssertString(Content("/SpiderBasic_Compilation0.html"), PeekS(UTF8("<html><head><title>é</title></head></html>"), -1, #PB_Ascii))

  Assert(WebServer::SetPage(Server, "/SpiderBasic_Compilation0.html", "/SpiderBasic_Compilation0.html?t=1", "", #False) = WebServer::#Page_First)
  Assert(FindString(Content("/SpiderBasic_Compilation0.html"), "<html><head><script>(") = 1)
  Assert(FindString(Content("/SpiderBasic_Compilation0.html?t=1&webview=1"), "<script>") = 0)
  AssertString(Content("/SpiderBasic_Compilation0.html", "", "HEAD"), "")
  AssertString(Content("/file.txt"), "0123456789")

  ; The same page waits, and only one of them gets the debugger
  ID$ = PageID()
  Assert(ID$ <> "")
  AssertString(WaitReload(AskReload(ID$), 500), "timeout")
  Assert(WebServer::SetPage(Server, "/SpiderBasic_Compilation0.html", "/url2", "", #False) = WebServer::#Page_None)
  ID$ = PageID()
  First = AskReload(ID$)
  Second = AskReload(ID$)
  Assert(WebServer::SetPage(Server, "/SpiderBasic_Compilation0.html", "/url3", "/debug3", #False) = WebServer::#Page_Reloads)
  Protected Replies$ = WaitReload(First) + "|" + WaitReload(Second)
  Assert(Replies$ = "/url3|/debug3" + #LF$ + "/url3" Or Replies$ = "/debug3" + #LF$ + "/url3|/url3") ; with the URL for the other tabs

  ; A page which wasn't waiting reloads as soon as it asks. The IDE opens a new page with the debugger: no other page
  ; gets it, even before the new page is opened
  Assert(WebServer::SetPage(Server, "/SpiderBasic_Compilation0.html", "/url4", "/debug4", #False) = WebServer::#Page_None)
  AssertString(WaitReload(AskReload(ID$)), "/url4")

  ; From another site
  AssertString(Status("/spiderbasic_reload?page=1"), "403")

  ; An old page is gone
  Assert(FindString(Request("/SpiderBasic_Compilation1.html"), "Location: /url4" + #CRLF$) > 0)

  ; After a save, no new page is opened: the debugger goes to the first page which asks, also for an old page (it was
  ; reloading when the program changed again)
  Assert(WebServer::SetPage(Server, "/SpiderBasic_Compilation0.html", "/url5", "/debug5", #True) = WebServer::#Page_None)
  Assert(FindString(Request("/SpiderBasic_Compilation1.html"), "Location: /debug5" + #CRLF$) > 0)
  Assert(FindString(Request("/SpiderBasic_Compilation1.html"), "Location: /url5" + #CRLF$) > 0)

  ; No more live reload
  ID$ = PageID()
  WebServer::SetPage(Server, "", "", "", #False)
  AssertString(WaitReload(AskReload(ID$), 500), "timeout")
  AssertString(Status("/SpiderBasic_Compilation1.html"), "404")
EndProcedureUnit

ProcedureUnit WebServer_PortInUse()
  Assert(WebServer::Start("127.0.0.1", #Port, Root$) = 0)
EndProcedureUnit
