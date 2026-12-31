; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the procedure browser code (ProcedureBrowser.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Jump from the '^' of Code$, return the line (1 based) of the cursor, or 0 if there was no jump
Procedure JumpFrom(Code$)
  Protected Line
  
  OpenTestSource(Code$)
  If JumpToProcedure()
    GetCursorPosition()
    Line = *ActiveSource\CurrentLine
  EndIf
  CloseTestSource()
  
  ProcedureReturn Line
EndProcedure

; The same procedure name in the global scope (line 1) and in a module (line 6)
Procedure.s JumpCode(Line$)
  ProcedureReturn "Procedure Init(a) : EndProcedure" + #LF$ +
                  "DeclareModule Geo" + #LF$ +
                  "  Declare Init(a)" + #LF$ +
                  "EndDeclareModule" + #LF$ +
                  "Module Geo" + #LF$ +
                  "  Procedure Init(a)" + #LF$ +
                  "    " + Line$ + #LF$ +
                  "  EndProcedure" + #LF$ +
                  "EndModule"
EndProcedure

; Main:: is the global scope (since PB 6.60)
ProcedureUnit JumpToProcedure_MainPrefix()
  Assert(JumpFrom(JumpCode("Main::In^it(1)")) = 1, "Main:: goes to the global scope")
  Assert(JumpFrom(JumpCode("main::In^it(1)")) = 1, "case insensitive")
  Assert(JumpFrom(JumpCode("In^it(1)")) = 6, "without prefix: the procedure of the module")
  Assert(JumpFrom(JumpCode("Geo::In^it(1)")) = 6, "with the prefix of the module")
EndProcedureUnit

; A module can have its own version of a PB function (since PB 6.60), its calls are not recorded by the source parser
ProcedureUnit JumpToProcedure_ModuleOverridesPBFunction()
  Protected Outside$
  
  SetTestPBFunction("Init")
  Assert(JumpFrom(JumpCode("In^it(1)")) = 6, "inside the module")
  Assert(JumpFrom(JumpCode("x = Foo(Geo::In^it (1))")) = 6, "with the module prefix")
  Assert(JumpFrom(JumpCode("In^it = 1")) = 0, "not a call")
  Assert(JumpFrom(JumpCode("*Object\In^it(1)")) = 0, "an interface method")
  Assert(JumpFrom(JumpCode("*Object \ In^it(1)")) = 0, "an interface method, with spaces")
  Assert(JumpFrom(JumpCode("Interface Test" + #LF$ + "In^it(a)" + #LF$ + "EndInterface")) = 0, "the definition of an interface method")
  
  ; (the procedure of the global scope on line 1 is not valid with the name of a PB function)
  Outside$ = Mid(JumpCode(""), Len("Procedure Init(a) : EndProcedure") + 1) + #LF$
  Assert(JumpFrom(Outside$ + "In^it(1)") = 0, "the PB function, outside the module")
  Assert(JumpFrom(Outside$ + "Geo::In^it(1)") = 6, "outside, with the module prefix")
  Assert(JumpFrom(Outside$ + "UseModule Geo" + #LF$ + "In^it(1)") = 0, "UseModule doesn't replace the PB function")
  Assert(JumpFrom(ReplaceString(Outside$, "    " + #LF$, "    Main::In^it(1)" + #LF$)) = 0, "Main:: is the PB function")
EndProcedureUnit

; The PB function is used until the procedure of the module is declared
ProcedureUnit JumpToProcedure_PBFunctionBeforeDeclare()
  Protected Before$ = "Module Geo" + #LF$ +
                      "  Procedure A()" + #LF$ +
                      "    MyPBStr^(1)" + #LF$ +
                      "  EndProcedure" + #LF$ +
                      "  Procedure.s MyPBStr(x, y)" + #LF$ +
                      "  EndProcedure" + #LF$ +
                      "EndModule"
  
  SetTestPBFunction("MyPBStr")
  Assert(JumpFrom(Before$) = 0, "the PB function, before the procedure")
  Assert(JumpFrom(ReplaceString(Before$, "Module Geo", "Module Geo : Declare.s MyPBStr(x, y)")) = 5, "after the Declare")
  Assert(JumpFrom("DeclareModule Geo : Declare.s MyPBStr(x, y) : EndDeclareModule" + #LF$ + Before$) = 6, "after the Declare of the DeclareModule")
EndProcedureUnit

; A macro of a DeclareModule is mostly used from outside of the module
; (https://github.com/fantaisie-software/purebasic/pull/656)
ProcedureUnit JumpToProcedure_MacroInDeclareModule()
  Protected Code$ = ReplaceString(JumpCode(""), "  Declare Init(a)", "  Declare Init(a) : Macro Show() : In^it(1) : EndMacro")
  
  Assert(JumpFrom(Code$) = 1, "the procedure of the global scope")
  Assert(JumpFrom(Mid(Code$, Len("Procedure Init(a) : EndProcedure") + 1)) = 6, "only in the module")
  
  SetTestPBFunction("Init")
  Assert(JumpFrom(Mid(Code$, Len("Procedure Init(a) : EndProcedure") + 1)) = 0, "the PB function")
EndProcedureUnit
