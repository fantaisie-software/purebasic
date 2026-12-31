; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the save of the sources (SourceManagement.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

Procedure OpenTestGUI()
  If IsWindow(#WINDOW_Main) = 0
    EditorWindowWidth = 800
    EditorWindowHeight = 600
    LoadTheme()
    AddTools_Init()
    AddHelpFiles_Init()
    CreateGUI()
  EndIf
EndProcedure

; Opens a form with a selected button, returns its source
Procedure OpenTestForm(Name$)
  Protected Code$ = "; Form Designer for PureBasic - 6.60" + #LF$ +
                    "Global Window_0" + #LF$ +
                    "Global Button_0" + #LF$ +
                    "Procedure OpenWindow_0(x = 0, y = 0, width = 600, height = 400)" + #LF$ +
                    "  Window_0 = OpenWindow(#PB_Any, x, y, width, height, " + #DQUOTE$ + #DQUOTE$ + ")" + #LF$ +
                    "  Button_0 = ButtonGadget(#PB_Any, 10, 10, 100, 25, " + #DQUOTE$ + "A" + #DQUOTE$ + ")" + #LF$ +
                    "EndProcedure" + #LF$
  
  Assert(LoadSourceFile(WriteTestSource(Code$, Name$)))
  Assert(*ActiveSource\IsForm, "opened as a form")
  FirstElement(FormWindows()\FormGadgets())
  FormWindows()\FormGadgets()\selected = #True
  FD_SelectGadget(@FormWindows()\FormGadgets())
  FormChanges(1)
  ProcedureReturn *ActiveSource
EndProcedure

; The autosave of a form that isn't displayed put its gadget in the properties grid, which then used it with the
; gadgets of the displayed form
; https://github.com/fantaisie-software/purebasic/pull/636
ProcedureUnit SourceManagement_AutoSaveHiddenForm()
  Protected *Hidden.SourceFile, *Displayed.SourceFile, *Gadget
  
  OpenTestGUI()
  ActivateTool("Form", #True)
  Assert(propgrid, "properties grid")
  
  *Displayed = OpenTestForm("Displayed.pbf")
  *Gadget = propgrid_gadget
  *Hidden = OpenTestForm("Hidden.pbf")
  Assert(propgrid_gadget <> *Gadget)
  
  ChangeCurrentElement(FileList(), *Displayed)
  ChangeActiveSourcecode(*Hidden)
  Assert(*ActiveSource = *Displayed)
  Assert(propgrid_gadget = *Gadget, "selected again by the tab switch")
  
  AutoSaveAll = #True
  AutoSave()
  
  Assert(GetSourceModified(*Hidden) = 0, "hidden form saved")
  Assert(GetSourceModified(*Displayed) = 0, "displayed form saved")
  Assert(*ActiveSource = *Displayed)
  Assert(propgrid_gadget = *Gadget, "gadget of the displayed form")
  Assert(@FormWindows() = *Displayed\IsForm, "displayed form is the current one")
  
  ; same thing when the displayed source isn't a form: the grid is empty
  NewSource("", #True)
  ChangeCurrentElement(FormWindows(), *Hidden\IsForm)
  *ActiveSource = *Hidden
  FormChanges(1)
  LastElement(FileList())
  *ActiveSource = @FileList()
  AutoSave()
  Assert(GetSourceModified(*Hidden) = 0, "hidden form saved from a code tab")
  Assert(propgrid_gadget = 0 And propgrid_win = 0, "grid still empty")
EndProcedureUnit
