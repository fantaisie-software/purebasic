; --------------------------------------------------------------------------------------------
;  IdeIpc.pb - local JSON-RPC 2.0 server inside the PureBasic IDE (added by patch_ide_ipc.py)
;
;  Transport : TCP on 127.0.0.1, random port. One JSON object per line (UTF-8, LF terminated).
;  Discovery : <config path>/ipc/<pid>.json holds port and token. <config path> is
;              %APPDATA%\PureBasic on Windows, ~/.purebasic on Linux/macOS. Programs started
;              by the IDE find the file of "their" IDE in the environment variable PB_IDE_IPC.
;  Request   : {"jsonrpc":"2.0","id":1,"token":"...","method":"doc.read","params":{...}}
;  Settings  : <config path>/IdeIpc.prefs   Enabled=1 (needs an IDE restart), AllowRun=0
;
;  Threading : the worker thread only touches sockets and the request queue. Every command runs
;              in the main thread, called from the main loop only (never from FlushEvents()).
;
;  Protected (not Define) is used on purpose: the IDE has hundreds of globals.
; --------------------------------------------------------------------------------------------

;{
;- Constants, structures, globals

#IdeIpc_Version       = 1         ; of the interface: increase it when a command changes
#IdeIpc_Event         = #PB_Event_FirstCustomValue + 7300
#IdeIpc_PickupTimeout = 3000      ; ms until a request that the main loop doesn't pick up gets "busy"
#IdeIpc_MaxLine       = 33554432  ; bytes
#IdeIpc_MaxOut        = 67108864  ; bytes of unread replies, until a client is closed
#IdeIpc_SendTimeout   = 60000     ; ms without any progress
#IdeIpc_MaxLog        = 5000      ; entries
#IdeIpc_Methods       = "ide.info doc.list project.info doc.new doc.open doc.save doc.activate doc.read doc.edit selection.get selection.set build.check build.run build.stop log.get"

; error codes (the negative 32600 range is defined by JSON-RPC)
#IdeIpc_E_Parse    = -32700
#IdeIpc_E_Request  = -32600
#IdeIpc_E_Method   = -32601
#IdeIpc_E_Params   = -32602
#IdeIpc_E_Auth     = -32001
#IdeIpc_E_Busy     = -32002 ; a dialog is open or a compilation runs: try again later
#IdeIpc_E_NotFound = -32003
#IdeIpc_E_Stale    = -32004 ; the text changed since it was read: read again
#IdeIpc_E_ReadOnly = -32005
#IdeIpc_E_Disabled = -32006
#IdeIpc_E_Failed   = -32007

Enumeration
  #IdeIpc_Queued
  #IdeIpc_Running
  #IdeIpc_Done
EndEnumeration

Structure IdeIpc_Request
  Client.i
  Json.i
  State.i
  Queued.q
  Reply$
EndStructure

Structure IdeIpc_Client
  ID.i
  *Buffer      ; received
  Used.i
  Size.i
  *Out         ; replies to send
  Length.i
  Sent.i
  LastSend.q
  Closing.i    ; close the connection when everything is sent
EndStructure

Structure IdeIpc_LogEntry
  Seq.i
  Kind$
  Text$
EndStructure

Structure IdeIpc_Edit
  First.i
  Last.i
  Text$
EndStructure

Global IdeIpc_Thread, IdeIpc_Server, IdeIpc_Mutex, IdeIpc_Quit, IdeIpc_Token$, IdeIpc_File$
Global IdeIpc_ErrorCode, IdeIpc_ErrorText$
Global IdeIpc_BuildOk, IdeIpc_BuildFile$, IdeIpc_BuildLine, IdeIpc_BuildText$
Global IdeIpc_LogSeq
Global NewList IdeIpc_Queue.IdeIpc_Request()   ; shared with the thread, protected by IdeIpc_Mutex
Global NewList IdeIpc_Clients.IdeIpc_Client()  ; thread only
Global NewList IdeIpc_Log.IdeIpc_LogEntry()    ; main thread only
Global NewList IdeIpc_Dialogs.s()              ; main thread only
;}

