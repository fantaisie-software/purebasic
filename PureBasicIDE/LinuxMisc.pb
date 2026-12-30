; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------


; linux specific file:
CompilerIf #CompileLinux
  
  Structure XClientMessageEvent
    type.l        ; int
    CompilerIf #PB_Compiler_Processor = #PB_Processor_x64
      alignment1.l
    CompilerEndIf
    serial.i      ; unsigned long    /* # of last request processed by server */
    send_event.l  ; Bool (=int)    /* true if this came from a SendEvent request */
    CompilerIf #PB_Compiler_Processor = #PB_Processor_x64
      alignment2.l
    CompilerEndIf
    *display      ; pointer  /* Display the event was read from */
    window.i      ; Window (= pointer)
    message_type.i; Atom (= pointer)
    format.l      ; int
    CompilerIf #PB_Compiler_Processor = #PB_Processor_x64
      alignment3.l
    CompilerEndIf
    StructureUnion
      b.b[20]      ; char
      s.w[10]      ; short
      l.i[5]       ; long is 64bit on Linux64!
    EndStructureUnion
  EndStructure
  
  Global AlreadyRunning
  
  Procedure OSStartupCode()
    Protected Home$, RunOncePath$
    Shared DetectedGUITerminal$, GUITerminalParameters$ ; for the debugger
    
    Home$ = GetEnvironmentVariable("HOME")
    If Right(Home$, 1) <> #Separator
      Home$ + #Separator
    EndIf
    
    ; If the PUREBASIC_HOME is not set, we use the path to the purebasic executable as a reference.
    ; This way IDE compilation should work completely without the PUREBASIC_HOME. (so it is only needed
    ; for commandline compilation). This should be easier to setup for people.
    ;
    If PureBasicPath$ = "" ; only change if not set by commandline -b
      CompilerIf #SpiderBasic
        PureBasicPath$ = GetEnvironmentVariable("SPIDERBASIC_HOME")
      CompilerElse
        PureBasicPath$ = GetEnvironmentVariable("PUREBASIC_HOME")
      CompilerEndIf
      
      If PureBasicPath$ = ""
        PureBasicPath$ = GetPathPart(ProgramFilename())
        
        ; Not an absolute path, combine it with the current directory to have an absolute one
        If Left(PureBasicPath$, 1) <> "/"
          PureBasicPath$ = GetCurrentDirectory() + PureBasicPath$
        EndIf
        
        ; cut the compilers dir part
        If Right(PureBasicPath$, 10) = "compilers/"
          PureBasicPath$ = Left(PureBasicPath$, Len(PureBasicPath$)-10)
        ElseIf Right(PureBasicPath$, 9) = "compilers"
          PureBasicPath$ = Left(PureBasicPath$, Len(PureBasicPath$)-9)
        Else
          PureBasicPath$ = "" ; Not a PureBasic/SpiderBasic root path
        EndIf
      EndIf
    EndIf
    
    ; check if what we have here is a valid path. (if /proc is not mounted, ProgramFileName() may return a relative path
    If FileSize(PureBasicPath$) <> -2
      CompilerIf #SpiderBasic
        MessageRequester("Error", "Can't locate the SpiderBasic install directory."+#LF$+
                                  "Please export the 'SPIDERBASIC_HOME' env variable before starting the IDE.", #PB_MessageRequester_Error)
      CompilerElse
        MessageRequester("Error", "Can't locate the PureBasic install directory."+#LF$+
                                  "Please export the 'PUREBASIC_HOME' env variable before starting the IDE.", #PB_MessageRequester_Error)
      CompilerEndIf
    EndIf
    
    Debug "PureBasicPath$ = " + PureBasicPath$
    
    If Right(PureBasicPath$, 1) <> #Separator
      PureBasicPath$ + #Separator
    EndIf
    
    ; Don't replace space with "\ " as all PureBasic commands like OpenFile() expect a real space.
    ;
    ; If FindString(PureBasicPath$, "\ ", 1) = 0
    ;   PureBasicPath$ = ReplaceString(PureBasicPath$, " ", "\ ") ; this is only needed here, to work on the commandline
    ; EndIf
    
    TempPath$         = "/tmp/"
    
    ; /tmp is shared by all the users, and the file of another one can't be overwritten, even by root: use one file per
    ; user (https://www.purebasic.fr/english/viewtopic.php?t=87617)
    TempSourceFile$   = TempPath$ + "PB_EditorOutput-" + Str(getuid_()) + ".pb"
    
    If PreferencesFile$ = "" ; Only change if not set by commandline
      PreferencesFile$  = PureBasicConfigPath() + #PreferenceFileName$
    EndIf
    
    If AddToolsFile$ = "" ; Only change if not set by commandline
      AddToolsFile$     = PureBasicConfigPath() + "tools.prefs"
    EndIf
    
    If TemplatesFile$ = "" ; Only change if not set by commandline
      TemplatesFile$    = PureBasicConfigPath() + "templates.prefs"
    EndIf
    
    If HistoryDatabaseFile$ = "" ; Only change if not set by commandline
      HistoryDatabaseFile$ = PureBasicConfigPath() + "history.db"
    EndIf
    
    If SourcePathSet = 0
      
      ; It's important to point on the examples when the path is not set as when your run PureBasic for the first
      ; time, you want to open examples to test them. This value can be changed in the prefs and won't be
      ; used if another pref is found
      ;
      SourcePath$ = PureBasicPath$ + "examples/"
    EndIf
    
    ; The files used by RunOnce go in a directory only this user can write to, not in /tmp: their names are
    ; predictable, so another user could put a file or a symbolic link there first.
    ;
    ; $XDG_RUNTIME_DIR (/run/user/<uid>) can be the one of another user (a root shell opened with 'su' keeps it),
    ; so only use it if it's really ours. The names have the user ID too, as $HOME can be kept the same way.
    ;
    RunOncePath$ = RTrim(GetEnvironmentVariable("XDG_RUNTIME_DIR"), "/")
    If GetFilePart(RunOncePath$) = Str(getuid_()) And FileSize(RunOncePath$) = -2
      RunOncePath$ + "/"
    Else
      RunOncePath$ = PureBasicConfigPath()
    EndIf
    
    CompilerIf #SpiderBasic
      RunOnceFile$      = RunOncePath$ + ".sbrunonce." + Str(getuid_()) + ".txt"
    CompilerElse
      RunOnceFile$      = RunOncePath$ + ".pbrunonce." + Str(getuid_()) + ".txt"
    CompilerEndIf
    RunningFile$        = RunOncePath$ + ".purebasic.running." + Str(getuid_())
    
    ;Debug "PureBasicPath: "+PureBasicPath$
    ;Debug "Preferences: "+ PreferencesFile$
    ;Debug "Tools settings: "+AddToolsFile$
    
    ButtonBackgroundColor = GetButtonBackgroundColor()
    
    
    ; Try to detect a gui terminal program, where the debugger can be displayed in...
    ; Note: somehow, when the title option is set, often it does not execute correctly (for example in gnome-terminal)
    ; so remove them all
    ;
    If system_(ToAscii("which gnome-terminal > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = "-- "

    ElseIf system_(ToAscii("which ptyxis > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0 ; default terminal on recent Ubuntu/Fedora GNOME
      GUITerminalParameters$ = "-- "

    ElseIf system_(ToAscii("which konsole > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "
      
    ElseIf system_(ToAscii("which aterm > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "
      
    ElseIf system_(ToAscii("which mlterm > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "
      
    ElseIf system_(ToAscii("which rxvt > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "
      
    ElseIf system_(ToAscii("which xterm > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "
      
    ElseIf system_(ToAscii("which lxterminal > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "
      
    ElseIf system_(ToAscii("which io.elementary.terminal > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0
      GUITerminalParameters$ = " -e "

    ElseIf system_(ToAscii("which x-terminal-emulator > "+TempPath$+"PB_TerminalTest.txt 2>/dev/null")) = 0 ; Debian alternative, '-e' is required by the policy
      GUITerminalParameters$ = " -e "

    Else
      GUITerminalParameters$ = ""
      
    EndIf
    
    ; read the which output, to get the full path (as the internal debugger doesn't search the PATH environment
    ;
    If GUITerminalParameters$ <> ""
      If ReadFile(#FILE_CompilerInfo, TempPath$+"PB_TerminalTest.txt")
        DetectedGUITerminal$ = ReadString(#FILE_CompilerInfo)
        CloseFile(#FILE_CompilerInfo)
      Else
        DetectedGUITerminal$ = ""
      EndIf
    EndIf
    
    DeleteFile(TempPath$+"PB_TerminalTest.txt")
    
    ProcedureReturn 1
  EndProcedure
  
  Procedure OSEndCode()
    
    If AlreadyRunning = 0
      DeleteFile(RunningFile$)
    EndIf
    
    ; still used for IDE->Debugger communication when using a FIFO
    DeleteFile(TempPath$ + ".purebasic.out")
    
  EndProcedure
  
  
  Declare RunOnce_MessageFilter(*XEvent.XClientMessageEvent, *Event.GdkEventClient, user_data)
  Declare RunOnce_Timer()
  
  
  ; determine things like StatusBarHeight once after the GUI is created.
  Procedure GetWindowMetrics()
    
    StatusbarHeight = StatusBarHeight(#STATUSBAR)
    
    ToolbarHeight = 35
    ToolbarTopOffset = 0
    
    ; MenuHeight = MenuHeight() ; returns a fixed value!
    ;
    CompilerIf #CompileLinuxGtk4
      MenuHeight = MenuHeight()
    CompilerElseIf #CompileLinuxGtk
      Protected MenuSize.GtkRequisition
      
      MenuSize.GtkRequisition;
      gtk_widget_size_request_(MenuID(#MENU), @MenuSize)
      MenuHeight = MenuSize\height
    CompilerElse
      MenuHeight = MenuHeight() ; WindowHeight() includes the menu bar on Qt as well
    CompilerEndIf
    
    ; Set up the callback for the RunOnce event
    ; (don't do this in OSStartupCode(), because at this point it is not determined if there is already an editor Window)
    ;
    CompilerIf #CompileLinuxGtk2
      gdk_add_client_message_filter_(gdk_atom_intern_("PureBasic_RunOnceSignal", 0), @RunOnce_MessageFilter(), 0)
    CompilerElse
      ; GTK3 has no client message filter anymore, so check regularly if another instance has written the RunOnce file
      ; (and delete any file left over from a previous session first)
      DeleteFile(RunOnceFile$)
      AddWindowTimer(#WINDOW_Main, #TIMER_RunOnce, 500)
      BindEvent(#PB_Event_Timer, @RunOnce_Timer(), #WINDOW_Main, #TIMER_RunOnce)
    CompilerEndIf
    
  EndProcedure
  
  
  Procedure LoadEditorFonts()
    
    ; The font still needs to be loaded for the Preferences display
    If LoadFont(#FONT_Editor, EditorFontName$, EditorFontSize)
      EditorFontID = FontID(#FONT_Editor)
    EndIf
    
    EditorBoldFontName$ = EditorFontName$
  EndProcedure
  
  
  Procedure UpdateToolbarView()
    
    CompilerIf #CompileLinuxGtk
      
      If ShowMainToolbar
        gtk_widget_show_(*MainToolbar)
      Else
        gtk_widget_hide_(*MainToolbar)
      EndIf
      
    CompilerElse
      
      If ShowMainToolbar
        QtScript("toolbar(" + #TOOLBAR + ").show()")
      Else
        QtScript("toolbar(" + #TOOLBAR + ").hide()")
      EndIf
      
    CompilerEndIf
    
  EndProcedure
  
  Procedure RunOnceSignalReceived()
    Static HandledContent$ ; content of a RunOnce file which couldn't be deleted
    Protected NewList ReceivedFiles.s()
    Protected Content$, IsNew
    
    If ReadFile(#FILE_RunOnce, RunOnceFile$)
      
      While Eof(#FILE_RunOnce) = 0
        AddElement(ReceivedFiles())
        ReceivedFiles() = ReadString(#FILE_RunOnce)
        Content$ + ReceivedFiles() + #LF$
        
        ;If Left(FileName$, 7) = "--LINE "
        ;  ; apply the current line commandline option
        ;  InitialSourceLine = Val(Right(FileName$, Len(FileName$)-7))
        ;  If InitialSourceLine > 0 And InitialSourceLine < GetLinesCount(*ActiveSource) ; apply the -l option
        ;    ChangeActiveLine(InitialSourceLine, -5)
        ;  EndIf
        ;ElseIf FileName$ <> ""
        ;  LoadSourceFile(FileName$)
        ;EndIf
        
        ; NOTE: Trying to open the files from here will cause the IDE to lock up on Linux x64,
        ;   so we add the names to this list (which is empty after startup), and the main loop
        ;   checks for the size of this list and opens it from there (see PureBasic.pb)
        ;
        ;   We still have the file reading in here, as all this could happen multiple times in succession
        ;   when PB files are opened by a file explorer etc.
        ;
      Wend
      CloseFile(#FILE_RunOnce)
      
      ; If the RunOnce file can't be deleted, RunOnce_Timer() finds it again at every check: only open its files once
      ;
      If DeleteFile(RunOnceFile$)
        HandledContent$ = ""
        IsNew = #True
      ElseIf Content$ <> HandledContent$
        HandledContent$ = Content$
        IsNew = #True
      EndIf
      
      If IsNew
        ForEach ReceivedFiles()
          AddElement(OpenFilesCommandLine())
          OpenFilesCommandLine() = ReceivedFiles()
        Next ReceivedFiles()
        
        ; Still need the SetWindowForeground here, as apparently it has no effect if we delay it until after the X message
        SetWindowForeground(#WINDOW_Main)
        ;ResizeMainWindow()
      EndIf
    EndIf
  EndProcedure
  
  ProcedureC RunOnce_MessageFilter(*XEvent.XClientMessageEvent, *Event.GdkEventClient, user_data)
    Static LastEventSender
    
    If Editor_RunOnce
      If *XEvent\l[0] <> LastEventSender
        RunOnceSignalReceived()
        LastEventSender = *XEvent\l[0]
      EndIf
      ProcedureReturn #GDK_FILTER_REMOVE ; there is only 1 instance, so no need to send this message further
    Else
      ProcedureReturn #GDK_FILTER_CONTINUE
    EndIf
    
  EndProcedure
  
  Procedure RunOnce_Timer()
    If Editor_RunOnce And FileSize(RunOnceFile$) >= 0
      RunOnceSignalReceived()
    EndIf
  EndProcedure
  
  ; Return true if PID is a running instance of this IDE
  Procedure IsRunningIDEInstance(PID)
    Protected IsRunning, Executable$, Length, *Buffer, ReadLength
    
    ; kill() with signal 0 doesn't kill: it returns 0 if the process exists and we may signal it,
    ; and -1 otherwise (no such process, belongs to another user, ...).
    ; PID 0 (empty or invalid lock file or session entry) would test the own process group.
    ; Our own PID is not another instance (possible after a crash and reboot,
    ; as the session history keeps the old PID).
    If PID > 0 And PID <> getpid_() And kill_(PID, 0) = 0
      ;
      ; if the IDE crashes, and then the PC is restarted, the PID handed to this procedure could be
      ; in use by another process, which will stop the IDE from starting.
      ; /proc/PID/exe is a symbolic link, so simply check if that leads to the IDE exe
      ;
      ; readlink() works with UTF-8 bytes and the result is not 0-terminated, so use the
      ; byte length and decode it as UTF-8.
      ;
      Executable$ = ProgramFilename()
      Length = StringByteLength(Executable$, #PB_UTF8)
      *Buffer = AllocateMemory(Length+1) ; do not use the exe length alone, as else we cannot tell if the link name is longer
      
      If *Buffer
        ReadLength = readlink_(ToAscii("/proc/"+Str(PID)+"/exe"), *Buffer, Length+1)
        If ReadLength = Length And PeekS(*Buffer, Length, #PB_UTF8 | #PB_ByteLength) = Executable$
          IsRunning = 1
        EndIf
        
        FreeMemory(*Buffer)
      EndIf
    EndIf
    
    ProcedureReturn IsRunning
  EndProcedure
  
  Procedure IsEditorRunning()
    Protected IsRunning, PID
    
    IsRunning = 0
    
    If ReadFile(#FILE_RunOnce, RunningFile$)
      PID = Val(ReadString(#FILE_RunOnce))
      CloseFile(#FILE_RunOnce)
      IsRunning = IsRunningIDEInstance(PID)
      
      If IsRunning = 0
        DeleteFile(RunningFile$) ; this was the file of a dead instance so delete it.
      EndIf
    EndIf
    
    If IsRunning = 0
      If CreateFile(#FILE_RunOnce, RunningFile$)
        WriteString(#FILE_RunOnce, Str(getpid_()))
        CloseFile(#FILE_RunOnce)
      EndIf
    EndIf
    
    AlreadyRunning = IsRunning
    ProcedureReturn IsRunning
  EndProcedure
  
  Procedure EmitRunOnceSignal()
    
    CompilerIf #CompileLinuxGtk2 ; TODO-GTK3 TODO-QT
      Protected Event.GdkEventClient
      
      Event.GdkEventClient
      Event\type         = #GDK_CLIENT_EVENT
      Event\send_event   = 1
      Event\message_type = gdk_atom_intern_("PureBasic_RunOnceSignal", 0)
      Event\data_format  = 32
      Event\l[0]         = getpid_() ; identify the sender, to filter out multiple arriving signals
      gdk_event_send_clientmessage_toall_(@Event)
    CompilerEndIf
    
  EndProcedure
  
  Procedure RunOnce_Startup(InitialSourceLine)
    Protected Result, TempFile$
    
    Result = #False ; do not close IDE
    
    If IsEditorRunning()
      ; Write to a temporary file first, so the running instance never reads it half written (it checks for the file with a timer on GTK3)
      TempFile$ = RunOnceFile$ + "." + Str(getpid_())
      If CreateFile(#FILE_RunOnce, TempFile$)
        ForEach OpenFilesCommandline()
          WriteStringN(#FILE_RunOnce, OpenFilesCommandline())
        Next OpenFilesCommandline()
        If InitialSourceLine <> -1
          WriteStringN(#FILE_RunOnce, "--LINE "+Str(InitialSourceLine)) ; send this option on to the opened IDE (always as last one!)
        EndIf
        CloseFile(#FILE_RunOnce)
        
        If RenameFile(TempFile$, RunOnceFile$)
          EmitRunOnceSignal()
          Result = #True ; close IDE
        Else
          DeleteFile(TempFile$) ; the running instance can't get the files, so open them in this one
        EndIf
      EndIf
    EndIf
    
    ProcedureReturn Result
  EndProcedure
  
  Procedure RunOnce_UpdateSetting()
    
    If Editor_RunOnce
      If CreateFile(#FILE_RunOnce, RunningFile$)
        WriteString(#FILE_RunOnce, Str(getpid_()))
        CloseFile(#FILE_RunOnce)
      EndIf
    Else
      DeleteFile(RunningFile$)
    EndIf
    
  EndProcedure
  
  ; Dead session detection
  Procedure Session_IsRunning(OSSessionID$)
    Protected PID
    ; The OSSessionID is the PID of the process
    PID = Val(OSSessionID$)
    ProcedureReturn IsRunningIDEInstance(PID)
  EndProcedure
  
  Procedure.s Session_Start()
    ; Return the current PID as the OSSessionID
    ; This can then be used to delect if the session is still active
    ProcedureReturn Str(getpid_())
  EndProcedure
  
  Procedure Session_End(OSSessionID$)
    ; No need to clean up anything
  EndProcedure
  
  CompilerIf #CompileLinuxGtk
  
    ProcedureC AutoComplete_GtkFocusSignal(*Window, *Event, user_data)
      
      If AutoCompleteWindowOpen
        If user_data+500 < ElapsedMilliseconds()  ; to ignore the immediate lost focus that seems to be reportet on Mandrake
          AutoComplete_Close()
        EndIf
      EndIf
      
      ProcedureReturn 1
    EndProcedure
    
    CompilerIf #CompileLinuxGtk4
      ImportC ""
        gdk_keyval_to_unicode_(keyval) As "gdk_keyval_to_unicode"
      EndImport
      
      ; GTK4 can't send an event to another widget: do what the editor does with a typed key (the list has the focus)
      ;
      Procedure AutoComplete_GtkForwardKey(*Event.GdkEventKey)
        Protected Char
        If *Event\type = #IDE_GDK_KEY_PRESS And *ActiveSource
          Select *Event\keyval
            Case $FF08 ; backspace
              SendEditorMessage(#SCI_DELETEBACK)
              ProcedureReturn
              
            Case $FFFF ; delete
              SendEditorMessage(#SCI_CLEAR)
              ProcedureReturn
              
            Case $FF0D, $FF8D ; return, numpad enter: like ScintillaShortcutHandler(), the autocomplete closes on the new line
              AutoComplete_Close()
              SendEditorMessage(#SCI_BEGINUNDOACTION)
              SendEditorMessage(#SCI_NEWLINE)
              SendEditorMessage(#SCI_ENDUNDOACTION)
              ProcedureReturn
              
            Case $FF50 ; home
              AutoComplete_Close()
              SendEditorMessage(#SCI_VCHOME)
              ProcedureReturn
              
            Case $FF57 ; end
              AutoComplete_Close()
              SendEditorMessage(#SCI_LINEEND)
              ProcedureReturn
          EndSelect
          
          If *Event\state & (#GDK_CONTROL_MASK | #GDK_MOD1_MASK) = 0
            Char = gdk_keyval_to_unicode_(*Event\keyval)
            If Char >= 32
              SendEditorMessage(#SCI_REPLACESEL, 0, ToUTF8(Chr(Char)))
              
              ; Same as the #SCN_CHARADDED handling, which isn't sent for an inserted text
              *ActiveSource\ModifiedSinceUpdate = 1
              If Char = '\'
                AutoComplete_Close()
              Else
                AutoComplete_WordUpdate()
              EndIf
            EndIf
          EndIf
        EndIf
      EndProcedure
    CompilerEndIf
    
    ProcedureC AutoComplete_GtkTabHandler(*Widget, *Event.GdkEventKey, user_data)
      Protected Accelerators, Key, NbEntriesFound
    
    
      If AutoCompleteWindowOpen
        CompilerIf #CompileLinuxGtk4
          ; The window shortcuts are in a GtkShortcutController, which gets the keys before this handler
          
        CompilerElse
        Accelerators = g_object_get_data_(gtk_widget_get_toplevel_(*Widget), "pb_accelerators")
        If Accelerators
          
          Key = *Event\keyval
          
          ; The TAB shortcut willn't be processed correctly, so catch it here
          ;
          If Key = $FF09 And KeyboardShortcuts(#MENU_AutoComplete_OK) = #PB_Shortcut_Tab
            AutoComplete_Insert()
            ProcedureReturn 1
          EndIf
          
          If *Event\type = #IDE_GDK_KEY_PRESS
            
            ; gtk_accel_groups_activate_() works as well for our case, but it's not sure than the shortcut is
            ; really in our accelerator list, so check it. Note the '& $F' for the query, without which it fails
            ;
            If gtk_accel_group_query_(Accelerators, Key, *Event\state & $F, @NbEntriesFound)
              ProcedureReturn gtk_accel_groups_activate_(gtk_widget_get_toplevel_(*Widget), Key, *Event\state)
            EndIf
            
          EndIf
        EndIf
        CompilerEndIf
        
        ; close autocomplete on PGUP/DOWN, LEFT and RIGHT
        If *Event\keyval = #GDK_Prior Or *Event\keyval = #GDK_Next Or *Event\keyval = #GDK_Left Or *Event\keyval = #GDK_Right
          AutoComplete_Close()
          
        ElseIf *Event\keyval <> $FF52  And *Event\keyval <> $FF54
          CompilerIf #CompileLinuxGtk4
            AutoComplete_GtkForwardKey(*Event)
          CompilerElse
            gtk_widget_event_(GadgetID(*ActiveSource\EditorGadget), *Event)  ; pass on any events except for up/down to the editor
          CompilerEndIf
          ProcedureReturn 1
          
        EndIf
      EndIf
      
      ProcedureReturn 0
    EndProcedure
  CompilerEndIf
  
  CompilerIf #CompileLinuxQt
    ProcedureC AutoComplete_QtEventFilter(*Event)
      Protected Type, Key
      
      If AutoCompleteWindowOpen
        Type = QT_EventType(*Event)
        If Type = 9 ; QEvent::FocusOut
          AutoComplete_Close()
          ProcedureReturn 1 ; event handled
          
        ElseIf Type = 6 Or Type = 7 ; QEvent::KeyPress or QEvent::KeyRelease
          Key = QT_EventKey(*Event)
          ; Close on PGUP/DOWN, LEFT and RIGHT
          If Key = $01000016 Or Key = $01000017 Or Key = $01000014 Or Key = $01000012
            AutoComplete_Close()
            ProcedureReturn 1 ; event handled
            
          ; Normal gadget handling for up and down
          ElseIf Key = $01000013 Or Key = $01000015
            ProcedureReturn 0
            
          ; Tab shortcut does not work with the forwarding trick below
;           ElseIf Type = 6 And Key = $01000001 And KeyboardShortcuts(#MENU_AutoComplete_OK) = #PB_Shortcut_Tab
;             AutoComplete_Insert()
;             ProcedureReturn 1
            
          ; Send all other keys to the editor
          Else
            QT_SendEvent(GadgetID(*ActiveSource\EditorGadget), *Event)
            ProcedureReturn 1 ; event handled
            
          EndIf
        EndIf
      EndIf
        
      ProcedureReturn 0 ; do default event handling
    EndProcedure
  CompilerEndIf
  
  Procedure AutoComplete_SetFocusCallback()
    
    CompilerIf #CompileLinuxGtk
      ; set the tab handler for the gadget
      ;
      GtkSignalConnect(GadgetID(#GADGET_AutoComplete_List), "key-press-event", @AutoComplete_GtkTabHandler(), 0)
      GtkSignalConnect(GadgetID(#GADGET_AutoComplete_List), "key-release-event", @AutoComplete_GtkTabHandler(), 0)
      
      ; set up a callback to close the autocomplete window if the user selects some other window
      ;
      GtkSignalConnect(WindowID(#WINDOW_AutoComplete), "focus-out-event", @AutoComplete_GtkFocusSignal(), ElapsedMilliseconds())
      
    CompilerElse
      
      ; For both key and focus events
      QT_SetEventFilter(GadgetID(#GADGET_AutoComplete_List), @AutoComplete_QtEventFilter())
      
    CompilerEndIf
      
  EndProcedure
  
  
  Procedure AutoComplete_AdjustWindowSize(MaxWidth, MaxHeight)
  EndProcedure
  
  
  Procedure ToolsPanel_ApplyColors(Gadget)
    
    ; Disable ToolsPanel colors for Linux, because of the background
    ; color bug of GtkTreeView based gadgets that we have no fix for so far.
    ; Better no color than this ugly color change.
    ;
    ; NOTE: This bug seems to be gone, all is working OK in ubuntu 11.04 and PB v4.70
    
    If Gadget = propgrid
      grid_SetGadgetColor(Gadget, #Grid_Color_Background, ToolsPanelBackColor)
      grid_SetGadgetColor(Gadget, #Grid_Color_CheckboxBackground, ToolsPanelBackColor)
      grid_SetDefaultStyle(Gadget,P_FontGrid, #P_FontGridSize, ToolsPanelFrontColor)
      
    Else
      If ToolsPanelUseColors
        SetGadgetColor(Gadget, #PB_Gadget_FrontColor, ToolsPanelFrontColor)
        SetGadgetColor(Gadget, #PB_Gadget_BackColor, ToolsPanelBackColor)
      EndIf
      
      If ToolsPanelFontID <> #PB_Default
        SetGadgetFont(Gadget, ToolsPanelFontID)
      EndIf
    EndIf
  EndProcedure
  
  Procedure IsScreenReaderActive()
    ProcedureReturn #False
  EndProcedure
  
CompilerEndIf

CompilerIf #CompileLinuxGtk2

  ; No help tool on GTK2 (see PureBasic.pb): F1 opens the online documentation in the browser
  ;
  Procedure DisplayHelp(CurrentWord$)
    Protected Url$, HelpDirectory$
    
    Url$ = "https://www." + LCase(#ProductName$) + ".com/documentation/" ; www.spiderbasic.com for SpiderBasic

    If CurrentWord$ <> ""
      If CheckPureBasicKeyWords(CurrentWord$) <> ""
        Url$ + LCase(CheckPureBasicKeyWords(CurrentWord$)) + ".html"
      Else
        ForceDefaultCompiler()
        If CompilerReady
          CompilerWrite("HELPDIRECTORY"+Chr(9)+CurrentWord$)
          HelpDirectory$ = CompilerRead()
          If HelpDirectory$ <> "" And HelpDirectory$ <> "UNKNOWN" And HelpDirectory$ <> "API"
            Url$ + LCase(HelpDirectory$ + "/" + CurrentWord$) + ".html"
          EndIf
        EndIf
      EndIf
    EndIf

    OpenWebBrowser(Url$)
  EndProcedure

CompilerEndIf
