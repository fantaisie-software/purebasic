; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the macro error window (DisplayMacroError.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Returns the text displayed by the macro error window for the given line of code
Procedure.s MacroErrorText(Line$, Encoding)
  NewList MacroLines.s()
  AddElement(MacroLines())
  MacroLines() = Line$
  
  If ListSize(FileList()) = 0
    AddElement(FileList())
  EndIf
  *ActiveSource = @FileList()
  *ActiveSource\Parser\Encoding = Encoding
  
  If IsWindow(#WINDOW_Main) = 0
    OpenWindow(#WINDOW_Main, 0, 0, 400, 300, "", #PB_Window_Invisible)
  EndIf
  
  DisplayMacroError(1, MacroLines())
  
  Protected Length, *Buffer, Text$
  Length = ScintillaSendMessage(#GADGET_MacroError_Scintilla, #SCI_GETLENGTH)
  *Buffer = AllocateMemory(Length + 1)
  ScintillaSendMessage(#GADGET_MacroError_Scintilla, #SCI_GETTEXT, Length + 1, *Buffer)
  
  If Encoding
    Text$ = PeekS(*Buffer, -1, #PB_UTF8)
  Else
    Text$ = PeekS(*Buffer, -1, #PB_Ascii)
  EndIf
  
  FreeMemory(*Buffer)
  CloseWindow(#WINDOW_MacroError)
  
  ProcedureReturn RTrim(RTrim(Text$, Chr(10)), Chr(13))
EndProcedure

; The accents were lost with an UTF-8 source
; https://www.purebasic.fr/english/viewtopic.php?t=90041
ProcedureUnit MacroError_Accents()
  Protected Line$
  Line$ = "a$ = " + Chr(34) + "été àçè" + Chr(34)
  AssertString(MacroErrorText(Line$, 1), Line$, "UTF-8 source")
  AssertString(MacroErrorText(Line$, 0), Line$, "ASCII source")
EndProcedureUnit
