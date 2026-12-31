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

; Creates a link to a directory. The junctions of Windows don't need the administrator rights.
Procedure LinkDirectory(Link$, Directory$)
  CompilerIf #CompileWindows
    ProcedureReturn RunProgram("cmd", ~"/c mklink /J \"" + Link$ + ~"\" \"" + Directory$ + ~"\"", "", #PB_Program_Wait | #PB_Program_Hide)
  CompilerElse
    ProcedureReturn RunProgram("ln", ~"-s \"" + Directory$ + ~"\" \"" + Link$ + ~"\"", "", #PB_Program_Wait)
  CompilerEndIf
EndProcedure

; https://www.purebasic.fr/english/viewtopic.php?t=87520
; A file opened through a link to its directory was opened again with its real path (Find in files)
ProcedureUnit SourceManagement_OpenLinkedFile()
  Protected File$ = WriteTestSource("Debug 1", "Linked.pb"), Base$ = GetPathPart(File$), Count, *Linked.SourceFile
  
  OpenTestGUI()
  CreateDirectory(Base$ + "Real")
  CreateDirectory(Base$ + "Other")
  Assert(CopyFile(File$, Base$ + "Real" + #Separator + "Linked.pb"))
  Assert(CopyFile(File$, Base$ + "Other" + #Separator + "Linked.pb"))
  LinkDirectory(Base$ + "Link", Base$ + "Real")
  Assert(FileSize(Base$ + "Link" + #Separator + "Linked.pb") > 0, "link created")
  
  Assert(LoadSourceFile(Base$ + "Link" + #Separator + "Linked.pb"))
  *Linked = *ActiveSource
  Count = ListSize(FileList())
  
  Assert(LoadSourceFile(Base$ + "Real" + #Separator + "Linked.pb"))
  Assert(ListSize(FileList()) = Count, "not opened twice")
  Assert(*ActiveSource = *Linked, "the opened tab is used")
  
  Assert(LoadSourceFile(Base$ + "Other" + #Separator + "Linked.pb"))
  Assert(ListSize(FileList()) = Count + 1, "another file with the same name")
  Assert(FindSourceFile(Base$ + "Missing" + #Separator + "Linked.pb") = 0, "no such file")
  
  CompilerIf #CompileWindows
    RemoveDirectory_(Base$ + "Link") ; only the junction, DeleteDirectory() would empty the real directory
  CompilerElse
    DeleteFile(Base$ + "Link")
  CompilerEndIf
  Assert(FileSize(Base$ + "Real" + #Separator + "Linked.pb") > 0)
EndProcedureUnit
