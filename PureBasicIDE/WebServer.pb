; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Small HTTP server, which serves the SpiderBasic programs run from the IDE: their files, and the SpiderBasic
; libraries (the '/spiderbasic/' URLs, see AddFolder()). All the servers share one thread, so a page loads even when
; the IDE is busy (compiling, modal requester...). The debugger has its own server (Communication_Http.pb).
;
; When this file is compiled directly (main file), it's a command line server, used by the unit tests
; (Libraries/RunSpiderUnitTests):
;
;   pbcompiler WebServer.pb --thread --console -e webserver
;   webserver <address:port> <directory> [<prefix>=<directory> ...]
;   webserver 127.0.0.1:8080 /home/me/program /spiderbasic/=/home/me/spiderbasic
;

CompilerIf #PB_Compiler_Thread = 0
  CompilerError "WebServer.pb needs the thread-safe option"
CompilerEndIf

DeclareModule WebServer
  ; Serves a folder at the given prefix of all the servers, like "/spiderbasic/"
  Declare AddFolder(Prefix$, Directory$)

  ; Returns the server, or 0 if the port can't be used. The address is an IP address, "" for all the interfaces
  Declare Start(Address$, Port, Directory$)

  ; Sets the running program, reloaded by the browsers when it changes (live reload, see HandleReload()). Path$ is its
  ; page ("" for no live reload), Url$ its path with the parameters, and DebugUrl$ the one for the debugger: only one
  ; page of this computer gets it ("" if none). Returns what the pages of this computer do:
  Enumeration
    #Page_First   ; there was no live reload on this server yet: no page can reload
    #Page_None    ; no page waits for a reload
    #Page_Reloads ; at least one page reloads
  EndEnumeration
  ; The IDE opens a new page for #Page_First, and for #Page_None unless Reloading is set (a page which isn't waiting
  ; will ask later, or it has been closed). DebugUrl$ is only kept for the pages of this computer when no new page is
  ; opened: it's decided here, so a page can't get it before the new one is opened.
  Declare SetPage(Server, Path$, Url$, DebugUrl$, Reloading)

  Declare Stop(Server)
  Declare StopAll() ; at the end of the program

  ; The programs started by the IDE must not get this socket (see below)
  Declare NoInherit(Socket)

  ; Ends the sending side of a connection, once the whole reply has been given to SendNetworkData() (see below)
  Declare ShutdownSend(Socket)
EndDeclareModule


