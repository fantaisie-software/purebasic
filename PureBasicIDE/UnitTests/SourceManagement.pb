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

; Only removes the link: DeleteDirectory() would empty the real directory on Windows
Procedure UnlinkDirectory(Link$)
  CompilerIf #CompileWindows
    RemoveDirectory_(Link$)
  CompilerElse
    DeleteFile(Link$)
  CompilerEndIf
EndProcedure

; Creates <Name>Real/<Name>.pb and the link <Name>Link to its directory, and opens the file through the link
Procedure OpenLinkedFile(Name$)
  Protected File$ = WriteTestSource("Debug 1" + #LF$ + "Debug 2" + #LF$ + "Debug 3", Name$ + ".pb"), Base$ = GetPathPart(File$) + Name$
  
  OpenTestGUI()
  CreateDirectory(Base$ + "Real")
  Assert(CopyFile(File$, Base$ + "Real" + #Separator + Name$ + ".pb"))
  LinkDirectory(Base$ + "Link", Base$ + "Real")
  Assert(FileSize(Base$ + "Link" + #Separator + Name$ + ".pb") > 0, "link created")
  Assert(LoadSourceFile(Base$ + "Link" + #Separator + Name$ + ".pb"))
  ProcedureReturn *ActiveSource
EndProcedure

; https://www.purebasic.fr/english/viewtopic.php?t=87520
; A file opened through a link to its directory was opened again with its real path (Find in files)
ProcedureUnit SourceManagement_OpenLinkedFile()
  Protected Base$ = UnitTestDirectory$, Real$ = Base$ + "LinkedReal" + #Separator + "Linked.pb", Count, *Linked.SourceFile
  
  *Linked = OpenLinkedFile("Linked")
  Count = ListSize(FileList())
  CreateDirectory(Base$ + "Other")
  Assert(CopyFile(Real$, Base$ + "Other" + #Separator + "Linked.pb"))
  
  Assert(LoadSourceFile(Real$))
  Assert(ListSize(FileList()) = Count, "not opened twice")
  Assert(*ActiveSource = *Linked, "the opened tab is used")
  
  Assert(LoadSourceFile(Base$ + "Other" + #Separator + "Linked.pb"))
  Assert(ListSize(FileList()) = Count + 1, "another file with the same name")
  Assert(FindSourceFile(Base$ + "Missing" + #Separator + "Linked.pb") = 0, "no such file")
  
  Assert(FindSourceFile(Base$ + "LinkedReal" + #Separator + "Missing.pb") = 0, "no such file in the directory")
  AssertString(RealFilename(Base$ + "LinkedLink" + #Separator + "Missing.pb"), "", "no such file in the link")
  
  UnlinkDirectory(Base$ + "LinkedLink")
  Assert(FileSize(Real$) > 0)
EndProcedureUnit

; The debugger didn't recognize an included file opened through a link
; https://github.com/fantaisie-software/purebasic/pull/658
ProcedureUnit SourceManagement_DebugLinkedFile()
  Protected Real$ = UnitTestDirectory$ + "DebuggedReal" + #Separator + "Debugged.pb", Files$, i, *Linked.SourceFile, *Debugger.DebuggerData
  
  *Linked = OpenLinkedFile("Debugged")
  Assert(IsDebuggedFile(*Linked) = 0)
  
  AddElement(RunningDebuggers())
  *Debugger = @RunningDebuggers()
  *Debugger\FileName$ = UnitTestDirectory$ + "Main.pb"
  
  ; the source path, the main file, then the included files
  Files$ = UnitTestDirectory$ + #LF$ + "Main.pb" + #LF$ + UnitTestDirectory$ + "Other.pb" + #LF$ + Real$ + #LF$
  *Debugger\NbIncludedFiles = 2
  *Debugger\IncludedFiles = AllocateMemory(StringByteLength(Files$, #PB_UTF8) + 1)
  PokeS(*Debugger\IncludedFiles, Files$, -1, #PB_UTF8)
  For i = 0 To MemorySize(*Debugger\IncludedFiles) - 1
    If PeekA(*Debugger\IncludedFiles + i) = #LF
      PokeA(*Debugger\IncludedFiles + i, 0)
    EndIf
  Next i
  
  Assert(IsDebuggedFile(*Linked) = *Debugger, "included file")
  Assert(GetDebuggerFileNumber(*Debugger, *Linked) = 2, "number of the included file")
  
  ; the same thing for the main file
  *Debugger\NbIncludedFiles = 0
  Assert(GetDebuggerFileNumber(*Debugger, *Linked) = -1, "not in this program")
  *Debugger\FileName$ = Real$
  Assert(IsDebuggedFile(*Linked) = *Debugger, "main file")
  Assert(GetDebuggerFileNumber(*Debugger, *Linked) = 0, "number of the main file")
  
  FreeMemory(*Debugger\IncludedFiles)
  DeleteElement(RunningDebuggers())
  UnlinkDirectory(UnitTestDirectory$ + "DebuggedLink")
EndProcedureUnit

; A file opened through a link wasn't linked to its project
; https://github.com/fantaisie-software/purebasic/pull/658
ProcedureUnit SourceManagement_ProjectLinkedFile()
  Protected Real$ = UnitTestDirectory$ + "ProjectReal" + #Separator + "Project.pb", *Linked.SourceFile, *RealFile.ProjectFile, *LinkFile.ProjectFile
  
  *Linked = OpenLinkedFile("Project")
  Assert(*Linked\ProjectFile = 0)
  
  AddElement(ProjectFiles())
  *RealFile = @ProjectFiles()
  *RealFile\FileName$ = Real$
  
  LinkSourceToProject(*Linked)
  Assert(*Linked\ProjectFile = *RealFile And *RealFile\Source = *Linked, "LinkSourceToProject()")
  
  UnlinkSourceFromProject(*Linked, #False)
  Assert(*Linked\ProjectFile = 0 And *RealFile\Source = 0)
  UpdateProjectFile(*RealFile)
  Assert(*Linked\ProjectFile = *RealFile And *RealFile\Source = *Linked, "UpdateProjectFile()")
  
  ; when the project has both names, the one of the opened file is used
  AddElement(ProjectFiles())
  *LinkFile = @ProjectFiles()
  *LinkFile\FileName$ = *Linked\FileName$
  LinkSourceToProject(*Linked)
  Assert(*Linked\ProjectFile = *LinkFile And *LinkFile\Source = *Linked And *RealFile\Source = 0, "same name first")
  UpdateProjectFile(*RealFile)
  Assert(*Linked\ProjectFile = *LinkFile And *LinkFile\Source = *Linked And *RealFile\Source = 0, "still linked to the same name")
  
  UnlinkSourceFromProject(*Linked, #False)
  ClearList(ProjectFiles())
  UnlinkDirectory(UnitTestDirectory$ + "ProjectLink")
EndProcedureUnit

; 'Edit' in the help didn't go to the line when the help source was opened through a link
; https://github.com/fantaisie-software/purebasic/pull/658
ProcedureUnit SourceManagement_HelpEditLinkedFile()
  Protected *Linked.SourceFile = OpenLinkedFile("Help")
  
  HelpTool_EditFile(UnitTestDirectory$ + "HelpReal" + #Separator + "Help.pb", 3)
  Assert(*ActiveSource = *Linked)
  Assert(ScintillaSendMessage(*Linked\EditorGadget, #SCI_LINEFROMPOSITION, ScintillaSendMessage(*Linked\EditorGadget, #SCI_GETCURRENTPOS)) = 2, "line displayed")
  
  UnlinkDirectory(UnitTestDirectory$ + "HelpLink")
EndProcedureUnit
