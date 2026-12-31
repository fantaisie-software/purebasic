; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; this file should contain all linux specific extension
; functions that are "self contained" ie, do not need anything of the
; IDE, so they can be reused by the debugger and such
;

CompilerIf #CompileLinux

  ; ---------------------------------------------------
  ; Required XLib stuff:
  ; ---------------------------------------------------
  
  ImportC "-lX11" ; link with XLib even if no gui commands are used
    XOpenDisplay(display_name)
    XCloseDisplay(display)
    XInternAtom(display, name.p-ascii, only_if_exists)
    XFree(pdata)
    XDefaultRootWindow(display)
    XGetWindowProperty(display, w, property, long_offset, long_length, delete, req_type, actual_type_return, actual_format_return, nitems_return, bytes_after_return, prop_return)
    XGetWMName(display, w, text_prop_return)
  EndImport
  
  CompilerIf #CompileLinuxGtk4
    ImportC ""
      ; GTK4 functions (the gtk imports are the GTK3 ones)
      gtk_native_get_surface_(*Widget) As "gtk_native_get_surface"
      gtk_combo_box_get_child_(*ComboBox) As "gtk_combo_box_get_child"
      gtk_scrollable_get_vadjustment_(*Scrollable) As "gtk_scrollable_get_vadjustment"
      gtk_widget_get_color_(*Widget, *Color) As "gtk_widget_get_color" ; GTK 4.10
      gtk_widget_get_preferred_size_(*Widget, *Minimum, *Natural) As "gtk_widget_get_preferred_size"
      gtk_widget_get_first_child_(*Widget) As "gtk_widget_get_first_child"
      gtk_widget_get_next_sibling_(*Widget) As "gtk_widget_get_next_sibling"
      gtk_frame_get_child_(*Frame) As "gtk_frame_get_child"
      gtk_label_set_wrap_(*Label, Wrap) As "gtk_label_set_wrap"
      gdk_x11_display_get_type_() As "gdk_x11_display_get_type"
      g_type_check_instance_is_a_(*Instance, Type) As "g_type_check_instance_is_a"
      gdk_x11_display_get_xdisplay_(*Display) As "gdk_x11_display_get_xdisplay"
      gdk_x11_surface_get_xid_(*Surface) As "gdk_x11_surface_get_xid"
      gtk_accessible_update_property_(*Accessible, Property.l, Value.p-utf8, EndMark.l) As "gtk_accessible_update_property"
      
      ; The GTK3 event signals ("key-press-event"...) emulated by the GtkBase library, with the GTK3 event structures
      PB_Gtk4_SignalConnect(*Instance, Signal.p-utf8, *Handler, *Data, Flags)
    EndImport
    
    ImportC "-lX11"
      XRaiseWindow(*Display, Window)
    EndImport
    
    ; Event types of the GTK3 event structures emulated by GtkBase: the GTK4 GdkEventType values, and its own ones for
    ; the events which don't exist anymore
    #IDE_GDK_KEY_PRESS     = 4    ; GTK4 GDK_KEY_PRESS
    #IDE_GDK_2BUTTON_PRESS = 1000 ; Gtk4Compat.h
  CompilerElseIf #CompileLinuxGtk
    ImportC ""
      gtk_widget_get_window_(window) As "gtk_widget_get_window" ; Gtk 2.14 or newer
      atk_object_set_name_(*Object, *Name) As "atk_object_set_name"
    EndImport
    
    #IDE_GDK_KEY_PRESS     = #GDK_KEY_PRESS
    #IDE_GDK_2BUTTON_PRESS = #GDK_2BUTTON_PRESS
  CompilerEndIf
  
  CompilerIf #CompileLinuxQt
    ImportC #BuildDirectory + "QtHelpers.a"
      Qt_ScrollEditorToBottom(*Widget)
      QT_CenterEditor(*Widget)
      QT_SelectComboBoxText(*Widget)
      QT_GetListViewScroll(*Widget)
      QT_SetListViewScroll(*Widget, Value)
      QT_WindowBackgroundColor(*Window)
      QT_GetViewPort(*Widget)
      QT_SetEventFilter(*Widget, *Handler)
      QT_SendEvent(*Widget, *Event)
      QT_EventType(*Event)
      QT_EventKey(*Event)
      QT_EventButton(*Event)
      QT_IsWayland()
      QT_IsAncestorOf(*Parent, *Widget)
    EndImport
  CompilerEndIf
  
  
  #Success = 0
  
  ; If there is no window manager that complies to the WM manager hints is present,
  ; the result is an empty string
  ;
  Procedure.s GetWindowManager()
    Protected Result$, xdisplay, _NET_SUPPORTING_WM_CHECK, _NET_WM_NAME, WINDOW_PROPERTY
    Protected UTF8_PROPERTY, resultdata, retbytes, retformat, retitems, rettype, child, resultdata2
    Protected resultstring
    
    Result$ = ""
    
    ; uses the default DISPLAY environment variable
    ; can also be a display string, needs to be ascii though!
    ;
    xdisplay = XOpenDisplay(#Null)
    
    If xdisplay
      
      _NET_SUPPORTING_WM_CHECK = XInternAtom(xdisplay, "_NET_SUPPORTING_WM_CHECK", #False)
      _NET_WM_NAME             = XInternAtom(xdisplay, "_NET_WM_NAME", #False)
      WINDOW_PROPERTY          = XInternAtom(xdisplay, "WINDOW", #False)
      UTF8_PROPERTY            = XInternAtom(xdisplay, "UTF8_STRING", #False)
      
      ; read the _NET_SUPPORTING_WM_CHECK from the X root window
      ;
      If XGetWindowProperty(xdisplay, XDefaultRootWindow(xdisplay), _NET_SUPPORTING_WM_CHECK, 0, 32, #False, WINDOW_PROPERTY, @rettype, @retformat, @retitems, @retbytes, @resultdata) = #Success And resultdata
        If rettype = WINDOW_PROPERTY And retformat = 32 And retitems >= 1
          child = PeekL(resultdata)
          
          ; the child must also have a _NET_SUPPORTING_WM_CHECK according to the specification
          ;
          If XGetWindowProperty(xdisplay, child, _NET_SUPPORTING_WM_CHECK, 0, 32, #False, WINDOW_PROPERTY, @rettype, @retformat, @retitems, @retbytes, @resultdata2) = #Success And resultdata2
            If rettype = WINDOW_PROPERTY And retformat = 32 And retitems >= 1 And PeekL(resultdata2) = child
              
              ; read the _NET_WM_NAME which stores the WM name for complying implementations
              ;
              If XGetWindowProperty(xdisplay, child, _NET_WM_NAME, 0, 6400, #False, UTF8_PROPERTY, @rettype, @retformat, @retitems, @retbytes, @resultstring) = #Success And resultstring
                If rettype = UTF8_PROPERTY And retformat = 8 And retitems >= 1
                  Result$ = PeekS(resultstring, -1, #PB_UTF8)
                EndIf
                XFree(resultstring)
              EndIf
              
            EndIf
            XFree(resultdata2)
          EndIf
          
        EndIf
        XFree(resultdata)
      EndIf
      
      XCloseDisplay(xdisplay) ; if we opened it, close it again!
    EndIf
    
    ProcedureReturn Result$
  EndProcedure
  
  CompilerIf #CompileLinuxGtk
    CompilerIf #CompileLinuxGtk4
      Structure Gtk4_RGBA ; GdkRGBA has float components in GTK4
        red.f
        green.f
        blue.f
        alpha.f
      EndStructure
      
      Procedure Gtk4_SetStyleColor(*Color.GdkColor, Red.d, Green.d, Blue.d)
        *Color\red   = Int(Red   * 65535)
        *Color\green = Int(Green * 65535)
        *Color\blue  = Int(Blue  * 65535)
      EndProcedure
    CompilerElseIf #CompileLinuxGtk3
      ImportC "" ; not in the API functions known by the compiler
        gtk_widget_get_style_context(*Widget)
        gtk_style_context_lookup_color(*Context, Name.p-utf8, *Color)
      EndImport
      
      Structure Gtk3_RGBA ; GdkRGBA has double components in GTK3
        red.d
        green.d
        blue.d
        alpha.d
      EndStructure
      
      Procedure Gtk3_SetStyleColor(*Color.GdkColor, Red.d, Green.d, Blue.d, Factor.d = 1.0)
        Red * Factor
        Green * Factor
        Blue * Factor
        If Red > 1   : Red = 1   : EndIf
        If Green > 1 : Green = 1 : EndIf
        If Blue > 1  : Blue = 1  : EndIf
        *Color\red   = Int(Red   * 65535)
        *Color\green = Int(Green * 65535)
        *Color\blue  = Int(Blue  * 65535)
      EndProcedure
    CompilerEndIf
    
    ; GTK3 updates the GtkStyle some time after a theme change (on #PB_Event_ThemeChanged it still has the colors of
    ; the previous theme), so the colors are read from the theme. Only the #GTK_STATE_NORMAL colors are set.
    ;
    ; GTK4 has no GtkStyle anymore and no way to get the theme background color: the text color tells if the theme is
    ; dark or light, and the background is the one of Adwaita. Only the #GTK_STATE_NORMAL colors are set.
    ;
    Procedure GetGtkStyle(*Widget)
      CompilerIf #CompileLinuxGtk4
        Static Style.GtkStyle
        Protected Fg.Gtk4_RGBA, Bg.d, Dark.d, Light.d
        
        gtk_widget_get_color_(*Widget, @Fg)
        If 0.299 * Fg\red + 0.587 * Fg\green + 0.114 * Fg\blue > 0.5 ; light text: dark theme
          Bg = 36 / 255   ; #242424
          Dark = Bg * 0.7
          Light = Bg + 0.15
        Else
          Bg = 250 / 255  ; #fafafa
          Dark = Bg * 0.7
          Light = 1.0
        EndIf
        
        Gtk4_SetStyleColor(@Style\fg[#GTK_STATE_NORMAL], Fg\red, Fg\green, Fg\blue)
        Gtk4_SetStyleColor(@Style\text[#GTK_STATE_NORMAL], Fg\red, Fg\green, Fg\blue)
        Gtk4_SetStyleColor(@Style\bg[#GTK_STATE_NORMAL], Bg, Bg, Bg)
        Gtk4_SetStyleColor(@Style\base[#GTK_STATE_NORMAL], Light, Light, Light)
        Gtk4_SetStyleColor(@Style\dark[#GTK_STATE_NORMAL], Dark, Dark, Dark)
        Gtk4_SetStyleColor(@Style\light[#GTK_STATE_NORMAL], Light, Light, Light)
        Gtk4_SetStyleColor(@Style\mid[#GTK_STATE_NORMAL], (Dark + Light) / 2, (Dark + Light) / 2, (Dark + Light) / 2)
        ProcedureReturn @Style
      CompilerElseIf #CompileLinuxGtk3
        Static Style.GtkStyle
        Protected Bg.Gtk3_RGBA, Fg.Gtk3_RGBA, Base.Gtk3_RGBA, Text.Gtk3_RGBA, *Context
        
        *Context = gtk_widget_get_style_context(*Widget)
        If gtk_style_context_lookup_color(*Context, "theme_bg_color", @Bg) = 0 Or
           gtk_style_context_lookup_color(*Context, "theme_fg_color", @Fg) = 0 Or
           gtk_style_context_lookup_color(*Context, "theme_base_color", @Base) = 0 Or
           gtk_style_context_lookup_color(*Context, "theme_text_color", @Text) = 0
          ProcedureReturn gtk_widget_get_style_(*Widget) ; a theme without these color names
        EndIf
        
        ; same shades as the ones of a GtkStyle
        Gtk3_SetStyleColor(@Style\fg[#GTK_STATE_NORMAL], Fg\red, Fg\green, Fg\blue)
        Gtk3_SetStyleColor(@Style\text[#GTK_STATE_NORMAL], Text\red, Text\green, Text\blue)
        Gtk3_SetStyleColor(@Style\bg[#GTK_STATE_NORMAL], Bg\red, Bg\green, Bg\blue)
        Gtk3_SetStyleColor(@Style\base[#GTK_STATE_NORMAL], Base\red, Base\green, Base\blue)
        Gtk3_SetStyleColor(@Style\dark[#GTK_STATE_NORMAL], Bg\red, Bg\green, Bg\blue, 0.7)
        Gtk3_SetStyleColor(@Style\light[#GTK_STATE_NORMAL], Bg\red, Bg\green, Bg\blue, 1.3)
        Style\mid[#GTK_STATE_NORMAL]\red   = (Style\dark[#GTK_STATE_NORMAL]\red   + Style\light[#GTK_STATE_NORMAL]\red)   / 2
        Style\mid[#GTK_STATE_NORMAL]\green = (Style\dark[#GTK_STATE_NORMAL]\green + Style\light[#GTK_STATE_NORMAL]\green) / 2
        Style\mid[#GTK_STATE_NORMAL]\blue  = (Style\dark[#GTK_STATE_NORMAL]\blue  + Style\light[#GTK_STATE_NORMAL]\blue)  / 2
        ProcedureReturn @Style
      CompilerElse
        ProcedureReturn gtk_widget_get_style_(*Widget)
      CompilerEndIf
    EndProcedure
    
    Procedure GtkCenterWindow(Window)
      CompilerIf #CompileLinuxGtk4
        ; No gtk_window_set_position() anymore (X11 only, the window can't be positioned on Wayland)
        If ExamineDesktops()
          ResizeWindow(Window, (DesktopUnscaledX(DesktopWidth(0)) - WindowWidth(Window, #PB_Window_FrameCoordinate)) / 2,
                               (DesktopUnscaledY(DesktopHeight(0)) - WindowHeight(Window, #PB_Window_FrameCoordinate)) / 2, #PB_Ignore, #PB_Ignore)
        EndIf
      CompilerElse
        gtk_window_set_position_(WindowID(Window), #GTK_WIN_POS_CENTER)
      CompilerEndIf
    EndProcedure
    
    Procedure GTKSignalConnect(*Widget, Signal$, Function, user_data)
      CompilerIf #CompileLinuxGtk4
        PB_Gtk4_SignalConnect(*Widget, Signal$, Function, user_data, 0)
      CompilerElse
        g_signal_connect_data_(*Widget, Signal$, Function, user_data, 0, 0)
      CompilerEndIf
    EndProcedure
  CompilerEndIf
  
  
  ; Gives a name to a gadget without a visible label, for the screen readers
  ; (https://www.purebasic.fr/english/viewtopic.php?t=86374)
  ;
  Procedure SetGadgetAccessibleName(Gadget, Name$)
    CompilerIf #CompileLinuxQt
      QtScript("gadget(" + Gadget + ").accessibleName = '" + ReplaceString(ReplaceString(Name$, "\", "\\"), "'", "\'") + "'")
      
    CompilerElseIf #CompileLinuxGtk4
      Protected *Entry
      
      gtk_accessible_update_property_(GadgetID(Gadget), 4, Name$, -1) ; GTK_ACCESSIBLE_PROPERTY_LABEL
      
      If GadgetType(Gadget) = #PB_GadgetType_ExplorerCombo ; the focus is in its entry
        *Entry = gtk_combo_box_get_child_(GadgetID(Gadget))
        If *Entry
          gtk_accessible_update_property_(*Entry, 4, Name$, -1)
        EndIf
      EndIf
      
    CompilerElse
      Protected *Name = UTF8(Name$), *Entry
      
      atk_object_set_name_(gtk_widget_get_accessible_(GadgetID(Gadget)), *Name)
      
      If GadgetType(Gadget) = #PB_GadgetType_ExplorerCombo ; the focus is in its entry
        *Entry = gtk_bin_get_child_(GadgetID(Gadget))
        If *Entry
          atk_object_set_name_(gtk_widget_get_accessible_(*Entry), *Name)
        EndIf
      EndIf
      
      FreeMemory(*Name)
    CompilerEndIf
  EndProcedure
  
  
  Procedure ShowWindowMaximized(Window)
    ; PB4 supports all this now (also gtk1)
    ;
    SetWindowState(Window, #PB_Window_Maximize)
    HideWindow(Window, 0)
  EndProcedure
  
  
  Procedure IsWindowMaximized(Window)
    If GetWindowState(Window) & #PB_Window_Maximize
      ProcedureReturn 1
    Else
      ProcedureReturn 0
    EndIf
  EndProcedure
  
  Procedure IsWindowMinimized(Window)
    
    If GetWindowState(Window) & #PB_Window_Minimize
      ProcedureReturn 1
    Else
      ProcedureReturn 0
    EndIf
    
  EndProcedure
  
  Procedure SetWindowForeground(Window)
    CompilerIf #CompileLinuxGtk4
      gtk_window_present_(WindowID(Window))
    CompilerElseIf #CompileLinuxGtk
      gdk_window_raise_(gtk_widget_get_window_(WindowID(Window)))
    CompilerElse
      If QT_IsWayland()
        ; Wayland doesn't allow to raise/activate a window, but a window shown again is put on top with the focus
        If GetActiveWindow() <> Window
          HideWindow(Window, #True)
          HideWindow(Window, #False)
        EndIf
        ProcedureReturn
      EndIf
      QtScript("window(" + Window + ").raise()")
    CompilerEndIf
    SetActiveWindow(Window)
  EndProcedure
  
  ; set window to the foreground without giving it the focus (and without a focus event!)
  Procedure SetWindowForeground_NoActivate(Window)
    CompilerIf #CompileLinuxGtk4
      ; GTK4 can't raise a window without activating it: X11 only
      Protected *Display = gtk_widget_get_display_(WindowID(Window)), *Surface = gtk_native_get_surface_(WindowID(Window))
      If *Surface And g_type_check_instance_is_a_(*Display, gdk_x11_display_get_type_())
        XRaiseWindow(gdk_x11_display_get_xdisplay_(*Display), gdk_x11_surface_get_xid_(*Surface))
      EndIf
    CompilerElseIf #CompileLinuxGtk
      gdk_window_raise_(gtk_widget_get_window_(WindowID(Window)))
    CompilerElse
      QtScript("window(" + Window + ").raise()")
    CompilerEndIf
  EndProcedure
  
  Procedure SetWindowStayOnTop(Window, StayOnTop, IsTool = #False)
    StickyWindow(Window, StayOnTop)
    
    CompilerIf #CompileLinuxGtk And #CompileLinuxGtk4 = 0
      ; Some window managers (labwc, used by Raspberry Pi OS) ignore the "above" state set by StickyWindow(). They
      ; keep a window above its parent, so a tool at least stays above the main window
      ; https://www.purebasic.fr/english/viewtopic.php?t=87639
      ;
      ; Not for the debugger windows: a window is minimized and raised with its parent, and they have to stay
      ; independent from the main window
      ;
      If IsTool And IsWindow(#WINDOW_Main)
        Protected *Screen = gtk_window_get_screen_(WindowID(Window))
        
        If gdk_x11_screen_supports_net_wm_hint_(*Screen, gdk_atom_intern_("_NET_WM_STATE_ABOVE", #False)) = #False
          If StayOnTop
            gtk_window_set_transient_for_(WindowID(Window), WindowID(#WINDOW_Main))
            
          ElseIf gtk_window_get_transient_for_(WindowID(Window)) = WindowID(#WINDOW_Main)
            gtk_window_set_transient_for_(WindowID(Window), #Null)
            
            ; wlroots (used by labwc) ignores a parent which is just removed: the root window replaces it. Only done
            ; there, as others can handle it as a parent for all the windows of the program
            ;
            If gtk_widget_get_window_(WindowID(Window)) And PeekS(gdk_x11_screen_get_window_manager_name_(*Screen), -1, #PB_UTF8) = "wlroots wm"
              gdk_window_set_transient_for_(gtk_widget_get_window_(WindowID(Window)), gdk_get_default_root_window_())
            EndIf
          EndIf
        EndIf
      EndIf
    CompilerEndIf
  EndProcedure
  
  
  Procedure GetPanelWidth(Gadget)
    ProcedureReturn GetGadgetAttribute(Gadget, #PB_Panel_ItemWidth)
  EndProcedure
  
  Procedure GetPanelHeight(Gadget)
    ProcedureReturn GetGadgetAttribute(Gadget, #PB_Panel_ItemHeight)
  EndProcedure
  
  
  Procedure SelectComboBoxText(Gadget)
    Protected *Entry
    
    CompilerIf #CompileLinuxGtk
      CompilerIf #CompileLinuxGtk4
        *Entry = gtk_combo_box_get_child_(GadgetID(Gadget))
      CompilerElse
        *Entry = gtk_bin_get_child_(GadgetID(Gadget))
      CompilerEndIf
      
      If *Entry
        gtk_editable_select_region_(*Entry, 0, -1)
        gtk_widget_grab_focus_(*Entry)
      EndIf
    CompilerElse
      QT_SelectComboBoxText(GadgetID(Gadget))
    CompilerEndIf
  EndProcedure
  
  
  Procedure RedrawGadget(Gadget)
    CompilerIf #CompileLinuxGtk
      gtk_widget_queue_draw_(GadgetID(Gadget))
    CompilerElse
      QtScript("gadget(" + Gadget + ").update()")
    CompilerEndIf
  EndProcedure
  
  Procedure GetButtonBackgroundColor()
    ProcedureReturn $FFFFFF ; TODO
  EndProcedure
  
  Procedure StartFlickerFix(Window)
  EndProcedure
  
  Procedure StopFlickerFix(Window, DoRedraw)
  EndProcedure
  
  Procedure StartGadgetFlickerFix(Gadget)
  EndProcedure
  
  Procedure StopGadgetFlickerFix(Gadget)
  EndProcedure
  
  Procedure ZeroMemory(*Buffer, Size)
    Protected i
    ;memset_(*Buffer, 0, Size)  ; somehow this causes an assembler error
    For i = 0 To size-1
      PokeB(*Buffer+i, 0)
    Next i
  EndProcedure
  
  CompilerIf #CompileLinuxGtk
    ImportC ""
      ; This is a varargs function, so do an import which allows us to set 1 value
      ; Terminator MUST be -1
      gtk_list_store_set_1(*Store, *Item, Column, *Value, Terminator) As "gtk_list_store_set"
      gtk_tree_store_set_1(*Store, *Item, Column, *Value, Terminator) As "gtk_tree_store_set"
    EndImport
  CompilerEndIf
  
  Global FileManagerExe$
  Global FileManagerParameters$
  Global FileManagerName$
  Global FileManagerFound
  
  Procedure DetectFileManager()
    Protected WindowManager$, CommandLine$, file
    Protected NewList Managers.s()
    
    If FileManagerFound = 0
      ;
      ; Try to find a suitable file manager from a list of managers
      ; Check the WindowManager name to try the ones that are usually the default
      ; on a WindowManager first
      ;
      WindowManager$ = UCase(GetWindowManager())
      
      ; Window manager names can contain version info etc
      ;
      If FindString(WindowManager$, "METACITY", 1)
        ; Gnome desktop
        AddElement(Managers()): Managers() = "nautilus"
        AddElement(Managers()): Managers() = "gnome-commander"
        AddElement(Managers()): Managers() = "dolphin"
        AddElement(Managers()): Managers() = "konqueror"
        AddElement(Managers()): Managers() = "krusader"
        AddElement(Managers()): Managers() = "thunar"
        AddElement(Managers()): Managers() = "nemo"
        AddElement(Managers()): Managers() = "pcmanfm"
        
      ElseIf FindString(WindowManager$, "KWIN", 1)
        ; KDE
        AddElement(Managers()): Managers() = "dolphin"   ; kde4 default
        AddElement(Managers()): Managers() = "konqueror" ; kde3 default
        AddElement(Managers()): Managers() = "krusader"
        AddElement(Managers()): Managers() = "nautilus"
        AddElement(Managers()): Managers() = "gnome-commander"
        AddElement(Managers()): Managers() = "thunar"
        AddElement(Managers()): Managers() = "nemo"
        AddElement(Managers()): Managers() = "pcmanfm"
        
        ; ElseIf FindString(WindowManager$, "XFWM", 1)
        ; Xfce (use the below fallback for that and others)
        
      ElseIf FindString(WindowManager$, "MUTTER", 1)
        ; Mutter
        AddElement(Managers()): Managers() = "nemo"
        AddElement(Managers()): Managers() = "pcmanfm"
        AddElement(Managers()): Managers() = "nautilus"
        AddElement(Managers()): Managers() = "gnome-commander"
        AddElement(Managers()): Managers() = "dolphin"
        AddElement(Managers()): Managers() = "konqueror"
        AddElement(Managers()): Managers() = "krusader"
        AddElement(Managers()): Managers() = "thunar"
        AddElement(Managers()): Managers() = "io.elementary.files"
        
      Else
        ; fallback
        AddElement(Managers()): Managers() = "thunar"
        AddElement(Managers()): Managers() = "dolphin"
        AddElement(Managers()): Managers() = "konqueror"
        AddElement(Managers()): Managers() = "krusader"
        AddElement(Managers()): Managers() = "nautilus"
        AddElement(Managers()): Managers() = "gnome-commander"
        AddElement(Managers()): Managers() = "nemo"
        AddElement(Managers()): Managers() = "pcmanfm"
        AddElement(Managers()): Managers() = "io.elementary.files"
        
      EndIf
      
      ; Test which file manager exists
      ;
      ForEach Managers()
        CommandLine$ = "which "+Managers()+" > "+TempPath$+"PB_ManagerTest.txt 2>/dev/null"
        If system_(ToAscii(CommandLine$)) = 0
          file = ReadFile(#PB_Any, TempPath$+"PB_ManagerTest.txt")
          If file
            FileManagerExe$  = ReadString(file)
            FileManagerFound = #True
            CloseFile(file)
            
            Select Managers()
                
              Case "nautilus"
                FileManagerName$ = "Nautilus"
                FileManagerParameters$ = ""
                
              Case "gnome-commander"
                FileManagerName$ = "Gnome Commander"
                FileManagerParameters$ = "-l "
                
              Case "konqueror"
                FileManagerName$ = "Konqueror"
                FileManagerParameters$ = ""
                
              Case "dolphin"
                FileManagerName$ = "Dolphin"
                FileManagerParameters$ = ""
                
              Case "krusader"
                FileManagerName$ = "Krusader"
                FileManagerParameters$ = "--left "
                
              Case "thunar"
                FileManagerName$ = "Thunar"
                FileManagerParameters$ = ""
                
              Case "nemo"
                FileManagerName$ = "Nemo"
                FileManagerParameters$ = ""
                
              Case "pcmanfm"
                FileManagerName$ = "PcManFM"
                FileManagerParameters$ = ""
                
              Case "io.elementary.files"
                FileManagerName$ = "elementary OS Files"
                FileManagerParameters$ = ""
              
            EndSelect
            
            Break
          EndIf
        EndIf
      Next Managers()
      
      DeleteFile(TempPath$+"PB_ManagerTest.txt")
    EndIf
  EndProcedure
  
  
  Procedure.s GetExplorerName()
    DetectFileManager()
    If FileManagerFound
      ProcedureReturn FileManagerName$
    Else
      ProcedureReturn "Filemanager"
    EndIf
  EndProcedure
  
  Procedure ShowExplorerDirectory(Directory$)
    DetectFileManager()
    If FileManagerFound
      RunProgram(FileManagerExe$, FileManagerParameters$+Chr(34)+Directory$+Chr(34), "")
    EndIf
  EndProcedure
  
  Procedure ShowExplorerFile(File$)
    ; For now, just launch the containing folder
    ShowExplorerDirectory(GetPathPart(File$))
  EndProcedure
  
  Procedure ModifierKeyPressed(Key)
    ; Not used on Linux
    ProcedureReturn 0
  EndProcedure
  
  Procedure OpenWebBrowser(Url$)
    Protected browser$
    
    If RunProgram("xdg-open", Url$, "") = #False
      browser$ = Trim(GetEnvironmentVariable("BROWSER"))
      If browser$ = ""
        If RunProgram("gnome-open", Url$, "") = #False
          If RunProgram("kfmclient","exec " + Url$, "") = #False
            If RunProgram("www-browser", Url$, "") = #False
              MessageRequester(#ProductName$, "Cannot open WebBrowser!")
            EndIf
          EndIf
        EndIf
      Else
        If RunProgram(browser$, Url$, "") = #False
          MessageRequester(#ProductName$, "Cannot open WebBrowser!")
        EndIf
      EndIf
    EndIf
    
  EndProcedure
  
  CompilerIf #CompileLinuxGtk
    ImportC ""
      gtk_adjustment_get_value.d(*Adjustment)
      gtk_adjustment_set_value(*Adjustment, Position.d)
    EndImport
  CompilerEndIf
  
  Procedure GetListViewScroll(Gadget)
    CompilerIf #CompileLinuxGtk
      CompilerIf #CompileLinuxGtk4
        ProcedureReturn gtk_adjustment_get_value(gtk_scrollable_get_vadjustment_(GadgetID(Gadget)))
      CompilerElse
        ProcedureReturn gtk_adjustment_get_value(gtk_tree_view_get_vadjustment_(GadgetID(Gadget)))
      CompilerEndIf
    CompilerElse
      ProcedureReturn QT_GetListViewScroll(GadgetID(Gadget))
    CompilerEndIf
  EndProcedure
  
  Procedure SetListViewScroll(Gadget, Position)
    CompilerIf #CompileLinuxGtk
      CompilerIf #CompileLinuxGtk4
        gtk_adjustment_set_value(gtk_scrollable_get_vadjustment_(GadgetID(Gadget)), Position)
      CompilerElse
        gtk_adjustment_set_value(gtk_tree_view_get_vadjustment_(GadgetID(Gadget)), Position)
      CompilerEndIf
    CompilerElse
      QT_SetListViewScroll(GadgetID(Gadget), Position)
    CompilerEndIf
  EndProcedure
  
CompilerEndIf
