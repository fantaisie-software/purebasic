; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

;windows only
CompilerIf #CompileWindows
  
  ; The GUID parameters are passed by value: as a pointer on x64, in two registers on ARM64 and on the stack on x86
  Interface IDE_IAccPropServices Extends IUnknown
    SetPropValue()
    SetPropServer()
    ClearProps()
    SetHwndProp()
    CompilerSelect #PB_Compiler_Processor
      CompilerCase #PB_Processor_x64
        SetHwndPropStr(hwnd, idObject.l, idChild.l, *idProp, str.s)
      CompilerCase #PB_Processor_Arm64
        SetHwndPropStr(hwnd, idObject.l, idChild.l, idProp1.q, idProp2.q, str.s)
      CompilerDefault
        SetHwndPropStr(hwnd, idObject.l, idChild.l, idProp1.l, idProp2.l, idProp3.l, idProp4.l, str.s)
    CompilerEndSelect
  EndInterface
  
  ; Gives a name to a gadget without a visible label, for the screen readers
  ; (https://www.purebasic.fr/english/viewtopic.php?t=86374)
  ;
  Procedure SetGadgetAccessibleName(Gadget, Name$)
    Static *Services.IDE_IAccPropServices, Initialized
    Protected Dim Window(2), i
    Protected *PropID = ?PROPID_ACC_NAME ; for the object -4 (OBJID_CLIENT)
    
    If Initialized = 0
      Initialized = 1
      CoInitialize_(0)
      CoCreateInstance_(?CLSID_AccPropServices, 0, #CLSCTX_INPROC_SERVER, ?IID_IAccPropServices, @*Services)
    EndIf
    
    If *Services
      Window(0) = GadgetID(Gadget)
      If GadgetType(Gadget) = #PB_GadgetType_ExplorerCombo ; the focus is in one of its children
        Window(1) = SendMessage_(GadgetID(Gadget), #CBEM_GETCOMBOCONTROL, 0, 0)
        Window(2) = SendMessage_(GadgetID(Gadget), #CBEM_GETEDITCONTROL, 0, 0)
      EndIf
      
      For i = 0 To 2
        If Window(i)
          CompilerSelect #PB_Compiler_Processor
            CompilerCase #PB_Processor_x64
              *Services\SetHwndPropStr(Window(i), -4, 0, *PropID, Name$)
            CompilerCase #PB_Processor_Arm64
              *Services\SetHwndPropStr(Window(i), -4, 0, PeekQ(*PropID), PeekQ(*PropID+8), Name$)
            CompilerDefault
              *Services\SetHwndPropStr(Window(i), -4, 0, PeekL(*PropID), PeekL(*PropID+4), PeekL(*PropID+8), PeekL(*PropID+12), Name$)
          CompilerEndSelect
        EndIf
      Next i
    EndIf
    
    DataSection
      CLSID_AccPropServices: ; {B5F8350B-0548-48B1-A6EE-88BD00B4A5E7}
      Data.l $B5F8350B
      Data.w $0548, $48B1
      Data.b $A6, $EE, $88, $BD, $00, $B4, $A5, $E7
      IID_IAccPropServices:  ; {6E26E776-04F0-495D-80E4-3330352E3169}
      Data.l $6E26E776
      Data.w $04F0, $495D
      Data.b $80, $E4, $33, $30, $35, $2E, $31, $69
      PROPID_ACC_NAME:       ; {608D3DF8-8128-4AA7-A428-F55E49267291}
      Data.l $608D3DF8
      Data.w $8128, $4AA7
      Data.b $A4, $28, $F5, $5E, $49, $26, $72, $91
    EndDataSection
  EndProcedure
  
  
  Procedure ShowWindowMaximized(Window)
    
    ShowWindow_(WindowID(Window), #SW_MAXIMIZE)
    
  EndProcedure
  
  Procedure IsWindowMaximized(Window)
    
    ProcedureReturn IsZoomed_(WindowID(Window))
    
  EndProcedure
  
  Procedure IsWindowMinimized(Window)
    
    ProcedureReturn IsIconic_(WindowID(Window))
    
  EndProcedure
  
  Procedure SetWindowForeground(Window)
    
    If GetWindowLongPtr_(WindowID(Window), #GWL_STYLE) & #WS_MINIMIZE
      ShowWindow_(WindowID(Window), #SW_RESTORE)
    EndIf
    
    BringWindowToTop_(WindowID(Window))
    SetForegroundWindow_(WindowID(Window))
    
    SetActiveWindow(Window)
    
  EndProcedure
  
  Procedure SetWindowForeground_NoActivate(Window)
    
    SetWindowPos_(WindowID(Window), #HWND_TOP, 0,0,0,0, #SWP_NOACTIVATE|#SWP_NOMOVE|#SWP_NOOWNERZORDER|#SWP_NOSIZE)
    
  EndProcedure
  
  ; windows only, force window to the foreground
  ;
  ; NOTE: This function is dangerous and can cause the IDE to hang.
  ;   Use this only when there is no other option.
  ;   (currently used only by AddTools.pb and by the Commiunication.pb in the Debugger)
  ;
  Procedure SetWindowForeground_Real(Window)
    Protected hWnd, foregroundThreadID, ourThreadID
    
    hWnd = WindowID(Window)
    
    If GetWindowLongPtr_(hWnd, #GWL_STYLE) & #WS_MINIMIZE
      ShowWindow_(hWnd, #SW_RESTORE)
    EndIf
    
    ; Check To see If we are the foreground thread
    
    foregroundThreadID = GetWindowThreadProcessId_(GetForegroundWindow_(), 0)
    ourThreadID = GetCurrentThreadId_()
    ; If not, attach our thread's 'input' to the foreground thread's
    
    If (foregroundThreadID <> ourThreadID)
      AttachThreadInput_(foregroundThreadID, ourThreadID, #True);
    EndIf
    
    ; Bring our window To the foreground
    SetForegroundWindow_(hWnd)
    
    ; If we attached our thread, detach it now
    If (foregroundThreadID <> ourThreadID)
      AttachThreadInput_(foregroundThreadID, ourThreadID, #False)
    EndIf
    
    ; Needed to redraw the frame, as the window is activated but the frame stay in inactive color (at least on XP)
    RedrawWindow_(hWnd, #Null, #Null, #RDW_FRAME | #RDW_INVALIDATE)
    
  EndProcedure
  
  Global LastForegroundPID.l ; the last program which had the focus, without the taskbar
  
  Procedure IsTaskbar(hWnd)
    Protected Class$ = Space(64)
    
    GetClassName_(hWnd, @Class$, 64)
    ProcedureReturn Bool(Class$ = "Shell_TrayWnd" Or Class$ = "Shell_SecondaryTrayWnd")
  EndProcedure
  
  Procedure ForegroundEventCallback(hHook, Event.l, hWnd, idObject.l, idChild.l, ThreadID.l, Time.l)
    Protected WindowPID.l
    
    If hWnd And IsTaskbar(hWnd) = 0
      GetWindowThreadProcessId_(hWnd, @WindowPID)
      If WindowPID
        LastForegroundPID = WindowPID
      EndIf
    EndIf
  EndProcedure
  
  ; Remember which program has the focus, for IsProgramForeground(). To call before the program is started
  ;
  Procedure TrackForegroundProgram()
    Static hHook
    
    If hHook = 0
      hHook = SetWinEventHook_(3, 3, 0, @ForegroundEventCallback(), 0, 0, 0) ; EVENT_SYSTEM_FOREGROUND, WINEVENT_OUTOFCONTEXT. Removed by Windows when the IDE quits
    EndIf
  EndProcedure
  
  ; Returns #True if the given program has the focus, or if it just lost it to the taskbar because its window was closed
  ;
  Procedure IsProgramForeground(ProgramPID)
    Protected hWnd, WindowPID.l
    
    hWnd = GetForegroundWindow_()
    If hWnd And IsTaskbar(hWnd) = 0
      GetWindowThreadProcessId_(hWnd, @WindowPID)
      ProcedureReturn Bool(WindowPID = ProgramPID)
    EndIf
    
    ; The user can also be using the taskbar while the program ends in the background
    ProcedureReturn Bool(LastForegroundPID = ProgramPID)
  EndProcedure
  
  ; Returns #True if a program started by the given one is running
  ;
  Procedure HasChildProgram(ProgramPID)
    Protected hSnapshot, Process.PROCESSENTRY32, Found, Result = #False
    
    hSnapshot = CreateToolhelp32Snapshot_(#TH32CS_SNAPPROCESS, 0)
    If hSnapshot <> #INVALID_HANDLE_VALUE
      Process\dwSize = SizeOf(PROCESSENTRY32)
      Found = Process32First_(hSnapshot, @Process)
      
      While Found And Result = #False
        If Process\th32ParentProcessID = ProgramPID
          ; Started by Windows for a console or a WebViewGadget(), they can still be there just after the end of the program
          Select LCase(PeekS(@Process\szExeFile))
            Case "conhost.exe", "msedgewebview2.exe"
            Default
              Result = #True
          EndSelect
        EndIf
        
        Found = Process32Next_(hSnapshot, @Process)
      Wend
      
      CloseHandle_(hSnapshot)
    EndIf
    
    ProcedureReturn Result
  EndProcedure
  
  Procedure SetWindowStayOnTop(Window, StayOnTop, IsTool = #False)
    
    If StayOnTop
      SetWindowPos_(WindowID(Window), #HWND_TOPMOST , 0, 0, 0, 0, #SWP_NOSIZE |#SWP_NOMOVE)
    Else
      SetWindowPos_(WindowID(Window), #HWND_NOTOPMOST , 0, 0, 0, 0, #SWP_NOSIZE |#SWP_NOMOVE)
    EndIf
    
  EndProcedure
  
  
  Procedure GetPanelWidth(Gadget)
    ;   tc.TC_ITEM\mask = #TCIF_PARAM
    ;   If SendMessage_(GadgetID(Gadget), #TCM_GETITEM, GetGadgetState(Gadget), @tc)
    ;     GetClientRect_(tc\lParam, rect.RECT)
    ;     ProcedureReturn rect\right
    ;   EndIf
    ProcedureReturn GetGadgetAttribute(Gadget, #PB_Panel_ItemWidth)
  EndProcedure
  
  Procedure GetPanelHeight(Gadget)
    ;   tc.TC_ITEM\mask = #TCIF_PARAM
    ;   If SendMessage_(GadgetID(Gadget), #TCM_GETITEM, GetGadgetState(Gadget), @tc)
    ;     GetClientRect_(tc\lParam, rect.RECT)
    ;     ProcedureReturn rect\bottom
    ;   EndIf
    ProcedureReturn GetGadgetAttribute(Gadget, #PB_Panel_ItemHeight)
  EndProcedure
  
  
  Procedure SelectComboBoxText(Gadget)
    
    SendMessage_(GadgetID(Gadget), #EM_SETSEL, 0, -1)
    SetFocus_(GadgetID(Gadget))
    
  EndProcedure
  
  Procedure RedrawGadget(Gadget)
    RedrawWindow_(GadgetID(Gadget), 0, 0, #RDW_INVALIDATE)
  EndProcedure
  
  
  Procedure GetButtonBackgroundColor()
    ProcedureReturn GetSysColor_(#COLOR_BTNFACE)
  EndProcedure
  
  Procedure StartFlickerFix(Window)
    ; LockWindowUpdate() seems to be better for us than #WM_SETREDRAW: it does weird things on Windows 8 (try with 100 recent file list, the main IDE flicker when loading a new file)
    LockWindowUpdate_(WindowID(Window))
  EndProcedure
  
  Procedure StopFlickerFix(Window, DoRedraw)
    LockWindowUpdate_(#Null)
  EndProcedure
  
  Procedure StartGadgetFlickerFix(Gadget)
    SendMessage_(GadgetID(Gadget), #WM_SETREDRAW, #False, 0)
  EndProcedure
  
  Procedure StopGadgetFlickerFix(Gadget)
    SendMessage_(GadgetID(Gadget), #WM_SETREDRAW, #True, 0)
    InvalidateRect_(GadgetID(Gadget), #Null, #True)
  EndProcedure
  
  
  Structure AdditionalStreamInfo_2 ; _2 to not collide with the richedit one! (in case richedit is used)
    Action.i                       ; 0=streamin 1=streamout
    Buffer.i
    Length.i
  EndStructure
  
  Procedure RichEdit_StreamCallback_2(*StreamInfo.AdditionalStreamInfo_2, *Buffer, BufferLength.l, *Result.LONG)
    Protected Result
    
    Result = 0
    
    If *StreamInfo\Action = 0  ; stream in
      
      If BufferLength < *StreamInfo\Length
        CopyMemory(*StreamInfo\Buffer, *Buffer, BufferLength)
        
        *StreamInfo\Buffer + BufferLength
        *StreamInfo\Length - BufferLength
        *Result\l = BufferLength
        
      Else
        CopyMemory(*StreamInfo\Buffer, *Buffer, *StreamInfo\Length)
        
        *Result\l = *StreamInfo\Length
        *StreamInfo\Length = 0
        
      EndIf
      
    Else  ; stream out
      
      If BufferLength < *StreamInfo\Length
        CopyMemory(*Buffer, *StreamInfo\Buffer, BufferLength)
        
        *StreamInfo\Buffer + BufferLength
        *StreamInfo\Length - BufferLength
        *Result\l = BufferLength
        
      Else
        CopyMemory(*Buffer, *StreamInfo\Buffer, *StreamInfo\Length)
        
        *Result\l = *StreamInfo\Length
        *StreamInfo\Length = 0
        
      EndIf
      
    EndIf
    
    ProcedureReturn Result
  EndProcedure
  
  #HDF_BITMAP_ON_RIGHT = $1000
  #HDI_IMAGE           = $0020
  
  #HDF_SORTUP   = $0400 ; WinXP+ with skins only, but that's enough
  #HDF_SORTDOWN = $0200
  
  Procedure SetSortArrow_NoTheme(Gadget, Column, Direction)
    Protected y, x, Pixel
    Static UpImage, DownImage
    
    If UpImage = 0
      UpImage   = CreateImage(#PB_Any, 10, 10)
      DownImage = CreateImage(#PB_Any, 10, 10)
      
      If StartDrawing(ImageOutput(DownImage))
        Box(0, 0, 10, 10, GetSysColor_(#COLOR_BTNFACE))
        Restore SortArrowImage
        For y = 0 To 9
          For x = 0 To 9
            Read.b Pixel
            If Pixel
              Plot(x, y, $000000)
            EndIf
          Next x
        Next y
        StopDrawing()
      EndIf
      
      If StartDrawing(ImageOutput(UpImage))
        Box(0, 0, 10, 10, GetSysColor_(#COLOR_BTNFACE))
        Restore SortArrowImage
        For y = 9 To 0 Step -1
          For x = 0 To 9
            Read.b Pixel
            If Pixel
              Plot(x, y, $000000)
            EndIf
          Next x
        Next y
        StopDrawing()
      EndIf
      
    EndIf
    
    Protected item.HD_ITEM, Header, Columns, Text$, i
    
    Header = SendMessage_(GadgetID(Gadget), #LVM_GETHEADER, 0, 0)
    If Header
      Columns = SendMessage_(Header, #HDM_GETITEMCOUNT, 0, 0)
      
      For i = 0 To Columns-1
        Text$ = GetGadgetItemText(Gadget, -1, i)
        
        If Column = i
          item\mask       = #HDI_BITMAP | #HDI_FORMAT | #HDI_TEXT
          item\fmt        = #HDF_BITMAP | #HDF_BITMAP_ON_RIGHT | #HDF_STRING
          item\pszText    = @Text$
          item\cchTextMax = Len(Text$)
          
          If Direction = 1
            item\hbm = ImageID(UpImage)
          Else
            item\hbm = ImageID(DownImage)
          EndIf
        Else
          item\mask       = #HDI_FORMAT | #HDI_TEXT
          item\fmt        = #HDF_STRING
          item\pszText    = @Text$
          item\cchTextMax = Len(Text$)
          item\hbm        = 0
        EndIf
        
        SendMessage_(Header, #HDM_SETITEM, i, @item)
      Next i
    EndIf
  EndProcedure
  
  DataSection
    
    SortArrowImage:
    Data.b 0,0,0,0,0,0,0,0,0,0
    Data.b 0,0,0,0,0,0,0,0,0,0
    Data.b 0,0,0,0,0,0,0,0,0,0
    Data.b 1,1,1,1,1,1,1,1,1,1
    Data.b 0,1,1,1,1,1,1,1,1,0
    Data.b 0,0,1,1,1,1,1,1,0,0
    Data.b 0,0,0,1,1,1,1,0,0,0
    Data.b 0,0,0,0,1,1,0,0,0,0
    Data.b 0,0,0,0,0,0,0,0,0,0
    Data.b 0,0,0,0,0,0,0,0,0,0
    
  EndDataSection
  
  Procedure SetSortArrow_Theme(Gadget, Column, Direction)
    Protected Header, Columns, item.HD_ITEM, i
    
    Header = SendMessage_(GadgetID(Gadget), #LVM_GETHEADER, 0, 0)
    
    If Header
      Columns = SendMessage_(Header, #HDM_GETITEMCOUNT, 0, 0)
      item.HD_ITEM\mask = #HDI_FORMAT
      
      For i = 0 To Columns-1
        If Column = i
          If Direction = 1
            item\fmt = #HDF_LEFT|#HDF_STRING|#HDF_SORTUP
          Else
            item\fmt = #HDF_LEFT|#HDF_STRING|#HDF_SORTDOWN
          EndIf
        Else
          item\fmt = #HDF_LEFT|#HDF_STRING
        EndIf
        
        SendMessage_(Header, #HDM_SETITEM, i, @item)
      Next i
    EndIf
  EndProcedure
  
  CompilerIf #PB_Compiler_Backend = #PB_Backend_C
    Import ""
      PB_Gadget_IsThemed.l
    EndImport
  CompilerEndIf
    
  
  ; Windows only
  ;
  ; Column: -1 to reset
  ; Direction: 1=ascending, -1=descending
  ;
  Procedure SetSortArrow(Gadget, Column, Direction)
    Protected IsThemed
    
    ; PB_Gadget_GetCommonControlsVersion() is called by ListIconGadget, so this is ok
    ;
    CompilerIf #PB_Compiler_Backend = #PB_Backend_C
      IsThemed = PB_Gadget_IsThemed
    CompilerElseIf #PB_Compiler_Processor = #PB_Processor_x86
      !extrn _PB_Gadget_IsThemed
      !mov eax, [_PB_Gadget_IsThemed]
      !mov [p.v_IsThemed], eax
    CompilerElse
      !extrn PB_Gadget_IsThemed
      !mov rax, qword 0
      !mov eax, dword [PB_Gadget_IsThemed]
      !mov [p.v_IsThemed], rax
    CompilerEndIf
    
    If IsThemed
      SetSortArrow_Theme(Gadget, Column, Direction)
    Else
      SetSortArrow_NoTheme(Gadget, Column, Direction)
    EndIf
  EndProcedure
  
  Procedure ZeroMemory(*Buffer, Size)
    RtlZeroMemory_(*Buffer, Size)
  EndProcedure
  
  Procedure.s GetExplorerName()
    ProcedureReturn "Explorer"
  EndProcedure
  
  Procedure ShowExplorerDirectory(Directory$)
    ShellExecute_(#Null, @"explore", @Directory$, #Null, #Null, #SW_SHOWNORMAL)
  EndProcedure
  
  Procedure ShowExplorerFile(File$)
    RunProgram("explorer.exe", "/SELECT," + #DQUOTE$ + File$ + #DQUOTE$, "")
  EndProcedure
  
  Procedure ModifierKeyPressed(Key)
    Protected vKey
    
    Select Key
      Case #PB_Shortcut_Shift:   vKey = #VK_SHIFT
      Case #PB_Shortcut_Control: vKey = #VK_CONTROL
      Case #PB_Shortcut_Alt:     vKey = #VK_MENU
    EndSelect
    
    If GetAsyncKeyState_(vKey) & $8000
      ProcedureReturn #True
    Else
      ProcedureReturn #False
    EndIf
  EndProcedure
  
  Procedure OpenWebBrowser(Url$)
    ShellExecute_(#Null, @"open", @Url$, @"", @"", #SW_SHOWNORMAL)
  EndProcedure
  
  Procedure GetListViewScroll(Gadget)
    ProcedureReturn SendMessage_(GadgetID(Gadget), #LB_GETTOPINDEX, 0, 0)
  EndProcedure
  
  Procedure SetListViewScroll(Gadget, Position)
    SendMessage_(GadgetID(Gadget), #LB_SETTOPINDEX, Position, 0)
  EndProcedure
  
CompilerEndIf