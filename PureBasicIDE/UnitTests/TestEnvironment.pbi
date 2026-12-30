; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Environment for the tests of the IDE code: the whole IDE (PureBasicIncludes.pb), without its startup
; code, initialized like the IDE does at startup, with default preferences.
;
; Use it like this (see README.md):
;
;   PureUnitOptions(MainCode, ThreadOnly)
;   XIncludeFile "TestEnvironment.pbi"
;
; MainCode is required, so the main code of the IDE (globals, NewList, Dim...) and of this file runs
; before the tests. ThreadOnly, as the IDE must be compiled in thread mode.
;
; Nothing in the user's PureBasic configuration is read or written: all the configuration files point
; to an empty temporary directory.

CompilerIf #PureUnit_ResidentVersion < 201
  CompilerError "The IDE tests need PureUnit 1.5 or newer (for PureUnitOptions(MainCode, ThreadOnly))"
CompilerEndIf

CompilerIf #PB_Compiler_Thread = 0
  CompilerError "The IDE tests must be compiled in thread mode: use PureUnitOptions(MainCode, ThreadOnly)"
CompilerEndIf

IncludePath "../"
XIncludeFile "PureBasicIncludes.pb"

;- Procedures of PureBasic.pb (not included)

; Called by MessageRequesterSafe() before any requester of the IDE: a requester would block the tests
; forever (and the IDE code must not need one when it is used correctly)
Procedure CloseSplashScreen()
  Fail("The IDE code opened a MessageRequester()")
EndProcedure

Procedure ShutdownIDE()
  Fail("The IDE code called ShutdownIDE()")
EndProcedure

;- Startup, like in PureBasic.pb (without ParseCommandline() and OSStartupCode())

Global UnitTestDirectory$ = GetTemporaryDirectory() + "PureBasicIDE_UnitTests_" + Hex(Date()) + Hex(Random($FFFFFF)) + #Separator
CreateDirectory(UnitTestDirectory$)

CompilerIf #SpiderBasic
  PureBasicPath$ = GetEnvironmentVariable("SPIDERBASIC_HOME")
CompilerElse
  PureBasicPath$ = GetEnvironmentVariable("PUREBASIC_HOME")
CompilerEndIf
If PureBasicPath$ <> "" And Right(PureBasicPath$, 1) <> #Separator
  PureBasicPath$ + #Separator
EndIf

PreferencesFile$     = UnitTestDirectory$ + #PreferenceFileName$
TemplatesFile$       = UnitTestDirectory$ + "Templates.prefs"
AddToolsFile$        = UnitTestDirectory$ + "Tools.prefs"
HistoryDatabaseFile$ = UnitTestDirectory$ + "History.db"
UpdateCheckFile$     = UnitTestDirectory$ + "UpdateCheck.xml"

InitToolbar()           ; must be before LoadPreferences()
InitSyntaxCheckArrays() ; must be before LoadPreferences()
LoadPreferences()       ; no file: all the default settings
LoadLanguage()
InitSyntaxHighlighting()

;- Helpers

ProcedureUnitShutdown TestEnvironmentShutdown()
  DeleteDirectory(UnitTestDirectory$, "", #PB_FileSystem_Recursive | #PB_FileSystem_Force)
EndProcedureUnit

; Write Code$ to a file of the temporary directory (UTF-8 with BOM, like the IDE), returns the full path
Procedure.s WriteTestSource(Code$, Name$ = "Test.pb")
  Protected File$ = UnitTestDirectory$ + Name$
  If CreateFile(#FILE_ScanSource, File$, #PB_UTF8)
    WriteStringFormat(#FILE_ScanSource, #PB_UTF8)
    WriteString(#FILE_ScanSource, Code$)
    CloseFile(#FILE_ScanSource)
  Else
    Fail("Cannot create " + File$)
  EndIf
  ProcedureReturn File$
EndProcedure

Global TestSourceWindow

; Open Code$ as the active source, in an editor in an invisible window, with the cursor on the first '^' of
; Code$ (which is removed). Close it with CloseTestSource()
Procedure OpenTestSource(Code$)
  Protected Position = FindString(Code$, "^") - 1, *Text
  
  Code$ = RemoveString(Code$, "^", #PB_String_CaseSensitive, 1, 1)
  
  TestSourceWindow = OpenWindow(#PB_Any, 0, 0, 400, 200, "", #PB_Window_Invisible)
  CreateStatusBar(#STATUSBAR, WindowID(TestSourceWindow))
  AddStatusBarField(100)
  AddStatusBarField(100)
  
  AddElement(FileList())
  FileList()\IsCode = #True
  FileList()\EditorGadget = ScintillaGadget(#PB_Any, 0, 0, 400, 150, 0)
  FileList()\Parser\Encoding = 1
  *ActiveSource = @FileList()
  
  ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_SETCODEPAGE, #SC_CP_UTF8)
  *Text = UTF8(Code$)
  ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_SETTEXT, 0, *Text)
  FreeMemory(*Text)
  If Position >= 0
    ScintillaSendMessage(*ActiveSource\EditorGadget, #SCI_GOTOPOS, Position)
  EndIf
  
  FullSourceScan(*ActiveSource)
  SortParserData(@*ActiveSource\Parser, *ActiveSource)
  GetCursorPosition()
EndProcedure

Procedure CloseTestSource()
  ChangeCurrentElement(FileList(), *ActiveSource)
  FreeSourceItemArray(@*ActiveSource\Parser)
  DeleteElement(FileList())
  *ActiveSource = 0
  FreeStatusBar(#STATUSBAR)
  CloseWindow(TestSourceWindow)
EndProcedure

; The tests run without the compiler, so there is no list of the PB functions: define one
Procedure SetTestPBFunction(Name$, Proto$ = "()")
  Dim BasicFunctions.FunctionEntry(1)
  BasicFunctions(0)\Name$  = Name$
  BasicFunctions(0)\Proto$ = Proto$
  PokeS(@BasicFunctions(0)\AsciiBuffer[0], Name$, 255, #PB_Ascii)
  BasicFunctions(0)\Ascii  = @BasicFunctions(0)\AsciiBuffer[0]
  NbBasicFunctions = 1
  
  RadixFree(BasicFunctionsTree)
  RadixInsert(BasicFunctionsTree, Name$, 1) ; index+1
  ClearMap(BasicFunctionMap())
  BasicFunctionMap(UCase(Name$)) = 1
EndProcedure

; PureUnit runs the tests in a random order: the function of SetTestPBFunction() must not be seen by the next test
ProcedureUnitAfter ResetTestPBFunctions()
  NbBasicFunctions = 0
  RadixFree(BasicFunctionsTree)
  ClearMap(BasicFunctionMap())
EndProcedureUnit
