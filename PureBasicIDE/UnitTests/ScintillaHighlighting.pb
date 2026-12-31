; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the editor gadget (ScintillaHighlighting.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; On macOS, the text is only drawn and clickable inside the Scintilla content, which kept its width when the editor
; became wider: the clicks in the right part were ignored
; https://www.purebasic.fr/english/viewtopic.php?t=84024
ProcedureUnit ResizeEditorGadget_ContentWidth()
  Protected Window, Gadget, ScrollWidth
  
  Window = OpenWindow(#PB_Any, 0, 0, 400, 300, "Test", #PB_Window_Invisible)
  Assert(Window)
  Gadget = ScintillaGadget(#PB_Any, 0, 0, 1, 1, 0)
  Assert(Gadget)
  
  ResizeEditorGadget(Gadget, 0, 0, 3000, 200)
  Assert(GadgetWidth(Gadget) = 3000)
  CompilerIf #CompileMacCocoa
    Assert(ScintillaSendMessage(Gadget, #SCI_GETSCROLLWIDTH) >= 3000, "content as wide as the editor")
  CompilerEndIf
  
  ; the width needed by a long line isn't lost when the editor is resized
  ScintillaSendMessage(Gadget, #SCI_SETSCROLLWIDTH, 5000)
  ResizeEditorGadget(Gadget, 0, 0, 3500, 200)
  ScrollWidth = ScintillaSendMessage(Gadget, #SCI_GETSCROLLWIDTH)
  Assert(ScrollWidth = 5000, "content of the long line kept: " + Str(ScrollWidth))
  
  CloseWindow(Window)
EndProcedureUnit
