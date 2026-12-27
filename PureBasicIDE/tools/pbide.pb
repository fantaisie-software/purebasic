; --------------------------------------------------------------------------------------------
;  pbide - command line client and MCP server for the PureBasic IDE (needs the IdeIpc patch)
;
;  Compile:  pbcompiler pbide.pb /CONSOLE /EXE pbide.exe       (Linux: pbcompiler pbide.pb -o pbide)
;
;  pbide list                            the running IDEs
;  pbide call <method> [name=value ...]  one command, prints the result as JSON
;  pbide call <method> -                 the same, with the parameters as a JSON object on stdin
;  pbide mcp                             MCP server on stdin/stdout, for LLM clients
;  Option: --pid <n>                     selects an IDE when more than one is running
;
;  Examples: pbide call doc.read doc=C:\Code\test.pb start=1 end=40 numbers=true
;            pbide call build.check
;  Exit code: 0 = ok, 1 = error (the JSON error object goes to stdout)
; --------------------------------------------------------------------------------------------

EnableExplicit

;{
;- Constants and globals

#Version$       = "1.0.0"
#McpModern$     = "2026-07-28" ; stateless protocol: no handshake
#McpLegacy$     = "2025-11-25 2025-06-18 2025-03-26 2024-11-05" ; with the initialize handshake
#McpMeta$       = "io.modelcontextprotocol/"
#ReplyTimeout   = 300000 ; ms, a compilation can take long
#E_NoIde        = -32010
#E_Connection   = -32011

Structure Instance
  Pid.i
  Port.i
  Token$
  Ide$
  File$
  Date.q
EndStructure

Global NewList Instances.Instance()
Global SelectedPid
Global Dim InputBuffer.a(0)
Global InputUsed, InputEnd
;}