Module WebServer
  EnableExplicit

  #ChunkSize      = 65536
  #MaxChunks      = 16         ; chunks sent at once to a client, before looking at the others
  #MaxRequestSize = 65536
  #RequestTimeout = 30 * 1000  ; to receive a request
  #SendTimeout    = 600 * 1000 ; without any data sent: a browser stops reading when a video is paused
  #CloseTimeout   = 2000       ; for the client to close the connection after the reply

  #ReloadTimeout  = 30 * 1000  ; a page waiting for a reload asks again after this time
  #ReloadPath     = "/spiderbasic_reload"

  Structure Server
    Server.i
    Address$
    Directory$
    Page$     ; see SetPage()
    PageID$   ; changes with each SetPage()
    Url$
    DebugUrl$
  EndStructure

  Structure Client
    *Server.Server
    Local.i      ; #True if it's on this computer
    PageID$      ; the page it has, when it waits for a reload
    Waiting.i    ; #True when it waits for a reload
    Request$     ; what has been received (one character per byte)
    Replied.i    ; #True when the reply is being sent
    *Buffer      ; data to send
    BufferSize.i
    BufferSent.i
    File.i       ; file to send after the buffer, 0 if none
    Remaining.q  ; bytes of the file not yet put in the buffer
    Closing.i    ; #True when the whole reply has been sent: waits for the client to close the connection
    LastActivity.q
  EndStructure

  Global NewList Servers.Server()
  Global NewMap Clients.Client()     ; by connection
  Global NewMap Folders$()           ; directories, by prefix
  Global NewMap MimeTypes$()         ; by lower case extension
  Global Mutex = CreateMutex()       ; for all the above
  Global Thread, Quit

  CompilerIf #PB_Compiler_OS <> #PB_OS_Windows
    CompilerIf #PB_Compiler_OS = #PB_OS_MacOS
      #FIOCLEX = $20006601
    CompilerElse
      #FIOCLEX = $5451
    CompilerEndIf

    ImportC ""
      ioctl(FD.l, Request.i) ; FIOCLEX takes no argument (fcntl() would need a variadic one)
      shutdown(FD.l, How.l)
    EndImport
  CompilerEndIf


  ; RunProgram() gives the open sockets to the new program. Without this, a program started by the IDE (a browser...)
  ; which is still there when the IDE quits keeps the port in use.
  ; A connection accepted by the server thread can still be given to a program started by the main thread before
  ; NoInherit() is called (the Network library has no accept() flag for it). That's why the connections end with
  ; ShutdownSend(): a closed socket held by another process would otherwise never end the connection.
  Procedure NoInherit(Socket)
    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      SetHandleInformation_(Socket, 1, 0) ; HANDLE_FLAG_INHERIT
    CompilerElse
      ioctl(Socket, #FIOCLEX)
    CompilerEndIf
  EndProcedure


  ; The client receives the end of the connection after the data, even if another process holds the socket too.
  ; The connection must then stay open until the client closes it: closing it with unread data (the rest of a POST...)
  ; sends a reset, and the client can lose the end of the reply.
  Procedure ShutdownSend(Socket)
    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      shutdown_(Socket, 1) ; SD_SEND
    CompilerElse
      shutdown(Socket, 1)  ; SHUT_WR
    CompilerEndIf
  EndProcedure


  Procedure InitMimeTypes()
    Protected Type$, Extensions$, k

    Restore MimeTypes
    Repeat
      Read.s Extensions$
      Read.s Type$
      If Extensions$ = ""
        Break
      EndIf

      For k = 1 To CountString(Extensions$, " ") + 1
        MimeTypes$(StringField(Extensions$, k, " ")) = Type$
      Next
    ForEver

    DataSection
      MimeTypes:
      Data.s "html htm"     , "text/html"
      Data.s "css"          , "text/css"
      Data.s "js mjs"       , "text/javascript"
      Data.s "json map"     , "application/json"
      Data.s "wasm"         , "application/wasm" ; needed by WebAssembly.instantiateStreaming()
      Data.s "webmanifest"  , "application/manifest+json"
      Data.s "xml"          , "text/xml"
      Data.s "txt md"       , "text/plain"
      Data.s "csv"          , "text/csv"
      Data.s "pdf"          , "application/pdf"
      Data.s "zip"          , "application/zip"
      Data.s "gz"           , "application/gzip"
      Data.s "png"          , "image/png"
      Data.s "jpg jpeg"     , "image/jpeg"
      Data.s "gif"          , "image/gif"
      Data.s "svg"          , "image/svg+xml"
      Data.s "webp"         , "image/webp"
      Data.s "avif"         , "image/avif"
      Data.s "bmp"          , "image/bmp"
      Data.s "ico"          , "image/x-icon"
      Data.s "wav"          , "audio/wav"
      Data.s "mp3"          , "audio/mpeg"
      Data.s "ogg oga"      , "audio/ogg"
      Data.s "m4a"          , "audio/mp4"
      Data.s "aac"          , "audio/aac"
      Data.s "flac"         , "audio/flac"
      Data.s "mid"          , "audio/midi"
      Data.s "mp4 m4v"      , "video/mp4"
      Data.s "webm"         , "video/webm"
      Data.s "ogv"          , "video/ogg"
      Data.s "mov"          , "video/quicktime"
      Data.s "avi"          , "video/x-msvideo"
      Data.s "mpg mpeg"     , "video/mpeg"
      Data.s "ttf"          , "font/ttf"
      Data.s "otf"          , "font/otf"
      Data.s "woff"         , "font/woff"
      Data.s "woff2"        , "font/woff2"
      Data.s "", ""
    EndDataSection
  EndProcedure


  ; Decodes the %XX of an URL path (one character per byte). Returns "" if it's invalid.
  Procedure.s DecodePath(Path$)
    Protected Length = Len(Path$)
    Protected *Bytes = AllocateMemory(Length + 1)
    Protected k = 1, Size, Byte, Result$

    While k <= Length
      Byte = Asc(Mid(Path$, k, 1))
      If Byte = '%'
        Byte = Val("$" + Mid(Path$, k + 1, 2))
        k + 2
      EndIf

      If Byte = 0
        FreeMemory(*Bytes)
        ProcedureReturn ""
      EndIf

      PokeA(*Bytes + Size, Byte)
      Size + 1
      k + 1
    Wend

    Result$ = PeekS(*Bytes, Size, #PB_UTF8 | #PB_ByteLength)
    FreeMemory(*Bytes)
    ProcedureReturn Result$
  EndProcedure


  Procedure.s EncodeName(Name$)
    Protected *Bytes = UTF8(Name$)
    Protected k, Byte, Result$

    For k = 0 To MemorySize(*Bytes) - 2
      Byte = PeekA(*Bytes + k)
      Select Byte
        Case 'a' To 'z', 'A' To 'Z', '0' To '9', '-', '_', '.', '~'
          Result$ + Chr(Byte)
        Default
          Result$ + "%" + RSet(Hex(Byte), 2, "0")
      EndSelect
    Next

    FreeMemory(*Bytes)
    ProcedureReturn Result$
  EndProcedure


  ; Windows opens a device for these names, in any directory and with any extension ('dir/com1.txt'): reading it could
  ; block the server thread
  Procedure IsDeviceName(Name$)
    Protected Base$ = UCase(StringField(Name$, 1, "."))

    ; Spaces before the extension are ignored too ('nul .txt')
    Base$ = RTrim(Base$)

    Select Base$
      Case "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", "CLOCK$"
        ProcedureReturn #True
    EndSelect

    ; COM0 to COM9, LPT0 to LPT9, and with the superscript digits ¹ ² ³
    If Len(Base$) = 4 And (Left(Base$, 3) = "COM" Or Left(Base$, 3) = "LPT") And FindString("0123456789¹²³", Right(Base$, 1))
      ProcedureReturn #True
    EndIf

    ProcedureReturn #False
  EndProcedure


  ; The file (or directory) of a decoded URL path, or "" if it's not allowed
  Procedure.s GetFilename(*Client.Client, Path$)
    Protected k, Name$

    ; Never leave the directory. The ':' is for Windows (drive, alternate stream of a file)
    If Left(Path$, 1) <> "/" Or FindString(Path$, "\")
      ProcedureReturn ""
    EndIf

    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      If FindString(Path$, ":")
        ProcedureReturn ""
      EndIf
    CompilerEndIf

    For k = 1 To CountString(Path$, "/") + 1
      Name$ = StringField(Path$, k, "/")
      If Name$ = ".."
        ProcedureReturn ""
      EndIf

      CompilerIf #PB_Compiler_OS = #PB_OS_Windows
        If IsDeviceName(Name$)
          ProcedureReturn ""
        EndIf
      CompilerEndIf
    Next

    ForEach Folders$()
      If Left(Path$, Len(MapKey(Folders$()))) = MapKey(Folders$())
        ProcedureReturn Folders$() + "/" + Mid(Path$, Len(MapKey(Folders$())) + 1)
      EndIf
    Next

    ProcedureReturn *Client\Server\Directory$ + Path$
  EndProcedure


  Procedure.s GetHeader(Request$, Name$)
    Protected k, Line$, Position

    For k = 2 To CountString(Request$, #CRLF$) + 1
      Line$ = StringField(Request$, k, #CRLF$)
      Position = FindString(Line$, ":")
      If Position And LCase(Left(Line$, Position - 1)) = Name$
        ProcedureReturn Trim(Mid(Line$, Position + 1))
      EndIf
    Next

    ProcedureReturn ""
  EndProcedure


  ; Starts the reply. Length is the size of the content: Content$, or a file sent afterward (Content$ is empty).
  Procedure Reply(*Client.Client, Status$, Headers$, Content$, Length.q, SendContent)
    Protected Header$, *Content, HeaderSize, ContentSize

    *Content = UTF8(Content$)
    If Content$
      Length = MemorySize(*Content) - 1
      If SendContent
        ContentSize = Length
      EndIf
    EndIf

    Header$ = "HTTP/1.1 " + Status$ + #CRLF$
    Header$ + Headers$
    If Left(Status$, 3) <> "304"
      Header$ + "Content-Length: " + Str(Length) + #CRLF$
    EndIf
    Header$ + "Cache-Control: no-cache" + #CRLF$ ; the browser always asks if the file has changed
    Header$ + "Connection: close" + #CRLF$
    Header$ + #CRLF$

    HeaderSize = Len(Header$)
    *Client\Buffer = AllocateMemory(HeaderSize + ContentSize + 1)
    PokeS(*Client\Buffer, Header$, HeaderSize, #PB_Ascii)
    If ContentSize
      CopyMemory(*Content, *Client\Buffer + HeaderSize, ContentSize)
    EndIf
    FreeMemory(*Content)

    *Client\BufferSize = HeaderSize + ContentSize
    *Client\BufferSent = 0
    *Client\Replied = #True
  EndProcedure


  Procedure ReplyError(*Client.Client, Status$, SendContent = #True, Headers$ = "")
    Reply(*Client, Status$, Headers$ + "Content-Type: text/plain" + #CRLF$, Status$, 0, SendContent)
  EndProcedure


  Structure Entry
    Name$
    Size.q
    Date.i
  EndStructure

  ; The content of a directory. Add3DArchive() reads it: the links must be relative, with an ending '/' for a directory
  Procedure ReplyDirectory(*Client.Client, Directory$, Path$, SendContent)
    Protected NewList Directories.Entry(), NewList Files.Entry()
    Protected Examine, Html$, Title$

    Examine = ExamineDirectory(#PB_Any, Directory$, "*")
    If Examine = 0
      ReplyError(*Client, "403 Forbidden", SendContent)
      ProcedureReturn
    EndIf

    While NextDirectoryEntry(Examine)
      If DirectoryEntryType(Examine) = #PB_DirectoryEntry_File
        AddElement(Files())
        Files()\Name$ = DirectoryEntryName(Examine)
        Files()\Size  = DirectoryEntrySize(Examine)
        Files()\Date  = DirectoryEntryDate(Examine, #PB_Date_Modified)
      ElseIf DirectoryEntryName(Examine) <> "." And DirectoryEntryName(Examine) <> ".."
        AddElement(Directories())
        Directories()\Name$ = DirectoryEntryName(Examine)
      EndIf
    Wend
    FinishDirectory(Examine)

    SortStructuredList(Directories(), #PB_Sort_Ascending | #PB_Sort_NoCase, OffsetOf(Entry\Name$), #PB_String)
    SortStructuredList(Files(), #PB_Sort_Ascending | #PB_Sort_NoCase, OffsetOf(Entry\Name$), #PB_String)

    Title$ = "Index of " + EscapeString(Path$, #PB_String_EscapeXML)
    Html$ = "<!DOCTYPE html>" + #LF$ + "<html><head><meta charset='utf-8'><title>" + Title$ + "</title></head><body><h1>" + Title$ + "</h1><table>" + #LF$

    If Path$ <> "/"
      Html$ + "<tr><td><a href='../'>../</a></td></tr>" + #LF$
    EndIf

    ForEach Directories()
      Html$ + "<tr><td><a href='./" + EncodeName(Directories()\Name$) + "/'>" + EscapeString(Directories()\Name$, #PB_String_EscapeXML) + "/</a></td></tr>" + #LF$
    Next

    ForEach Files()
      Html$ + "<tr><td><a href='./" + EncodeName(Files()\Name$) + "'>" + EscapeString(Files()\Name$, #PB_String_EscapeXML) + "</a></td>"
      Html$ + "<td>" + Str(Files()\Size) + "</td><td>" + FormatDate("%yyyy-%mm-%dd %hh:%ii", Files()\Date) + "</td></tr>" + #LF$
    Next

    Html$ + "</table></body></html>" + #LF$

    Reply(*Client, "200 OK", "Content-Type: text/html; charset=utf-8" + #CRLF$, Html$, 0, SendContent)
  EndProcedure


  ; Digits only (a position in a range): Val() would read 'abc' as 0
  Procedure IsNumber(Text$)
    Protected k

    If Text$ = "" Or Len(Text$) > 18
      ProcedureReturn #False
    EndIf

    For k = 1 To Len(Text$)
      If FindString("0123456789", Mid(Text$, k, 1)) = 0
        ProcedureReturn #False
      EndIf
    Next

    ProcedureReturn #True
  EndProcedure


  Procedure ReplyFile(*Client.Client, Filename$, SendContent)
    Protected Size.q = FileSize(Filename$), Date, File
    Protected Headers$, ETag$, Status$ = "200 OK"
    Protected Range$, First$, Last$, RangeStart.q, RangeEnd.q
    Protected MimeType$ = "application/octet-stream"

    ; Reading the map directly would add the unknown extensions to it
    If FindMapElement(MimeTypes$(), LCase(GetExtensionPart(Filename$)))
      MimeType$ = MimeTypes$()
    EndIf

    ; Same name with '.gz'
    If Size < 0
      If FindString(GetHeader(*Client\Request$, "accept-encoding"), "gzip") And FileSize(Filename$ + ".gz") >= 0
        Filename$ + ".gz"
        Size = FileSize(Filename$)
        Headers$ = "Content-Encoding: gzip" + #CRLF$
      Else
        ReplyError(*Client, "404 Not Found", SendContent)
        ProcedureReturn
      EndIf
    EndIf

    ; A date has seconds: a file which just changed can change again without changing its tag
    Date = GetFileDate(Filename$, #PB_Date_Modified)
    If Abs(Date() - Date) > 2
      ETag$ = #DQUOTE$ + Hex(Date) + "-" + Hex(Size) + #DQUOTE$
      Headers$ + "ETag: " + ETag$ + #CRLF$

      If GetHeader(*Client\Request$, "if-none-match") = ETag$
        Reply(*Client, "304 Not Modified", Headers$, "", 0, #False)
        ProcedureReturn
      EndIf
    EndIf

    RangeEnd = Size - 1

    ; One range only (several are optional: the whole file is sent)
    Range$ = GetHeader(*Client\Request$, "range")
    If GetHeader(*Client\Request$, "if-range") And GetHeader(*Client\Request$, "if-range") <> ETag$
      Range$ = "" ; the file has changed
    EndIf

    ; A range which doesn't parse, or ends before it starts, is ignored: the whole file is sent (RFC 9110, 14.2)
    If Left(Range$, 6) = "bytes=" And FindString(Range$, ",") = 0 And CountString(Range$, "-") = 1
      First$ = Trim(StringField(Mid(Range$, 7), 1, "-"))
      Last$ = Trim(StringField(Mid(Range$, 7), 2, "-"))

      If First$ = "" And IsNumber(Last$) ; the end of the file
        RangeStart = Size - Val(Last$)
        If RangeStart < 0
          RangeStart = 0
        EndIf
        If Val(Last$) = 0 ; no byte
          RangeStart = Size
        EndIf
      ElseIf IsNumber(First$) And (Last$ = "" Or IsNumber(Last$))
        RangeStart = Val(First$)
        If Last$ And Val(Last$) < RangeStart
          Range$ = ""
        ElseIf Last$ And Val(Last$) < RangeEnd
          RangeEnd = Val(Last$)
        EndIf
      Else
        Range$ = ""
      EndIf
    Else
      Range$ = ""
    EndIf

    If Range$
      If RangeStart >= Size
        ReplyError(*Client, "416 Range Not Satisfiable", SendContent, "Content-Range: bytes */" + Str(Size) + #CRLF$)
        ProcedureReturn
      EndIf

      Status$ = "206 Partial Content"
      Headers$ + "Content-Range: bytes " + Str(RangeStart) + "-" + Str(RangeEnd) + "/" + Str(Size) + #CRLF$
    Else
      RangeStart = 0
      RangeEnd = Size - 1
    EndIf

    ; Shared, so the compiler can write the file meanwhile
    File = ReadFile(#PB_Any, Filename$, #PB_File_SharedRead | #PB_File_SharedWrite)
    If File = 0
      ReplyError(*Client, "403 Forbidden", SendContent)
      ProcedureReturn
    EndIf

    Headers$ + "Content-Type: " + MimeType$ + #CRLF$
    Headers$ + "Accept-Ranges: bytes" + #CRLF$
    Reply(*Client, Status$, Headers$, "", RangeEnd - RangeStart + 1, SendContent)

    If SendContent
      FileSeek(File, RangeStart)
      *Client\File = File
      *Client\Remaining = RangeEnd - RangeStart + 1
    Else
      CloseFile(File)
    EndIf
  EndProcedure


  ; Sends the page of the running program, with the script which reloads it when the program changes
  Procedure ReplyLivePage(*Client.Client, Filename$, SendContent)
    Protected File, Html$, Script$, Position

    File = ReadFile(#PB_Any, Filename$, #PB_File_SharedRead | #PB_File_SharedWrite)
    If File = 0
      ReplyError(*Client, "404 Not Found", SendContent)
      ProcedureReturn
    EndIf

    ReadStringFormat(File) ; skips the BOM
    Html$ = ReadString(File, #PB_UTF8 | #PB_File_IgnoreEOL)
    CloseFile(File)

    ; The server replies when there is something new (or with nothing, after a while).
    ; If it's gone (the IDE is closed), the page waits for it to come back.
    ; The reply is the URL to load, followed by the one for the other pages when it has the debugger (see UpdateWaitingPage()).
    ;
    ; A browser opens about 6 connections to a server: the tabs of a page share one request. The one with the lock asks,
    ; and tells the others (secure context only: on 127.0.0.1, not from a phone). Not the page with the debugger, which
    ; can be stopped: it asks by itself.
    Script$ = "<script>(function() {"
    Script$ + "var page = '" + *Client\Server\PageID$ + "', name = 'spiderbasic_reload_' + page;"
    Script$ + "function poll(done) {"
    Script$ +   "fetch('" + #ReloadPath + "?page=' + page, {cache: 'no-store', headers: {'X-SpiderBasic': '1'}})"
    Script$ +   ".then(function(reply) { if (!reply.ok) throw reply.status; return reply.text(); })"
    Script$ +   ".then(function(text) { if (text) done(text.split('\n')); else poll(done); })"
    Script$ +   ".catch(function() { setTimeout(function() { poll(done); }, 2000); });"
    Script$ + "}"
    Script$ + "if (window.BroadcastChannel && navigator.locks && location.search.indexOf('spiderdebug=') < 0) {"
    Script$ +   "var channel = new BroadcastChannel(name);"
    Script$ +   "channel.onmessage = function(event) { location.replace(event.data); };"
    Script$ +   "navigator.locks.request(name, function() { return new Promise(function() {"
    Script$ +     "poll(function(urls) { channel.postMessage(urls[1] || urls[0]); location.replace(urls[0]); });"
    Script$ +   "}); });"
    Script$ + "} else {"
    Script$ +   "poll(function(urls) { location.replace(urls[0]); });"
    Script$ + "}"
    Script$ + "})();</script>"

    Position = FindString(Html$, "<head>", 1, #PB_String_NoCase)
    If Position
      Html$ = InsertString(Html$, Script$, Position + 6)
    Else
      Html$ + Script$
    EndIf

    Reply(*Client, "200 OK", "Content-Type: text/html" + #CRLF$, Html$, 0, SendContent)
  EndProcedure


  ; A page of the program waits for a new version: the reply is sent by Update()
  Procedure HandleReload(*Client.Client, Query$)
    If GetHeader(*Client\Request$, "x-spiderbasic") = "" ; another site can't send it: the reply can have the address of the debugger
      ReplyError(*Client, "403 Forbidden")
      ProcedureReturn
    EndIf

    *Client\PageID$ = GetURLPart("http://localhost/" + Query$, "page")
    *Client\Waiting = #True
  EndProcedure


  ; Replies to a page waiting for a reload, if there is something new
  Procedure UpdateWaitingPage(*Client.Client)
    Protected *Server.Server = *Client\Server
    Protected Url$

    If *Server\Page$ <> "" And *Server\PageID$ <> *Client\PageID$
      Url$ = *Server\Url$
      If *Client\Local And *Server\DebugUrl$ <> ""
        Url$ = *Server\DebugUrl$ + #LF$ + Url$ ; the URL for the other tabs, which share this request
        *Server\DebugUrl$ = ""
      EndIf
    ElseIf ElapsedMilliseconds() - *Client\LastActivity < #ReloadTimeout
      ProcedureReturn ; nothing new yet
    EndIf

    *Client\Waiting = #False
    *Client\LastActivity = ElapsedMilliseconds()
    Reply(*Client, "200 OK", "Content-Type: text/plain" + #CRLF$, Url$, 0, #True)
  EndProcedure


  ; The page of a program run before, deleted since
  Procedure IsOldPage(*Client.Client, Path$)
    Protected Page$ = *Client\Server\Page$

    If Page$ = "" Or Path$ = Page$
      ProcedureReturn #False
    EndIf

    ProcedureReturn Bool(Left(Path$, 24) = "/SpiderBasic_Compilation" And Right(Path$, 5) = ".html")
  EndProcedure


  Procedure HandleRequest(*Client.Client)
    Protected Line$ = StringField(*Client\Request$, 1, #CRLF$)
    Protected Method$ = StringField(Line$, 1, " ")
    Protected Url$ = StringField(Line$, 2, " ")
    Protected RawPath$, Query$, Path$, Filename$, Position
    Protected SendContent = Bool(Method$ <> "HEAD")

    If Method$ <> "GET" And Method$ <> "HEAD"
      ReplyError(*Client, "405 Method Not Allowed", #True, "Allow: GET, HEAD" + #CRLF$)
      ProcedureReturn
    EndIf

    Position = FindString(Url$, "?")
    If Position
      RawPath$ = Left(Url$, Position - 1)
      Query$ = Mid(Url$, Position)
    Else
      RawPath$ = Url$
    EndIf

    Path$ = DecodePath(RawPath$)
    If Path$ = #ReloadPath And SendContent
      HandleReload(*Client, Query$)
      ProcedureReturn
    EndIf

    Filename$ = GetFilename(*Client, Path$)
    If Filename$ = ""
      ReplyError(*Client, "403 Forbidden", SendContent)
      ProcedureReturn
    EndIf

    If Right(Path$, 1) <> "/"
      If FileSize(Filename$) = -2
        If Left(RawPath$, 2) = "//" ; a browser would read the location as another site
          ReplyError(*Client, "404 Not Found", SendContent)
        Else
          ReplyError(*Client, "301 Moved Permanently", SendContent, "Location: " + RawPath$ + "/" + Query$ + #CRLF$)
        EndIf
      ElseIf *Client\Server\Page$ <> "" And Path$ = *Client\Server\Page$ And FindString(Query$, "&webview=") = 0 ; the IDE reloads its WebView itself
        ReplyLivePage(*Client, Filename$, SendContent)
      ElseIf IsOldPage(*Client, Path$) And FileSize(Filename$) < 0
        ; A page which was reloading when the program changed again: it can be the one for the debugger
        If *Client\Local And *Client\Server\DebugUrl$ <> "" And SendContent
          ReplyError(*Client, "302 Found", SendContent, "Location: " + *Client\Server\DebugUrl$ + #CRLF$)
          *Client\Server\DebugUrl$ = ""
        Else
          ReplyError(*Client, "302 Found", SendContent, "Location: " + *Client\Server\Url$ + #CRLF$)
        EndIf
      Else
        ReplyFile(*Client, Filename$, SendContent)
      EndIf

    ElseIf FileSize(Filename$) <> -2
      ReplyError(*Client, "404 Not Found", SendContent)

    ElseIf FileSize(Filename$ + "index.html") >= 0
      ReplyFile(*Client, Filename$ + "index.html", SendContent)

    ElseIf FileSize(Filename$ + "index.htm") >= 0
      ReplyFile(*Client, Filename$ + "index.htm", SendContent)

    Else
      ReplyDirectory(*Client, Filename$, Path$, SendContent)
    EndIf
  EndProcedure


  ; Frees the current client of the map
  Procedure FreeClient()
    If Clients()\File
      CloseFile(Clients()\File)
    EndIf
    If Clients()\Buffer
      FreeMemory(Clients()\Buffer)
    EndIf
    DeleteMapElement(Clients())
  EndProcedure


  Procedure ReceiveData(Connection)
    Protected *Chunk, Size, HeaderEnd

    *Chunk = AllocateMemory(#ChunkSize)
    Size = ReceiveNetworkData(Connection, *Chunk, #ChunkSize)

    ; After the header, the data isn't used (the body of a POST...), but it must be read
    If Size > 0 And FindMapElement(Clients(), Str(Connection)) And Clients()\Replied = #False And Clients()\Waiting = #False
      Clients()\Request$ + PeekS(*Chunk, Size, #PB_Ascii)
      HeaderEnd = FindString(Clients()\Request$, #CRLF$ + #CRLF$)

      If HeaderEnd
        Clients()\Request$ = Left(Clients()\Request$, HeaderEnd - 1)
        HandleRequest(@Clients())
        Clients()\LastActivity = ElapsedMilliseconds()
      ElseIf Len(Clients()\Request$) > #MaxRequestSize
        ReplyError(@Clients(), "431 Request Header Fields Too Large")
      EndIf
    EndIf

    FreeMemory(*Chunk)
  EndProcedure


  ; Sends what the connection accepts for now. Returns #False when the client is done.
  ; SendNetworkData() never waits: it sends a part of the data, or returns -1 when the connection is full (or lost).
  Procedure SendData(*Client.Client, Connection)
    Protected Chunk, Size

    For Chunk = 1 To #MaxChunks
      If *Client\BufferSent = *Client\BufferSize
        If *Client\Remaining = 0
          ProcedureReturn #False
        EndIf

        ; Next part of the file
        If *Client\BufferSize <> #ChunkSize
          FreeMemory(*Client\Buffer)
          *Client\Buffer = AllocateMemory(#ChunkSize)
        EndIf

        Size = #ChunkSize
        If Size > *Client\Remaining
          Size = *Client\Remaining
        EndIf

        Size = ReadData(*Client\File, *Client\Buffer, Size)
        If Size <= 0 ; the file got smaller
          ProcedureReturn #False
        EndIf

        *Client\Remaining - Size
        *Client\BufferSize = Size
        *Client\BufferSent = 0
      EndIf

      Size = SendNetworkData(Connection, *Client\Buffer + *Client\BufferSent, *Client\BufferSize - *Client\BufferSent)
      If Size <= 0
        Break
      EndIf

      *Client\BufferSent + Size
      *Client\LastActivity = ElapsedMilliseconds()
    Next

    ProcedureReturn #True
  EndProcedure


  ; Returns #True if something happened
  Procedure Update()
    Protected Event, Result, Connection, Timeout, Keep, ClientAddress$
    Protected Time.q = ElapsedMilliseconds()

    ForEach Servers()
      Repeat
        Event = NetworkServerEvent(Servers()\Server)
        Connection = EventClient()

        Select Event
          Case #PB_NetworkEvent_Connect
            NoInherit(ConnectionID(Connection))
            AddMapElement(Clients(), Str(Connection))
            Clients()\Server = @Servers()
            ClientAddress$ = IPString(GetClientIP(Connection))
            Clients()\Local = Bool(Left(ClientAddress$, 4) = "127." Or ClientAddress$ = Servers()\Address$)
            Clients()\LastActivity = Time

          Case #PB_NetworkEvent_Data
            ReceiveData(Connection)

          Case #PB_NetworkEvent_Disconnect
            If FindMapElement(Clients(), Str(Connection))
              FreeClient()
            EndIf

        EndSelect

        If Event <> #PB_NetworkEvent_None
          Result = #True
        EndIf
      Until Event = #PB_NetworkEvent_None
    Next

    ForEach Clients()
      Connection = Val(MapKey(Clients()))
      Timeout = #RequestTimeout

      If Clients()\Waiting
        Timeout = #ReloadTimeout * 2
        UpdateWaitingPage(@Clients()) ; replies when there is something new
      EndIf

      If Clients()\Closing
        ; The data the client still sends is read (and dropped) by ReceiveData(), and its Disconnect frees it
        Timeout = #CloseTimeout

      ElseIf Clients()\Replied
        Timeout = #SendTimeout
        Keep = SendData(@Clients(), Connection)
        If Clients()\LastActivity >= Time
          Result = #True
        EndIf

        ; Everything is sent: the client gets the end of the connection, and closes it (see ShutdownSend())
        If Keep = #False
          ShutdownSend(ConnectionID(Connection))
          Clients()\Closing = #True
          Clients()\LastActivity = ElapsedMilliseconds()
        EndIf
      EndIf

      If ElapsedMilliseconds() - Clients()\LastActivity > Timeout
        CloseNetworkConnection(Connection)
        FreeClient()
      EndIf
    Next

    ProcedureReturn Result
  EndProcedure


  Procedure ServerThread(Dummy)
    Protected Busy, LastBusy.q

    Repeat
      LockMutex(Mutex)
        Busy = Update()
      UnlockMutex(Mutex)

      If Busy
        LastBusy = ElapsedMilliseconds()
        Delay(0)
      ElseIf ElapsedMilliseconds() - LastBusy < 200
        Delay(1)
      Else
        Delay(10)
      EndIf
    Until Quit
  EndProcedure


  Procedure.s RemoveSeparator(Directory$)
    While Right(Directory$, 1) = "/" Or Right(Directory$, 1) = "\"
      Directory$ = Left(Directory$, Len(Directory$) - 1)
    Wend

    ProcedureReturn Directory$
  EndProcedure


  Procedure AddFolder(Prefix$, Directory$)
    LockMutex(Mutex)
      Folders$(Prefix$) = RemoveSeparator(Directory$)
    UnlockMutex(Mutex)
  EndProcedure


  Procedure Start(Address$, Port, Directory$)
    Protected Server

    Server = CreateNetworkServer(#PB_Any, Port, #PB_Network_TCP | #PB_Network_IPv4, Address$)
    If Server = 0
      ProcedureReturn 0
    EndIf

    NoInherit(ServerID(Server))

    LockMutex(Mutex)
      If MapSize(MimeTypes$()) = 0
        InitMimeTypes()
      EndIf

      AddElement(Servers())
      Servers()\Server = Server
      Servers()\Address$ = Address$
      Servers()\Directory$ = RemoveSeparator(Directory$)
    UnlockMutex(Mutex)

    If Thread = 0
      Quit = #False
      Thread = CreateThread(@ServerThread(), 0)
    EndIf

    ProcedureReturn Server
  EndProcedure


  Procedure SetPage(Server, Path$, Url$, DebugUrl$, Reloading)
    Static NextID
    Protected Result = #Page_None

    LockMutex(Mutex)
      ForEach Servers()
        If Servers()\Server = Server
          If Servers()\Page$ = ""
            Result = #Page_First
          Else
            ForEach Clients()
              If Clients()\Server = @Servers() And Clients()\Waiting And Clients()\Local
                Result = #Page_Reloads
              EndIf
            Next
          EndIf

          NextID + 1
          Servers()\Page$ = Path$
          Servers()\PageID$ = Str(Date()) + "-" + Str(NextID) ; with the date: a page of a previous session of the IDE reloads
          Servers()\Url$ = Url$
          If Result = #Page_Reloads Or (Result = #Page_None And Reloading)
            Servers()\DebugUrl$ = DebugUrl$
          Else
            Servers()\DebugUrl$ = "" ; the IDE opens a new page with it
          EndIf
          Break
        EndIf
      Next
    UnlockMutex(Mutex)

    ProcedureReturn Result
  EndProcedure


  Procedure Stop(Server)
    LockMutex(Mutex)
      ForEach Servers()
        If Servers()\Server = Server
          ForEach Clients()
            If Clients()\Server = @Servers()
              FreeClient()
            EndIf
          Next

          CloseNetworkServer(Server) ; closes its connections too
          DeleteElement(Servers())
          Break
        EndIf
      Next
    UnlockMutex(Mutex)
  EndProcedure


  Procedure StopAll()
    If Thread
      Quit = #True
      If WaitThread(Thread, 1000) = 0
        ; Called by the error handler of the IDE, and it's our thread which crashed: it can hold the mutex
        ProcedureReturn
      EndIf
      Thread = 0
    EndIf

    While FirstElement(Servers())
      Stop(Servers()\Server)
    Wend
  EndProcedure

EndModule


CompilerIf #PB_Compiler_IsMainFile

  OpenConsole()

  Define Address$ = ProgramParameter(0), Directory$ = ProgramParameter(1), Folder$, k

  If CountString(Address$, ":") <> 1 Or Directory$ = ""
    ConsoleError("Usage: webserver <address:port> <directory> [<prefix>=<directory> ...]")
    End 1
  EndIf

  For k = 2 To CountProgramParameters() - 1
    Folder$ = ProgramParameter(k)
    WebServer::AddFolder(StringField(Folder$, 1, "="), Mid(Folder$, FindString(Folder$, "=") + 1))
  Next

  If WebServer::Start(StringField(Address$, 1, ":"), Val(StringField(Address$, 2, ":")), Directory$) = 0
    ConsoleError("Can't start the web server on " + Address$ + " (is the port in use?)")
    End 1
  EndIf

  PrintN("Web server started on " + Address$)

  Repeat
    Delay(1000)
  ForEver

CompilerEndIf
