; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the debugger tooltip of the editor (IDEDebugger.pb). The code of HighlightingEngine.pb it uses is tested here
; too, as it's only compiled with the IDE or the debugger.

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Return the expression of the debugger tooltip for the word at the '^' of Line$
Procedure.s TooltipExpression(Line$)
  Protected Column = FindString(Line$, "^") - 1
  ProcedureReturn GetDebuggerTooltipExpression(RemoveString(Line$, "^"), Column)
EndProcedure

ProcedureUnit Tooltip_Expression()
  AssertString(TooltipExpression("a = Va^lue + 1"), "Value")
  AssertString(TooltipExpression("a = Position\Sub[2]\x^ + 1"), "Position\Sub[2]\x")
  AssertString(TooltipExpression("Li^st() = 1"), "List()")
  AssertString(TooltipExpression(~"a\\Ma^p(\"b)\", (1)) + (2)"), ~"a\\Map(\"b)\", (1))", "the key of a field")
  AssertString(TooltipExpression(~"a\\Ma^p(~\"b\\\")\") + (2)"), ~"a\\Map(~\"b\\\")\")", "escaped string")
  AssertString(TooltipExpression("a\Ma^p(1 ; )"), "a\Map", "not closed")
  AssertString(TooltipExpression("Fun^ction(1)"), "Function", "could be a function")
EndProcedureUnit

; https://www.purebasic.fr/english/viewtopic.php?t=89737
; The object of the With was ignored
ProcedureUnit Tooltip_With()
  AssertString(TooltipExpression("  \so^mething() = 1"), "\something()", "the With is on a previous line")
  AssertString(TooltipExpression("  a = \Sub\x^"), "\Sub\x")
  AssertString(TooltipExpression(~"  \\not^hing(\"ptb\") = 1"), ~"\\nothing(\"ptb\")", "with a key")
  AssertString(TooltipExpression("With myMap() : \so^mething() = 1 : EndWith"), "myMap()\something()", "same line")
  AssertString(TooltipExpression("With a : \x = 1 : EndWith : \x^ = 1"), "", "after the EndWith")
  AssertString(TooltipExpression("With a : b\x^ = 1 : EndWith"), "b\x", "another object")
EndProcedureUnit

; The keyword before the '\' was used as the object
ProcedureUnit Tooltip_WithAfterKeyword()
  AssertString(TooltipExpression("Debug \Si^ze"), "\Size")
  AssertString(TooltipExpression("  debug" + #TAB$ + "\Sub\Si^ze"), "\Sub\Size", "tab and case")
  AssertString(TooltipExpression("If \Li^st() = 1"), "\List()")
  AssertString(TooltipExpression("If a = 1 And \Si^ze"), "\Size")
  AssertString(TooltipExpression("ForEach \Li^st()"), "\List()")
  AssertString(TooltipExpression("ProcedureReturn \Si^ze"), "\Size")
  AssertString(TooltipExpression(~"Case \\Ma^p(\"a\")"), ~"\\Map(\"a\")")
  AssertString(TooltipExpression("x = 1 + \Si^ze"), "\Size")
  AssertString(TooltipExpression("With a : Debug \x^ : EndWith"), "a\x", "same line")
  AssertString(TooltipExpression("Debug \x^"), "\x")

  AssertString(TooltipExpression("Position \x^ = 1"), "Position \x", "a space in a path")
  AssertString(TooltipExpression("*Next \x^ = 1"), "*Next \x", "a pointer named like a keyword")
  AssertString(TooltipExpression("a\Next \x^ = 1"), "a\Next \x", "a field named like a keyword")
EndProcedureUnit

ProcedureUnit Tooltip_FindWithObject()
  Protected Object.String
  
  Assert(FindWithObject("With myMap()", @Object))
  AssertString(Object\s, "myMap()")
  Assert(FindWithObject(#TAB$ + "with" + #TAB$ + "*p\Sub[1] ; comment", @Object))
  AssertString(Object\s, "*p\Sub[1]", "tabs, case and comment")
  Assert(FindWithObject("a = 1 : With Position.Point", @Object))
  AssertString(Object\s, "Position", "without the type")
  Assert(FindWithObject("With *p.Geo::Point\Sub", @Object))
  AssertString(Object\s, "*p\Sub", "type of a module")
  Assert(FindWithObject("With Geo::Position", @Object))
  AssertString(Object\s, "Geo::Position", "object of a module")
  Assert(FindWithObject(~"With m(\"a;b:c\")", @Object))
  AssertString(Object\s, ~"m(\"a;b:c\")", "separators in a string")
  Assert(FindWithObject(~"With m(~\"a\\\":b\")", @Object))
  AssertString(Object\s, ~"m(~\"a\\\":b\")", "escaped string")
  
  Assert(FindWithObject("  EndWith", @Object))
  AssertString(Object\s, "")
  Assert(FindWithObject("Procedure.s Test()", @Object))
  AssertString(Object\s, "", "a With can't start before the procedure")
  
  Assert(FindWithObject("", @Object) = #False)
  Assert(FindWithObject("; With a", @Object) = #False, "comment")
  Assert(FindWithObject(~"Debug \": With a\"", @Object) = #False, "string")
  Assert(FindWithObject(~"Debug \"not closed : With a", @Object) = #False)
  Assert(FindWithObject("Debug ':'", @Object) = #False)
  Assert(FindWithObject("WithFlag = 1 : a\With = 2", @Object) = #False, "other names")
EndProcedureUnit