;{
;- Console (raw UTF-8, independent of the code page)

Procedure WriteOut(Text$)
  Define *Buffer = UTF8(Text$ + #LF$)
  WriteConsoleData(*Buffer, MemorySize(*Buffer) - 1)
  FreeMemory(*Buffer)
EndProcedure

; Reads one line. Returns #False at the end of the input
Procedure ReadLine(*Line.String)
  Define Position, Received
  Repeat
    While Position < InputUsed
      If InputBuffer(Position) = 10
        *Line\s = RTrim(PeekS(@InputBuffer(0), Position, #PB_UTF8 | #PB_ByteLength), #CR$)
        InputUsed - Position - 1
        If InputUsed > 0
          MoveMemory(@InputBuffer(Position + 1), @InputBuffer(0), InputUsed)
        EndIf
        ProcedureReturn #True
      EndIf
      Position + 1
    Wend
    If InputEnd
      If InputUsed > 0 ; last line without a newline
        *Line\s = PeekS(@InputBuffer(0), InputUsed, #PB_UTF8 | #PB_ByteLength)
        InputUsed = 0
        ProcedureReturn #True
      EndIf
      ProcedureReturn #False
    EndIf
    If ArraySize(InputBuffer()) < InputUsed + 65536
      ReDim InputBuffer(ArraySize(InputBuffer()) * 2 + 65536)
    EndIf
    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      Received = ReadConsoleData(@InputBuffer(InputUsed), 65536)
    CompilerElse ; here, ReadConsoleData() waits for all requested bytes or the end of the input
      Received = ReadConsoleData(@InputBuffer(InputUsed), 1)
    CompilerEndIf
    If Received <= 0
      InputEnd = #True
    Else
      InputUsed + Received
    EndIf
  ForEver
EndProcedure

Procedure.s ReadAll()
  Define Line.String, Text$
  While ReadLine(@Line)
    Text$ + Line\s + #LF$
  Wend
  ProcedureReturn Text$
EndProcedure
;}

;{
;- JSON helpers

Macro PutStr(Object, Name, Value)
  SetJSONString(AddJSONMember(Object, Name), Value)
EndMacro

Procedure.s GetStr(*Object, Name$)
  Define *Value
  If *Object And JSONType(*Object) = #PB_JSON_Object
    *Value = GetJSONMember(*Object, Name$)
    If *Value And JSONType(*Value) = #PB_JSON_String
      ProcedureReturn GetJSONString(*Value)
    EndIf
  EndIf
EndProcedure

Procedure GetInt(*Object, Name$)
  Define *Value = GetJSONMember(*Object, Name$)
  If *Value And JSONType(*Value) = #PB_JSON_Number
    ProcedureReturn GetJSONInteger(*Value)
  EndIf
EndProcedure

; Text of a JSON value, as JSON
Procedure.s ValueToText(*Value)
  Define Json, Index, Text$
  If *Value
    Select JSONType(*Value)
      Case #PB_JSON_Object
        Text$ = "{"
        If ExamineJSONMembers(*Value)
          While NextJSONMember(*Value)
            If Index: Text$ + ",": EndIf
            Json = CreateJSON(#PB_Any)
            SetJSONString(JSONValue(Json), JSONMemberKey(*Value))
            Text$ + ComposeJSON(Json) + ":" + ValueToText(JSONMemberValue(*Value))
            FreeJSON(Json)
            Index + 1
          Wend
        EndIf
        ProcedureReturn Text$ + "}"
      Case #PB_JSON_Array
        Text$ = "["
        For Index = 0 To JSONArraySize(*Value) - 1
          If Index: Text$ + ",": EndIf
          Text$ + ValueToText(GetJSONElement(*Value, Index))
        Next
        ProcedureReturn Text$ + "]"
      Case #PB_JSON_String
        Json = CreateJSON(#PB_Any)
        SetJSONString(JSONValue(Json), GetJSONString(*Value))
        Text$ = ComposeJSON(Json)
        FreeJSON(Json)
        ProcedureReturn Text$
      Case #PB_JSON_Number
        If GetJSONDouble(*Value) = GetJSONQuad(*Value)
          ProcedureReturn Str(GetJSONQuad(*Value))
        EndIf
        ProcedureReturn StrD(GetJSONDouble(*Value))
      Case #PB_JSON_Boolean
        If GetJSONBoolean(*Value)
          ProcedureReturn "true"
        EndIf
        ProcedureReturn "false"
    EndSelect
  EndIf
  ProcedureReturn "null"
EndProcedure

Procedure.s Quote(Text$)
  Define Json = CreateJSON(#PB_Any), Result$
  SetJSONString(JSONValue(Json), Text$)
  Result$ = ComposeJSON(Json)
  FreeJSON(Json)
  ProcedureReturn Result$
EndProcedure

Procedure.s ErrorText(Code, Message$)
  ProcedureReturn ~"{\"error\":{\"code\":" + Str(Code) + ~",\"message\":" + Quote(Message$) + "}}"
EndProcedure
;}

;{
;- Connection to the IDE

Procedure.s IpcDirectory()
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    ProcedureReturn GetEnvironmentVariable("APPDATA") + "\PureBasic\ipc\"
  CompilerElse
    ProcedureReturn GetHomeDirectory() + ".purebasic/ipc/"
  CompilerEndIf
EndProcedure

Procedure AddInstance(File$)
  Define Json = LoadJSON(#PB_Any, File$), *Root
  If Json
    *Root = JSONValue(Json)
    If JSONType(*Root) = #PB_JSON_Object
      AddElement(Instances())
      Instances()\Pid    = GetInt(*Root, "pid")
      Instances()\Port   = GetInt(*Root, "port")
      Instances()\Token$ = GetStr(*Root, "token")
      Instances()\Ide$   = GetStr(*Root, "ide")
      Instances()\File$  = File$
      Instances()\Date   = GetFileDate(File$, #PB_Date_Modified)
    EndIf
    FreeJSON(Json)
  EndIf
EndProcedure

; Fills Instances(), the preferred one first
Procedure FindInstances()
  Define Directory, File$
  ClearList(Instances())
  Directory = ExamineDirectory(#PB_Any, IpcDirectory(), "*.json")
  If Directory
    While NextDirectoryEntry(Directory)
      If DirectoryEntryType(Directory) = #PB_DirectoryEntry_File
        AddInstance(IpcDirectory() + DirectoryEntryName(Directory))
      EndIf
    Wend
    FinishDirectory(Directory)
  EndIf
  SortStructuredList(Instances(), #PB_Sort_Descending, OffsetOf(Instance\Date), TypeOf(Instance\Date)) ; newest first
  File$ = GetEnvironmentVariable("PB_IDE_IPC") ; set when this program was started by an IDE
  ForEach Instances()
    If (SelectedPid And Instances()\Pid = SelectedPid) Or (SelectedPid = 0 And File$ <> "" And Instances()\File$ = File$)
      MoveElement(Instances(), #PB_List_First)
      Break
    EndIf
  Next
EndProcedure

; Connects to the preferred running IDE, which is the current element of Instances() then
Procedure Connect()
  Define Connection
  FindInstances()
  ForEach Instances()
    If SelectedPid = 0 Or Instances()\Pid = SelectedPid
      Connection = OpenNetworkConnection("127.0.0.1", Instances()\Port, #PB_Network_TCP | #PB_Network_IPv4, 2000)
      If Connection
        ProcedureReturn Connection
      EndIf
      DeleteFile(Instances()\File$) ; left behind by an IDE that crashed
    EndIf
  Next
EndProcedure

; Returns the JSON reply of the IDE, or the same kind of error object
Procedure.s CallIde(Method$, Params$)
  Define Connection, *Send, *Receive, *New, Length, Position, Result, Size = 65536, Used, Reply$, Done, Timeout.q

  Connection = Connect()
  If Connection = 0
    ProcedureReturn ErrorText(#E_NoIde, "No running PureBasic IDE with IPC found. Start the patched IDE first.")
  EndIf

  *Send    = UTF8(~"{\"jsonrpc\":\"2.0\",\"id\":1,\"token\":" + Quote(Instances()\Token$) + ~",\"method\":" + Quote(Method$) + ~",\"params\":" + Params$ + "}" + #LF$)
  *Receive = AllocateMemory(Size)
  Length   = MemorySize(*Send) - 1
  Timeout  = ElapsedMilliseconds() + #ReplyTimeout
  While Position < Length And ElapsedMilliseconds() < Timeout
    Result = Length - Position
    If Result > 65536: Result = 65536: EndIf
    Result = SendNetworkData(Connection, *Send + Position, Result)
    If Result > 0
      Position + Result
    Else
      Delay(5)
    EndIf
  Wend
  FreeMemory(*Send)

  While Done = #False And ElapsedMilliseconds() < Timeout
    Select NetworkClientEvent(Connection)
      Case #PB_NetworkEvent_Data
        If Size - Used < 65536
          *New = ReAllocateMemory(*Receive, Size * 2 + 65536)
          If *New = 0
            Break
          EndIf
          *Receive = *New
          Size = Size * 2 + 65536
        EndIf
        Result = ReceiveNetworkData(Connection, *Receive + Used, 65536)
        If Result > 0
          Used + Result
          Done = Bool(PeekA(*Receive + Used - 1) = 10) ; the reply is one line
        EndIf
      Case #PB_NetworkEvent_Disconnect
        Connection = 0
        Break
      Default
        Delay(2)
    EndSelect
  Wend
  If Connection
    CloseNetworkConnection(Connection)
  EndIf
  If Done
    Reply$ = PeekS(*Receive, Used - 1, #PB_UTF8 | #PB_ByteLength)
  Else
    Reply$ = ErrorText(#E_Connection, "The connection to the IDE was lost, or it did not answer in time.")
  EndIf
  FreeMemory(*Receive)
  ProcedureReturn Reply$
EndProcedure
;}

;{
;- MCP server

; Properties: "name:type:description|..." with a * after the name if it is required
Procedure.s Tool(Name$, Properties$, Description$)
  Define i, Item$, Property$, Type$, Schema$, Required$, Text$
  For i = 1 To CountString(Properties$, "|") + Bool(Properties$ <> "")
    Item$     = StringField(Properties$, i, "|")
    Property$ = StringField(Item$, 1, ":")
    Type$     = StringField(Item$, 2, ":")
    If Right(Property$, 1) = "*"
      Property$ = RTrim(Property$, "*")
      If Required$: Required$ + ",": EndIf
      Required$ + Quote(Property$)
    EndIf
    If Schema$: Schema$ + ",": EndIf
    Text$ = Quote(Mid(Item$, Len(StringField(Item$, 1, ":")) + Len(Type$) + 3))
    Select Type$
      Case "doc"
        Schema$ + Quote(Property$) + ~":{\"type\":[\"string\",\"integer\"],\"description\":" + Text$ + "}"
      Case "edits"
        Schema$ + Quote(Property$) + ~":{\"type\":\"array\",\"description\":" + Text$ + ~",\"items\":{\"type\":\"object\",\"properties\":{" +
                  ~"\"start\":{\"type\":\"integer\",\"description\":\"first line to replace (1 based)\"}," +
                  ~"\"end\":{\"type\":\"integer\",\"description\":\"last line to replace, or start-1 to insert before start\"}," +
                  ~"\"text\":{\"type\":\"string\",\"description\":\"new complete lines, without line numbers. Empty deletes the lines\"}}," +
                  ~"\"required\":[\"start\",\"end\",\"text\"]}}"
      Default
        Schema$ + Quote(Property$) + ~":{\"type\":" + Quote(Type$) + ~",\"description\":" + Text$ + "}"
    EndSelect
  Next
  ProcedureReturn ~"{\"name\":" + Quote(Name$) + ~",\"description\":" + Quote(Description$) + ~",\"inputSchema\":{\"type\":\"object\",\"properties\":{" + Schema$ + ~"},\"required\":[" + Required$ + "]}}"
EndProcedure

Procedure.s ToolList()
  Define Doc$ = "doc:doc:full path or id of an open document (default is the active tab)"
  ProcedureReturn "[" +
    Tool("ide_info", "", "Information about the running PureBasic IDE: compiler version, settings file, whether running programs is allowed.") + "," +
    Tool("doc_list", "", "Lists all documents that are open in the PureBasic IDE, with id, path, unsaved state and revision.") + "," +
    Tool("project_info", "", "Files and compile targets of the project that is open in the IDE.") + "," +
    Tool("doc_new", "text:string:text of the document|activate:boolean:show the document (default true)", "Creates a new document without a file name. doc_save with a path gives it one.") + "," +
    Tool("doc_open", "path*:string:full path of an existing file|activate:boolean:show the file (default true). false keeps the current tab", "Opens a file in the IDE, or switches to its tab.") + "," +
    Tool("doc_read", Doc$ + "|start:integer:first line (default 1)|end:integer:last line (default is the last one)|numbers:boolean:line numbers in front of the lines (default true)", "Reads a document from the editor, including unsaved changes. The first line of the result has the revision (rev) that doc_edit needs.") + "," +
    Tool("doc_edit", Doc$ + "|rev*:string:revision from the last doc_read or doc_edit of this document|edits*:edits:all line numbers refer to the text as it was read, also with more than one edit", "Replaces, inserts or deletes lines in the editor as one undo step. Does not save. Fails without any change if the user edited the text in the meantime: read it again then.") + "," +
    Tool("doc_save", Doc$ + "|path:string:file name, only for a document that has none yet|force:boolean:overwrite a file that another program changed on disk", "Saves a document.") + "," +
    Tool("doc_activate", Doc$ + "|line:integer:line to scroll to", "Shows a document (and a line) to the user.") + "," +
    Tool("selection_get", "", "The text that the user has selected in the active tab, with its position.") + "," +
    Tool("selection_set", Doc$ + "|start_line*:integer:first line|start_column:integer:default 1|end_line:integer:default is start_line|end_column:integer:default is the end of the line", "Selects text in the editor, to show it to the user.") + "," +
    Tool("build_check", Doc$, "Compiles the document as it is in the editor, without running it. Depending on its settings, the IDE saves changed documents first. Returns ok, or the file, line and message of the error, and the warnings.") + "," +
    Tool("build_run", Doc$, "Compiles and runs the program. Read its debug output with log_get, starting at log_since. Must be allowed by the user.") + "," +
    Tool("build_stop", Doc$, "Stops the running program of a document.") + "," +
    Tool("log_get", "since:integer:only entries after this number (default 0)|limit:integer:default 200", "Messages of the compiler and debugger (kind ide) and the output of Debug (kind debug).") + "]"
EndProcedure

Procedure.s ToolResult(Text$, IsError)
  Define Result$ = ~"{\"resultType\":\"complete\",\"content\":[{\"type\":\"text\",\"text\":" + Quote(Text$) + ~"}],\"isError\":"
  If IsError
    ProcedureReturn Result$ + "true}"
  EndIf
  ProcedureReturn Result$ + "false}"
EndProcedure

Procedure.s CallTool(*Params)
  Define Name$ = GetStr(*Params, "name"), *Arguments = GetJSONMember(*Params, "arguments"), Params$ = "{}", Reply$, Json, *Reply, *Result, Result$
  If *Arguments And JSONType(*Arguments) = #PB_JSON_Object
    If Name$ = "doc_read" And GetJSONMember(*Arguments, "numbers") = 0
      SetJSONBoolean(AddJSONMember(*Arguments, "numbers"), #True)
    EndIf
    Params$ = ValueToText(*Arguments)
  ElseIf Name$ = "doc_read"
    Params$ = ~"{\"numbers\":true}"
  EndIf

  Reply$ = CallIde(ReplaceString(Name$, "_", "."), Params$)
  Json   = ParseJSON(#PB_Any, Reply$)
  If Json = 0
    ProcedureReturn ToolResult("Invalid reply from the IDE.", #True)
  EndIf
  *Reply  = JSONValue(Json)
  *Result = GetJSONMember(*Reply, "result")
  If *Result = 0
    Result$ = ToolResult(GetStr(GetJSONMember(*Reply, "error"), "message"), #True)
  ElseIf Name$ = "doc_read" ; plain text is easier to read than a JSON string
    Result$ = "rev=" + GetStr(*Result, "rev") + " lines=" + GetInt(*Result, "start") + "-" + GetInt(*Result, "end") + " of " + GetInt(*Result, "lines")
    If GetJSONBoolean(GetJSONMember(*Result, "modified")):     Result$ + " unsaved": EndIf
    If GetJSONBoolean(GetJSONMember(*Result, "disk_changed")): Result$ + " file-changed-on-disk": EndIf
    If GetJSONBoolean(GetJSONMember(*Result, "read_only")):    Result$ + " read-only": EndIf
    Result$ = ToolResult(Result$ + " path=" + GetStr(*Result, "path") + #LF$ + GetStr(*Result, "text"), #False)
  Else
    Result$ = ToolResult(ValueToText(*Result), #False)
  EndIf
  FreeJSON(Json)
  ProcedureReturn Result$
EndProcedure

Procedure RunMcp()
  Define Line.String, Json, *Root, *ID, *Params, *Meta, Method$, Version$, Head$, Result$
  Define ServerInfo$ = ~"{\"name\":\"purebasic-ide\",\"version\":" + Quote(#Version$) + "}"
  Define Instructions$ = Quote("Controls the PureBasic IDE that the user has open. Documents live in the editor and can have unsaved changes: use doc_read and doc_edit for files that are open in the IDE, not the file system. Read before you edit, and run build_check after a change. Create new source files as UTF-8 with BOM, because the IDE reads files without a BOM as Ascii.")

  While ReadLine(@Line)
    If Trim(Line\s) = "": Continue: EndIf
    Json = ParseJSON(#PB_Any, Line\s)
    If Json = 0
      WriteOut(~"{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32700,\"message\":\"Parse error\"}}")
      Continue
    EndIf
    *Root   = JSONValue(Json)
    Method$ = GetStr(*Root, "method")
    *ID = 0
    If JSONType(*Root) = #PB_JSON_Object
      *ID = GetJSONMember(*Root, "id")
    Else
      WriteOut(~"{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32600,\"message\":\"Invalid request\"}}")
    EndIf

    If *ID ; everything else is a notification, which gets no answer
      Head$    = ~"{\"jsonrpc\":\"2.0\",\"id\":" + ValueToText(*ID) + ","
      Result$  = ""
      Version$ = ""
      *Params  = GetJSONMember(*Root, "params")
      If *Params And JSONType(*Params) = #PB_JSON_Object
        *Meta = GetJSONMember(*Params, "_meta")
        If *Meta
          Version$ = GetStr(*Meta, #McpMeta$ + "protocolVersion")
        EndIf
      Else
        *Params = 0
      EndIf

      If Version$ <> "" And Version$ <> #McpModern$
        WriteOut(Head$ + ~"\"error\":{\"code\":-32022,\"message\":\"Unsupported protocol version\",\"data\":{\"supported\":[\"" + #McpModern$ + ~"\"],\"requested\":" + Quote(Version$) + "}}}")
      Else
        Select Method$
          Case "initialize" ; handshake of the older protocol versions
            Version$ = GetStr(*Params, "protocolVersion")
            If Version$ = "" Or FindString(" " + #McpLegacy$ + " ", " " + Version$ + " ") = 0
              Version$ = StringField(#McpLegacy$, 1, " ")
            EndIf
            Result$ = ~"{\"protocolVersion\":" + Quote(Version$) + ~",\"capabilities\":{\"tools\":{}},\"serverInfo\":" + ServerInfo$ + ~",\"instructions\":" + Instructions$ + "}"
          Case "server/discover"
            Result$ = ~"{\"resultType\":\"complete\",\"supportedVersions\":[\"" + #McpModern$ + ~"\"],\"capabilities\":{\"tools\":{}},\"instructions\":" + Instructions$ +
                      ~",\"ttlMs\":3600000,\"cacheScope\":\"public\",\"_meta\":{\"" + #McpMeta$ + ~"serverInfo\":" + ServerInfo$ + "}}"
          Case "ping"
            Result$ = "{}"
          Case "tools/list"
            Result$ = ~"{\"resultType\":\"complete\",\"ttlMs\":3600000,\"cacheScope\":\"public\",\"tools\":" + ToolList() + "}"
          Case "tools/call"
            If GetStr(*Params, "name") <> "" And FindString(ToolList(), ~"{\"name\":" + Quote(GetStr(*Params, "name")) + ",")
              Result$ = CallTool(*Params)
            Else
              WriteOut(Head$ + ~"\"error\":{\"code\":-32602,\"message\":\"Unknown tool\"}}")
            EndIf
          Default
            WriteOut(Head$ + ~"\"error\":{\"code\":-32601,\"message\":\"Method not found\"}}")
        EndSelect
        If Result$ <> ""
          WriteOut(Head$ + ~"\"result\":" + Result$ + "}")
        EndIf
      EndIf
    EndIf
    FreeJSON(Json)
  Wend
EndProcedure
;}

;{
;- Command line

; name=value arguments to a JSON object. Whole numbers, true and false are converted, except for names that need a text
Procedure.s ParseArguments(List Arguments$())
  Define Text$, Name$, Value$, Position
  ForEach Arguments$()
    Position = FindString(Arguments$(), "=")
    If Position < 2
      ProcedureReturn ""
    EndIf
    Name$  = Left(Arguments$(), Position - 1)
    Value$ = Mid(Arguments$(), Position + 1)
    If Name$ = "rev" Or Name$ = "path" Or Name$ = "text" Or (Value$ <> "true" And Value$ <> "false" And Str(Val(Value$)) <> Value$)
      Value$ = Quote(Value$)
    EndIf
    If Text$: Text$ + ",": EndIf
    Text$ + Quote(Name$) + ":" + Value$
  Next
  ProcedureReturn "{" + Text$ + "}"
EndProcedure

Procedure Main()
  Define NewList Arguments$()
  Define i, Command$, Method$, Params$, Reply$, Json, *Result, Connection
  While i < CountProgramParameters()
    If ProgramParameter(i) = "--pid"
      i + 1
      SelectedPid = Val(ProgramParameter(i))
    Else
      AddElement(Arguments$())
      Arguments$() = ProgramParameter(i)
    EndIf
    i + 1
  Wend
  If FirstElement(Arguments$())
    Command$ = Arguments$()
    DeleteElement(Arguments$())
  EndIf

  Select Command$
    Case "mcp"
      RunMcp()
      ProcedureReturn 0

    Case "list"
      FindInstances()
      ForEach Instances()
        Connection = OpenNetworkConnection("127.0.0.1", Instances()\Port, #PB_Network_TCP | #PB_Network_IPv4, 2000)
        If Connection
          CloseNetworkConnection(Connection)
          WriteOut(Str(Instances()\Pid) + #TAB$ + Instances()\Ide$)
        EndIf
      Next
      ProcedureReturn 0

    Case "call"
      If FirstElement(Arguments$())
        Method$ = Arguments$()
        DeleteElement(Arguments$())
        If FirstElement(Arguments$()) And Arguments$() = "-"
          Params$ = ReadAll()
          Json = ParseJSON(#PB_Any, RemoveString(Params$, Chr($FEFF), #PB_String_CaseSensitive, 1, 1)) ; some shells send a BOM
          Params$ = ""
          If Json
            If JSONType(JSONValue(Json)) = #PB_JSON_Object
              Params$ = ValueToText(JSONValue(Json))
            EndIf
            FreeJSON(Json)
          EndIf
        Else
          Params$ = ParseArguments(Arguments$())
        EndIf
        If Params$ = ""
          WriteOut(ErrorText(-32602, "Invalid parameters. Use name=value, or - with a JSON object on stdin."))
          ProcedureReturn 1
        EndIf
        Reply$ = CallIde(Method$, Params$)
        Json   = ParseJSON(#PB_Any, Reply$)
        If Json
          *Result = GetJSONMember(JSONValue(Json), "result")
          If *Result
            WriteOut(ValueToText(*Result))
            ProcedureReturn 0
          EndIf
          WriteOut(~"{\"error\":" + ValueToText(GetJSONMember(JSONValue(Json), "error")) + "}")
        EndIf
        ProcedureReturn 1
      EndIf
  EndSelect

  WriteOut("pbide " + #Version$ + " - client for the PureBasic IDE" + #LF$ +
           "  pbide list" + #LF$ +
           "  pbide call <method> [name=value ...]" + #LF$ +
           "  pbide call <method> -      (parameters as a JSON object on stdin)" + #LF$ +
           "  pbide mcp                  (MCP server on stdin/stdout)" + #LF$ +
           "  --pid <n>                  selects an IDE" + #LF$ +
           "'pbide call ide.info' lists the methods.")
  ProcedureReturn 1
EndProcedure
;}

CompilerIf #PB_Compiler_IsMainFile
  Define ExitCode
  If OpenConsole()
    ExitCode = Main()
    CloseConsole()
  EndIf
  End ExitCode
CompilerEndIf
