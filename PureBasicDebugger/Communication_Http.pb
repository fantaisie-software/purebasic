; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------


; Debugger communication with a SpiderBasic program, which runs in a web page (the WebView panel or a browser).
;
; The IDE runs a small HTTP server on 127.0.0.1, and the page gets its port and a token in its URL
; ('spiderdebug=<port>:<token>', see debug.js). The IDE can't reach the page: the page always makes the requests,
; and the IDE's commands travel in the replies:
;
;   POST /<token>/events   : messages from the page while it runs. Reply: []
;   GET  /<token>/commands : long-poll of a running page, replied with [] when commands are queued (the page then
;                            gets them with /poll), or after 20 s. The commands don't go in this reply: a busy page
;                            can't read it until it returns to the browser, while it still polls.
;   POST /<token>/sync     : synchronous request of a paused page (it waits in it): messages from the page, replied
;                            with the queued commands, or [] after 2 s so the page sends it again
;                            (WebKitGTK aborts a synchronous request after 10 s)
;   POST /<token>/poll     : the same, replied at once (a busy page checking for a Stop request)
;
; A message is {"c": command, "v1": value1, "v2": value2, "d": "data"}, with the #COMMAND_ numbers. Each request
; uses its own connection, closed after the reply. Init and End also carry "s", the session id of the page: a reloaded
; page has a new one, and the End of the old page (a beacon on /events) is ignored when it arrives after the new Init.

