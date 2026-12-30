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
ProcedureUnit Toolbar_RelativeIconPath()
  PureBasicPath$ = UnitTestDirectory$
  CreateDirectory(UnitTestDirectory$ + "Icons")
  
  CreateImage(0, 16, 16)
  Assert(SaveImage(0, UnitTestDirectory$ + "Icons" + #Separator + "Test.bmp"))
  FreeImage(0)
  
  SetCurrentDirectory(GetTemporaryDirectory())
  
  ToolbarItemCount = 1
  Toolbar(1)\Name$   = "External:Icons" + #Separator + "Test.bmp"
  Toolbar(1)\Action$ = "Menu:New"
  
  OpenWindow(#WINDOW_Main, 0, 0, 400, 300, "", #PB_Window_Invisible)
  Assert(CreateIDEToolbar())
  Assert(Toolbar(1)\Image And IsImage(Toolbar(1)\Image), "icon loaded")
  
  FreeIDEToolbar()
EndProcedureUnit
