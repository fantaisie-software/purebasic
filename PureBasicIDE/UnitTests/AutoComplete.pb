; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the AutoComplete list (AutoComplete.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Return the AutoComplete list at the '^' of Code$, sorted, as "|Entry|Entry|", without opening the window
Procedure.s AutoCompleteAt(Code$)
  Protected Line$, Column, StartIndex, EndIndex, WordStart$, ModulePrefix$, Result$ = "|"
  
  OpenTestSource(Code$)
  
  ; like OpenAutoCompleteWindow()
  Line$  = GetCurrentLine()
  Column = *ActiveSource\CurrentColumnChars-1
  If GetWordBoundary(@Line$, Len(Line$), Column, @StartIndex, @EndIndex, 1)
    WordStart$ = Mid(Line$, StartIndex+1, Column-StartIndex)
    Column = StartIndex
  EndIf
  ModulePrefix$ = GetModulePrefix(@Line$, Len(Line$), Column)
  AutoComplete_IsModule = Bool(ModulePrefix$ <> "")
  
  AutoComplete_Clear()
  AutoComplete_FillNormal(WordStart$, ModulePrefix$, "", 0)
  
  If WordStart$ = ""
    RadixEnumerateAll(AutoCompleteTree, *AutoCompleteDisplay())
  Else
    RadixEnumeratePrefix(AutoCompleteTree, WordStart$, *AutoCompleteDisplay())
  EndIf
  ForEach *AutoCompleteDisplay()
    Result$ + PeekS(*AutoCompleteDisplay()) + "|"
  Next *AutoCompleteDisplay()
  
  CloseTestSource()
  ProcedureReturn Result$
EndProcedure

; A global scope and a module, with Line$ in a procedure of the module
Procedure.s MainModuleCode(Line$)
  ProcedureReturn "#MyConstant = 1" + #LF$ +
                  "Structure MyPoint : x.l : EndStructure" + #LF$ +
                  "Global MyGlobal.l" + #LF$ +
                  "Procedure MyProcedure(a) : EndProcedure" + #LF$ +
                  "DeclareModule Geo" + #LF$ +
                  "  Declare MyPublic()" + #LF$ +
                  "EndDeclareModule" + #LF$ +
                  "Module Geo" + #LF$ +
                  "  Global MyPrivate.l" + #LF$ +
                  "  Procedure MyPublic()" + #LF$ +
                  "    " + Line$ + #LF$ +
                  "  EndProcedure" + #LF$ +
                  "EndModule"
EndProcedure

;- Main:: (the global scope, since PB 6.60)

ProcedureUnit AutoComplete_MainPrefix()
  Protected Result$
  
  Result$ = AutoCompleteAt(MainModuleCode("Debug Main::^"))
  Assert(FindString(Result$, "|MyProcedure|"), "a procedure: " + Result$)
  Assert(FindString(Result$, "|MyGlobal|"), "a variable: " + Result$)
  Assert(FindString(Result$, "|#MyConstant|"), "a constant: " + Result$)
  Assert(FindString(Result$, "MyPrivate") = 0 And FindString(Result$, "MyPublic") = 0, "nothing of the module: " + Result$)
  Assert(FindString(Result$, "Geo") = 0, "no module name: " + Result$)
  
  Result$ = AutoCompleteAt(MainModuleCode("Debug main::MyP^"))
  Assert(FindString(Result$, "|MyProcedure|"), "case insensitive: " + Result$)
  Assert(FindString(Result$, "MyGlobal") = 0, "only the started word: " + Result$)
EndProcedureUnit

; Main:: also gives access to the functions and constants of PB, unlike the other modules
ProcedureUnit AutoComplete_MainPrefixPBItems()
  Protected Result$
  
  RadixFree(ConstantTree)
  Dim ConstantList.s(1)
  ConstantList(0) = "#MyPBConstant"
  RadixInsert(ConstantTree, ConstantList(0), 1)
  SetTestPBFunction("MyPBFunction")
  
  Result$ = AutoCompleteAt(MainModuleCode("Debug Main::My^"))
  Assert(FindString(Result$, "|MyPBFunction|"), "a PB function: " + Result$)
  Result$ = AutoCompleteAt(MainModuleCode("Debug Main::#My^"))
  Assert(FindString(Result$, "|#MyPBConstant|"), "a PB constant: " + Result$)
  Result$ = AutoCompleteAt(MainModuleCode("Debug Main::^"))
  Assert(FindString(Result$, "MyPB") = 0, "only the items of the source without a started word: " + Result$)
  Result$ = AutoCompleteAt(MainModuleCode("Debug Geo::My^"))
  AssertString(Result$, "|MyPublic|", "only the public items of another module")
  Result$ = AutoCompleteAt(MainModuleCode("Debug Main::EndPr^"))
  AssertString(Result$, "|", "no keywords")
EndProcedureUnit

ProcedureUnit AutoComplete_MainName()
  Protected Result$, OldAddBrackets = AutoCompleteAddBrackets
  
  AutoCompleteAddBrackets = #False
  Result$ = AutoCompleteAt(MainModuleCode("Debug Ma^"))
  Assert(FindString(Result$, "|Main|"), "inside a module: " + Result$)
  AutoCompleteAddBrackets = #True
  Result$ = AutoCompleteAt(MainModuleCode("Debug Ma^"))
  Assert(FindString(Result$, "|Main::|"), "with the operator: " + Result$)
  AutoCompleteAddBrackets = OldAddBrackets
  
  Result$ = AutoCompleteAt(MainModuleCode("") + #LF$ + "Debug Ma^")
  Assert(FindString(Result$, "Main") = 0, "not in the global scope: " + Result$)
EndProcedureUnit

CompilerIf #CompileLinux
  UndefineMacro AutoComplete_WordUpdate ; it only posts an event for the main loop, call the procedure directly
CompilerEndIf

; Type Text$ at the cursor and update the open list, return its content like AutoCompleteAt()
Procedure.s AutoCompleteType(Text$)
  Protected *Text = UTF8(Text$), Result$ = "|", i
  
  ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_REPLACESEL, 0, *Text)
  FreeMemory(*Text)
  AutoComplete_WordUpdate()
  
  For i = 0 To CountGadgetItems(#GADGET_AutoComplete_List) - 1
    Result$ + GetGadgetItemText(#GADGET_AutoComplete_List, i) + "|"
  Next i
  ProcedureReturn Result$
EndProcedure

; The list opened right after Main:: has no PB items: they must be added when a word is started
ProcedureUnit AutoComplete_MainPrefixTyping()
  Protected Result$, i
  
  SetTestPBFunction("MyPBFunction")
  AutoCompleteAt(MainModuleCode("Debug Main::^")) ; fills the list
  
  OpenWindow(#WINDOW_AutoComplete, 0, 0, 200, 200, "", #PB_Window_Invisible)
  ListViewGadget(#GADGET_AutoComplete_List, 0, 0, 200, 200)
  OpenTestSource(MainModuleCode("Debug Main::^"))
  AutoComplete_CurrentModule$ = "Main"
  
  Result$ = AutoCompleteType("")
  Assert(FindString(Result$, "|MyProcedure|") And FindString(Result$, "MyPB") = 0, "right after Main::, only the source: " + Result$)
  Result$ = AutoCompleteType("M")
  Assert(FindString(Result$, "|MyProcedure|") And FindString(Result$, "|MyPBFunction|"), "a word is started: " + Result$)
  Result$ = AutoCompleteType("yPB")
  AssertString(Result$, "|MyPBFunction|", "only the PB function matches")
  For i = 1 To Len("MyPB")
    ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_DELETEBACK)
  Next i
  Result$ = AutoCompleteType("")
  Assert(FindString(Result$, "|MyProcedure|") And FindString(Result$, "MyPB") = 0, "the word is removed: " + Result$)
  
  CloseTestSource()
  CloseWindow(#WINDOW_AutoComplete)
EndProcedureUnit

;- Structures of PB

; The structures of PB are only listed where a structure is expected, so they don't replace a variable with the same name
; (https://github.com/fantaisie-software/purebasic/pull/659)
ProcedureUnit AutoComplete_PBStructures()
  Protected Result$, OldOption = AutocompletePBOptions(#PBITEM_Structure)
  
  Assert(OldOption, "the option is on by default")
  AutocompletePBOptions(#PBITEM_Structure) = #True
  RadixFree(StructureTree)
  Dim StructureList.s(1)
  StructureList(0) = "ZZRECT"
  RadixInsert(StructureTree, StructureList(0), 1) ; index+1
  
  ; not expected
  AssertString(AutoCompleteAt("Define zzrect.l" + #LF$ + "zzr^"), "|zzrect|", "the variable of the source")
  AssertString(AutoCompleteAt("zzr^"), "|", "an ordinary word")
  AssertString(AutoCompleteAt("Debug 1 + zzr^"), "|", "in an expression")
  AssertString(AutoCompleteAt("MyExtends zzr^"), "|", "not the Extends keyword")
  AssertString(AutoCompleteAt("ClearStructure(zzr^"), "|", "the pointer parameter")
  AssertString(AutoCompleteAt("Debug SizeOf(Long) + zzr^"), "|", "after the function")
  AssertString(AutoCompleteAt("Debug Main::zzr^"), "|", "with Main::")
  
  ; expected
  AssertString(AutoCompleteAt("Define zzrect.l" + #LF$ + "Define a.zzr^"), "|ZZRECT|", "a type")
  AssertString(AutoCompleteAt("Define.zzr^"), "|ZZRECT|", "the type of Define")
  AssertString(AutoCompleteAt("Procedure Test(*a.zzr^"), "|ZZRECT|", "the type of a parameter")
  AssertString(AutoCompleteAt("Structure Test Extends zzr^"), "|ZZRECT|", "Extends")
  AssertString(AutoCompleteAt("Debug SizeOf(zzr^"), "|ZZRECT|", "SizeOf()")
  AssertString(AutoCompleteAt("*a = AllocateStructure( zzr^"), "|ZZRECT|", "AllocateStructure()")
  AssertString(AutoCompleteAt("ClearStructure(*a, zzr^"), "|ZZRECT|", "ClearStructure()")
  AssertString(AutoCompleteAt("CopyStructure(@a(1, 2), *b," + #LF$ + "  zzr^"), "|ZZRECT|", "CopyStructure(), on two lines")
  AssertString(AutoCompleteAt("Define a.Main::zzr^"), "|ZZRECT|", "a type with Main::")
  
  AutocompletePBOptions(#PBITEM_Structure) = #False
  AssertString(AutoCompleteAt("Define a.zzr^"), "|", "the option is off")
  
  RadixFree(StructureTree) ; the tests run in any order
  AutocompletePBOptions(#PBITEM_Structure) = OldOption
EndProcedureUnit

;- Macros of the residents

; They weren't listed (https://www.purebasic.fr/english/viewtopic.php?t=75350)
ProcedureUnit AutoComplete_ResidentMacros()
  Protected Result$
  
  AddElement(ResidentMacros()) : ResidentMacros() = "ZzMacro(a, b)"
  AddElement(ResidentMacros()) : ResidentMacros() = "ZzEmpty()"
  AddElement(ResidentMacros()) : ResidentMacros() = "ZzSimple"
  Protected OldAddBrackets = AutoCompleteAddBrackets
  AutoCompleteAddBrackets = #True
  
  Result$ = AutoCompleteAt("zz^")
  Assert(FindString(Result$, "|ZzMacro(|"), "with parameters: " + Result$)
  Assert(FindString(Result$, "|ZzEmpty()|"), "without parameters: " + Result$)
  Assert(FindString(Result$, "|ZzSimple|"), "without parenthesis: " + Result$)
  
  Result$ = AutoCompleteAt("zzm^")
  Assert(FindString(Result$, "ZzSimple") = 0, "only the started word: " + Result$)
  
  ClearList(ResidentMacros())
  AutoCompleteAddBrackets = OldAddBrackets ; the tests run in any order
EndProcedureUnit

; The macros wrapping an API function ('_' at the end) follow the option of the API functions
; (https://github.com/fantaisie-software/purebasic/pull/634)
ProcedureUnit AutoComplete_ResidentMacrosOptions()
  Protected OldFunction    = AutocompletePBOptions(#PBITEM_Function)
  Protected OldAPIFunction = AutocompletePBOptions(#PBITEM_APIFunction)
  Protected Result$
  
  AddElement(ResidentMacros()) : ResidentMacros() = "ZzMacro(a, b)"
  AddElement(ResidentMacros()) : ResidentMacros() = "ZzWrapper_(a, b)"
  
  AutocompletePBOptions(#PBITEM_Function)    = #True
  AutocompletePBOptions(#PBITEM_APIFunction) = #False
  Result$ = AutoCompleteAt("zz^")
  Assert(FindString(Result$, "|ZzMacro"), "PB functions only: " + Result$)
  Assert(FindString(Result$, "|ZzWrapper_") = 0, "PB functions only: " + Result$)
  
  AutocompletePBOptions(#PBITEM_Function)    = #False
  AutocompletePBOptions(#PBITEM_APIFunction) = #True
  Result$ = AutoCompleteAt("zz^")
  Assert(FindString(Result$, "|ZzMacro") = 0, "API functions only: " + Result$)
  Assert(FindString(Result$, "|ZzWrapper_"), "API functions only: " + Result$)
  
  AutocompletePBOptions(#PBITEM_APIFunction) = #False
  Result$ = AutoCompleteAt("zz^")
  Assert(FindString(Result$, "|Zz") = 0, "no function: " + Result$)
  
  ClearList(ResidentMacros())
  AutocompletePBOptions(#PBITEM_Function)    = OldFunction ; the tests run in any order
  AutocompletePBOptions(#PBITEM_APIFunction) = OldAPIFunction
EndProcedureUnit

; The IDE was blocked, using more and more memory, when the compiler stopped while sending the list
; (https://github.com/fantaisie-software/purebasic/pull/634)
ProcedureUnit AutoComplete_ResidentMacrosCompilerStopped()
  Protected OldProgram = CompilerProgram
  
  ; a "compiler" which sends one macro and stops, without 'OUTPUT<tab>COMPLETE'
  CompilerIf #CompileWindows
    CompilerProgram = RunProgram("cmd.exe", "/c echo ZzMacro", "", #PB_Program_Open | #PB_Program_Hide | #PB_Program_Read | #PB_Program_UTF8)
  CompilerElse
    CompilerProgram = RunProgram("/bin/echo", "ZzMacro", "", #PB_Program_Open | #PB_Program_Hide | #PB_Program_Read | #PB_Program_UTF8)
  CompilerEndIf
  Assert(CompilerProgram, "the program can't be started")
  
  ClearList(ResidentMacros())
  ReadResidentMacros()
  Assert(ListSize(ResidentMacros()) = 1, "macros read: " + Str(ListSize(ResidentMacros())))
  Assert(FirstElement(ResidentMacros()) And ResidentMacros() = "ZzMacro", "the macro sent before the stop")
  
  CloseProgram(CompilerProgram)
  CompilerProgram = OldProgram
  ClearList(ResidentMacros())
EndProcedureUnit

; Starts a "compiler" which waits for NbCommands commands, announces 5 functions, sends only one and stops,
; without 'OUTPUT<tab>COMPLETE'
Procedure RunStoppedCompiler(NbCommands, Function$)
  Protected i, Script$
  Protected Flags = #PB_Program_Open | #PB_Program_Hide | #PB_Program_Read | #PB_Program_Write | #PB_Program_UTF8
  
  CompilerIf #CompileWindows
    For i = 1 To NbCommands
      Script$ + "set /p x=&"
    Next i
    ProcedureReturn RunProgram("cmd.exe", "/c " + Script$ + "echo 5&echo " + Function$, "", Flags)
  CompilerElse
    For i = 1 To NbCommands
      Script$ + "read x; "
    Next i
    ProcedureReturn RunProgram("/bin/sh", ~"-c \"" + Script$ + "echo 5; echo '" + Function$ + ~"'\"", "", Flags)
  CompilerEndIf
EndProcedure

; The IDE was blocked when the compiler stopped while sending the list
; (https://github.com/fantaisie-software/purebasic/pull/647)
ProcedureUnit AutoComplete_ImportedFunctionsCompilerStopped()
  Protected OldProgram = CompilerProgram, Count
  Protected Dim Functions.FunctionEntry(0)
  
  CompilerProgram = RunStoppedCompiler(1, "ZzImport_(arg1)")
  Assert(CompilerProgram, "the program can't be started")
  
  Count = ReadImportedFunctions(Functions())
  Assert(Count = 1, "functions read: " + Str(Count))
  AssertString(Functions(0)\Name$, "ZzImport")
  AssertString(Functions(0)\Proto$, "(arg1)")
  
  CloseProgram(CompilerProgram)
  CompilerProgram = OldProgram
EndProcedureUnit

; Same for the list of the PB functions
ProcedureUnit AutoComplete_FunctionsCompilerStopped()
  Protected OldProgram = CompilerProgram, OldReady = CompilerReady
  
  CompilerProgram = RunStoppedCompiler(2, "ZzFunction (arg1)") ; MACROLIST and FUNCTIONLIST
  Assert(CompilerProgram, "the program can't be started")
  
  CompilerReady = 1
  InitSyntaxHighlighting()
  CompilerReady = OldReady
  Assert(NbBasicFunctions = 1, "functions read: " + Str(NbBasicFunctions))
  AssertString(BasicFunctions(0)\Name$, "ZzFunction")
  AssertString(BasicFunctions(0)\Proto$, "(arg1)")
  Assert(IsBasicFunction("ZZFUNCTION") = 0, "the function must be known")
  
  CloseProgram(CompilerProgram)
  CompilerProgram = OldProgram
  RadixFree(BasicFunctionsTree)
  InitSyntaxHighlighting() ; no function again, for the other tests
EndProcedureUnit

; https://www.purebasic.fr/english/viewtopic.php?t=81791
; Inside a macro, the items of the module around it were missing
ProcedureUnit AutoComplete_MacroInModule()
  Protected Result$
  Protected Declare$ = "#Outside = 1" + #LF$ + "DeclareModule Geo" + #LF$ + "  #Public = 1" + #LF$ + "EndDeclareModule" + #LF$ + "Module Geo" + #LF$ + "  #Private = 2" + #LF$
  
  Result$ = AutoCompleteAt(Declare$ + "  Macro Show() : PrintN(#P^" + #LF$ + "EndModule")
  Assert(FindString(Result$, "|#Private|"), "a constant of the module: " + Result$)
  Assert(FindString(Result$, "|#Public|"), "a constant of its declaration: " + Result$)
  
  Result$ = AutoCompleteAt(Declare$ + "  Macro Show()" + #LF$ + "    PrintN(#^)" + #LF$ + "  EndMacro" + #LF$ + "EndModule")
  Assert(FindString(Result$, "|#Private|"), "a macro on several lines: " + Result$)
  Assert(FindString(Result$, "#Outside") = 0, "nothing of the global scope: " + Result$)
  
  Result$ = AutoCompleteAt(Declare$ + "EndModule" + #LF$ + "Macro Show()" + #LF$ + "  PrintN(#^)" + #LF$ + "EndMacro")
  Assert(FindString(Result$, "|#Outside|"), "a macro outside of the module: " + Result$)
  Assert(FindString(Result$, "#Private") = 0, "nothing of the module: " + Result$)
EndProcedureUnit

; A macro of a DeclareModule is mostly used from outside of the module, so it needs the items of the global scope
; (https://github.com/fantaisie-software/purebasic/pull/656)
ProcedureUnit AutoComplete_MacroInDeclareModule()
  Protected Result$
  Protected Declare$ = "#Outside = 1" + #LF$ + "DeclareModule Geo" + #LF$ + "  #Public = 1" + #LF$
  Protected Module$ = #LF$ + "EndDeclareModule" + #LF$ + "Module Geo" + #LF$ + "  #Private = 2" + #LF$ + "EndModule"
  
  Result$ = AutoCompleteAt(Declare$ + "  Macro Show()" + #LF$ + "    PrintN(#^)" + #LF$ + "  EndMacro" + Module$)
  Assert(FindString(Result$, "|#Outside|"), "a constant of the global scope: " + Result$)
  Assert(FindString(Result$, "|#Public|"), "a constant of the declaration: " + Result$)
  Assert(FindString(Result$, "#Private") = 0, "nothing of the implementation: " + Result$)
  
  Result$ = AutoCompleteAt(Declare$ + "  Macro Show()" + #LF$ + "  EndMacro" + #LF$ + "  #Other = #^" + Module$)
  Assert(FindString(Result$, "|#Public|"), "after the macro: " + Result$)
  Assert(FindString(Result$, "#Outside") = 0, "nothing of the global scope after the macro: " + Result$)
EndProcedureUnit
