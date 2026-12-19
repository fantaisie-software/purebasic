; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software and Gaetan DUPONT-PANON. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------
CompilerSelect #PB_Compiler_OS
  CompilerCase #PB_OS_Windows
    #Slash = '\'
    #BadSlash = '/'
  CompilerDefault
    #Slash = '/'
    #BadSlash = '\'
CompilerEndSelect

Procedure.i EqualPathLen (s1$, s2$)
  ; -- return length of identical part of the paths in s1$ and s2$
  Protected maxEqual, temp, equal, ret
  Protected *p1.Character, *p2.Character
  
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    s1$ = UCase(s1$)
    s2$ = UCase(s2$)
  CompilerEndIf
  
  maxEqual = Len(s1$)
  temp = Len(s2$)
  If maxEqual > temp
    maxEqual = temp
  EndIf
  
  *p1 = @s1$
  *p2 = @s2$
  equal = 0
  ret = 0
  While equal < maxEqual And *p1\c = *p2\c
    equal + 1
    If *p1\c = #Slash
      ret = equal
    EndIf
    *p1 + SizeOf(character)
    *p2 + SizeOf(character)
  Wend
  
  ProcedureReturn ret
EndProcedure
Procedure.s RelativePath (baseDir$, absPath$)
  ; -- convert an absolute path to a relative one
  ; in : baseDir$: full name of a directory, with trailing (back)slash
  ;      absPath$: full name of a path to a directory or file
  ; out: absPath$ converted, so that it is relative to baseDir$
  Protected equal, s, i, parent$, ret$=""
  
  CompilerIf #PB_Compiler_OS = #PB_OS_Windows
    If UCase(Left(baseDir$, 1)) <> UCase(Left(absPath$, 1))
      ProcedureReturn absPath$  ; can't build a relative path
    EndIf
  CompilerEndIf
  
  baseDir$ = ReplaceString(baseDir$, Chr(#BadSlash), Chr(#Slash))
  absPath$ = ReplaceString(absPath$, Chr(#BadSlash), Chr(#Slash))
  equal = EqualPathLen(baseDir$, absPath$)
  
  s = CountString(Mid(baseDir$, equal+1), Chr(#Slash))
  parent$ = ".." + Chr(#Slash)
  For i = 1 To s
    ret$ + parent$
  Next
  
  ProcedureReturn ret$ + Mid(absPath$, equal+1)
EndProcedure
Procedure OpenDoc(doc.s)
  CompilerIf #PB_Compiler_OS=#PB_OS_MacOS
    RunProgram("open",doc,"",#PB_Program_Open)
  CompilerElse
    RunProgram(doc)
  CompilerEndIf
EndProcedure

; Column widths of the properties grid, in pixels: the fold icons, the property names,
; and the values, which always keep a part of the width even when the panel is narrow
Procedure FD_PropGridColumnWidths()
  Protected available, namewidth, valuewidth, minvaluewidth
  
  grid_SetColumnWidth(propgrid, 0, DesktopScaledX(20))
  
  ; the value column always fits the button of the combobox and spin cells, even if the
  ; grid then scrolls horizontally: a narrower cell can't be drawn
  minvaluewidth = DesktopScaledX(40)
  If minvaluewidth < grid_ComboButtonWidth() + DesktopScaledX(8)
    minvaluewidth = grid_ComboButtonWidth() + DesktopScaledX(8)
  EndIf
  
  ; the grid draws 1 pixel before the first column, and 1 pixel after each column for its separator
  available = grid_GadgetInnerWidth(propgrid) - grid_GetColumnWidth(propgrid, 0) - 4
  If available < 0
    available = 0
  EndIf
  
  grid_SetColumnWidth(propgrid, 1)
  namewidth = grid_GetColumnWidth(propgrid, 1)
  If namewidth > available * 60 / 100
    namewidth = available * 60 / 100
    grid_SetColumnWidth(propgrid, 1, namewidth)
  EndIf
  
  valuewidth = available - namewidth
  If valuewidth < minvaluewidth
    valuewidth = minvaluewidth
  EndIf
  grid_SetColumnWidth(propgrid, 2, valuewidth)
EndProcedure

; Colors of a new Form Designer grid in the dark theme (the light one keeps the grid's own colors).
; The Tools Panel colors are then applied to the property grid by ToolsPanel_ApplyColors().
;
Procedure FD_ApplyGridTheme(grid)
  If ActiveColorSet = #COLORSET_Dark
    grid_SetGadgetColor(grid, #Grid_Color_Background, RGB(32, 32, 32))
    grid_SetGadgetColor(grid, #Grid_Color_CheckboxBackground, RGB(32, 32, 32))
    grid_SetDefaultStyle(grid, P_FontGrid, #P_FontGridSize, RGB(235, 235, 235))
    grid_SetGadgetColor(grid, #Grid_Color_HeaderBackground, RGB(45, 45, 45))
    grid_SetGadgetColor(grid, #Grid_Color_HeaderText, RGB(220, 220, 220))
    grid_SetGadgetColor(grid, #Grid_Color_SelectAllButton, RGB(60, 60, 60))
    grid_SetGadgetColor(grid, #Grid_Color_LineLight, RGB(60, 60, 60))
    grid_SetGadgetColor(grid, #Grid_Color_LineDark, RGB(85, 85, 85))
    grid_SetGadgetColor(grid, #Grid_Color_CellFirstSelected, RGBA(50, 80, 120, 200))
    grid_SetGadgetColor(grid, #Grid_Color_CellSelected, RGBA(40, 65, 100, 200))
    grid_SetGadgetColor(grid, #Grid_Color_ButtonBackground, RGB(60, 60, 60))
    grid_SetGadgetColor(grid, #Grid_Color_ButtonHighlight, RGB(75, 75, 75))
    grid_SetGadgetColor(grid, #Grid_Color_ButtonBorder, RGB(110, 110, 110))
    grid_SetGadgetColor(grid, #Grid_Color_ButtonArrow, RGB(220, 220, 220))
    grid_SetGadgetColor(grid, #Grid_Color_ListBackground, RGB(45, 45, 45))
    grid_SetGadgetColor(grid, #Grid_Color_ListText, RGB(235, 235, 235))
    grid_SetGadgetColor(grid, #Grid_Color_ListSelected, RGB(60, 90, 130))
  EndIf
EndProcedure

; Drawing functions for special cells in grid gadget
Procedure DrawFileRequester(x,y,width,height,col,row)
  Protected address, text.s, x1, y1
  
  height - 1
  width - 2
  
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  DrawingFont(FontID(#Form_Font))
  address = grid_GetCellData(propgrid,col,row)
  text.s = ""
  
  If address
    text.s = PeekS(grid_GetCellData(propgrid,col,row))
    DrawText(x,y,text, ToolsPanelFrontColor)
  EndIf
  
  x1 = x + TextWidth(text) + DesktopScaledX(3)
  y1 = y
  width = width + x - x1
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(18),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  x = x1 + (width - TextWidth("...")) / 2
  y = y1 - DesktopScaledY(2)
  DrawingFont(FontID(#Form_Font))
  DrawText(x,y,"...",grid_color_button_text)
EndProcedure
Procedure DrawFontPicker(x,y,width,height,col,row)
  Protected address, text.s, x1, y1
  
  height - 1
  width - 2
  
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  DrawingFont(FontID(#Form_Font))
  address = grid_GetCellData(propgrid,col,row)
  text.s = ""
  
  If address
    text.s = PeekS(grid_GetCellData(propgrid,col,row))
    DrawText(x,y,text, ToolsPanelFrontColor)
  EndIf
  
  x1 = x + TextWidth(text) + DesktopScaledX(3)
  y1 = y
  width = width + x - x1
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, height,DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  x = x1 + (width - TextWidth("...")) / 2
  y = y1 - DesktopScaledY(2)
  DrawingFont(FontID(#Form_Font))
  DrawText(x,y,"...",grid_color_button_text)
EndProcedure
Procedure DrawColorPicker(x,y,width,height,col,row)
  Protected color, x1, y1
  
  height - 1
  width - 2
  
  color = grid_GetCellData(propgrid,col,row)
  
  If color > -1
    DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
    Box(x,y,DesktopScaledX(32),height,color)
  Else
    DrawingMode(#PB_2DDrawing_Outlined)
  EndIf
  DrawingMode(#PB_2DDrawing_Outlined)
  Box(x,y,DesktopScaledX(32),height,RGB(0,0,0))
  
  x1 = x + DesktopScaledX(34)
  y1 = y
  width = width - DesktopScaledX(34)
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, height,DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  x = x1 + (width - TextWidth("...")) / 2
  y = y1 - DesktopScaledY(2)
  DrawingFont(FontID(#Form_Font))
  DrawText(x,y,"...",grid_color_button_text)
EndProcedure
Procedure DrawButton(x1,y1,width,height,col,row)
  Protected caption.s, x, y
  
  height - 1
  width - 2
  
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(8))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(9),width-2, DesktopScaledY(7),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(18),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  DrawingFont(FontID(#Form_Font))
  caption.s = Language("Form", "Select")
  x = x1 + (width- TextWidth(caption)) / 2
  y = y1 + (DesktopScaledY(18) - TextHeight(caption)) / 2
  DrawText(x,y,caption,grid_color_button_text)
EndProcedure
Procedure DrawButtonB(x1,y1,width,height,col,row)
  Protected caption.s, x, y
  
  height - 1
  width - 2
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(22),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  DrawingFont(FontID(#Form_Font))
  caption.s = Language("Form", "Select")
  x = x1 + (width- TextWidth(caption)) / 2
  y = y1 + (DesktopScaledY(22) - TextHeight(caption)) / 2
  DrawText(x,y,caption,grid_color_button_text)
EndProcedure
Procedure DrawButtonC(x1,y1,width,height,col,row)
  Protected caption.s, x, y
  
  height - 1
  width - 2
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(22),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  DrawingFont(FontID(#Form_Font))
  caption.s = Language("Form", "SetRelativePath")
  x = x1 + (width- TextWidth(caption)) / 2
  y = y1 + (DesktopScaledY(22) - TextHeight(caption)) / 2
  DrawText(x,y,caption,grid_color_button_text)
EndProcedure
Procedure DrawUp(x1,y1,width,height,col,row)
  Protected x, y
  
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(22),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  x = x1 + (width - ImageWidth(#Img_Up)) / 2
  y = y1 + (DesktopScaledY(22) - ImageHeight(#Img_Up)) / 2
  DrawAlphaImage(ImageID(#Img_Up),x,y)
EndProcedure
Procedure DrawDown(x1,y1,width,height,col,row)
  Protected x, y
  
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(22),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  x = x1 + (width - ImageWidth(#Img_Down)) / 2
  y = y1 + (DesktopScaledY(22) - ImageHeight(#Img_Down)) / 2
  DrawAlphaImage(ImageID(#Img_Down),x,y)
EndProcedure
Procedure DrawDelete(x1,y1,width,height,col,row)
  Protected x, y
  
  DrawingMode(#PB_2DDrawing_Gradient)
  BackColor(grid_color_button_top)
  FrontColor(grid_color_button_mid)
  LinearGradient(x1+1,y1+1,x1+1, y1+DesktopScaledY(9))
  Box(x1+1,y1+1,width-2, DesktopScaledY(10))
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  Box(x1+1,y1+DesktopScaledY(11),width-2, DesktopScaledY(9),grid_color_button_bottom)
  DrawingMode(#PB_2DDrawing_Outlined)
  RoundBox(x1,y1,width, DesktopScaledY(22),DesktopScaledX(3),DesktopScaledY(3),grid_color_button_border)
  DrawingMode(#PB_2DDrawing_Transparent | #PB_2DDrawing_NativeText)
  x = x1 + (width - ImageWidth(#Img_Delete)) / 2
  y = y1 + (DesktopScaledY(22) - ImageHeight(#Img_Delete)) / 2
  DrawAlphaImage(ImageID(#Img_Delete),x,y)
EndProcedure

; Images manager
Procedure ImageManager(img.s)
  
  If Not FindMapElement(Images(),img)
    Images(img) = LoadImage(#PB_Any,img)
  EndIf
  
  ProcedureReturn Images(img)
EndProcedure
Procedure AddImage(img.s)
  ForEach FormWindows()\FormImg()
    If img = FormWindows()\FormImg()\img
      ProcedureReturn @FormWindows()\FormImg()
      Break
    EndIf
  Next
  
  AddElement(FormWindows()\FormImg())
  FormWindows()\FormImg()\img = img
  FormWindows()\FormImg()\inline = inlineimg
  FormWindows()\FormImg()\pbany = FormVariable
  ProcedureReturn @FormWindows()\FormImg()
EndProcedure
Procedure CleanImageList()
  Protected found
  
  PushListPosition(FormWindows())
  ForEach FormWindows()
    ForEach FormWindows()\FormImg()
      found = 0
      
      ForEach FormWindows()\FormGadgets()
        If FormWindows()\FormGadgets()\image = @FormWindows()\FormImg()
          found = 1
          Break
        EndIf
      Next
      
      ForEach FormWindows()\FormMenus()
        If FormWindows()\FormMenus()\icon = @FormWindows()\FormImg()
          found = 1
          Break
        EndIf
      Next
      
      ForEach FormWindows()\FormStatusbars()
        If FormWindows()\FormStatusbars()\img = @FormWindows()\FormImg()
          found = 1
          Break
        EndIf
      Next
      
      ForEach FormWindows()\FormToolbars()
        If FormWindows()\FormToolbars()\img = @FormWindows()\FormImg()
          found = 1
          Break
        EndIf
      Next
      
      If Not found ; image is used nowhere, delete it!
        DeleteElement(FormWindows()\FormImg())
      EndIf
    Next
  Next
  
  PopListPosition(FormWindows())
EndProcedure

Procedure FormChanges(change.b)
  If ListSize(FormWindows())
    FormWindows()\changes_monitor = change
    UpdateSourceStatus(change)
    
    If change = 0
      FormWindows()\changes_code = 0
    EndIf
  EndIf
EndProcedure
