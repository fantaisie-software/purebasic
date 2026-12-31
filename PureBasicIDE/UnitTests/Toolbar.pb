; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the IDE toolbar (ToolbarManagement.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The relative path of an external icon was relative to the current directory
; https://www.purebasic.fr/english/viewtopic.php?t=90001
ProcedureUnit Toolbar_ExternalIconPath()
  CompilerIf #CompileWindows
    PureBasicPath$ = "C:\PureBasic\"
    AssertString(ExternalToolbarIconPath("External:Icons\Run.png"), "C:\PureBasic\Icons\Run.png")
    AssertString(ExternalToolbarIconPath("External:Run.png"), "C:\PureBasic\Run.png")
    AssertString(ExternalToolbarIconPath("External:D:\Icons\Run.png"), "D:\Icons\Run.png", "already absolute")
    AssertString(ExternalToolbarIconPath("External:D:/Icons/Run.png"), "D:\Icons\Run.png", "already absolute, with /")
  CompilerElse
    PureBasicPath$ = "/opt/purebasic/"
    AssertString(ExternalToolbarIconPath("External:Icons/Run.png"), "/opt/purebasic/Icons/Run.png")
    AssertString(ExternalToolbarIconPath("External:Run.png"), "/opt/purebasic/Run.png")
    AssertString(ExternalToolbarIconPath("External:/home/user/Run.png"), "/home/user/Run.png", "already absolute")
  CompilerEndIf
EndProcedureUnit
