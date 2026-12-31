; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------


; Current width of the tools panel (same formula as ToolsPanel_Hide)
;
Procedure GetToolsPanelWidth()
  If ToolsPanelSide = 0
    ProcedureReturn GadgetWidth(#GADGET_ToolsSplitter) - GetGadgetState(#GADGET_ToolsSplitter)
  Else
    ProcedureReturn GetGadgetState(#GADGET_ToolsSplitter)
  EndIf
EndProcedure

; Set the width of the tools panel (same formula as ToolsPanel_Show)
; Returns #True if the splitter moved: the current tool and the source container are then resized
; by the splitter event (or here on OS X, where SetGadgetState() sends no splitter event)
;
Procedure SetToolsPanelWidth(Width)
  Protected OldState = GetGadgetState(#GADGET_ToolsSplitter)
  
  If ToolsPanelSide = 0
    SetGadgetState(#GADGET_ToolsSplitter, GadgetWidth(#GADGET_ToolsSplitter) - Width)
  Else
    SetGadgetState(#GADGET_ToolsSplitter, Width)
  EndIf
  
  If GetGadgetState(#GADGET_ToolsSplitter) = OldState
    ProcedureReturn #False ; no change (same width, or clamped by the splitter)
  EndIf
  
  CompilerIf #CompileMac
    If ToolsPanelVisible And CurrentTool
      CurrentTool\ResizeHandler(GetPanelWidth(#GADGET_ToolsPanel), GetPanelHeight(#GADGET_ToolsPanel))
    EndIf
    If ErrorLogVisible = 0
      UpdateSourceContainer()
    EndIf
  CompilerEndIf
  
  ProcedureReturn #True
EndProcedure

; Store the current panel width in the displayed tool (call BEFORE CurrentTool changes)
;
Procedure RememberToolWidth()
  Protected *Tool.ToolsPanelEntry = CurrentTool
  Protected Width
  If *Tool And ToolsPanelWidthsReady And ToolsPanelMode And ToolsPanelVisible
    Width = GetToolsPanelWidth()
    If Width >= #ToolsPanel_MinStoredWidth
      *Tool\PanelWidth = Width
    EndIf
  EndIf
EndProcedure

; Apply the stored width of the displayed tool (CurrentTool).
; No stored width: use the panel width from the preferences (ToolsPanelWidth).
; Returns #True if the panel width changed (see SetToolsPanelWidth()): the tool is then already resized.
;
Procedure ApplyToolWidth()
  Protected *Tool.ToolsPanelEntry = CurrentTool
  If *Tool And ToolsPanelWidthsReady And ToolsPanelMode And ToolsPanelVisible
    If *Tool\PanelWidth > 0
      ProcedureReturn SetToolsPanelWidth(*Tool\PanelWidth)
    Else
      ProcedureReturn SetToolsPanelWidth(ToolsPanelWidth)
    EndIf
  EndIf
  ProcedureReturn #False
EndProcedure

; PanelOnly: only select the tool if it is in the tools panel (no separate window, and an auto-hidden panel stays hidden)
;
Procedure ActivateTool(Name$, PanelOnly = #False)
  Protected Opened, *PanelToolData.ToolsPanelEntry, Flags, Title$, WindowWidth, WindowHeight, Window
  Protected Tool.ToolsPanelInterface, Height
  
  Opened = 0
  
  If *HiddenPanelTool And *HiddenPanelTool\ToolID$ = Name$
    ProcedureReturn ; it's in the tools panel, but there is nothing to show for now
  EndIf
  
  If ToolsPanelMode
    ; try the tools in the panel first
    ;
    ForEach UsedPanelTools()
      *PanelToolData.ToolsPanelEntry = UsedPanelTools()
      If *PanelToolData\ToolID$ = Name$
        ; Only switch if it's not already the displayed tool, as the resize can force a full redraw of the tool
        If CurrentTool <> UsedPanelTools() Or GetGadgetState(#GADGET_ToolsPanel) <> ListIndex(UsedPanelTools())
          RememberToolWidth() ; width of the tool we leave (CurrentTool is still the old one)
          SetGadgetState(#GADGET_ToolsPanel, ListIndex(UsedPanelTools()))
          CurrentTool = UsedPanelTools()
          If ApplyToolWidth() = #False ; else the tool is resized by the splitter event
            CurrentTool\ResizeHandler(GetPanelWidth(#GADGET_ToolsPanel), GetPanelHeight(#GADGET_ToolsPanel))
          EndIf
        EndIf
        Opened = 1
        Break
      EndIf
    Next UsedPanelTools()
    
    If Opened And PanelOnly = #False And ToolsPanelAutoHide And ToolsPanelVisible = 0
      If ToolsPanelHideDelay < 2500
        ToolsPanelHideTime.q = ElapsedMilliseconds() + 2500 ; stay open for at least 2.5 seconds!
      Else
        ToolsPanelHideTime.q = ElapsedMilliseconds() + ToolsPanelHideDelay
      EndIf
      ToolsPanel_Show()
    EndIf
  EndIf
  
  If Opened = 0 And PanelOnly = #False
    
    ; now try the rest and open in external window
    ;
    ForEach AvailablePanelTools()
      If AvailablePanelTools()\ToolID$ = Name$
        If AvailablePanelTools()\IsSeparateWindow
          HideWindow(AvailablePanelTools()\ToolWindowID, #False) ; the window is only hidden when closed
          SetWindowForeground(AvailablePanelTools()\ToolWindowID) ; also activates it (not possible on Wayland, see LinuxExtensions.pb)
        Else
          
          ; Created invisible, and shown once the tool is created and resized, to avoid displaying it while being built
          Flags = #PB_Window_SystemMenu|#PB_Window_SizeGadget|#PB_Window_MinimizeGadget|#PB_Window_MaximizeGadget|#PB_Window_Invisible
          If AvailablePanelTools()\ToolWindowX = 0
            Flags | #PB_Window_ScreenCentered
          EndIf
          
          If AvailablePanelTools()\ExternalPlugin
            Title$ = AvailablePanelTools()\PanelTitle$
          Else
            Title$ = Language("ToolsPanel", AvailablePanelTools()\PanelTitle$)
          EndIf
          
          WindowWidth = AvailablePanelTools()\ToolWindowWidth
          If WindowWidth < AvailablePanelTools()\ToolMinWindowWidth
            WindowWidth = AvailablePanelTools()\ToolMinWindowWidth
          EndIf
          
          WindowHeight = AvailablePanelTools()\ToolWindowHeight
          If WindowHeight < AvailablePanelTools()\ToolMinWindowHeight
            WindowHeight = AvailablePanelTools()\ToolMinWindowHeight
          EndIf
          
          Window = OpenWindow(#PB_Any, AvailablePanelTools()\ToolWindowX, AvailablePanelTools()\ToolWindowY, WindowWidth, WindowHeight, Title$, Flags)
          If Window
            EnsureWindowOnDesktop(Window)
            WindowBounds(Window, AvailablePanelTools()\ToolMinWindowWidth, AvailablePanelTools()\ToolMinWindowHeight, #PB_Ignore, #PB_Ignore)
            
            AvailablePanelTools()\IsSeparateWindow = 1
            AvailablePanelTools()\ToolWindowID = Window
            Tool.ToolsPanelInterface = @AvailablePanelTools()
            Tool\CreateFunction()
            
            If #DEFAULT_CanWindowStayOnTop
              ;               CompilerIf #CompileWindows
              ;                 AvailablePanelTools()\ToolStayOnTop = CheckBoxGadget(#PB_Any, 5, WindowHeight(Window)-23, WindowWidth(Window)-10, 23, Language("Misc","StayOnTop"))
              ;               CompilerElse
              ;                 AvailablePanelTools()\ToolStayOnTop = CheckBoxGadget(#PB_Any, 5, WindowHeight(Window)-25, WindowWidth(Window)-10, 25, Language("Misc","StayOnTop"))
              ;               CompilerEndIf
              AvailablePanelTools()\ToolStayOnTop = CheckBoxGadget(#PB_Any, 5, WindowHeight(Window)-25, WindowWidth(Window)-10, 25, Language("Misc","StayOnTop"))
              Height = GetRequiredHeight(AvailablePanelTools()\ToolStayOnTop)
              ResizeGadget(AvailablePanelTools()\ToolStayOnTop, 5, WindowHeight(Window)-Height-5, WindowWidth(Window)-10, Height)
              SetGadgetState(AvailablePanelTools()\ToolStayOnTop, AvailablePanelTools()\IsToolStayOnTop)
              SetWindowStayOnTop(Window, AvailablePanelTools()\IsToolStayOnTop, #True)
              Tool\ResizeHandler(WindowWidth(Window), WindowHeight(Window)-Height-5)
            Else
              Tool\ResizeHandler(WindowWidth(Window), WindowHeight(Window))
            EndIf

            HideWindow(Window, #False)
          EndIf
        EndIf
        
        Break
      EndIf
    Next AvailablePanelTools()
    
  EndIf
  
EndProcedure

; Creates the "hidden panel" image. This procedure is used on OSX, and as fallback for the other os
;
Procedure ToolsPanel_CreateFake_Default()
  
  CatchImage(#IMAGE_ToolsPanelRight, ?Image_ToolsPanelRight)
  CatchImage(#IMAGE_ToolsPanelLeft, ?Image_ToolsPanelLeft)
  
  If ToolsPanelSide = 0
    ImageGadget(#GADGET_ToolsPanelFake, 0, 0, 0, 0, ImageID(#IMAGE_ToolsPanelRight))
  Else
    ImageGadget(#GADGET_ToolsPanelFake, 0, 0, 0, 0, ImageID(#IMAGE_ToolsPanelLeft))
  EndIf
  ToolsPanelHiddenWidth = 16
  
EndProcedure


; Special Windows procedure for the vertical.
; Does not work on XP, so windows still needs the default fallback
;
CompilerIf #CompileWindows
  Global FakeToolsPanelProc
  
  ; Draws the vertical tabs with the dark theme, as Windows has no dark tab control
  ;
  Procedure ToolsPanel_DrawFakeDark(hWnd)
    Protected Paint.PAINTSTRUCT, hDC, Client.RECT, Item.RECT, Index, Selected, Brush, FrameBrush, SelectedBrush, Angle, x, y
    Protected LogFont.LOGFONT, Font, OldFont, TabItem.TC_ITEM, Text$, Size.SIZE
    
    hDC = BeginPaint_(hWnd, @Paint)
    If hDC
      Brush         = CreateSolidBrush_(RGB(32, 32, 32)) ; same colors as SetTabBarThemeColors()
      SelectedBrush = CreateSolidBrush_(RGB(60, 60, 60))
      FrameBrush    = CreateSolidBrush_(RGB(85, 85, 85))
      
      GetClientRect_(hWnd, @Client)
      FillRect_(hDC, @Client, Brush)
      
      ; same font as the control, turned like its tabs: from top to bottom on the right side, from bottom to top on the left one
      If ToolsPanelSide = 0
        Angle = 2700
      Else
        Angle = 900
      EndIf
      GetObject_(SendMessage_(hWnd, #WM_GETFONT, 0, 0), SizeOf(LOGFONT), @LogFont)
      LogFont\lfEscapement  = Angle
      LogFont\lfOrientation = Angle
      Font    = CreateFontIndirect_(@LogFont)
      OldFont = SelectObject_(hDC, Font)
      SetBkMode_(hDC, #TRANSPARENT)
      SetTextColor_(hDC, RGB(235, 235, 235))
      
      Selected = SendMessage_(hWnd, #TCM_GETCURSEL, 0, 0)
      For Index = 0 To SendMessage_(hWnd, #TCM_GETITEMCOUNT, 0, 0) - 1
        SendMessage_(hWnd, #TCM_GETITEMRECT, Index, @Item)
        If Index = Selected
          FillRect_(hDC, @Item, SelectedBrush)
        EndIf
        FrameRect_(hDC, @Item, FrameBrush)
        
        Text$ = Space(256)
        TabItem\mask       = #TCIF_TEXT
        TabItem\pszText    = @Text$
        TabItem\cchTextMax = 256
        SendMessage_(hWnd, #TCM_GETITEM, Index, @TabItem)
        Text$ = PeekS(TabItem\pszText)
        
        GetTextExtentPoint32_(hDC, @Text$, Len(Text$), @Size)
        If ToolsPanelSide = 0 ; the text goes down from its top right corner
          x = (Item\left + Item\right + Size\cy) / 2
          y = (Item\top + Item\bottom - Size\cx) / 2
        Else                  ; the text goes up from its bottom left corner
          x = (Item\left + Item\right - Size\cy) / 2
          y = (Item\top + Item\bottom + Size\cx) / 2
        EndIf
        TextOut_(hDC, x, y, @Text$, Len(Text$))
      Next Index
      
      SelectObject_(hDC, OldFont)
      DeleteObject_(Font)
      DeleteObject_(Brush)
      DeleteObject_(SelectedBrush)
      DeleteObject_(FrameBrush)
      EndPaint_(hWnd, @Paint)
    EndIf
  EndProcedure
  
  Procedure ToolsPanel_FakeCallback(hWnd, Message, wParam, lParam)
    If ActiveColorSet = #COLORSET_Dark
      Select Message
        Case #WM_ERASEBKGND
          ProcedureReturn #True ; all is drawn in #WM_PAINT
          
        Case #WM_PAINT
          ToolsPanel_DrawFakeDark(hWnd)
          ProcedureReturn 0
      EndSelect
    EndIf
    
    ProcedureReturn CallWindowProc_(FakeToolsPanelProc, hWnd, Message, wParam, lParam)
  EndProcedure
  
  Procedure ToolsPanel_CreateFake_Windows()
    Protected style, *ToolData.ToolsPanelEntry, Text$, panelitem.TC_ITEM
    Static Font ; loaded once, as the panel is created again when a project is opened or closed
    
    #TCS_VERTICAL = $80
    #TCS_RIGHT = $2
    
    ; on windows we have a special replacement for the hidden panel (= vertical tab)
    ; which does not work on XP.
    ; Intrestingly, this works ok on vista (though the gadget is displayed without skins there)
    If OSVersion() <> #PB_OS_Windows_XP
      
      ; this frees the old fake panel created below as well, as it is its child.
      ;
      ContainerGadget(#GADGET_ToolsPanelFake, 0, 0, 0, 0)
      CloseGadgetList()
      
      If ToolsPanelSide = 0
        style = #TCS_RIGHT
      Else
        style = 0
      EndIf
      
      
      FakeToolsPanelID = CreateWindowEx_(0, "SysTabControl32", "", #WS_VISIBLE|#WS_OVERLAPPED|#WS_CHILD|#WS_CLIPSIBLINGS|#TCS_MULTILINE|#TCS_VERTICAL|style, 0, 0, 0, 0, GadgetID(#GADGET_ToolsPanelFake), 0, GetModuleHandle_(#Null$) , 0)
      If FakeToolsPanelID
        FakeToolsPanelProc = SetWindowLongPtr_(FakeToolsPanelID, #GWL_WNDPROC, @ToolsPanel_FakeCallback())
        
        ; we use MS Sans serif for the vertical panel, as any other try to modify the
        ; system default font looks ugly.
        ; all this will not be done on XP anyway (were there is another default font)
        ;
        If Font = 0
          Font = LoadFont(#PB_Any, "MS Sans Serif", 10, #PB_Font_HighQuality)
        EndIf
        SendMessage_(FakeToolsPanelID, #WM_SETFONT, FontID(Font), 0)
        
        ForEach UsedPanelTools()
          *ToolData.ToolsPanelEntry = UsedPanelTools()
          If *ToolData\ExternalPlugin
            Text$ = *ToolData\PanelTitle$
          Else
            Text$ = Language("ToolsPanel", *ToolData\PanelTitle$)
          EndIf
          
          panelitem.TC_ITEM\mask = #TCIF_TEXT
          panelitem\pszText = @Text$
          SendMessage_(FakeToolsPanelID, #TCM_INSERTITEM, ListIndex(UsedPanelTools()), @panelitem)
          
        Next UsedPanelTools()
        
      EndIf
      
      ToolsPanelHiddenWidth = 25 ; width of the vertical panel
    Else
      ; use the fallback procedure on XP
      ToolsPanel_CreateFake_Default()
      
    EndIf
    
  EndProcedure
CompilerEndIf

; Special linux procedure for the vertical panel
;
CompilerIf #CompileLinuxGtk
  
  CompilerIf #CompileLinuxGtk4 = 0
    ImportC ""
      gtk_label_set_angle_(*Label.GtkWidget, angle.d) As "gtk_label_set_angle" ; Gtk 2.6+
    EndImport
  CompilerEndIf
  
  Procedure ToolsPanel_CreateFake_Linux(IsUpdate)
    Protected *ToolData.ToolsPanelEntry, *LabelContainer.GtkWidget, *Children, *Label.GtkWidget
    
    PanelGadget(#GADGET_ToolsPanelFake, 0, 0, 0, 0)
    
    ; If the gadget is visible (toolspanel update), then we get the same warning as mentioned below
    ; So just hide it (this is done after creation anyway, so it does not hurt)
    If IsUpdate
      HideGadget(#GADGET_ToolsPanelFake, 1)
    EndIf
    
    ForEach UsedPanelTools()
      *ToolData.ToolsPanelEntry = UsedPanelTools()
      If *ToolData\ExternalPlugin
        AddGadgetItem(#GADGET_ToolsPanelFake, -1, *ToolData\PanelTitle$)
      Else
        AddGadgetItem(#GADGET_ToolsPanelFake, -1, Language("ToolsPanel", *ToolData\PanelTitle$))
      EndIf
      
      ; set the needed orientation for the tab label
      ; Note that the actual label is now inside a container (because of image support)
      ; GTK4 has no rotated labels anymore (a CSS transform doesn't change the layout size): the text stays horizontal
      ;
      CompilerIf #CompileLinuxGtk4 = 0
      *LabelContainer.GtkWidget = gtk_notebook_get_tab_label_(GadgetID(#GADGET_ToolsPanelFake), gtk_notebook_get_nth_page_(GadgetID(#GADGET_ToolsPanelFake), ListIndex(UsedPanelTools())))
      *Children = gtk_container_get_children_(*LabelContainer)
      *Label.GtkWidget = g_list_nth_data_(*Children, 1) ; label is the second child (image slot is always present)
      g_list_free_(*Children)                           ; free this list
      
      If ToolsPanelSide = 0
        gtk_label_set_angle_(*Label, 270)
      Else
        gtk_label_set_angle_(*Label, 90)
      EndIf
      CompilerEndIf
    Next UsedPanelTools()
    
    CloseGadgetList()
    
    ; make it vertical
    ;
    If ToolsPanelSide = 0
      gtk_notebook_set_tab_pos_(GadgetID(#GADGET_ToolsPanelFake), #GTK_POS_RIGHT)
    Else
      gtk_notebook_set_tab_pos_(GadgetID(#GADGET_ToolsPanelFake), #GTK_POS_LEFT)
    EndIf
    
    ; Note: ToolsPanelHiddenWidth cannot be set here, as the window is not shown
    ;  yet, and there is no way to calculate the tab height. This variable is set
    ;  in the main source when the PanelTabHeight is calculated as well.
    ;
    ; Note: We have to set this to a high enough value for the startup, else we get
    ;  a gtk warning by some theme engine (CRITICAL **: clearlooks_style_draw_box_gap: assertion `width >= -1' failed)
    ;  The real value is set later in PureBasic.pb
    ;
    If IsUpdate = #False
      ToolsPanelHiddenWidth = 50
    EndIf
        
  EndProcedure
CompilerEndIf


; create the gadget that represents the "hidden" panel
;
Procedure ToolsPanel_CreateFake(IsUpdate)
  CompilerSelect #PB_Compiler_OS
    CompilerCase #PB_OS_Windows: ToolsPanel_CreateFake_Windows()
    CompilerCase #PB_OS_Linux
      CompilerIf #CompileLinuxGtk
        ToolsPanel_CreateFake_Linux(IsUpdate)
      CompilerElse
        ToolsPanel_CreateFake_Default()
      CompilerEndIf
    CompilerCase #PB_OS_MacOS:   ToolsPanel_CreateFake_Default() ; use same as windows fallback
  CompilerEndSelect
  
  HideGadget(#GADGET_ToolsPanelFake, 1)
EndProcedure

CompilerIf #CompileLinuxGtk
  ; The vertical tabs of the hidden panel can need more width than the horizontal tab height (GTK3),
  ; else they are pushed outside of the window and their labels can't be seen.
  ; The panel must be displayed (GTK4 gives no size for a hidden widget). Also called when its tabs
  ; have changed (project tab), as the startup value may come from a panel without tabs.
  ;
  Procedure ToolsPanel_UpdateHiddenWidth()
    Protected FakePanelSize.GtkRequisition
    
    If GadgetType(#GADGET_ToolsPanelFake) = #PB_GadgetType_Panel
      CompilerIf #CompileLinuxGtk4
        gtk_widget_get_preferred_size_(GadgetID(#GADGET_ToolsPanelFake), @FakePanelSize, #Null)
      CompilerElse
        gtk_widget_size_request_(GadgetID(#GADGET_ToolsPanelFake), @FakePanelSize)
      CompilerEndIf
      ToolsPanelHiddenWidth = Max(ToolsPanelHiddenWidth, FakePanelSize\width)
    EndIf
    ToolsPanelHiddenWidthPending = #False
  EndProcedure
CompilerEndIf


Procedure ToolsPanel_Create(IsUpdate)
  Protected *ToolData.ToolsPanelEntry, PanelTool.ToolsPanelInterface
  
  UseGadgetList(WindowID(#WINDOW_Main))
  
  ToolsPanel_CreateFake(IsUpdate)
  
  If ToolsPanelMode
    
    If IsGadget(#GADGET_ToolsPanel) ; we do not destroy the gadget anymore
      OpenGadgetList(#GADGET_ToolsPanel)
    Else
      PanelGadget(#GADGET_ToolsPanel, 0, 0, 0, 0)
    EndIf
    
    ForEach UsedPanelTools()
      *ToolData.ToolsPanelEntry = UsedPanelTools()
      
      If *ToolData\ExternalPlugin
        AddGadgetItem(#GADGET_ToolsPanel, -1, *ToolData\PanelTitle$)
      Else
        AddGadgetItem(#GADGET_ToolsPanel, -1, Language("ToolsPanel", *ToolData\PanelTitle$))
      EndIf
      PanelTool.ToolsPanelInterface = UsedPanelTools()
      PanelTool\CreateFunction()
    Next UsedPanelTools()
    
    FirstElement(UsedPanelTools())  ; set the current tool.. very important!
    CurrentTool = UsedPanelTools()
    
    CloseGadgetList()
    
    CompilerIf #CompileWindows
      SetWindowLongPtr_(GadgetID(#GADGET_ToolsPanel), #GWL_STYLE, GetWindowLongPtr_(GadgetID(#GADGET_ToolsPanel), #GWL_STYLE) | #TCS_MULTILINE)
    CompilerEndIf
    
  Else
    If IsGadget(#GADGET_ToolsPanel) = 0
      PanelGadget(#GADGET_ToolsPanel, 0, 0, 0, 0) ; still create the gadget if we do not need a panel
      CloseGadgetList()
    EndIf
    HideGadget(#GADGET_ToolsPanel, 1)
    CurrentTool = 0 ; no tool is displayed anymore
    
  EndIf
  
  If *HiddenPanelTool And HiddenPanelToolIndex = 0
    *HiddenPanelToolNext = CurrentTool ; it would be the displayed tool
  EndIf
  
EndProcedure

; The project tool is only displayed while a project is open. When there is none, it's removed from UsedPanelTools(), as
; this list has the same items as the panel. The preferences use ToolsPanel_GetAllTools(), so it stays in them.

Procedure ToolsPanel_HideProjectTool()
  Protected *ToolData.ToolsPanelEntry
  
  *HiddenPanelTool = 0
  
  If IsProject = 0
    ForEach UsedPanelTools()
      *ToolData = UsedPanelTools()
      If *ToolData\ToolID$ = "ProjectPanel"
        *HiddenPanelTool     = *ToolData
        HiddenPanelToolIndex = ListIndex(UsedPanelTools())
        *HiddenPanelToolNext = -1 ; it wasn't displayed
        DeleteElement(UsedPanelTools())
        Break
      EndIf
    Next UsedPanelTools()
  EndIf
EndProcedure

; Adds the hidden project tool to the list, at its place (the new element is the current one)
;
Procedure ToolsPanel_InsertHiddenTool(List Tools.i())
  If SelectElement(Tools(), HiddenPanelToolIndex)
    InsertElement(Tools())
  Else
    LastElement(Tools())
    AddElement(Tools())
  EndIf
  Tools() = *HiddenPanelTool
EndProcedure

Procedure ToolsPanel_GetAllTools(List Tools.i())
  CopyList(UsedPanelTools(), Tools())
  
  If *HiddenPanelTool
    ToolsPanel_InsertHiddenTool(Tools())
  EndIf
EndProcedure

; Displays the tool selected in UsedPanelTools()
;
Procedure ToolsPanel_SelectTool()
  RememberToolWidth() ; width of the tool we leave (CurrentTool is still the old one)
  CurrentTool = UsedPanelTools()
  SetGadgetState(#GADGET_ToolsPanel, ListIndex(UsedPanelTools()))
  If ApplyToolWidth() = #False ; else the tool is resized by the splitter event
    CurrentTool\ResizeHandler(GetPanelWidth(#GADGET_ToolsPanel), GetPanelHeight(#GADGET_ToolsPanel))
  EndIf
EndProcedure

; A project has been opened or closed (does nothing if the project tool is already in the right state). Only this tool is
; created or destroyed, as ToolsPanel_Update() would destroy the WebView, so the running program of the SpiderBasic IDE.
;
Procedure ToolsPanel_UpdateProjectTool()
  Protected *ToolData.ToolsPanelEntry, Tool.ToolsPanelInterface, *Displayed, OldGadgetList, IsDisplayed
  
  If IsGadget(#GADGET_ToolsPanel) = 0 Or Bool(IsProject) = Bool(*HiddenPanelTool = 0)
    ProcedureReturn
  EndIf
  
  *Displayed = CurrentTool
  
  If IsProject
    *ToolData = *HiddenPanelTool
    Tool      = *HiddenPanelTool
    ToolsPanel_InsertHiddenTool(UsedPanelTools())
    *HiddenPanelTool = 0
    
    ; display it if it was when it has been hidden, and another tool has not been selected since
    IsDisplayed = Bool(*Displayed = *HiddenPanelToolNext)
    
    OldGadgetList = UseGadgetList(WindowID(#WINDOW_Main))
    OpenGadgetList(#GADGET_ToolsPanel)
    AddGadgetItem(#GADGET_ToolsPanel, ListIndex(UsedPanelTools()), Language("ToolsPanel", *ToolData\PanelTitle$))
    Tool\CreateFunction()
    CloseGadgetList()
    UseGadgetList(OldGadgetList)
    
    If ToolsPanelMode = 0 ; it's the only tool: the panel wasn't displayed
      ToolsPanelMode = 1
      HideGadget(#GADGET_ToolsPanel, 0)
      If ToolsPanelAutoHide = 0
        ToolsPanel_Show()
      EndIf
    EndIf
    
    If IsDisplayed
      *Displayed = *ToolData
    EndIf
    
  Else
    ToolsPanel_HideProjectTool()
    If *HiddenPanelTool = 0 ; it's not in the tools panel
      ProcedureReturn
    EndIf
    
    If *Displayed = *HiddenPanelTool
      RememberToolWidth()
      CurrentTool = 0
      *Displayed  = 0
      If SelectElement(UsedPanelTools(), HiddenPanelToolIndex) Or LastElement(UsedPanelTools())
        *Displayed = UsedPanelTools()
      EndIf
      *HiddenPanelToolNext = *Displayed
    EndIf
    
    Tool = *HiddenPanelTool
    Tool\DestroyFunction()
    RemoveGadgetItem(#GADGET_ToolsPanel, HiddenPanelToolIndex)
    
    If ListSize(UsedPanelTools()) = 0
      ToolsPanelMode = 0
      ToolsPanel_Hide()
    EndIf
  EndIf
  
  ; Always needed, as RemoveGadgetItem() selects the first item on Windows
  ForEach UsedPanelTools()
    If UsedPanelTools() = *Displayed
      ToolsPanel_SelectTool()
      Break
    EndIf
  Next UsedPanelTools()
  
  ; The panel displayed while the tools panel is hidden has the same items
  OldGadgetList = UseGadgetList(WindowID(#WINDOW_Main))
  ToolsPanel_CreateFake(#True)
  UseGadgetList(OldGadgetList)
  ToolsPanelHiddenWidthPending = #True
  If ToolsPanelMode And ToolsPanelVisible = 0
    ToolsPanel_Hide() ; selects the displayed tool in it
    HideGadget(#GADGET_ToolsPanelFake, 0)
    CompilerIf #CompileLinuxGtk
      ToolsPanel_UpdateHiddenWidth()
    CompilerEndIf
  EndIf
  ResizeMainWindow()
EndProcedure

Procedure ToolsPanel_Update()
  Protected *ToolData.ToolsPanelEntry, PanelTool.ToolsPanelInterface, Tool.ToolsPanelInterface
  Protected Window, OldSide, DummyGadget, FirstGadget, SecondGadget
  
  ; because you can also change the order of items in the ToolsPanel completely,
  ; we destroy the whole ToolsPanel and recreate it.
  ;
  RememberToolWidth() ; keep the width of the tool shown before the update
  
  ForEach UsedPanelTools()
    *ToolData.ToolsPanelEntry = UsedPanelTools()
    If *ToolData\NeedDestroyFunction
      PanelTool.ToolsPanelInterface = UsedPanelTools()
      PanelTool\DestroyFunction()
    EndIf
  Next UsedPanelTools()
  
  ClearList(UsedPanelTools())
  
  If IsGadget(#GADGET_ToolsPanel)
    ClearGadgetItems(#GADGET_ToolsPanel) ; no more freegadget
  EndIf
  
  ; Close any tools in external tool windows to avoid any conflicts
  ;
  ForEach AvailablePanelTools()
    If AvailablePanelTools()\IsSeparateWindow
      If AvailablePanelTools()\NeedDestroyFunction
        Tool.ToolsPanelInterface = @AvailablePanelTools()
        Tool\DestroyFunction()
      EndIf
      
      If MemorizeWindow And IsWindowMinimized(AvailablePanelTools()\ToolWindowID) = 0 And IsWindowMaximized(AvailablePanelTools()\ToolWindowID) = 0
        Window = AvailablePanelTools()\ToolWindowID
        AvailablePanelTools()\ToolWindowX     = WindowX(Window)
        AvailablePanelTools()\ToolWindowY      = WindowY(Window)
        AvailablePanelTools()\ToolWindowWidth  = WindowWidth(Window)
        AvailablePanelTools()\ToolWindowHeight = WindowHeight(Window)
      EndIf
      CloseWindow(AvailablePanelTools()\ToolWindowID)
      AvailablePanelTools()\ToolWindowID = -1
      AvailablePanelTools()\IsSeparateWindow = 0
    EndIf
  Next AvailablePanelTools()
  
  ; copy the NewUsedPanelTools() to the UsedPanelTools()
  ;
  ForEach NewUsedPanelTools()
    AddElement(UsedPanelTools())
    UsedPanelTools() = NewUsedPanelTools()
  Next NewUsedPanelTools()
  
  ToolsPanel_HideProjectTool()
  
  If ListSize(UsedPanelTools()) > 0
    ToolsPanelMode = 1
  Else
    ToolsPanelMode = 0
  EndIf
  
  ; now re-create the whole thing
  ;
  ToolsPanel_Create(#True)
  
  ; Swap the gadgets in the splitter if the Toolspanelside changed.
  ; we need to check which is the toolspanel, as ToolsPanelSide is already updated,
  ; we cannot use that one to know where the panel is now :)
  ;
  If GadgetType(GetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_FirstGadget)) = #PB_GadgetType_Panel
    OldSide = 1
  Else
    OldSide = 0
  EndIf
  
  If OldSide <> ToolsPanelSide
    ; create a dummy gadget for the swap
    DummyGadget = ContainerGadget(#PB_Any, 0, 0, 0, 0)
    CloseGadgetList()
    
    FirstGadget  = GetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_FirstGadget)
    SecondGadget = GetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_SecondGadget)
    
    SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_FirstGadget, DummyGadget)
    SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_SecondGadget, FirstGadget)
    SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_FirstGadget, SecondGadget)
    
    ; reverse the sizes as well
    SetGadgetState(#GADGET_ToolsSplitter, GadgetWidth(#GADGET_ToolsSplitter)-GetGadgetState(#GADGET_ToolsSplitter))
    
    FreeGadget(DummyGadget)
  EndIf
  
  ApplyToolWidth() ; CurrentTool is the first tool of the new list: its own width, else the preferences one
  
  If ToolsPanelVisible = 0
    HideGadget(#GADGET_ToolsPanelFake, 0)
  EndIf
  
  If ToolsPanelAutoHide Or  ToolsPanelMode = 0 ; hide the panel if we do not need it
    ToolsPanel_Hide()
  ElseIf ToolsPanelMode
    ToolsPanel_Show()
  EndIf
  
  ; Resize the currently displayed tool
  ;
  If ToolsPanelVisible And CurrentTool
    CurrentTool\ResizeHandler(GetPanelWidth(#GADGET_ToolsPanel), GetPanelHeight(#GADGET_ToolsPanel))
  EndIf
EndProcedure

; Returns #True if the gadget is the tools panel, or is somewhere in it
;
Procedure IsToolsPanelGadget(Gadget)
  Protected Panel, Child, Result
  
  If Gadget = #GADGET_ToolsPanel
    ProcedureReturn #True
  EndIf
  
  If IsGadget(Gadget)
    Panel = GadgetID(#GADGET_ToolsPanel)
    Child = GadgetID(Gadget)
    
    CompilerIf #CompileWindows
      Result = IsChild_(Panel, Child)
    CompilerElseIf #CompileMac
      Result = CocoaMessage(0, Child, "isDescendantOf:", Panel) & $FF ; BOOL
    CompilerElseIf #CompileLinuxQt
      Result = QT_IsAncestorOf(Panel, Child)
    CompilerElse
      Result = gtk_widget_is_ancestor_(Child, Panel)
    CompilerEndIf
  EndIf
  
  ProcedureReturn Bool(Result)
EndProcedure

; Returns #True if the user is in a text field of the tools panel (filter of the procedure browser, etc.)
; Not for the other gadgets: a click on a tab or in a list would keep the panel open
;
Procedure IsToolsPanelTextFieldActive()
  Protected Gadget
  
  If GetActiveWindow() = #WINDOW_Main
    Gadget = GetActiveGadget()
    If IsGadget(Gadget) And GadgetType(Gadget) = #PB_GadgetType_String
      ProcedureReturn IsToolsPanelGadget(Gadget)
    EndIf
  EndIf
  
  ProcedureReturn #False
EndProcedure

; checks the autohide state of the ToolsPanel.
; If ToolsPanelAutoHide is set, the OS specific Event code must ensure that
; this is called either on any mouse movement or in a timer interval
; to ensure correct updates of this
;
Procedure ToolsPanel_CheckAutoHide()
  Protected MouseX, Offset, PanelWidth
  
  If ToolsPanelAutoHide And ToolsPanelMode
    MouseX = WindowMouseX(#WINDOW_Main)
    
    If MouseX <> -1 And WindowMouseY(#WINDOW_Main) <> -1 ; do nothing if mouse is outside of the window
      
      If ToolsPanelSide = 0 ; right side
        Offset = EditorWindowWidth - MouseX
      Else
        Offset = MouseX
      EndIf
      PanelWidth = GetToolsPanelWidth() ; not ToolsPanelWidth, which keeps the preferences width
      
      ;Debug "Width: " + Str(PanelWidth) + ", X: "+Str(Offset)
      
      If ToolsPanelVisible And Offset > PanelWidth + 40
        If IsToolsPanelTextFieldActive() ; the rest of the text would be typed in the source code
          ToolsPanelHideTime = 0
          ProcedureReturn
        EndIf
        
        If ToolsPanelHideTime = 0 ; first time the panel was left
          ToolsPanelHideTime.q = ElapsedMilliseconds() + ToolsPanelHideDelay
        EndIf
        
        ; checked right away, so a delay of 0 hides the panel immediately (https://www.purebasic.fr/english/viewtopic.php?t=60053)
        If ToolsPanelHideTime <= ElapsedMilliseconds() ; the hide timeout has passed
          ToolsPanel_Hide()
          ToolsPanelHideTime = 0
        EndIf
        
      ElseIf ToolsPanelVisible = 0 And Offset < ToolsPanelHiddenWidth
        ToolsPanel_Show()
        ToolsPanelHideTime = 0
        
      EndIf
      
    EndIf
    
  EndIf
EndProcedure

Procedure ToolsPanel_Hide()
  Protected State, ActiveGadget
  
  CompilerIf #CompileWindows
    If FakeToolsPanelID
      SendMessage_(FakeToolsPanelID, #TCM_SETCURSEL, GetGadgetState(#GADGET_ToolsPanel), 0)
    EndIf
  CompilerEndIf
  
  CompilerIf #CompileLinuxGtk
    If GadgetType(#GADGET_ToolsPanelFake) = #PB_GadgetType_Panel ; check if we used the vertical panel
      SetGadgetState(#GADGET_ToolsPanelFake, GetGadgetState(#GADGET_ToolsPanel))
    EndIf
  CompilerEndIf
  
  If ToolsPanelVisible ; no check for ToolsPanelMode here, as we call this to hide the panel when ToolsPanelMode = 0
    RememberToolWidth()
    ActiveGadget = GetActiveGadget() ; before the reparenting, which removes the focus on macOS
    If ErrorLogVisible
      State = GetGadgetState(#GADGET_LogSplitter) ; somehow the reparenting makes the slider jump in the second splitter on linux, so only reset it after ResizeWindow()
    EndIf
    
    CompilerIf #CompileWindows
      ; Temporarily disable painting to avoid flickering while reparenting.
      SendMessage_(WindowID(#WINDOW_Main), #WM_SETREDRAW, #False, 0)
    CompilerEndIf
    
    If ToolsPanelSide = 0
      ToolsPanelWidth_Hidden = GadgetWidth(#GADGET_ToolsSplitter) - GetGadgetState(#GADGET_ToolsSplitter)
      SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_FirstGadget, #GADGET_ToolsDummy)
    Else
      ToolsPanelWidth_Hidden = GetGadgetState(#GADGET_ToolsSplitter)
      SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_SecondGadget, #GADGET_ToolsDummy)
    EndIf
    
    ToolsPanelVisible = 0
    HideGadget(#GADGET_ToolsPanelFake, 0)
    CompilerIf #CompileLinuxGtk
      If ToolsPanelHiddenWidthPending
        ToolsPanel_UpdateHiddenWidth()
      EndIf
    CompilerEndIf
    ResizeMainWindow()
    CompilerIf #CompileWindows
      ; Restore painting to have updated visuals reflected.
      SendMessage_(WindowID(#WINDOW_Main), #WM_SETREDRAW, #True, 0)
    CompilerEndIf
    HideGadget(#GADGET_ToolsSplitter, 1)
    
    If ErrorLogVisible
      SetGadgetState(#GADGET_LogSplitter, State)
    EndIf
    
    ; The focus is lost when its gadget changes its parent (macOS): put it back. If it was in the hidden panel, the editor gets it
    ; https://www.purebasic.fr/english/viewtopic.php?t=88458
    If GetActiveWindow() = #WINDOW_Main
      If IsGadget(ActiveGadget) = 0 Or IsToolsPanelGadget(ActiveGadget)
        ActivateMainWindow()
      ElseIf GetActiveGadget() <> ActiveGadget ; the editor, the error log, the filter of the project...
        SetActiveGadget(ActiveGadget)
      EndIf
    EndIf
  EndIf
  
EndProcedure

Procedure ToolsPanel_Show()
  Protected State, OldGadget
  
  If ToolsPanelVisible = 0 And ToolsPanelMode
    If ErrorLogVisible
      State = GetGadgetState(#GADGET_LogSplitter) ; somehow the reparenting makes the slider jump in the second splitter on linux, so only reset it after ResizeWindow()
      OldGadget = #GADGET_LogSplitter
    Else
      OldGadget = #GADGET_SourceContainer
    EndIf
    
    HideGadget(#GADGET_ToolsSplitter, 0)
    
    If ToolsPanelSide = 0
      SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_FirstGadget, OldGadget)
    Else
      SetGadgetAttribute(#GADGET_ToolsSplitter, #PB_Splitter_SecondGadget, OldGadget)
    EndIf
    
    ToolsPanelVisible = 1
    HideGadget(#GADGET_ToolsPanelFake, 1)
    ResizeMainWindow()
    
    ; apply the old state again.
    If ToolsPanelSide = 0
      SetGadgetState(#GADGET_ToolsSplitter, GadgetWidth(#GADGET_ToolsSplitter)-ToolsPanelWidth_Hidden)
    Else
      SetGadgetState(#GADGET_ToolsSplitter, ToolsPanelWidth_Hidden)
    EndIf
    ApplyToolWidth() ; width of the displayed tool, if it has one
    
    If ErrorLogVisible
      SetGadgetState(#GADGET_LogSplitter, State)
    EndIf
  EndIf
  
EndProcedure

DataSection
  
  Image_ToolsPanelRight:
    IncludeBinary "data/ToolsPanelRight.png"
  
  Image_ToolsPanelLeft:
    IncludeBinary "data/ToolsPanelLeft.png"
  
EndDataSection