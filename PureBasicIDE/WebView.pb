; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

Procedure WebView_CreateFunction(*Entry.ToolsPanelEntry)
  
  StringGadget(#GADGET_WebView_Url, 4, 4, 0, 25, "", #PB_String_ReadOnly)
  ButtonImageGadget(#GADGET_WebView_LiveReload, 0, 4, 25, 25, ImageID(#IMAGE_WebView_LiveReload), #PB_Button_Toggle)
  GadgetToolTip(#GADGET_WebView_LiveReload, RemoveString(Language("MenuItem", "LiveReload"), "&"))
  ButtonImageGadget(#GADGET_WebView_OpenBrowser, 0, 4, 25, 25, ImageID(#IMAGE_WebView_OpenBrowser))
  
  WebViewGadget(#GADGET_WebView_WebView, 0, 33, 0, 0, #PB_WebView_Debug)
  
  WebViewOpen = #True
  LiveReload_UpdateButtons()
EndProcedure

Procedure WebView_DestroyFunction(*Entry.ToolsPanelEntry)
  
  WebViewOpen = #False
  WebProgramID = 0 ; its program is gone with it
EndProcedure


Procedure WebView_ResizeHandler(*Entry.ToolsPanelEntry, PanelWidth, PanelHeight)
  
  ResizeGadget(#GADGET_WebView_Url        , #PB_Ignore   , #PB_Ignore, PanelWidth-63, #PB_Ignore)
  ResizeGadget(#GADGET_WebView_LiveReload , PanelWidth-55, #PB_Ignore, #PB_Ignore   , #PB_Ignore)
  ResizeGadget(#GADGET_WebView_OpenBrowser, PanelWidth-27, #PB_Ignore, #PB_Ignore   , #PB_Ignore)
  ResizeGadget(#GADGET_WebView_WebView, #PB_Ignore, #PB_Ignore, PanelWidth, PanelHeight-GadgetY(#GADGET_WebView_WebView))
  
EndProcedure

Procedure WebView_EventHandler(*Entry.ToolsPanelEntry, EventGadgetID)
  
  Select EventGadgetID
    Case #GADGET_WebView_LiveReload
      LiveReload_Toggle()
      
    Case #GADGET_WebView_OpenBrowser
      OpenSpiderWebBrowser(RemoveString(GetGadgetText(#GADGET_WebView_Url), "&webview=1")) ; see Compiler_Run()
  EndSelect

EndProcedure


Procedure WebView_PreferenceStart(*Entry.ToolsPanelEntry)
EndProcedure


Procedure WebView_PreferenceApply(*Entry.ToolsPanelEntry)
EndProcedure


Procedure WebView_PreferenceCreate(*Entry.ToolsPanelEntry)
EndProcedure


Procedure WebView_PreferenceDestroy(*Entry.ToolsPanelEntry)
EndProcedure


Procedure WebView_PreferenceEvents(*Entry.ToolsPanelEntry, EventGadgetID)
EndProcedure


Procedure WebView_PreferenceChanged(*Entry.ToolsPanelEntry, IsConfigOpen)
EndProcedure

Procedure SetWebViewUrl(Url$, Activate = #True)
  If WebViewOpen = #False ; the program runs in a browser
    ProcedureReturn
  EndIf
  
  SetGadgetText(#GADGET_WebView_Url, Url$)
  SetGadgetText(#GADGET_WebView_WebView, Url$)
  
  If Activate
    ActivateTool("WebView")
    SetActiveGadget(#GADGET_WebView_WebView)
  EndIf
EndProcedure


; Only one program runs at a time in the WebView: a new one replaces it (see Compiler_Run()), and it's stopped when the
; user changes to a source which isn't part of it. A program running in a browser (the WebView isn't open) isn't stopped:
; it isn't displayed in the IDE, and it can be the one of a phone.

Procedure WebProgram_Started(*Target.CompileTarget)
  If WebViewOpen
    WebProgramID = *Target\ID
  Else
    WebProgramID = 0
  EndIf
EndProcedure


; A new run replaces the program (Compiler_Run()): a pending tab change doesn't stop it anymore
;
Procedure WebProgram_Replaced()
  WebProgramID = 0
  RemoveWindowTimer(#WINDOW_Main, #TIMER_WebProgram)
EndProcedure


; IsKill: with the Kill command. Else the debug output of a program which has ended by itself stays.
;
Procedure WebProgram_Stop(IsKill)
  If *WebViewDebugger And IsDebuggerValid(*WebViewDebugger)
    If IsKill Or *WebViewDebugger\CanDestroy = 0
      Debugger_Kill(*WebViewDebugger)
      *WebViewDebugger = 0
    EndIf ; else it has ended by itself: its windows stay, and the next run closes them (Compiler_Run())
  Else
    *WebViewDebugger = 0
  EndIf
  WebProgramID = 0
  LiveReload_ProgramKilled() ; no more reload until the next Compile/Run
  SetWebViewUrl("", #False)  ; Set a blank URL to empty the webview and actually stop the JS program, without displaying it
EndProcedure


; Is the active source part of the running program ? Its main source, its project's options or one of its included files
; (the debugger shows them when the program stops, and 'Run on Save' is used while editing them). For a project, only the
; files of the running target: the other files of the project can be the ones of another target.
;
Procedure WebProgram_IsActiveSource()
  Protected *Target.CompileTarget = FindTargetFromID(WebProgramID), *Program.LiveReloadProgram
  
  If *Target = 0 ; its source or its project has been closed
    ProcedureReturn #False
  EndIf
  
  If *Target\IsProject
    If *ActiveSource = *ProjectInfo
      ProcedureReturn #True
    EndIf
  ElseIf *ActiveSource = *ProjectInfo
    ProcedureReturn #False
  ElseIf *ActiveSource = *Target
    ProcedureReturn #True
  EndIf
  
  If *ActiveSource\FileName$ = "" ; a new source, not saved: it can't be included
    ProcedureReturn #False
  EndIf
  
  ; Its sources, from the last Compile/Run of the target (see LiveReload_ProgramStarted())
  *Program = FindMapElement(LiveReloadPrograms(), Str(WebProgramID))
  If *Program = 0
    ; Not compiled by Compile/Run (only Run): its included files are unknown, only its main file is part of it
    ProcedureReturn Bool(*Target\RunSourceFileName$ <> "" And IsEqualFile(*Target\RunSourceFileName$, *ActiveSource\FileName$))
  EndIf
  
  ForEach *Program\Files$()
    If IsEqualFile(*Program\Files$(), *ActiveSource\FileName$)
      ProcedureReturn #True
    EndIf
  Next *Program\Files$()
  
  ProcedureReturn #False
EndProcedure


; The active source has changed. The program is stopped by a timer and not here: it closes the debugger windows, which can
; process events, and the source can be changed only for a moment (compilation of a project, save requester...).
;
Procedure WebProgram_SourceChanged()
  If WebProgramID
    AddWindowTimer(#WINDOW_Main, #TIMER_WebProgram, 10)
  EndIf
EndProcedure


Procedure WebProgram_Timer()
  If CompilerBusy Or LiveReloading
    ProcedureReturn ; later
  EndIf
  
  RemoveWindowTimer(#WINDOW_Main, #TIMER_WebProgram)
  
  If WebProgramID And WebViewOpen And WebProgram_IsActiveSource() = #False
    ; A program stopped by the debugger (breakpoint, error, step) isn't killed: the user can look at another source
    ; meanwhile. It's stopped by the next tab change once it runs again (or by the next run).
    If *WebViewDebugger And IsDebuggerValid(*WebViewDebugger) And *WebViewDebugger\CanDestroy = 0
      If *WebViewDebugger\ProgramState <> 0 And *WebViewDebugger\ProgramState <> -1 And *WebViewDebugger\ProgramState <> -2
        ProcedureReturn
      EndIf
    EndIf
    WebProgram_Stop(#False)
  EndIf
EndProcedure


Procedure OpenSpiderWebBrowser(Url$)
  OpenUrlInBrowser(OptionWebBrowser$, Url$)
EndProcedure



;- Initialisation code
; This will make this Tool available to the editor
;
Define WebView_VT.ToolsPanelFunctions

WebView_VT\CreateFunction      = @WebView_CreateFunction()
WebView_VT\DestroyFunction     = @WebView_DestroyFunction()
WebView_VT\ResizeHandler       = @WebView_ResizeHandler()
WebView_VT\EventHandler        = @WebView_EventHandler()
WebView_VT\PreferenceStart     = @WebView_PreferenceStart()
WebView_VT\PreferenceApply     = @WebView_PreferenceApply()
WebView_VT\PreferenceCreate    = @WebView_PreferenceCreate()
WebView_VT\PreferenceDestroy   = @WebView_PreferenceDestroy()
WebView_VT\PreferenceEvents    = @WebView_PreferenceEvents()
WebView_VT\PreferenceChanged   = @WebView_PreferenceChanged()


AddElement(AvailablePanelTools())

AvailablePanelTools()\FunctionsVT          = @WebView_VT
AvailablePanelTools()\NeedPreferences      = 0 ; the one setting is stored in the global section
AvailablePanelTools()\NeedConfiguration    = 0
AvailablePanelTools()\PreferencesWidth     = 320
AvailablePanelTools()\PreferencesHeight    = 80
AvailablePanelTools()\NeedDestroyFunction  = 1
AvailablePanelTools()\ToolID$              = "WebView"
AvailablePanelTools()\PanelTitle$          = "WebViewShort"
AvailablePanelTools()\ToolName$            = "WebViewLong"
AvailablePanelTools()\PanelTabOrder        = 5

