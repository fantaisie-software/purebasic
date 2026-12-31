; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the properties of the form designer (FormDesigner/mainevents.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

#SplitterPositionRow = 20

; Creates what the form designer needs, once for all the tests
Procedure InitFormDesigner()
  If IsWindow(#WINDOW_Main)
    ProcedureReturn
  EndIf
  
  OpenWindow(#WINDOW_Main, 0, 0, 400, 400, "", #PB_Window_Invisible) ; used by InitVars()
  CanvasGadget(#GADGET_Form, 0, 0, 100, 100)
  ScrollBarGadget(#GADGET_Form_ScrollH, 0, 0, 100, 10, 0, 10, 1)
  ScrollBarGadget(#GADGET_Form_ScrollV, 0, 0, 10, 100, 0, 10, 1, #PB_ScrollBar_Vertical)
  InitVars()
  FD_Init()
  
  ContainerGadget(#Form_GridContainer, 100, 0, 300, 400)
  propgrid = GridGadget(0, 0, 300, 400, #WINDOW_Main, 3, 0, 20, 100, P_FontGrid, #P_FontGridSize, 0, #Form_GridContainer)
  propgrid_combo = grid_CreateComboBox(propgrid)
  propgrid_proccombo = grid_CreateComboBox(propgrid)
  CloseGadgetList()
EndProcedure

Procedure.s SplitterPosition()
  ProcedureReturn grid_GetCellString(propgrid, 2, #SplitterPositionRow)
EndProcedure

; Types a value as splitter position
Procedure SetSplitterPosition(Value$)
  grid_SetCellString(propgrid, 2, #SplitterPositionRow, Value$)
  FD_ProcessEventGridGadget(2, #SplitterPositionRow)
EndProcedure

; The splitter position is in the same units as the code, the state is in pixels.
; The units only differ with a DPI scaling, in a program compiled with --dpiaware (PureUnit doesn't use it)
; https://github.com/fantaisie-software/purebasic/pull/653
Procedure CheckSplitterPosition(Flags, Width, Height, Scaled)
  Protected Label$
  
  InitFormDesigner()
  
  AddElement(FormWindows())
  AddElement(FormWindows()\FormGadgets())
  FormWindows()\FormGadgets()\type = #Form_Type_Splitter
  FormWindows()\FormGadgets()\flags = Flags
  FormWindows()\FormGadgets()\x2 = DesktopScaledX(Width)
  FormWindows()\FormGadgets()\y2 = DesktopScaledY(Height)
  FormWindows()\FormGadgets()\state = Scaled
  
  FD_SelectGadget(FormWindows()\FormGadgets())
  Label$ = grid_GetCellString(propgrid, 1, #SplitterPositionRow)
  AssertString(Label$, Language("Form", "SplitterPosition"))
  AssertString(SplitterPosition(), "100")
  
  FD_ProcessEventGridGadget(2, #SplitterPositionRow)
  Assert(FormWindows()\FormGadgets()\state = Scaled, "same position")
  
  ; outside of the splitter: the previous position is put back
  SetSplitterPosition("250")
  Assert(FormWindows()\FormGadgets()\state = Scaled, "position too big")
  AssertString(SplitterPosition(), "100")
  AssertString(grid_GetCellString(propgrid, 1, #SplitterPositionRow), Label$)
  
  propgrid_gadget = 0
  DeleteElement(FormWindows())
EndProcedure

ProcedureUnit SplitterPosition_Vertical()
  CheckSplitterPosition(FlagValue("#PB_Splitter_Vertical"), 200, 400, DesktopScaledX(100))
EndProcedureUnit

ProcedureUnit SplitterPosition_Horizontal()
  CheckSplitterPosition(0, 400, 200, DesktopScaledY(100))
EndProcedureUnit
