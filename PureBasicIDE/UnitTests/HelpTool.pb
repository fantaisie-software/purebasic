; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the help tool (HelpTool.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Umlauts and accents in the syntax line of a help page
; https://www.purebasic.fr/english/viewtopic.php?t=90055
ProcedureUnit ColorCode_NonAsciiNames()
  Protected Result$

  SetUpHighlightingColors()
  Result$ = HelpTool_ColorCode("Ergebnis = CanvasGadget(#Gadget, x, y, Breite, Höhe [, Größe])")
  Assert(FindString(Result$, "Höhe"), Result$)
  Assert(FindString(Result$, "Größe"), Result$)
  Assert(FindString(Result$, "<span class='s4'>#Gadget</span>"), Result$) ; still colored
EndProcedureUnit
