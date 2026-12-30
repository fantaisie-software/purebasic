; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the display of the macro error window (DisplayMacroError.pb, CodeViewer.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The module separator was shown as ": :", and the error line was unreadable with a dark color scheme
; https://www.purebasic.fr/english/viewtopic.php?t=88918
ProcedureUnit MacroError_ModuleSeparatorAndColors()
  Protected Length, *Buffer, Line$
  Protected NewList MacroLines.s()
  
  AddElement(FileList())
  *ActiveSource = @FileList()
  *ActiveSource\Parser\Encoding = 1
  
  OpenWindow(#WINDOW_Main, 0, 0, 400, 300, "", #PB_Window_Invisible)
  
  Line$ = "Interface IObject Extends Collection::IObject"
  AddElement(MacroLines())
  MacroLines() = Line$
  
  DisplayMacroError(1, MacroLines())
  
  Length = ScintillaSendMessage(#GADGET_MacroError_Scintilla, #SCI_GETLENGTH)
  *Buffer = AllocateMemory(Length + 1)
  ScintillaSendMessage(#GADGET_MacroError_Scintilla, #SCI_GETTEXT, Length + 1, *Buffer)
  Assert(FindString(PeekS(*Buffer, -1, #PB_UTF8), Line$), "module separator")
  FreeMemory(*Buffer)
  
  Assert(ScintillaSendMessage(#GADGET_MacroError_Scintilla, #SCI_GETELEMENTCOLOUR, #SC_ELEMENT_SELECTION_INACTIVE_BACK) & $FFFFFF = Colors(#COLOR_Selection)\DisplayValue, "inactive selection background")
  Assert(ScintillaSendMessage(#GADGET_MacroError_Scintilla, #SCI_GETELEMENTCOLOUR, #SC_ELEMENT_SELECTION_INACTIVE_TEXT) & $FFFFFF = Colors(#COLOR_SelectionFront)\DisplayValue, "inactive selection text")
  
  CloseWindow(#WINDOW_MacroError)
EndProcedureUnit