;{
;- Hooks called by the IDE (main thread)

; Replaces MessageRequester() while a command runs. Always picks the answer that changes nothing
Procedure IdeIpc_Dialog(Title$, Text$, Flags)
  AddElement(IdeIpc_Dialogs())
  IdeIpc_Dialogs() = Text$
  If Flags & #PB_MessageRequester_YesNoCancel = #PB_MessageRequester_YesNoCancel
    ProcedureReturn #PB_MessageRequester_Cancel
  ElseIf Flags & #PB_MessageRequester_YesNo
    ProcedureReturn #PB_MessageRequester_No
  EndIf
  ProcedureReturn #PB_MessageRequester_Ok
EndProcedure

Procedure IdeIpc_OnCompileOk()
  IdeIpc_BuildOk = #True
EndProcedure

Procedure IdeIpc_OnCompileError(File$, Line, Message$)
  IdeIpc_BuildOk    = #False
  IdeIpc_BuildFile$ = File$
  IdeIpc_BuildLine  = Line
  IdeIpc_BuildText$ = Message$
EndProcedure

Procedure IdeIpc_AddLog(Kind$, Text$)
  If IdeIpc_Thread
    If ListSize(IdeIpc_Log()) >= #IdeIpc_MaxLog
      FirstElement(IdeIpc_Log())
      DeleteElement(IdeIpc_Log())
    EndIf
    LastElement(IdeIpc_Log())
    AddElement(IdeIpc_Log())
    IdeIpc_LogSeq + 1
    IdeIpc_Log()\Seq   = IdeIpc_LogSeq
    IdeIpc_Log()\Kind$ = Kind$
    IdeIpc_Log()\Text$ = Text$
  EndIf
EndProcedure

Procedure IdeIpc_OnLog(Text$)
  If Left(Text$, 8) <> "[Debug] " ; already captured by IdeIpc_OnDebug(), whatever the IDE settings are
    IdeIpc_AddLog("ide", Text$)
  EndIf
EndProcedure

Procedure IdeIpc_OnDebug(*Debugger.DebuggerData)
  Protected Text$
  If IdeIpc_Thread
    Select *Debugger\Command\Command
      Case #COMMAND_Debug
        Select *Debugger\Command\Value1
          Case 5: Text$ = Str(*Debugger\Command\Value2)
          Case 8: Text$ = PeekS(*Debugger\CommandData, *Debugger\Command\DataSize / #CharSize)
          Case 9: Text$ = StrF_Debug(PeekF(@*Debugger\Command\Value2))
        EndSelect
        IdeIpc_AddLog("debug", Text$)
      Case #COMMAND_DebugDouble
        IdeIpc_AddLog("debug", StrD_Debug(PeekD(@*Debugger\Command\Value1)))
      Case #COMMAND_DebugQuad
        IdeIpc_AddLog("debug", Str(PeekQ(@*Debugger\Command\Value1)))
    EndSelect
  EndIf
EndProcedure
;}

;{
;- JSON helpers

Procedure IdeIpc_Error(Code, Text$)
  IdeIpc_ErrorCode  = Code
  IdeIpc_ErrorText$ = Text$
  ProcedureReturn #False
EndProcedure

Procedure IdeIpc_Has(*Params, Name$)
  If *Params
    ProcedureReturn GetJSONMember(*Params, Name$)
  EndIf
EndProcedure

Procedure.s IdeIpc_GetStr(*Params, Name$)
  Protected *Value = IdeIpc_Has(*Params, Name$)
  If *Value And JSONType(*Value) = #PB_JSON_String
    ProcedureReturn GetJSONString(*Value)
  EndIf
EndProcedure

Procedure IdeIpc_GetInt(*Params, Name$, DefaultValue)
  Protected *Value = IdeIpc_Has(*Params, Name$)
  If *Value And JSONType(*Value) = #PB_JSON_Number
    ProcedureReturn GetJSONInteger(*Value)
  EndIf
  ProcedureReturn DefaultValue
EndProcedure

Procedure IdeIpc_GetBool(*Params, Name$, DefaultValue)
  Protected *Value = IdeIpc_Has(*Params, Name$)
  If *Value And JSONType(*Value) = #PB_JSON_Boolean
    ProcedureReturn GetJSONBoolean(*Value)
  EndIf
  ProcedureReturn DefaultValue
EndProcedure

Macro IdeIpc_PutStr(Object, Name, Value)
  SetJSONString(AddJSONMember(Object, Name), Value)
EndMacro

Macro IdeIpc_PutInt(Object, Name, Value)
  SetJSONInteger(AddJSONMember(Object, Name), Value)
EndMacro

Macro IdeIpc_PutBool(Object, Name, Value)
  SetJSONBoolean(AddJSONMember(Object, Name), Bool(Value))
EndMacro

Procedure IdeIpc_PutArray(*Object, Name$)
  ProcedureReturn SetJSONArray(AddJSONMember(*Object, Name$))
EndProcedure

; Reply with an error only. *ID is the JSON value of the request id (or 0)
Procedure.s IdeIpc_Reply(*ID, Code, Text$, Json = 0)
  Protected *Root, *Error, Result$
  If Json = 0
    Json = CreateJSON(#PB_Any)
    SetJSONObject(JSONValue(Json))
  EndIf
  *Root = JSONValue(Json)
  IdeIpc_PutStr(*Root, "jsonrpc", "2.0")
  If *ID And JSONType(*ID) = #PB_JSON_String
    IdeIpc_PutStr(*Root, "id", GetJSONString(*ID))
  ElseIf *ID And JSONType(*ID) = #PB_JSON_Number
    SetJSONQuad(AddJSONMember(*Root, "id"), GetJSONQuad(*ID))
  Else
    SetJSONNull(AddJSONMember(*Root, "id"))
  EndIf
  If Code
    If GetJSONMember(*Root, "result")
      RemoveJSONMember(*Root, "result")
    EndIf
    *Error = SetJSONObject(AddJSONMember(*Root, "error"))
    IdeIpc_PutInt(*Error, "code", Code)
    IdeIpc_PutStr(*Error, "message", Text$)
  EndIf
  Result$ = ComposeJSON(Json)
  FreeJSON(Json)
  ProcedureReturn Result$
EndProcedure
;}

;{
;- Document helpers

Macro IdeIpc_Sci(Source, Message, wParam = 0, lParam = 0)
  ScintillaSendMessage(Source\EditorGadget, Message, wParam, lParam)
EndMacro

Procedure IdeIpc_IsDesignView(*Source.SourceFile)
  Protected *Form.FormWindow = *Source\IsForm
  If *Form And *Form\current_view = 0
    ProcedureReturn #True
  EndIf
EndProcedure

; Selects the document of the "doc" parameter: id (number), file name with path, or nothing (active tab)
Procedure IdeIpc_FindDoc(*Params)
  Protected *Source.SourceFile, *Found, ID, File$

  If IdeIpc_Has(*Params, "doc") = 0
    If *ActiveSource And *ActiveSource <> *ProjectInfo
      ProcedureReturn *ActiveSource
    EndIf
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_NotFound, "The active tab is not a source file. Pass 'doc'.")
  EndIf

  ID    = IdeIpc_GetInt(*Params, "doc", 0)
  File$ = IdeIpc_GetStr(*Params, "doc")
  PushListPosition(FileList())
  ForEach FileList()
    *Source = @FileList()
    If *Source <> *ProjectInfo
      If (ID And *Source\ID = ID) Or (File$ <> "" And *Source\FileName$ <> "" And IsEqualFile(*Source\FileName$, File$))
        *Found = *Source
        Break
      EndIf
    EndIf
  Next
  PopListPosition(FileList())

  If *Found = 0
    IdeIpc_Error(#IdeIpc_E_NotFound, "This document is not open in the IDE. Use doc.list or doc.open.")
  EndIf
  ProcedureReturn *Found
EndProcedure

; #False if the document was closed, for example by the user while the IDE handled events during a compilation
Procedure IdeIpc_Exists(*Source)
  Protected Result
  PushListPosition(FileList())
  ForEach FileList()
    If @FileList() = *Source
      Result = #True
      Break
    EndIf
  Next
  PopListPosition(FileList())
  ProcedureReturn Result
EndProcedure

Procedure IdeIpc_Switch(*Source.SourceFile)
  If *Source <> *ActiveSource And IdeIpc_Exists(*Source)
    ChangeCurrentElement(FileList(), *Source)
    ChangeActiveSourcecode()
  EndIf
EndProcedure

; Raw bytes of a document (zero terminated, in its encoding). Free the result with FreeMemory()
Procedure IdeIpc_GetBytes(*Source.SourceFile, *Length.INTEGER)
  Protected *Buffer, Length, Code$, *Form.FormWindow
  If IdeIpc_IsDesignView(*Source) ; the editor gadget is not up to date in design view
    PushListPosition(FormWindows())
    ChangeCurrentElement(FormWindows(), *Source\IsForm)
    Code$ = FD_SelectCode(1, 0)
    PopListPosition(FormWindows())
    *Buffer = UTF8(Code$)
    Length  = MemorySize(*Buffer) - 1
  Else
    Length  = IdeIpc_Sci(*Source, #SCI_GETLENGTH)
    *Buffer = AllocateMemory(Length + 1)
    If *Buffer
      IdeIpc_Sci(*Source, #SCI_GETTEXT, Length + 1, *Buffer)
    EndIf
  EndIf
  *Length\i = Length
  ProcedureReturn *Buffer
EndProcedure

Procedure IdeIpc_Format(*Source.SourceFile)
  If *Source\Parser\Encoding = 1 Or IdeIpc_IsDesignView(*Source)
    ProcedureReturn #PB_UTF8
  EndIf
  ProcedureReturn #PB_Ascii
EndProcedure

; The revision is a hash of the text: no bookkeeping, and an undo gives back the old revision
Procedure.s IdeIpc_Rev(*Source.SourceFile)
  Protected Length, *Buffer = IdeIpc_GetBytes(*Source, @Length), Result$ = "empty"
  If *Buffer
    If Length > 0
      Result$ = Left(Fingerprint(*Buffer, Length, #PB_Cipher_MD5), 12)
    EndIf
    FreeMemory(*Buffer)
  EndIf
  ProcedureReturn Result$
EndProcedure

Procedure IdeIpc_DiskChanged(*Source.SourceFile)
  If *Source\FileName$ <> "" And *Source\ExistsOnDisk And *Source\IsForm = 0
    If FileSize(*Source\FileName$) <> *Source\DiskFileSize
      ProcedureReturn #True
    ElseIf *Source\LastWriteDate <> GetFileDate(*Source\FileName$, #PB_Date_Modified)
      ProcedureReturn Bool(*Source\DiskChecksum <> FileFingerprint(*Source\FileName$, #PB_Cipher_MD5))
    EndIf
  EndIf
EndProcedure

Procedure.s IdeIpc_Newline(*Source.SourceFile)
  Select IdeIpc_Sci(*Source, #SCI_GETEOLMODE)
    Case #SC_EOL_CRLF: ProcedureReturn #CRLF$
    Case #SC_EOL_CR:   ProcedureReturn #CR$
  EndSelect
  ProcedureReturn #LF$
EndProcedure

Procedure.s IdeIpc_ToLF(Text$)
  ProcedureReturn ReplaceString(ReplaceString(Text$, #CRLF$, #LF$), #CR$, #LF$)
EndProcedure

Procedure IdeIpc_PutDoc(*Object, *Source.SourceFile)
  IdeIpc_PutInt (*Object, "id",           *Source\ID)
  IdeIpc_PutStr (*Object, "path",         *Source\FileName$)
  IdeIpc_PutBool(*Object, "active",       *Source = *ActiveSource)
  IdeIpc_PutBool(*Object, "modified",     GetSourceModified(*Source))
  IdeIpc_PutBool(*Object, "disk_changed", IdeIpc_DiskChanged(*Source))
  IdeIpc_PutBool(*Object, "read_only",    Bool(IdeIpc_Sci(*Source, #SCI_GETREADONLY) Or IdeIpc_IsDesignView(*Source)))
  IdeIpc_PutBool(*Object, "design_view",  IdeIpc_IsDesignView(*Source))
  IdeIpc_PutInt (*Object, "lines",        GetLinesCount(*Source))
  IdeIpc_PutStr (*Object, "rev",          IdeIpc_Rev(*Source))
EndProcedure

; A relative name would depend on the current directory of the IDE
Procedure IdeIpc_IsFullPath(File$)
  CompilerIf #CompileWindows
    ProcedureReturn Bool(Mid(File$, 2, 2) = ":\" Or Mid(File$, 2, 2) = ":/" Or Left(File$, 2) = "\\")
  CompilerElse
    ProcedureReturn Bool(Left(File$, 1) = "/")
  CompilerEndIf
EndProcedure

; Byte position of a column (1 based), at most the end of the line
Procedure IdeIpc_Position(*Source.SourceFile, Line, Column)
  Protected Result = IdeIpc_Sci(*Source, #SCI_POSITIONFROMLINE, Line - 1), LineEnd = IdeIpc_Sci(*Source, #SCI_GETLINEENDPOSITION, Line - 1)
  If Column > 1
    Result = IdeIpc_Sci(*Source, #SCI_POSITIONRELATIVE, Result, Column - 1)
    If Result = 0 Or Result > LineEnd ; 0: outside of the text
      Result = LineEnd
    EndIf
  EndIf
  ProcedureReturn Result
EndProcedure

Procedure IdeIpc_IsRunning(*Source.SourceFile)
  Protected *Debugger.DebuggerData = GetDebuggerForFile(*Source)
  If *Debugger And *Debugger\CanDestroy = 0
    ProcedureReturn #True
  EndIf
EndProcedure

Procedure IdeIpc_AllowRun()
  Protected Result
  OpenPreferences(PureBasicConfigPath() + "IdeIpc.prefs")
  Result = Bool(ReadPreferenceLong("AllowRun", 0) = 1)
  ClosePreferences()
  ProcedureReturn Result
EndProcedure
;}

;{
;- Commands. They fill *R (the result object), or call IdeIpc_Error()

Procedure IdeIpc_CmdInfo(*R)
  Protected *Array, i
  IdeIpc_PutStr (*R, "ide",       #ProductName$)
  IdeIpc_PutStr (*R, "compiler",  DefaultCompiler\VersionString$)
  IdeIpc_PutInt (*R, "version",   #IdeIpc_Version)
  IdeIpc_PutStr (*R, "path",      ProgramFilename())
  IdeIpc_PutStr (*R, "settings",  PureBasicConfigPath() + "IdeIpc.prefs")
  IdeIpc_PutBool(*R, "allow_run", IdeIpc_AllowRun())
  *Array = IdeIpc_PutArray(*R, "methods")
  For i = 1 To CountString(#IdeIpc_Methods, " ") + 1
    SetJSONString(AddJSONElement(*Array), StringField(#IdeIpc_Methods, i, " "))
  Next
EndProcedure

Procedure IdeIpc_CmdDocList(*R)
  Protected *Array = IdeIpc_PutArray(*R, "docs")
  PushListPosition(FileList())
  ForEach FileList()
    If @FileList() <> *ProjectInfo
      IdeIpc_PutDoc(SetJSONObject(AddJSONElement(*Array)), @FileList())
    EndIf
  Next
  PopListPosition(FileList())
EndProcedure

Procedure IdeIpc_CmdProject(*R)
  Protected *Array, *Item
  IdeIpc_PutBool(*R, "open", IsProject)
  If IsProject
    IdeIpc_PutStr(*R, "name", ProjectName$)
    IdeIpc_PutStr(*R, "path", ProjectFile$)
    *Array = IdeIpc_PutArray(*R, "files")
    PushListPosition(ProjectFiles())
    ForEach ProjectFiles()
      SetJSONString(AddJSONElement(*Array), ProjectFiles()\FileName$)
    Next
    PopListPosition(ProjectFiles())
    *Array = IdeIpc_PutArray(*R, "targets")
    PushListPosition(ProjectTargets())
    ForEach ProjectTargets()
      *Item = SetJSONObject(AddJSONElement(*Array))
      IdeIpc_PutStr (*Item, "name",    ProjectTargets()\Name$)
      IdeIpc_PutStr (*Item, "input",   ProjectTargets()\MainFile$)
      IdeIpc_PutStr (*Item, "output",  ProjectTargets()\OutputFile$)
      IdeIpc_PutBool(*Item, "default", ProjectTargets()\IsDefault)
    Next
    PopListPosition(ProjectTargets())
  EndIf
EndProcedure

Procedure IdeIpc_CmdOpen(*Params, *R)
  Protected File$ = IdeIpc_GetStr(*Params, "path"), *Source.SourceFile, *Old = *ActiveSource
  If IdeIpc_IsFullPath(File$) = #False
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'path' (full file name) is required.")
  ElseIf FileSize(File$) < 0
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_NotFound, "File not found: " + File$)
  ElseIf IsProjectFile(File$)
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Project files can only be opened by the user.")
  EndIf

  LoadSourceFile(File$)
  *Source = *ActiveSource
  If *Source And *Source <> *ProjectInfo And *Source\FileName$ <> "" And IsEqualFile(*Source\FileName$, File$)
    If IdeIpc_GetBool(*Params, "activate", #True) = #False
      IdeIpc_Switch(*Old) ; does nothing if it was an empty new tab, as the IDE replaces that
    EndIf
    IdeIpc_PutDoc(*R, *Source)
  Else
    IdeIpc_Error(#IdeIpc_E_Failed, "The IDE did not open this file.")
  EndIf
EndProcedure

; Creates a document without a file name
Procedure IdeIpc_CmdNew(*Params, *R)
  Protected *Source.SourceFile, *Old = *ActiveSource, Text$ = IdeIpc_ToLF(IdeIpc_GetStr(*Params, "text")), *Bytes, Newline$
  If IdeIpc_Has(*Params, "text") And JSONType(IdeIpc_Has(*Params, "text")) <> #PB_JSON_String
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'text' must be a string.")
  ElseIf OptionEncoding = 0 ; new documents are Ascii
    *Bytes = Ascii(Text$)
    If PeekS(*Bytes, -1, #PB_Ascii) <> Text$
      FreeMemory(*Bytes)
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "The text has characters that a new Ascii encoded document can't hold.")
    EndIf
    FreeMemory(*Bytes)
  EndIf

  NewSource("", #False)
  *Source = *ActiveSource
  If *Source = 0 Or *Source = *Old
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Failed, "The IDE did not create a document.")
  EndIf
  If Text$ <> ""
    Newline$ = IdeIpc_Newline(*Source)
    If Newline$ <> #LF$
      Text$ = ReplaceString(Text$, #LF$, Newline$)
    EndIf
    If IdeIpc_Format(*Source) = #PB_UTF8
      *Bytes = UTF8(Text$)
    Else
      *Bytes = Ascii(Text$)
    EndIf
    IdeIpc_Sci(*Source, #SCI_SETTARGETSTART, 0)
    IdeIpc_Sci(*Source, #SCI_SETTARGETEND,   0)
    IdeIpc_Sci(*Source, #SCI_REPLACETARGET,  MemorySize(*Bytes) - 1, *Bytes)
    FreeMemory(*Bytes)
    FullSourceScan(*Source)
    UpdateFolding(*Source, 0, -1)
    UpdateProcedureList()
    UpdateVariableViewer()
    UpdateSourceStatus(-1)
  EndIf
  If IdeIpc_GetBool(*Params, "activate", #True) = #False
    IdeIpc_Switch(*Old)
  EndIf
  IdeIpc_PutDoc(*R, *Source)
EndProcedure

Procedure IdeIpc_CmdSave(*Params, *R)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), *Old = *ActiveSource, File$, Result, IsNew
  If *Source
    File$ = IdeIpc_GetStr(*Params, "path")
    If *Source\FileName$ = ""
      IsNew = #True
      If File$ = ""
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "This document has no file name yet: 'path' is required.")
      ElseIf IdeIpc_IsFullPath(File$) = #False
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'path' must be a full file name.")
      ElseIf FileSize(File$) <> -1
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Failed, "This file exists already: " + File$)
      ElseIf FindSourceFile(File$)
        ChangeCurrentElement(FileList(), *ActiveSource)
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Failed, "A document with this name is already open: " + File$)
      EndIf
      ChangeCurrentElement(FileList(), *ActiveSource)
    ElseIf File$ <> "" And IsEqualFile(File$, *Source\FileName$) = 0
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'path' is only for documents without a file name.")
    ElseIf IdeIpc_DiskChanged(*Source) And IdeIpc_GetBool(*Params, "force", #False) = #False
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Stale, "The file was changed on disk by another program. Pass force=true to overwrite it.")
    Else
      File$ = *Source\FileName$
    EndIf

    IdeIpc_Switch(*Source)
    Result = SaveSourceFile(File$)
    If Result
      If IsNew ; same steps as in SaveSourceAs()
        UnlinkSourceFromProject(*ActiveSource, #True)
        *ActiveSource\FileName$ = File$
        LinkSourceToProject(*ActiveSource)
        UpdateMainWindowTitle()
        RefreshSourceTitle(*ActiveSource)
        HistoryEvent(*ActiveSource, #HISTORY_SaveAs)
        UpdateIsCodeStatus()
      Else
        HistoryEvent(*ActiveSource, #HISTORY_Save)
      EndIf
    EndIf
    IdeIpc_Switch(*Old)

    If Result
      IdeIpc_PutDoc(*R, *Source)
    Else
      IdeIpc_Error(#IdeIpc_E_Failed, "The file could not be saved: " + File$)
    EndIf
  EndIf
EndProcedure

Procedure IdeIpc_CmdActivate(*Params, *R)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), Line
  If *Source
    IdeIpc_Switch(*Source)
    Line = IdeIpc_GetInt(*Params, "line", 0)
    If Line > 0 And Line <= GetLinesCount(*Source) And IdeIpc_IsDesignView(*Source) = 0
      ChangeActiveLine(Line, -5)
    EndIf
    IdeIpc_PutDoc(*R, *Source)
  EndIf
EndProcedure

; Adds the line number (and a tab) in front of each line
Procedure.s IdeIpc_Number(Text$, First)
  Protected Count = CountString(Text$, #LF$) + 1, Result$, *Out, *Write, *Start, *Char.Character = @Text$
  *Out = AllocateMemory(StringByteLength(Text$) + Count * 12 * SizeOf(Character) + SizeOf(Character))
  If *Out = 0
    ProcedureReturn Text$
  EndIf
  *Write = *Out + PokeS(*Out, Str(First) + #TAB$)
  *Start = *Char
  If *Char
    While *Char\c
      If *Char\c = 10
        First + 1
        CopyMemory(*Start, *Write, *Char + SizeOf(Character) - *Start)
        *Write + *Char + SizeOf(Character) - *Start
        *Write + PokeS(*Write, Str(First) + #TAB$)
        *Start = *Char + SizeOf(Character)
      EndIf
      *Char + SizeOf(Character)
    Wend
    If *Char > *Start
      CopyMemory(*Start, *Write, *Char - *Start)
      *Write + *Char - *Start
    EndIf
  EndIf
  PokeC(*Write, 0)
  Result$ = PeekS(*Out)
  FreeMemory(*Out)
  ProcedureReturn Result$
EndProcedure

Procedure IdeIpc_CmdRead(*Params, *R)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), First, Last, Count, *Buffer, Length, StartPos, EndPos, Text$, Design
  If *Source
    *Buffer = IdeIpc_GetBytes(*Source, @Length)
    If *Buffer = 0
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Failed, "Out of memory.")
    EndIf
    First = IdeIpc_GetInt(*Params, "start", 1)
    If IdeIpc_IsDesignView(*Source)
      ; generated code: always the whole text
      Text$ = IdeIpc_ToLF(PeekS(*Buffer, -1, #PB_UTF8))
      First = 1
      Count = CountString(Text$, #LF$) + 1
      Last  = Count
    Else
      Count = GetLinesCount(*Source)
      Last  = IdeIpc_GetInt(*Params, "end", Count)
      If Last > Count: Last = Count: EndIf
      If First < 1 Or First > Last
        FreeMemory(*Buffer)
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Invalid line range. The document has " + Str(Count) + " lines.")
      EndIf
      StartPos = IdeIpc_Sci(*Source, #SCI_POSITIONFROMLINE, First - 1)
      EndPos   = IdeIpc_Sci(*Source, #SCI_GETLINEENDPOSITION, Last - 1)
      If EndPos > StartPos
        Text$ = IdeIpc_ToLF(PeekS(*Buffer + StartPos, EndPos - StartPos, IdeIpc_Format(*Source) | #PB_ByteLength))
      EndIf
    EndIf
    FreeMemory(*Buffer)

    If IdeIpc_GetBool(*Params, "numbers", #False)
      Text$ = IdeIpc_Number(Text$, First)
    EndIf
    IdeIpc_PutDoc(*R, *Source)
    SetJSONInteger(GetJSONMember(*R, "lines"), Count) ; differs from the editor gadget in design view
    IdeIpc_PutInt(*R, "start", First)
    IdeIpc_PutInt(*R, "end",   Last)
    IdeIpc_PutStr(*R, "text",  Text$)
  EndIf
EndProcedure

Procedure IdeIpc_CmdEdit(*Params, *R)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), *Old = *ActiveSource
  Protected *Array, *Item, i, Count, Previous, Format, Newline$, Text$, *Bytes, Length, StartPos, EndPos
  Protected NewList Edits.IdeIpc_Edit()

  If *Source = 0
    ProcedureReturn
  EndIf
  *Array = IdeIpc_Has(*Params, "edits")
  If *Array = 0 Or JSONType(*Array) <> #PB_JSON_Array Or JSONArraySize(*Array) = 0
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'edits' must be a non-empty array of {start, end, text}.")
  ElseIf IdeIpc_IsDesignView(*Source)
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_ReadOnly, "The form is shown in design view. The user must switch it to code view first.")
  ElseIf IdeIpc_Sci(*Source, #SCI_GETREADONLY)
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_ReadOnly, "The document is read-only, because its program is being debugged. Use build.stop first.")
  ElseIf IdeIpc_GetStr(*Params, "rev") = ""
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'rev' from the last doc.read is required.")
  ElseIf IdeIpc_GetStr(*Params, "rev") <> IdeIpc_Rev(*Source)
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Stale, "The text changed since this revision. Read the document again.")
  EndIf

  ; check everything before the first change
  Count    = GetLinesCount(*Source)
  Format   = IdeIpc_Format(*Source)
  Newline$ = IdeIpc_Newline(*Source)
  For i = 0 To JSONArraySize(*Array) - 1
    *Item = GetJSONElement(*Array, i)
    If JSONType(*Item) <> #PB_JSON_Object Or IdeIpc_Has(*Item, "start") = 0 Or IdeIpc_Has(*Item, "end") = 0 Or IdeIpc_Has(*Item, "text") = 0
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Edit " + Str(i) + ": 'start', 'end' and 'text' are required.")
    ElseIf JSONType(IdeIpc_Has(*Item, "start")) <> #PB_JSON_Number Or JSONType(IdeIpc_Has(*Item, "end")) <> #PB_JSON_Number Or JSONType(IdeIpc_Has(*Item, "text")) <> #PB_JSON_String
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Edit " + Str(i) + ": 'start' and 'end' must be numbers, 'text' a string.")
    EndIf
    AddElement(Edits())
    Edits()\First = IdeIpc_GetInt(*Item, "start", 0)
    Edits()\Last  = IdeIpc_GetInt(*Item, "end", 0)
    If Edits()\First < 1 Or Edits()\First > Count + 1 Or Edits()\Last > Count Or Edits()\Last < Edits()\First - 1
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Edit " + Str(i) + ": invalid line range. The document has " + Str(Count) + " lines.")
    EndIf
    Text$ = IdeIpc_ToLF(IdeIpc_GetStr(*Item, "text"))
    If Format = #PB_Ascii
      *Bytes = Ascii(Text$)
      If PeekS(*Bytes, -1, #PB_Ascii) <> Text$
        FreeMemory(*Bytes)
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Edit " + Str(i) + ": the text has characters that this Ascii encoded document can't hold.")
      EndIf
      FreeMemory(*Bytes)
    EndIf
    Edits()\Text$ = Text$
  Next

  ; all line numbers refer to the text as it was read: apply from the bottom to the top
  SortStructuredList(Edits(), #PB_Sort_Ascending, OffsetOf(IdeIpc_Edit\First), TypeOf(IdeIpc_Edit\First))
  Previous = 0
  ForEach Edits()
    If Edits()\First <= Previous
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "The edits overlap at line " + Str(Edits()\First) + ".")
    EndIf
    Previous = Edits()\Last
    If Previous < Edits()\First: Previous = Edits()\First - 1: EndIf
    If ListIndex(Edits()) < ListSize(Edits()) - 1
      PushListPosition(Edits())
      i = Edits()\First
      NextElement(Edits())
      If Edits()\First = i
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Two edits start at line " + Str(i) + ". Combine them.")
      EndIf
      PopListPosition(Edits())
    EndIf
  Next

  IdeIpc_Switch(*Source) ; the editor callbacks of the IDE only work for the active source
  IdeIpc_Sci(*Source, #SCI_BEGINUNDOACTION)
  LastElement(Edits())
  Repeat
    Count = GetLinesCount(*Source) ; the edits below this one can have changed it
    Text$ = Edits()\Text$
    If Text$ <> "" And Right(Text$, 1) <> #LF$
      Text$ + #LF$ ; the text always holds complete lines
    EndIf
    If Edits()\First > Count ; append after the last line
      StartPos = IdeIpc_Sci(*Source, #SCI_GETLENGTH)
      EndPos   = StartPos
      If Text$ <> ""
        Text$ = #LF$ + Left(Text$, Len(Text$) - 1)
      EndIf
    Else
      StartPos = IdeIpc_Sci(*Source, #SCI_POSITIONFROMLINE, Edits()\First - 1)
      If Edits()\Last < Count
        EndPos = IdeIpc_Sci(*Source, #SCI_POSITIONFROMLINE, Edits()\Last)
      Else ; the last line has no newline
        EndPos = IdeIpc_Sci(*Source, #SCI_GETLENGTH)
        If Text$ <> ""
          Text$ = Left(Text$, Len(Text$) - 1)
        ElseIf Edits()\First > 1
          StartPos = IdeIpc_Sci(*Source, #SCI_GETLINEENDPOSITION, Edits()\First - 2)
        EndIf
      EndIf
    EndIf
    If Newline$ <> #LF$
      Text$ = ReplaceString(Text$, #LF$, Newline$)
    EndIf
    If Format = #PB_UTF8
      *Bytes = UTF8(Text$)
    Else
      *Bytes = Ascii(Text$)
    EndIf
    Length = MemorySize(*Bytes) - 1
    IdeIpc_Sci(*Source, #SCI_SETTARGETSTART, StartPos)
    IdeIpc_Sci(*Source, #SCI_SETTARGETEND,   EndPos)
    IdeIpc_Sci(*Source, #SCI_REPLACETARGET,  Length, *Bytes)
    FreeMemory(*Bytes)
  Until PreviousElement(Edits()) = 0
  IdeIpc_Sci(*Source, #SCI_ENDUNDOACTION)

  If *Source\IsCode
    FullSourceScan(*Source)
    UpdateFolding(*Source, 0, -1)
    UpdateProcedureList()
    UpdateVariableViewer()
  EndIf
  UpdateSourceStatus(-1)
  IdeIpc_Switch(*Old) ; don't let the text that the user types go to another tab
  IdeIpc_PutDoc(*R, *Source)
EndProcedure

Procedure IdeIpc_CmdSelection(*Params, *R, IsSet)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), Line1, Column1, Line2, Column2, *Buffer, Length, StartPos, EndPos, Text$
  If *Source
    If IsSet = #False And *Source <> *ActiveSource
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "The selection can only be read from the active tab. Use doc.activate first.")
    ElseIf IdeIpc_IsDesignView(*Source)
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_ReadOnly, "The form is shown in design view, which has no text selection.")
    EndIf
    If IsSet
      Line1   = IdeIpc_GetInt(*Params, "start_line", 0)
      Column1 = IdeIpc_GetInt(*Params, "start_column", 1)
      Line2   = IdeIpc_GetInt(*Params, "end_line", Line1)
      Column2 = IdeIpc_GetInt(*Params, "end_column", -1)
      If Line1 < 1 Or Line2 < Line1 Or Line2 > GetLinesCount(*Source) Or Column1 < 1
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Invalid selection. The document has " + Str(GetLinesCount(*Source)) + " lines.")
      EndIf
      StartPos = IdeIpc_Position(*Source, Line1, Column1)
      EndPos   = IdeIpc_Sci(*Source, #SCI_GETLINEENDPOSITION, Line2 - 1)
      If Column2 > 0
        EndPos = IdeIpc_Position(*Source, Line2, Column2)
      EndIf
      If EndPos < StartPos
        ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "Invalid selection: the end is before the start.")
      EndIf
      IdeIpc_Switch(*Source)
      ChangeActiveLine(Line1, -5)
      ; not SetSelection(), as it calls FlushEvents()
      IdeIpc_Sci(*Source, #SCI_SETSEL, StartPos, EndPos)
      UpdateCursorPosition()
    EndIf
    ; not GetSelection(), as it counts an emoji as two columns, and Scintilla as one
    StartPos = IdeIpc_Sci(*Source, #SCI_GETSELECTIONSTART)
    EndPos   = IdeIpc_Sci(*Source, #SCI_GETSELECTIONEND)
    Line1    = IdeIpc_Sci(*Source, #SCI_LINEFROMPOSITION, StartPos) + 1
    Line2    = IdeIpc_Sci(*Source, #SCI_LINEFROMPOSITION, EndPos) + 1
    Column1  = IdeIpc_Sci(*Source, #SCI_COUNTCHARACTERS, IdeIpc_Sci(*Source, #SCI_POSITIONFROMLINE, Line1 - 1), StartPos) + 1
    Column2  = IdeIpc_Sci(*Source, #SCI_COUNTCHARACTERS, IdeIpc_Sci(*Source, #SCI_POSITIONFROMLINE, Line2 - 1), EndPos) + 1
    If EndPos > StartPos
      *Buffer = IdeIpc_GetBytes(*Source, @Length)
      If *Buffer
        Text$ = IdeIpc_ToLF(PeekS(*Buffer + StartPos, EndPos - StartPos, IdeIpc_Format(*Source) | #PB_ByteLength))
        FreeMemory(*Buffer)
      EndIf
    EndIf
    IdeIpc_PutDoc(*R, *Source)
    IdeIpc_PutInt(*R, "start_line",   Line1)
    IdeIpc_PutInt(*R, "start_column", Column1)
    IdeIpc_PutInt(*R, "end_line",     Line2)
    IdeIpc_PutInt(*R, "end_column",   Column2)
    IdeIpc_PutStr(*R, "text",         Text$)
  EndIf
EndProcedure

Procedure IdeIpc_CmdBuild(*Params, *R, CheckSyntax)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), *Old = *ActiveSource, *Array, *Item, DiskChanged, Conflict$
  If *Source = 0
    ProcedureReturn
  ElseIf CheckSyntax = #False And IdeIpc_AllowRun() = #False
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Disabled, "Running programs is disabled. The user can allow it with AllowRun=1 in " + PureBasicConfigPath() + "IdeIpc.prefs")
  ElseIf *Source\IsCode = 0
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "This document is not a " + #ProductName$ + " source.")
  ElseIf CompilerReady = 0
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Busy, "The compiler is not ready yet.")
  ElseIf CheckSyntax = #False And IdeIpc_IsRunning(*Source)
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Busy, "The program is already running. Use build.stop first.")
  EndIf

  ; with the autosave setting of the IDE, compiling would overwrite newer files on disk
  If AutoSave
    PushListPosition(FileList())
    ForEach FileList()
      If @FileList() <> *ProjectInfo And (@FileList() = *Source Or AutoSaveAll) And GetSourceModified(@FileList()) And IdeIpc_DiskChanged(@FileList())
        Conflict$ = FileList()\FileName$
      EndIf
    Next
    PopListPosition(FileList())
    If Conflict$ <> ""
      ProcedureReturn IdeIpc_Error(#IdeIpc_E_Stale, "Both the editor text and the file on disk were changed: " + Conflict$ + ". Compiling would overwrite the file (autosave is on). Use doc.save with force=true, or let the user decide.")
    EndIf
  EndIf

  IdeIpc_BuildOk    = #False
  IdeIpc_BuildFile$ = ""
  IdeIpc_BuildLine  = -1
  IdeIpc_BuildText$ = ""
  DiskChanged       = IdeIpc_DiskChanged(*Source)
  ClearList(Warnings())

  ; same as #MENU_SyntaxCheck and #MENU_CompileRun
  IdeIpc_Switch(*Source)
  ForceDebugger   = 0
  ForceNoDebugger = 0
  If *ActiveSource\ProjectFile And *DefaultTarget
    CompileRunProject(CheckSyntax)
  Else
    If *ActiveSource\IsForm
      FD_PrepareTestCode()
    EndIf
    CompileRun(CheckSyntax)
  EndIf

  IdeIpc_PutBool(*R, "ok", IdeIpc_BuildOk)
  If IdeIpc_BuildText$ <> ""
    *Item = SetJSONObject(AddJSONMember(*R, "error"))
    IdeIpc_PutStr(*Item, "file",    IdeIpc_BuildFile$)
    IdeIpc_PutInt(*Item, "line",    IdeIpc_BuildLine)
    IdeIpc_PutStr(*Item, "message", IdeIpc_BuildText$)
  EndIf
  *Array = IdeIpc_PutArray(*R, "warnings")
  ForEach Warnings()
    *Item = SetJSONObject(AddJSONElement(*Array))
    IdeIpc_PutStr(*Item, "file",    Warnings()\File$)
    IdeIpc_PutInt(*Item, "line",    Warnings()\Line)
    IdeIpc_PutStr(*Item, "message", Warnings()\Message$)
  Next
  IdeIpc_PutBool(*R, "disk_changed", DiskChanged)
  If CheckSyntax = #False
    IdeIpc_PutBool(*R, "running",   Bool(IdeIpc_Exists(*Source) And IdeIpc_IsRunning(*Source))) ; only known with the debugger of the IDE
    IdeIpc_PutInt (*R, "log_since", IdeIpc_LogSeq)
  ElseIf IdeIpc_BuildOk ; after an error, the IDE shows its line
    IdeIpc_Switch(*Old)
  EndIf
EndProcedure

Procedure IdeIpc_CmdStop(*Params, *R)
  Protected *Source.SourceFile = IdeIpc_FindDoc(*Params), *Debugger.DebuggerData
  If *Source
    If IdeIpc_IsRunning(*Source)
      *Debugger = GetDebuggerForFile(*Source)
      Debugger_Kill(*Debugger)
      IdeIpc_PutBool(*R, "stopped", #True)
    Else
      IdeIpc_PutBool(*R, "stopped", #False)
      IdeIpc_PutStr (*R, "message", "No program of this document runs in the debugger of the IDE.")
    EndIf
  EndIf
EndProcedure

Procedure IdeIpc_CmdLog(*Params, *R)
  Protected Since = IdeIpc_GetInt(*Params, "since", 0), Limit = IdeIpc_GetInt(*Params, "limit", 200)
  Protected *Array = IdeIpc_PutArray(*R, "entries"), *Item, NextSeq = Since, Count, Running
  If Limit < 1
    ProcedureReturn IdeIpc_Error(#IdeIpc_E_Params, "'limit' must be 1 or more.")
  EndIf
  If Since > IdeIpc_LogSeq ; a number from before the last start of the IDE
    Since   = 0
    NextSeq = 0
  EndIf
  ForEach IdeIpc_Log()
    If IdeIpc_Log()\Seq > Since
      If Count >= Limit
        Break
      EndIf
      *Item = SetJSONObject(AddJSONElement(*Array))
      IdeIpc_PutInt(*Item, "seq",  IdeIpc_Log()\Seq)
      IdeIpc_PutStr(*Item, "kind", IdeIpc_Log()\Kind$)
      IdeIpc_PutStr(*Item, "text", IdeIpc_Log()\Text$)
      NextSeq = IdeIpc_Log()\Seq
      Count + 1
    EndIf
  Next
  ForEach RunningDebuggers()
    If RunningDebuggers()\CanDestroy = 0
      Running = #True
    EndIf
  Next
  IdeIpc_PutInt (*R, "next",    NextSeq)
  IdeIpc_PutBool(*R, "more",    Bool(NextSeq < IdeIpc_LogSeq))
  IdeIpc_PutBool(*R, "running", Running)
EndProcedure
;}

;{
;- Dispatcher (main thread)

Procedure.s IdeIpc_Execute(Json)
  Protected *Root = JSONValue(Json), *Params = GetJSONMember(*Root, "params"), Method$ = IdeIpc_GetStr(*Root, "method")
  Protected Reply = CreateJSON(#PB_Any), *R, *Array

  IdeIpc_ErrorCode = 0
  ClearList(IdeIpc_Dialogs())
  *R = SetJSONObject(AddJSONMember(SetJSONObject(JSONValue(Reply)), "result"))

  If *Params And JSONType(*Params) <> #PB_JSON_Object
    IdeIpc_Error(#IdeIpc_E_Params, "'params' must be an object.")
  ElseIf CompilerBusy
    IdeIpc_Error(#IdeIpc_E_Busy, "The IDE is compiling.")
  ElseIf IsWindow(#WINDOW_FileMonitor)
    IdeIpc_Error(#IdeIpc_E_Busy, "The IDE asks the user about a file that was changed on disk.")
  Else
    Select Method$
      Case "ide.info"      : IdeIpc_CmdInfo(*R)
      Case "doc.list"      : IdeIpc_CmdDocList(*R)
      Case "project.info"  : IdeIpc_CmdProject(*R)
      Case "doc.new"       : IdeIpc_CmdNew(*Params, *R)
      Case "doc.open"      : IdeIpc_CmdOpen(*Params, *R)
      Case "doc.save"      : IdeIpc_CmdSave(*Params, *R)
      Case "doc.activate"  : IdeIpc_CmdActivate(*Params, *R)
      Case "doc.read"      : IdeIpc_CmdRead(*Params, *R)
      Case "doc.edit"      : IdeIpc_CmdEdit(*Params, *R)
      Case "selection.get" : IdeIpc_CmdSelection(*Params, *R, #False)
      Case "selection.set" : IdeIpc_CmdSelection(*Params, *R, #True)
      Case "build.check"   : IdeIpc_CmdBuild(*Params, *R, #True)
      Case "build.run"     : IdeIpc_CmdBuild(*Params, *R, #False)
      Case "build.stop"    : IdeIpc_CmdStop(*Params, *R)
      Case "log.get"       : IdeIpc_CmdLog(*Params, *R)
      Default              : IdeIpc_Error(#IdeIpc_E_Method, "Unknown method: " + Method$)
    EndSelect
  EndIf

  ; suppressed message boxes
  If ListSize(IdeIpc_Dialogs()) > 0
    If IdeIpc_ErrorCode
      ForEach IdeIpc_Dialogs()
        IdeIpc_ErrorText$ + " [IDE: " + IdeIpc_Dialogs() + "]"
      Next
    Else
      *Array = IdeIpc_PutArray(*R, "dialogs")
      ForEach IdeIpc_Dialogs()
        SetJSONString(AddJSONElement(*Array), IdeIpc_Dialogs())
      Next
    EndIf
  EndIf
  ProcedureReturn IdeIpc_Reply(GetJSONMember(*Root, "id"), IdeIpc_ErrorCode, IdeIpc_ErrorText$, Reply)
EndProcedure

; Called by the main loop after each event. Runs one request
Procedure IdeIpc_Process()
  Protected *Request.IdeIpc_Request, Reply$
  If IdeIpc_Thread And IdeIpc_Active = 0
    LockMutex(IdeIpc_Mutex)
    ForEach IdeIpc_Queue()
      If IdeIpc_Queue()\State = #IdeIpc_Queued
        *Request = @IdeIpc_Queue()
        *Request\State = #IdeIpc_Running ; from now on, the thread doesn't delete it
        Break
      EndIf
    Next
    UnlockMutex(IdeIpc_Mutex)

    If *Request
      IdeIpc_Active = #True
      Reply$ = IdeIpc_Execute(*Request\Json)
      IdeIpc_Active = #False
      LockMutex(IdeIpc_Mutex)
      *Request\Reply$ = Reply$
      *Request\State  = #IdeIpc_Done
      UnlockMutex(IdeIpc_Mutex)
    EndIf
  EndIf
EndProcedure
;}

;{
;- Worker thread

; Adds a reply to the output of a client. IdeIpc_Pump() sends it, so a client that does not read can't block the others
Procedure IdeIpc_Send(Client, Text$)
  Protected *Data, Length, *New, *Client.IdeIpc_Client
  PushListPosition(IdeIpc_Clients())
  ForEach IdeIpc_Clients()
    If IdeIpc_Clients()\ID = Client
      *Client = @IdeIpc_Clients()
      Break
    EndIf
  Next
  PopListPosition(IdeIpc_Clients())
  If *Client
    *Data  = UTF8(Text$ + #LF$)
    Length = MemorySize(*Data) - 1
    If *Client\Out = 0
      *New = AllocateMemory(Length, #PB_Memory_NoClear)
      *Client\LastSend = ElapsedMilliseconds()
    ElseIf *Client\Length + Length <= #IdeIpc_MaxOut
      *New = ReAllocateMemory(*Client\Out, *Client\Length + Length, #PB_Memory_NoClear)
    EndIf
    If *New
      CopyMemory(*Data, *New + *Client\Length, Length)
      *Client\Out    = *New
      *Client\Length + Length
    Else
      *Client\Closing = #True
    EndIf
    FreeMemory(*Data)
  EndIf
EndProcedure

; Returns #False if the connection must be closed
Procedure IdeIpc_Line(Client, Line$)
  Protected Json, *Root
  If Trim(Line$) = ""
    ProcedureReturn #True
  EndIf
  Json = ParseJSON(#PB_Any, Line$)
  If Json = 0
    IdeIpc_Send(Client, IdeIpc_Reply(0, #IdeIpc_E_Parse, "Invalid JSON. Send one JSON object per line."))
    ProcedureReturn #False ; this also stops web browsers (HTTP requests) at their first line
  EndIf
  *Root = JSONValue(Json)
  If JSONType(*Root) <> #PB_JSON_Object
    IdeIpc_Send(Client, IdeIpc_Reply(0, #IdeIpc_E_Request, "A request must be a JSON object."))
  ElseIf IdeIpc_GetStr(*Root, "token") <> IdeIpc_Token$
    IdeIpc_Send(Client, IdeIpc_Reply(GetJSONMember(*Root, "id"), #IdeIpc_E_Auth, "Missing or wrong token."))
  ElseIf GetJSONMember(*Root, "id") = 0 Or IdeIpc_GetStr(*Root, "method") = ""
    IdeIpc_Send(Client, IdeIpc_Reply(GetJSONMember(*Root, "id"), #IdeIpc_E_Request, "'id' and 'method' are required."))
    FreeJSON(Json)
    ProcedureReturn #True
  Else
    LockMutex(IdeIpc_Mutex)
    LastElement(IdeIpc_Queue())
    AddElement(IdeIpc_Queue())
    IdeIpc_Queue()\Client = Client
    IdeIpc_Queue()\Json   = Json
    IdeIpc_Queue()\Queued = ElapsedMilliseconds()
    UnlockMutex(IdeIpc_Mutex)
    PostEvent(#IdeIpc_Event, #WINDOW_Main, 0)
    ProcedureReturn #True
  EndIf
  FreeJSON(Json)
  ProcedureReturn #False
EndProcedure

; Removes the client that is the current element. Its running request stays until it is done
Procedure IdeIpc_RemoveClient()
  LockMutex(IdeIpc_Mutex)
  ForEach IdeIpc_Queue()
    If IdeIpc_Queue()\Client = IdeIpc_Clients()\ID
      IdeIpc_Queue()\Client = 0
      If IdeIpc_Queue()\State = #IdeIpc_Queued
        FreeJSON(IdeIpc_Queue()\Json)
        DeleteElement(IdeIpc_Queue())
      EndIf
    EndIf
  Next
  UnlockMutex(IdeIpc_Mutex)
  If IdeIpc_Clients()\Buffer
    FreeMemory(IdeIpc_Clients()\Buffer)
  EndIf
  If IdeIpc_Clients()\Out
    FreeMemory(IdeIpc_Clients()\Out)
  EndIf
  DeleteElement(IdeIpc_Clients())
EndProcedure

; Sends the next part of the waiting replies. Returns #True if there was something to do
Procedure IdeIpc_Pump()
  Protected Client, Count, Result
  ForEach IdeIpc_Clients()
    Client = IdeIpc_Clients()\ID
    If IdeIpc_Clients()\Out
      Count = IdeIpc_Clients()\Length - IdeIpc_Clients()\Sent
      If Count > 65536: Count = 65536: EndIf
      Count = SendNetworkData(Client, IdeIpc_Clients()\Out + IdeIpc_Clients()\Sent, Count)
      If Count > 0
        Result = #True
        IdeIpc_Clients()\Sent + Count
        IdeIpc_Clients()\LastSend = ElapsedMilliseconds()
      EndIf ; else the socket buffer is full
      If IdeIpc_Clients()\Sent = IdeIpc_Clients()\Length
        FreeMemory(IdeIpc_Clients()\Out)
        IdeIpc_Clients()\Out    = 0
        IdeIpc_Clients()\Length = 0
        IdeIpc_Clients()\Sent   = 0
      ElseIf ElapsedMilliseconds() - IdeIpc_Clients()\LastSend > #IdeIpc_SendTimeout
        IdeIpc_RemoveClient()
        CloseNetworkConnection(Client)
        Continue
      EndIf
    EndIf
    If IdeIpc_Clients()\Closing And IdeIpc_Clients()\Out = 0
      IdeIpc_RemoveClient()
      CloseNetworkConnection(Client)
    EndIf
  Next
  ProcedureReturn Result
EndProcedure

Procedure IdeIpc_Receive()
  Protected *Client.IdeIpc_Client = @IdeIpc_Clients(), Received, *New, *Byte.Ascii, *End, *Start, Ok = #True
  If *Client\Size - *Client\Used < 65536
    *New = ReAllocateMemory(*Client\Buffer, *Client\Size * 2 + 65536, #PB_Memory_NoClear)
    If *New = 0
      ProcedureReturn #False
    EndIf
    *Client\Size   = *Client\Size * 2 + 65536
    *Client\Buffer = *New
  EndIf
  Received = ReceiveNetworkData(*Client\ID, *Client\Buffer + *Client\Used, 65536)
  If Received <= 0 Or *Client\Closing
    ProcedureReturn #True ; a lost connection gets its own disconnect event
  EndIf

  *Byte  = *Client\Buffer + *Client\Used
  *End   = *Byte + Received
  *Start = *Client\Buffer
  While *Byte < *End And Ok
    If *Byte\a = 10
      Ok = IdeIpc_Line(*Client\ID, PeekS(*Start, *Byte - *Start, #PB_UTF8 | #PB_ByteLength))
      *Start = *Byte + 1
    EndIf
    *Byte + 1
  Wend
  *Client\Used = *End - *Start
  If *Start > *Client\Buffer And *Client\Used > 0
    MoveMemory(*Start, *Client\Buffer, *Client\Used)
  EndIf
  ProcedureReturn Bool(Ok And *Client\Used < #IdeIpc_MaxLine)
EndProcedure

Procedure IdeIpc_Worker(Dummy)
  Protected Event, Client, Reply$, Pending, NextWake.q

  While IdeIpc_Quit = 0
    ; network
    Event = NetworkServerEvent(IdeIpc_Server)
    If Event
      Client = EventClient()
      Select Event
        Case #PB_NetworkEvent_Connect
          AddElement(IdeIpc_Clients())
          IdeIpc_Clients()\ID     = Client
          IdeIpc_Clients()\Size   = 65536
          IdeIpc_Clients()\Buffer = AllocateMemory(65536, #PB_Memory_NoClear)
        Case #PB_NetworkEvent_Data
          ForEach IdeIpc_Clients()
            If IdeIpc_Clients()\ID = Client
              If IdeIpc_Receive() = #False
                IdeIpc_Clients()\Closing = #True
              EndIf
              Break
            EndIf
          Next
        Case #PB_NetworkEvent_Disconnect
          ForEach IdeIpc_Clients()
            If IdeIpc_Clients()\ID = Client
              IdeIpc_RemoveClient()
              Break
            EndIf
          Next
      EndSelect
    EndIf

    ; replies and timeouts. One per loop, and never send while the queue is locked
    Client  = 0
    Pending = #False
    Reply$  = ""
    LockMutex(IdeIpc_Mutex)
    ForEach IdeIpc_Queue()
      If IdeIpc_Queue()\State = #IdeIpc_Done
        Reply$ = IdeIpc_Queue()\Reply$
      ElseIf IdeIpc_Queue()\State = #IdeIpc_Queued
        If IdeIpc_Modal > 0
          Reply$ = IdeIpc_Reply(GetJSONMember(JSONValue(IdeIpc_Queue()\Json), "id"), #IdeIpc_E_Busy, "A message box is open in the IDE. The user must answer it first.")
        ElseIf ElapsedMilliseconds() - IdeIpc_Queue()\Queued > #IdeIpc_PickupTimeout
          Reply$ = IdeIpc_Reply(GetJSONMember(JSONValue(IdeIpc_Queue()\Json), "id"), #IdeIpc_E_Busy, "The IDE is busy (dialog open or compilation running). Nothing was done, try again later.")
        Else
          Pending = #True
        EndIf
      EndIf
      If Reply$ <> ""
        Client = IdeIpc_Queue()\Client
        FreeJSON(IdeIpc_Queue()\Json)
        DeleteElement(IdeIpc_Queue())
        Break
      EndIf
    Next
    UnlockMutex(IdeIpc_Mutex)
    If Client
      IdeIpc_Send(Client, Reply$)
    EndIf

    ; FlushEvents() may have eaten the event: wake up the main loop again
    If Pending And ElapsedMilliseconds() > NextWake
      PostEvent(#IdeIpc_Event, #WINDOW_Main, 0)
      NextWake = ElapsedMilliseconds() + 100
    EndIf
    If IdeIpc_Pump() = #False And Event = 0 And Reply$ = ""
      Delay(10)
    EndIf
  Wend
  CloseNetworkServer(IdeIpc_Server)
EndProcedure
;}

;{
;- Start and stop (main thread)

Procedure IdeIpc_Start()
  Protected Config$ = PureBasicConfigPath() + "IdeIpc.prefs", Enabled, Json, *Root, i, Port, ProcessID, *Random

  If FileSize(Config$) < 0 And CreatePreferences(Config$)
    PreferenceComment(" IDE IPC for LLM tools. Enabled needs an IDE restart, AllowRun works at once.")
    PreferenceComment(" AllowRun=1 lets IPC clients run the programs that are open in the IDE.")
    WritePreferenceLong("Enabled", 1)
    WritePreferenceLong("AllowRun", 0)
    ClosePreferences()
  EndIf
  OpenPreferences(Config$)
  Enabled = ReadPreferenceLong("Enabled", 1)
  ClosePreferences()
  If Enabled = 0
    ProcedureReturn
  EndIf

  *Random = AllocateMemory(16)
  If *Random = 0 Or OpenCryptRandom() = 0 Or CryptRandomData(*Random, 16) = 0
    ProcedureReturn
  EndIf
  IdeIpc_Token$ = ""
  For i = 0 To 15
    IdeIpc_Token$ + RSet(Hex(PeekA(*Random + i)), 2, "0")
  Next
  FreeMemory(*Random)

  For i = 1 To 50
    Port = 49152 + CryptRandom(16000)
    IdeIpc_Server = CreateNetworkServer(#PB_Any, Port, #PB_Network_TCP | #PB_Network_IPv4, "127.0.0.1")
    If IdeIpc_Server: Break: EndIf
  Next
  If IdeIpc_Server = 0
    ProcedureReturn
  EndIf

  CompilerIf #CompileWindows
    ProcessID = GetCurrentProcessId_()
  CompilerElse
    ProcessID = getpid_()
  CompilerEndIf
  CreateDirectory(PureBasicConfigPath() + "ipc")
  IdeIpc_File$ = PureBasicConfigPath() + "ipc" + #PS$ + Str(ProcessID) + ".json"
  Json  = CreateJSON(#PB_Any)
  *Root = SetJSONObject(JSONValue(Json))
  IdeIpc_PutInt(*Root, "version",  #IdeIpc_Version)
  IdeIpc_PutInt(*Root, "pid",      ProcessID)
  IdeIpc_PutInt(*Root, "port",     Port)
  IdeIpc_PutStr(*Root, "token",    IdeIpc_Token$)
  IdeIpc_PutStr(*Root, "ide",      ProgramFilename())
  CompilerIf #CompileWindows = 0
    SetFileAttributes(PureBasicConfigPath() + "ipc", #PB_FileSystem_ReadUser | #PB_FileSystem_WriteUser | #PB_FileSystem_ExecUser)
  CompilerEndIf
  i = SaveJSON(Json, IdeIpc_File$)
  FreeJSON(Json)

  IdeIpc_Mutex = CreateMutex()
  If i
    IdeIpc_Thread = CreateThread(@IdeIpc_Worker(), 0)
  EndIf
  If IdeIpc_Thread
    SetEnvironmentVariable("PB_IDE_IPC", IdeIpc_File$)
  Else
    CloseNetworkServer(IdeIpc_Server)
    DeleteFile(IdeIpc_File$)
  EndIf
EndProcedure

Procedure IdeIpc_Stop()
  If IdeIpc_Thread
    DeleteFile(IdeIpc_File$)
    IdeIpc_Quit = #True
    WaitThread(IdeIpc_Thread, 2000)
    IdeIpc_Thread = 0
  EndIf
EndProcedure
;}