CompilerIf #SpiderBasic

  #HttpDebug_SyncWait     = 2000
  #HttpDebug_CommandsWait = 20000
  #HttpDebug_SendWait     = 10000            ; how long a reply can take to be sent (the page doesn't read it: the connection is cut)
  #HttpDebug_ShutdownWait = 2000             ; how long the page has to close the connection after the reply
  #HttpDebug_CloseWait    = 1000             ; how long Close() waits for the page to take the last commands (Kill)
  #HttpDebug_FlushWait    = 500              ; how long Close() waits for the last replies to be sent
  #HttpDebug_MaxHeader    = 16384            ; a request whose headers are longer is refused
  #HttpDebug_MaxBody      = 64 * 1024 * 1024 ; a larger body is refused (a memory dump in base64 is 4/3 of its size)

  Structure HttpDebug_Request
    *Buffer
    Size.i
  EndStructure

  ; A reply being sent. The sending happens in HttpDebug_Update(): the IDE never waits for a page.
  Structure HttpDebug_Sending
    *Buffer       ; header and body
    Size.i
    Sent.i
    Shutdown.i    ; #True when everything is sent: waits for the page to close the connection
    Time.q        ; when the reply, or the wait for the close, started
  EndStructure

  Structure HttpDebug_Communication
    *Vtbl.CommunicationVtbl

    Server.i
    Port.i
    Token$

    Map Requests.HttpDebug_Request() ; requests being received, by client
    Map Replies.HttpDebug_Sending()  ; replies being sent, by client

    SyncClient.i     ; paused page waiting for commands (/sync), 0 if none
    SyncTime.q
    CommandsClient.i ; long-poll of a running page (/commands), 0 if none
    CommandsTime.q
    LastRequest.q    ; time of the last request of the page, 0 if none yet

    Session$         ; id of the page which sent the last Init (a reloaded page has a new one), "" if none
    PageEnded.i      ; the page sent End (closed or reloaded), and no Init since
    KillQueued.i     ; a Kill was sent to the page
    ProfilerSize.i   ; number of lines of the profiler table (ProfilerOffsets), the size of the ProfilerData

    List Outgoing.s()                  ; commands for the page (JSON objects)
    List Incoming.CommandStackStruct() ; messages from the page, for Receive()
  EndStructure


  Procedure HttpDebug_Forget(*This.HttpDebug_Communication, Client)
    If FindMapElement(*This\Requests(), Str(Client))
      If *This\Requests()\Buffer
        FreeMemory(*This\Requests()\Buffer)
      EndIf
      DeleteMapElement(*This\Requests())
    EndIf

    If *This\SyncClient = Client
      *This\SyncClient = 0
    EndIf

    If *This\CommandsClient = Client
      *This\CommandsClient = 0
    EndIf
  EndProcedure


  ; Frees the current element of *This\Replies(), and closes its connection unless it's already gone
  Procedure HttpDebug_FreeReply(*This.HttpDebug_Communication, Close)
    If Close
      CloseNetworkConnection(Val(MapKey(*This\Replies())))
    EndIf

    FreeMemory(*This\Replies()\Buffer)
    DeleteMapElement(*This\Replies())
  EndProcedure


  ; Sends what the connections accept of the replies. SendNetworkData() never waits: it only sends what the connection
  ; accepts, and fails when it's full, or lost (its Disconnect event then frees the reply).
  Procedure HttpDebug_SendReplies(*This.HttpDebug_Communication)
    Protected Client, Result

    ForEach *This\Replies()
      Client = Val(MapKey(*This\Replies()))

      If *This\Replies()\Shutdown
        If ElapsedMilliseconds() - *This\Replies()\Time > #HttpDebug_ShutdownWait
          HttpDebug_FreeReply(*This, #True)
        EndIf
        Continue
      EndIf

      While *This\Replies()\Sent < *This\Replies()\Size
        Result = SendNetworkData(Client, *This\Replies()\Buffer + *This\Replies()\Sent, *This\Replies()\Size - *This\Replies()\Sent)
        If Result <= 0
          Break
        EndIf
        *This\Replies()\Sent + Result
      Wend

      If *This\Replies()\Sent = *This\Replies()\Size
        ; Ending the connection matters: WebKit counts it as open until then, and blocks after 6 per host. The page
        ; closes it once it has the reply (closing it here could lose the end of the reply, see WebServer::ShutdownSend())
        WebServer::ShutdownSend(ConnectionID(Client))
        *This\Replies()\Shutdown = #True
        *This\Replies()\Time = ElapsedMilliseconds()

      ElseIf ElapsedMilliseconds() - *This\Replies()\Time > #HttpDebug_SendWait
        ; The page doesn't read it: it gets a failed request (a reply shorter than its Content-Length)
        HttpDebug_FreeReply(*This, #True)
      EndIf
    Next
  EndProcedure


  Procedure HttpDebug_Reply(*This.HttpDebug_Communication, Client, Body$, Status$ = "200 OK")
    Protected *Body, Length, Header$, HeaderSize

    *Body = UTF8(Body$)
    Length = MemorySize(*Body) - 1

    Header$ = "HTTP/1.1 " + Status$ + #CRLF$
    Header$ + "Content-Type: text/plain; charset=utf-8" + #CRLF$
    Header$ + "Access-Control-Allow-Origin: *" + #CRLF$
    Header$ + "Access-Control-Allow-Methods: GET, POST" + #CRLF$
    Header$ + "Cache-Control: no-store" + #CRLF$
    Header$ + "Content-Length: " + Str(Length) + #CRLF$
    Header$ + "Connection: close" + #CRLF$
    Header$ + #CRLF$

    HttpDebug_Forget(*This, Client)

    ; One buffer, so the connection can take any part of it
    If AddMapElement(*This\Replies(), Str(Client))
      HeaderSize = Len(Header$)
      *This\Replies()\Size = HeaderSize + Length
      *This\Replies()\Buffer = AllocateMemory(HeaderSize + Length + 1)
      PokeS(*This\Replies()\Buffer, Header$, HeaderSize, #PB_Ascii)
      If Length
        CopyMemory(*Body, *This\Replies()\Buffer + HeaderSize, Length)
      EndIf
      *This\Replies()\Time = ElapsedMilliseconds()
    EndIf

    FreeMemory(*Body)

    HttpDebug_SendReplies(*This)
  EndProcedure


  ; Replies with all the queued commands
  Procedure HttpDebug_ReplyCommands(*This.HttpDebug_Communication, Client)
    Protected Body$

    Body$ = "["
    ForEach *This\Outgoing()
      If Body$ <> "["
        Body$ + ","
      EndIf
      Body$ + *This\Outgoing()
    Next
    Body$ + "]"

    ClearList(*This\Outgoing())
    HttpDebug_Reply(*This, Client, Body$)
  EndProcedure


  ; Sends the queued commands if the page waits for them, or tells a running page to ask for them
  Procedure HttpDebug_Deliver(*This.HttpDebug_Communication)
    If ListSize(*This\Outgoing()) > 0
      If *This\SyncClient
        HttpDebug_ReplyCommands(*This, *This\SyncClient)
      ElseIf *This\CommandsClient
        HttpDebug_Reply(*This, *This\CommandsClient, "[]")
      EndIf
    EndIf
  EndProcedure


  ; The answers to the variable requests have their entries in 'e', an array of arrays in the order of the native data.
  ; The layout gives the item kinds of an entry, one character each:
  ;   b: byte, L: long, I: integer (8 bytes, the page is 64-bit), a: ascii string, u: string in the IDE format,
  ;   t: the type byte of the entry, v: a value of that type (see GetValueSize()), k: map key (IsCurrent byte + string)
  ;
  Procedure.s HttpDebug_EntryLayout(Command)
    Select Command
      Case #COMMAND_GlobalNames                  : ProcedureReturn "tbbLaa"
      Case #COMMAND_Globals                      : ProcedureReturn "tv"
      Case #COMMAND_Locals, #COMMAND_HistoryLocals: ProcedureReturn "tbbLav"
      Case #COMMAND_ArrayInfo                    : ProcedureReturn "aaabb"
      Case #COMMAND_ListInfo                     : ProcedureReturn "aabbII"
      Case #COMMAND_MapInfo                      : ProcedureReturn "aabbIk"
      Case #COMMAND_History                      : ProcedureReturn "Lu"
      Case #COMMAND_Procedures                   : ProcedureReturn "aa"
      Case #COMMAND_ProcedureStats               : ProcedureReturn "L"
      Case #COMMAND_Modules                      : ProcedureReturn "a"
      Case #COMMAND_ProfilerOffsets, #COMMAND_ProfilerData: ProcedureReturn "L"
      Case #COMMAND_Libraries                    : ProcedureReturn "aaaL"
      Case #COMMAND_LibraryInfo                  : ProcedureReturn "Ia"
    EndSelect

    ProcedureReturn ""
  EndProcedure


  ; The value of the command which gives its number of entries (1 or 2), as the native readers loop on it: it's set to
  ; the number of entries written. 0: the number comes from elsewhere (ProfilerData: the size of the ProfilerOffsets).
  Procedure HttpDebug_EntryCountValue(Command)
    Select Command
      Case #COMMAND_History, #COMMAND_Procedures, #COMMAND_ProcedureStats, #COMMAND_Modules, #COMMAND_ProfilerOffsets, #COMMAND_Libraries
        ProcedureReturn 1
      Case #COMMAND_GlobalNames, #COMMAND_Globals, #COMMAND_Locals, #COMMAND_HistoryLocals, #COMMAND_ArrayInfo, #COMMAND_ListInfo, #COMMAND_MapInfo, #COMMAND_LibraryInfo
        ProcedureReturn 2
    EndSelect

    ProcedureReturn 0
  EndProcedure


  Structure HttpDebug_Writer
    *Buffer
    Size.i
    Position.i
  EndStructure


  ; Returns where to write Length more bytes
  Procedure HttpDebug_Reserve(*Writer.HttpDebug_Writer, Length)
    Protected *NewBuffer

    If *Writer\Position + Length > *Writer\Size
      *Writer\Size = (*Writer\Position + Length) * 2 + 4096

      If *Writer\Buffer
        *NewBuffer = ReAllocateMemory(*Writer\Buffer, *Writer\Size)
      Else
        *NewBuffer = AllocateMemory(*Writer\Size)
      EndIf

      If *NewBuffer = 0
        ProcedureReturn 0
      EndIf

      *Writer\Buffer = *NewBuffer
    EndIf

    ProcedureReturn *Writer\Buffer + *Writer\Position
  EndProcedure


  Procedure HttpDebug_WriteInteger(*Writer.HttpDebug_Writer, Size, Value.q)
    Protected *Pointer = HttpDebug_Reserve(*Writer, Size)

    If *Pointer
      Select Size
        Case 1: PokeB(*Pointer, Value)
        Case 2: PokeW(*Pointer, Value)
        Case 4: PokeL(*Pointer, Value)
        Default: PokeQ(*Pointer, Value)
      EndSelect

      *Writer\Position + Size
    EndIf
  EndProcedure


  Procedure HttpDebug_WriteString(*Writer.HttpDebug_Writer, Text$, Format)
    Protected Length = StringByteLength(Text$, Format)
    Protected *Pointer

    If Format = #PB_Ascii Or Format = #PB_UTF8
      *Pointer = HttpDebug_Reserve(*Writer, Length + 1)
      Length + 1
    Else
      *Pointer = HttpDebug_Reserve(*Writer, Length + SizeOf(Character))
      Length + SizeOf(Character)
    EndIf

    If *Pointer
      PokeS(*Pointer, Text$, -1, Format)
      *Writer\Position + Length
    EndIf
  EndProcedure


  Procedure.q HttpDebug_JSONQuad(Value)
    If Value And JSONType(Value) = #PB_JSON_Number
      ProcedureReturn GetJSONQuad(Value)
    EndIf

    ProcedureReturn 0
  EndProcedure


  Procedure.s HttpDebug_JSONString(Value)
    If Value And JSONType(Value) = #PB_JSON_String
      ProcedureReturn GetJSONString(Value)
    ElseIf Value And JSONType(Value) = #PB_JSON_Number
      ProcedureReturn StrD(GetJSONDouble(Value))
    EndIf

    ProcedureReturn ""
  EndProcedure


  ; A map key: IsCurrent byte, then the key if there is one (null in the JSON: no current element)
  Procedure HttpDebug_WriteKey(*Writer.HttpDebug_Writer, Value)
    If Value And JSONType(Value) = #PB_JSON_String
      HttpDebug_WriteInteger(*Writer, 1, 1)
      HttpDebug_WriteString(*Writer, GetJSONString(Value), #PB_Unicode)
    Else
      HttpDebug_WriteInteger(*Writer, 1, 0)
    EndIf
  EndProcedure


  ; A value in the format GetValueSize() reads
  Procedure HttpDebug_WriteValue(*Writer.HttpDebug_Writer, Type, Value)
    Protected *Pointer

    If IS_POINTER(Type) Or IS_INTEGER(Type)
      HttpDebug_WriteInteger(*Writer, 8, HttpDebug_JSONQuad(Value))
      ProcedureReturn
    EndIf

    Select Type & #TYPEMASK
      Case #TYPE_BYTE, #TYPE_ASCII
        HttpDebug_WriteInteger(*Writer, 1, HttpDebug_JSONQuad(Value))

      Case #TYPE_WORD, #TYPE_UNICODE
        HttpDebug_WriteInteger(*Writer, 2, HttpDebug_JSONQuad(Value))

      Case #TYPE_LONG, #TYPE_CHARACTER
        HttpDebug_WriteInteger(*Writer, 4, HttpDebug_JSONQuad(Value))

      Case #TYPE_QUAD
        HttpDebug_WriteInteger(*Writer, 8, HttpDebug_JSONQuad(Value))

      Case #TYPE_FLOAT
        *Pointer = HttpDebug_Reserve(*Writer, 4)
        If *Pointer
          If Value And JSONType(Value) = #PB_JSON_Number
            PokeF(*Pointer, GetJSONFloat(Value))
          Else
            PokeF(*Pointer, 0)
          EndIf
          *Writer\Position + 4
        EndIf

      Case #TYPE_DOUBLE
        *Pointer = HttpDebug_Reserve(*Writer, 8)
        If *Pointer
          If Value And JSONType(Value) = #PB_JSON_Number
            PokeD(*Pointer, GetJSONDouble(Value))
          Else
            PokeD(*Pointer, 0)
          EndIf
          *Writer\Position + 8
        EndIf

      Case #TYPE_STRING, #TYPE_FIXEDSTRING
        HttpDebug_WriteString(*Writer, HttpDebug_JSONString(Value), #PB_Unicode)

      Case #TYPE_ARRAY
        HttpDebug_WriteString(*Writer, HttpDebug_JSONString(Value), #PB_Ascii)

      Case #TYPE_LINKEDLIST
        If Value And JSONType(Value) = #PB_JSON_Array And JSONArraySize(Value) = 2
          HttpDebug_WriteInteger(*Writer, 8, HttpDebug_JSONQuad(GetJSONElement(Value, 0)))
          HttpDebug_WriteInteger(*Writer, 8, HttpDebug_JSONQuad(GetJSONElement(Value, 1)))
        Else
          HttpDebug_WriteInteger(*Writer, 8, -1)
          HttpDebug_WriteInteger(*Writer, 8, -1)
        EndIf

      Case #TYPE_MAP
        If Value And JSONType(Value) = #PB_JSON_Array And JSONArraySize(Value) = 2
          HttpDebug_WriteInteger(*Writer, 8, HttpDebug_JSONQuad(GetJSONElement(Value, 0)))
          HttpDebug_WriteKey(*Writer, GetJSONElement(Value, 1))
        Else
          HttpDebug_WriteInteger(*Writer, 8, -1)
          HttpDebug_WriteInteger(*Writer, 1, 0)
        EndIf

      ; #TYPE_STRUCTURE: no value

    EndSelect
  EndProcedure


  ; Writes one item of the data. Letters: t = type byte (also the type of the next 'v'), T = only sets the type of the next
  ; 'v', b = byte, L = long, I = 8 byte integer, D = double, a = ascii string, u = string in the IDE format, 8 = UTF-8
  ; string, v = value of the current type, k = map key (IsCurrent byte, then the key), B = raw bytes in base64
  Procedure HttpDebug_WriteItem(*Writer.HttpDebug_Writer, Letter$, Item, *Type.INTEGER)
    Protected *Pointer, Text$, Length

    Select Letter$
      Case "t"
        *Type\i = HttpDebug_JSONQuad(Item)
        HttpDebug_WriteInteger(*Writer, 1, *Type\i)
      Case "T": *Type\i = HttpDebug_JSONQuad(Item)
      Case "b": HttpDebug_WriteInteger(*Writer, 1, HttpDebug_JSONQuad(Item))
      Case "L": HttpDebug_WriteInteger(*Writer, 4, HttpDebug_JSONQuad(Item))
      Case "I": HttpDebug_WriteInteger(*Writer, 8, HttpDebug_JSONQuad(Item))
      Case "a": HttpDebug_WriteString(*Writer, HttpDebug_JSONString(Item), #PB_Ascii)
      Case "u": HttpDebug_WriteString(*Writer, HttpDebug_JSONString(Item), #PB_Unicode)
      Case "8": HttpDebug_WriteString(*Writer, HttpDebug_JSONString(Item), #PB_UTF8)
      Case "v": HttpDebug_WriteValue(*Writer, *Type\i, Item)
      Case "k": HttpDebug_WriteKey(*Writer, Item)
      Case "B"
        ; raw bytes, in base64 (memory dump, object data)
        Text$ = HttpDebug_JSONString(Item)
        Length = Len(Text$) * 3 / 4 + 4
        *Pointer = HttpDebug_Reserve(*Writer, Length)
        If *Pointer
          *Writer\Position + Base64Decoder(Text$, *Pointer, Length)
        EndIf
      Case "D"
        *Pointer = HttpDebug_Reserve(*Writer, 8)
        If *Pointer
          If Item And JSONType(Item) = #PB_JSON_Number
            PokeD(*Pointer, GetJSONDouble(Item))
          Else
            PokeD(*Pointer, 0)
          EndIf
          *Writer\Position + 8
        EndIf
    EndSelect
  EndProcedure


  Procedure HttpDebug_SetData(*Incoming.CommandStackStruct, *Writer.HttpDebug_Writer)
    If *Writer\Position > 0
      *Incoming\CommandData = *Writer\Buffer
      *Incoming\Command\DataSize = *Writer\Position
    ElseIf *Writer\Buffer
      FreeMemory(*Writer\Buffer)
    EndIf
  EndProcedure


  ; Writes the entries in the layout of HttpDebug_EntryLayout() as the data of the command. The native readers trust the
  ; number of entries: an entry which isn't an array of the layout's size is written with zeros and empty strings, and
  ; the value holding the number of entries is set to the number written (no 'e': none). MinimumEntries pads the data
  ; with zeroed entries (ProfilerData, read up to the size of the ProfilerOffsets).
  Procedure HttpDebug_WriteEntries(*Incoming.CommandStackStruct, Entries, Layout$, MinimumEntries = 0)
    Protected Writer.HttpDebug_Writer, Type.INTEGER
    Protected Entry, Valid, Count, i, k

    If Entries And JSONType(Entries) = #PB_JSON_Array
      Count = JSONArraySize(Entries)
    EndIf

    For i = 0 To Max(Count, MinimumEntries) - 1
      Entry = 0
      If i < Count
        Entry = GetJSONElement(Entries, i)
      EndIf
      Valid = Bool(Entry And JSONType(Entry) = #PB_JSON_Array And JSONArraySize(Entry) >= Len(Layout$))

      For k = 1 To Len(Layout$)
        If Valid
          HttpDebug_WriteItem(@Writer, Mid(Layout$, k, 1), GetJSONElement(Entry, k - 1), @Type)
        ElseIf Mid(Layout$, k, 1) = "t" ; 0 isn't a type: a long, whose value is 0
          Type\i = #TYPE_LONG
          HttpDebug_WriteInteger(@Writer, 1, #TYPE_LONG)
        ElseIf Mid(Layout$, k, 1) = "T"
          Type\i = #TYPE_LONG
        Else
          HttpDebug_WriteItem(@Writer, Mid(Layout$, k, 1), 0, @Type)
        EndIf
      Next k
    Next i

    Select HttpDebug_EntryCountValue(*Incoming\Command\Command)
      Case 1: *Incoming\Command\Value1 = Max(Count, MinimumEntries)
      Case 2: *Incoming\Command\Value2 = Max(Count, MinimumEntries)
    EndSelect

    HttpDebug_SetData(*Incoming, @Writer)
  EndProcedure


  ; Writes the parts of a message whose data has no fixed layout (expressions, watchlist, array/list/map content):
  ; [[letter, value], ...], with the letters of HttpDebug_WriteItem()
  Procedure HttpDebug_WriteParts(*Incoming.CommandStackStruct, Parts)
    Protected Writer.HttpDebug_Writer, Type.INTEGER
    Protected Part, i

    For i = 0 To JSONArraySize(Parts) - 1
      Part = GetJSONElement(Parts, i)

      If JSONType(Part) = #PB_JSON_Array And JSONArraySize(Part) = 2
        HttpDebug_WriteItem(@Writer, HttpDebug_JSONString(GetJSONElement(Part, 0)), GetJSONElement(Part, 1), @Type)
      EndIf
    Next i

    HttpDebug_SetData(*Incoming, @Writer)
  EndProcedure


  ; Turns a message of the page into a command for the debugger, with its data in the layout the native
  ; executable uses
  Procedure HttpDebug_AddIncoming(*This.HttpDebug_Communication, Message)
    Protected *Command.CommandInfo, Text$, Files, Size, i, *Buffer, *Pointer, Entries, Parts, Layout$, Command, Session$

    If JSONType(Message) <> #PB_JSON_Object Or GetJSONMember(Message, "c") = 0
      ProcedureReturn
    EndIf

    ; The page sends its session id with Init and End. On a reload, the End of the old page (navigator.sendBeacon(), its
    ; own connection) can arrive after the Init of the new one: it must not end the new page's program.
    Command = GetJSONInteger(GetJSONMember(Message, "c"))
    Session$ = HttpDebug_JSONString(GetJSONMember(Message, "s"))

    Select Command
      Case #COMMAND_Init
        *This\Session$ = Session$
        *This\PageEnded = #False
        *This\ProfilerSize = 0

      Case #COMMAND_End
        If Session$ <> *This\Session$
          ProcedureReturn
        EndIf
        *This\PageEnded = #True

      Case #COMMAND_ProfilerOffsets
        If GetJSONMember(Message, "v2")
          *This\ProfilerSize = GetJSONInteger(GetJSONMember(Message, "v2"))
        EndIf
    EndSelect

    AddElement(*This\Incoming())
    *Command.CommandInfo = @*This\Incoming()\Command
    *Command\Command = Command
    *Command\TimeStamp = Date()

    If GetJSONMember(Message, "v1")
      *Command\Value1 = GetJSONInteger(GetJSONMember(Message, "v1"))
    EndIf

    If GetJSONMember(Message, "v2")
      *Command\Value2 = GetJSONInteger(GetJSONMember(Message, "v2"))
    EndIf

    If GetJSONMember(Message, "d")
      Text$ = GetJSONString(GetJSONMember(Message, "d"))
    EndIf

    Select *Command\Command

      Case #COMMAND_Init
        ; Data: source path, main file and included files, null terminated UTF-8 strings
        *Command\Value2 = #DEBUGGER_Version
        Files = GetJSONMember(Message, "files")

        If Files And JSONType(Files) = #PB_JSON_Array
          Size = 0
          For i = 0 To JSONArraySize(Files) - 1
            Size + StringByteLength(HttpDebug_JSONString(GetJSONElement(Files, i)), #PB_UTF8) + 1
          Next i

          *Buffer = AllocateMemory(Size + 1)
          *Pointer = *Buffer
          For i = 0 To JSONArraySize(Files) - 1
            *Pointer + PokeS(*Pointer, HttpDebug_JSONString(GetJSONElement(Files, i)), -1, #PB_UTF8) + 1
          Next i

          *This\Incoming()\CommandData = *Buffer
          *Command\DataSize = Size
        EndIf

      Case #COMMAND_Debug, #COMMAND_ControlDebugOutput
        ; Data: string in the IDE format, DataSize in characters
        *Buffer = AllocateMemory((Len(Text$) + 1) * SizeOf(Character))
        PokeS(*Buffer, Text$)
        *This\Incoming()\CommandData = *Buffer
        *Command\DataSize = Len(Text$)

      Default
        Entries = GetJSONMember(Message, "e")
        Parts = GetJSONMember(Message, "p")
        Layout$ = HttpDebug_EntryLayout(*Command\Command)

        If Parts And JSONType(Parts) = #PB_JSON_Array
          HttpDebug_WriteParts(*This\Incoming(), Parts)

        ElseIf Layout$ <> ""
          ; the size of the profiler table is only known from the ProfilerOffsets
          If *Command\Command = #COMMAND_ProfilerData
            HttpDebug_WriteEntries(*This\Incoming(), Entries, Layout$, *This\ProfilerSize)
          Else
            HttpDebug_WriteEntries(*This\Incoming(), Entries, Layout$)
          EndIf

        ; Data: null terminated UTF-8 string
        ElseIf GetJSONMember(Message, "d")
          *This\Incoming()\CommandData = UTF8(Text$)
          *Command\DataSize = MemorySize(*This\Incoming()\CommandData)
        EndIf

    EndSelect
  EndProcedure


  ; A request must carry the token, except the CORS preflight of the browser
  Procedure HttpDebug_IsAllowed(*This.HttpDebug_Communication, Method$, Path$)
    If Method$ = "OPTIONS"
      ProcedureReturn #True
    EndIf

    ProcedureReturn Bool(Left(Path$, Len(*This\Token$) + 2) = "/" + *This\Token$ + "/")
  EndProcedure


  Procedure HttpDebug_Handle(*This.HttpDebug_Communication, Client, Method$, Path$, *Body, BodySize)
    Protected Route$, JSON, Messages, i

    If Method$ = "OPTIONS"
      HttpDebug_Reply(*This, Client, "", "204 No Content")
      ProcedureReturn
    EndIf

    Route$ = Mid(Path$, Len(*This\Token$) + 3)
    *This\LastRequest = ElapsedMilliseconds()

    If BodySize > 0
      JSON = ParseJSON(#PB_Any, PeekS(*Body, BodySize, #PB_UTF8 | #PB_ByteLength))
      If JSON
        Messages = JSONValue(JSON)
        If JSONType(Messages) = #PB_JSON_Array
          For i = 0 To JSONArraySize(Messages) - 1
            HttpDebug_AddIncoming(*This, GetJSONElement(Messages, i))
          Next i
        EndIf
        FreeJSON(JSON)
      EndIf
    EndIf

    Select Route$
      Case "commands"
        If ListSize(*This\Outgoing()) > 0
          HttpDebug_Reply(*This, Client, "[]")
        Else
          If *This\CommandsClient ; a reloaded page may leave an old one
            HttpDebug_Reply(*This, *This\CommandsClient, "[]")
          EndIf
          *This\CommandsClient = Client
          *This\CommandsTime = ElapsedMilliseconds()
        EndIf

      Case "sync"
        If ListSize(*This\Outgoing()) > 0
          HttpDebug_ReplyCommands(*This, Client)
        Else
          If *This\SyncClient
            HttpDebug_Reply(*This, *This\SyncClient, "[]")
          EndIf
          *This\SyncClient = Client
          *This\SyncTime = ElapsedMilliseconds()
        EndIf

      Case "poll"
        HttpDebug_ReplyCommands(*This, Client)

      Default ; "events"
        HttpDebug_Reply(*This, Client, "[]")

    EndSelect
  EndProcedure


  ; Reads the data of a client, and handles its request once complete
  Procedure HttpDebug_Read(*This.HttpDebug_Communication, Client)
    Protected *Request.HttpDebug_Request, *Chunk, Size, Received$, HeaderEnd, Header$, RequestLine$, Method$, Path$, ContentLength, i, Line$, BodyStart

    *Request.HttpDebug_Request = FindMapElement(*This\Requests(), Str(Client))
    If *Request = 0
      *Request = AddMapElement(*This\Requests(), Str(Client))
    EndIf

    ; One read per #PB_NetworkEvent_Data: the event comes again while data remains, and another read would block
    ; when the data received so far was a multiple of the chunk size (the IDE would freeze)
    *Chunk = AllocateMemory(65536)
    Size = ReceiveNetworkData(Client, *Chunk, 65536)
    If Size > 0
      If *Request\Buffer
        *Request\Buffer = ReAllocateMemory(*Request\Buffer, *Request\Size + Size)
      Else
        *Request\Buffer = AllocateMemory(Size)
      EndIf
      CopyMemory(*Chunk, *Request\Buffer + *Request\Size, Size)
      *Request\Size + Size
    EndIf
    FreeMemory(*Chunk)

    If *Request\Size = 0
      ProcedureReturn
    EndIf

    ; The request line, checked as soon as it's there: a request without the token gets nothing kept
    Received$ = PeekS(*Request\Buffer, Min(*Request\Size, #HttpDebug_MaxHeader), #PB_Ascii)
    If FindString(Received$, #CRLF$) = 0
      If *Request\Size >= #HttpDebug_MaxHeader
        HttpDebug_Reply(*This, Client, "[]", "400 Bad Request")
      EndIf
      ProcedureReturn
    EndIf

    RequestLine$ = StringField(Received$, 1, #CRLF$)
    Method$ = StringField(RequestLine$, 1, " ")
    Path$ = StringField(RequestLine$, 2, " ")

    If HttpDebug_IsAllowed(*This, Method$, Path$) = #False
      HttpDebug_Reply(*This, Client, "[]", "403 Forbidden")
      ProcedureReturn
    EndIf

    ; The headers end with an empty line
    HeaderEnd = FindString(Received$, #CRLF$ + #CRLF$)
    If HeaderEnd = 0
      If *Request\Size >= #HttpDebug_MaxHeader
        HttpDebug_Reply(*This, Client, "[]", "431 Request Header Fields Too Large")
      EndIf
      ProcedureReturn
    EndIf

    Header$ = Left(Received$, HeaderEnd - 1)

    ContentLength = 0
    For i = 2 To CountString(Header$, #CRLF$) + 1
      Line$ = StringField(Header$, i, #CRLF$)
      If LCase(Trim(StringField(Line$, 1, ":"))) = "content-length"
        ContentLength = Val(Trim(StringField(Line$, 2, ":")))
      EndIf
    Next i

    If ContentLength < 0 Or ContentLength > #HttpDebug_MaxBody
      HttpDebug_Reply(*This, Client, "[]", "413 Payload Too Large")
      ProcedureReturn
    EndIf

    BodyStart = HeaderEnd + 3 ; offset of the body in the buffer
    If *Request\Size < BodyStart + ContentLength
      ProcedureReturn
    EndIf

    HttpDebug_Handle(*This, Client, Method$, Path$, *Request\Buffer + BodyStart, ContentLength)

    ; The reply forgets the request, unless the page is waiting: drop its data now
    *Request = FindMapElement(*This\Requests(), Str(Client))
    If *Request And *Request\Buffer
      FreeMemory(*Request\Buffer)
      *Request\Buffer = 0
      *Request\Size = 0
    EndIf
  EndProcedure


  ; Processes the network events, and answers the waiting requests which reached their time limit
  Procedure HttpDebug_Update(*This.HttpDebug_Communication)
    Protected Event, *Chunk

    Repeat
      Event = NetworkServerEvent(*This\Server)
      Select Event
        Case #PB_NetworkEvent_Connect
          WebServer::NoInherit(ConnectionID(EventClient()))

        Case #PB_NetworkEvent_Data
          If FindMapElement(*This\Replies(), Str(EventClient()))
            ; Already answered: the data must still be read (closing a connection with unread data resets it)
            *Chunk = AllocateMemory(65536)
            ReceiveNetworkData(EventClient(), *Chunk, 65536)
            FreeMemory(*Chunk)
          Else
            HttpDebug_Read(*This, EventClient())
          EndIf

        Case #PB_NetworkEvent_Disconnect
          HttpDebug_Forget(*This, EventClient())
          If FindMapElement(*This\Replies(), Str(EventClient()))
            HttpDebug_FreeReply(*This, #False) ; the library has closed it
          EndIf

      EndSelect
    Until Event = #PB_NetworkEvent_None

    HttpDebug_SendReplies(*This)

    If *This\SyncClient And ElapsedMilliseconds() - *This\SyncTime > #HttpDebug_SyncWait
      HttpDebug_Reply(*This, *This\SyncClient, "[]")
    EndIf

    If *This\CommandsClient And ElapsedMilliseconds() - *This\CommandsTime > #HttpDebug_CommandsWait
      HttpDebug_Reply(*This, *This\CommandsClient, "[]")
    EndIf
  EndProcedure


  Procedure.s HttpDebug_GetInfo(*This.HttpDebug_Communication)
    ProcedureReturn Str(*This\Port) + ":" + *This\Token$
  EndProcedure


  Procedure HttpDebug_Connect(*This.HttpDebug_Communication)
    ProcedureReturn #True ; the page connects when it starts
  EndProcedure


  Procedure HttpDebug_Disconnect(*This.HttpDebug_Communication)
  EndProcedure


  Procedure HttpDebug_Send(*This.HttpDebug_Communication, *Command.CommandInfo, *CommandData)
    Protected JSON, Message, Strings, *Pointer, Length

    If *Command\Command = #COMMAND_Kill
      *This\KillQueued = #True
    EndIf

    JSON = CreateJSON(#PB_Any)
    If JSON
      Message = SetJSONObject(JSONValue(JSON))
      SetJSONInteger(AddJSONMember(Message, "c"), *Command\Command)
      SetJSONInteger(AddJSONMember(Message, "v1"), *Command\Value1)
      SetJSONInteger(AddJSONMember(Message, "v2"), *Command\Value2)

      If *CommandData And *Command\DataSize > 0
        Select *Command\Command
          Case #COMMAND_GetArrayListData, #COMMAND_EvaluateExpression, #COMMAND_EvaluateExpressionWithStruct, #COMMAND_SetVariable, #COMMAND_GetMemory
            ; Data: null terminated strings in the IDE format (the name and the range, the target and the value...)
            Strings = SetJSONArray(AddJSONMember(Message, "s"))
            *Pointer = *CommandData
            While *Pointer < *CommandData + *Command\DataSize
              Length = MemoryStringLength(*Pointer)
              If (*Pointer - *CommandData) / SizeOf(Character) + Length > *Command\DataSize / SizeOf(Character)
                Length = (*CommandData + *Command\DataSize - *Pointer) / SizeOf(Character)
              EndIf
              SetJSONString(AddJSONElement(Strings), PeekS(*Pointer, Length))
              *Pointer + (Length + 1) * SizeOf(Character)
            Wend

          Case #COMMAND_BreakPoint
            ; Data of a data breakpoint: LONG id, then the condition in the IDE format
            If *Command\DataSize >= SizeOf(Long)
              SetJSONInteger(AddJSONMember(Message, "id"), PeekL(*CommandData))
              Length = (*Command\DataSize - SizeOf(Long)) / SizeOf(Character)
              SetJSONString(AddJSONMember(Message, "d"), PeekS(*CommandData + SizeOf(Long), Length))
            EndIf

          Case #COMMAND_GetObjectText, #COMMAND_GetObjectData
            ; Data: INTEGER object id
            If *Command\DataSize >= SizeOf(Integer)
              SetJSONInteger(AddJSONMember(Message, "id"), PeekI(*CommandData))
            EndIf

          Default
            SetJSONString(AddJSONMember(Message, "d"), PeekS(*CommandData, *Command\DataSize, #PB_UTF8 | #PB_ByteLength))
        EndSelect
      EndIf

      AddElement(*This\Outgoing())
      *This\Outgoing() = ComposeJSON(JSON)
      FreeJSON(JSON)

      HttpDebug_Deliver(*This)
    EndIf
  EndProcedure


  Procedure HttpDebug_Receive(*This.HttpDebug_Communication, *Command.CommandInfo, *pCommandData.INTEGER)
    HttpDebug_Update(*This)

    If FirstElement(*This\Incoming())
      CopyMemory(@*This\Incoming()\Command, *Command, SizeOf(CommandInfo))
      *pCommandData\i = *This\Incoming()\CommandData
      DeleteElement(*This\Incoming())
      ProcedureReturn #True
    EndIf

    ProcedureReturn #False
  EndProcedure


  Procedure HttpDebug_CheckErrors(*This.HttpDebug_Communication, *Command.CommandInfo, ProcessObject)
    ProcedureReturn #False ; an idle page sends nothing: no timeout
  EndProcedure


  Procedure HttpDebug_Close(*This.HttpDebug_Communication)
    Protected Start.q, Waiting, Kill.CommandInfo

    ; The debugger goes away (Kill, a new run, the IDE closed, an error): the page must stop, or a paused one would
    ; resume without a debugger once its requests fail. Not needed when the page already ended.
    If *This\PageEnded = #False And *This\KillQueued = #False
      Kill\Command = #COMMAND_Kill
      HttpDebug_Send(*This, @Kill, 0)
    EndIf

    ; The queued commands only reach the page with one of its requests: a running page asks for them with /poll after
    ; the [] of its /commands, a busy one polls every 200 ms. Keep serving it a moment if it's still there.
    If ListSize(*This\Outgoing()) > 0
      Start = ElapsedMilliseconds()

      If *This\SyncClient Or *This\CommandsClient Or (*This\LastRequest And Start - *This\LastRequest < #HttpDebug_CloseWait)
        HttpDebug_Deliver(*This)

        While ListSize(*This\Outgoing()) > 0 And ElapsedMilliseconds() - Start < #HttpDebug_CloseWait
          Delay(10)
          HttpDebug_Update(*This)
        Wend
      EndIf
    EndIf

    ; Release a waiting page
    If *This\SyncClient
      HttpDebug_Reply(*This, *This\SyncClient, "[]")
    EndIf

    If *This\CommandsClient
      HttpDebug_Reply(*This, *This\CommandsClient, "[]")
    EndIf

    ; Give the replies being sent a moment (they're small: they usually went at once)
    Start = ElapsedMilliseconds()
    Repeat
      Waiting = #False
      ForEach *This\Replies()
        If *This\Replies()\Shutdown = #False
          Waiting = #True
        EndIf
      Next

      If Waiting = #False Or ElapsedMilliseconds() - Start > #HttpDebug_FlushWait
        Break
      EndIf

      Delay(5)
      HttpDebug_Update(*This)
    ForEver

    CloseNetworkServer(*This\Server) ; closes its connections too

    ForEach *This\Requests()
      If *This\Requests()\Buffer
        FreeMemory(*This\Requests()\Buffer)
      EndIf
    Next

    ForEach *This\Replies()
      FreeMemory(*This\Replies()\Buffer)
    Next

    ForEach *This\Incoming()
      If *This\Incoming()\CommandData
        FreeMemory(*This\Incoming()\CommandData)
      EndIf
    Next

    FreeStructure(*This)
  EndProcedure


  Procedure CreateHttpCommunication()
    Protected *This.HttpDebug_Communication, i

    *This.HttpDebug_Communication = AllocateStructure(HttpDebug_Communication)
    *This\Vtbl = ?HttpDebug_Vtbl

    ; The port and the token come from the cryptographic generator: Random() can be predicted
    Dim Bytes.a(8 + 20 * 2 - 1) ; token, then 2 bytes per port attempt
    If OpenCryptRandom()
      CryptRandomData(@Bytes(0), ArraySize(Bytes()) + 1)
      CloseCryptRandom()
    Else
      RandomData(@Bytes(0), ArraySize(Bytes()) + 1)
    EndIf

    ; A random port in the dynamic range, only reachable from this computer
    For i = 1 To 20
      *This\Port = 49152 + (Bytes(8 + (i - 1) * 2) | (Bytes(8 + (i - 1) * 2 + 1) << 8)) % 16001
      *This\Server = CreateNetworkServer(#PB_Any, *This\Port, #PB_Network_TCP | #PB_Network_IPv4, "127.0.0.1")
      If *This\Server
        Break
      EndIf
    Next i

    If *This\Server = 0
      FreeStructure(*This)
      ProcedureReturn 0
    EndIf

    ; The WebView starts a process: if it got the socket, the port would still accept connections after we close it, and
    ; the last request of a page would wait for a reply which never comes (the next run waited for 10 s with WebKitGTK)
    WebServer::NoInherit(ServerID(*This\Server))

    ; Every request must carry it, so another page of this computer can't drive the debugger
    For i = 0 To 7
      *This\Token$ + RSet(Hex(Bytes(i)), 2, "0")
    Next i

    ProcedureReturn *This
  EndProcedure


  DataSection

    HttpDebug_Vtbl:
    Data.i @HttpDebug_GetInfo()
    Data.i @HttpDebug_Connect()
    Data.i @HttpDebug_Disconnect()
    Data.i @HttpDebug_Send()
    Data.i @HttpDebug_Receive()
    Data.i @HttpDebug_CheckErrors()
    Data.i @HttpDebug_Close()

  EndDataSection

CompilerEndIf
