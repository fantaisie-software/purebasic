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


Procedure OpenSpiderWebBrowser(Url$)
  
  If Url$ = ""
    ProcedureReturn
  EndIf
  
  CompilerIf #CompileWindows
    If OptionWebBrowser$
      RunProgram(OptionWebBrowser$, Url$, "")
    Else
      RunProgram(Url$) ; Will launch the default browser
    EndIf
    
  CompilerElseIf #CompileLinux
    If OptionWebBrowser$
      RunProgram(OptionWebBrowser$, Url$, "")
    Else
      RunProgram("xdg-open", Url$, "") ; Will launch the default browser
    EndIf
    
  CompilerElseIf #CompileMac
    If OptionWebBrowser$
      RunProgram("open", "-a " + OptionWebBrowser$ + " " + Url$, "")
    Else
      RunProgram("open", Url$, "") ; Will launch the default browser
    EndIf
  CompilerEndIf
  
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

