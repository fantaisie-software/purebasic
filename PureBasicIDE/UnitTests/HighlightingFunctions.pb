; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the find / replace helpers (HighlightingFunctions.pb), used by the Find/Replace window,
; Find in Files and the selection highlighting

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Is the first Match$ found in Text$ a whole word? (ASCII strings: chars = bytes in UTF-8)
Procedure WholeWordAt(Text$, Match$)
  Protected *Buffer = UTF8(Text$)
  Protected Offset = FindString(Text$, Match$) - 1
  Protected Result = IsWholeWordMatch(*Buffer, *Buffer + MemorySize(*Buffer) - 1, *Buffer + Offset, Len(Match$))
  FreeMemory(*Buffer)
  ProcedureReturn Result
EndProcedure

ProcedureUnit WholeWord_Basics()
  Assert(WholeWordAt("a = Window + 1", "Window"))
  Assert(WholeWordAt("Window", "Window"), "whole buffer")
  Assert(WholeWordAt("OpenWindow(0)", "Window") = #False, "word character before")
  Assert(WholeWordAt("Window2 = 1", "Window") = #False, "word character after")
  Assert(WholeWordAt("a_Window", "Window") = #False, "underscore is a word character")
EndProcedureUnit

; https://github.com/fantaisie-software/purebasic/pull/542
ProcedureUnit WholeWord_NonWordEdges()
  Assert(WholeWordAt("x = #Window", "#Window"), "match starting with a non-word character")
  Assert(WholeWordAt("x=#Window", "#Window"), "no space before")
  Assert(WholeWordAt("Data[ZC-12]", "[ZC-"), "match starting and ending with non-word characters")
  Assert(WholeWordAt("x = #WindowMain", "#Window") = #False, "the right edge is still checked")
EndProcedureUnit

ProcedureUnit GetWord_AtPosition()
  Protected Line$ = "  a = OpenWindow(#Main, x*y)"
  
  AssertString(GetWord(@Line$, Len(Line$), 8), "OpenWindow", "inside a word")
  AssertString(GetWord(@Line$, Len(Line$), 6), "OpenWindow", "at the word start")
  AssertString(GetWord(@Line$, Len(Line$), 16), "OpenWindow", "just after the word")
  AssertString(GetWord(@Line$, Len(Line$), 19), "Main", "without the # (only the AutoComplete mode keeps it)")
  AssertString(GetWord(@Line$, Len(Line$), 24), "x", "x*y is two words")
  AssertString(GetWord(@Line$, Len(Line$), 26), "y")
EndProcedureUnit

ProcedureUnit GetModulePrefix_BeforeCursor()
  Protected Line$ = "x = Module::Name"
  
  AssertString(GetModulePrefix(@Line$, Len(Line$), 12), "Module", "the cursor after ::")
  AssertString(GetModulePrefix(@Line$, Len(Line$), 4), "", "no ::")
  
  Line$ = "Mod :: x"
  AssertString(GetModulePrefix(@Line$, Len(Line$), 7), "Mod", "spaces around ::")
EndProcedureUnit

; Returns the kind of the end of the line: 0 = code, 1 = comment, 2 = string, 3 = char constant
ProcedureUnit IsCommentOrString_LineEnd()
  Assert(IsCommentOrString("x = 1") = 0)
  Assert(IsCommentOrString("x = 1 ; comment") = 1)
  Assert(IsCommentOrString(~"x = \"abc") = 2, "open string")
  Assert(IsCommentOrString(~"x = \"a;b\" + y") = 0, "; inside a closed string")
  Assert(IsCommentOrString(~"x = \"a\" ; c") = 1)
  Assert(IsCommentOrString("x = 'a") = 3, "open char constant")
  Assert(IsCommentOrString("x = ';' + y") = 0, "closed char constant")
  Assert(IsCommentOrString(~"x = ~\"a\\\"b") = 2, "an escaped quote does not end an escaped string")
  Assert(IsCommentOrString(~"x = ~\"a\\\"b\" + y") = 0, "closed escaped string")
  Assert(IsCommentOrString("x = ~" + #DQUOTE$ + "a\") = 2, "ends after a backslash")
  Assert(IsCommentOrString("") = 0)
EndProcedureUnit

; The QuickHelp shows the parameters of the function the cursor is in
ProcedureUnit FindEnclosingFunction_Parameters()
  Protected Line$, Start, Parameter
  
  Line$ = "OpenWindow(0, 10, "
  AssertString(FindEnclosingFunction(Line$, Len(Line$), @Start, @Parameter), "OPENWINDOW")
  Assert(Start = 0 And Parameter = 3, Str(Start) + "," + Str(Parameter))
  
  Line$ = "x = Left(Mid(a$, 1, 2), "
  AssertString(FindEnclosingFunction(Line$, Len(Line$), @Start, @Parameter), "LEFT", "after a closed inner call")
  Assert(Start = 4 And Parameter = 2, Str(Start) + "," + Str(Parameter))
  
  Line$ = "x = Left(Mid(a$, "
  AssertString(FindEnclosingFunction(Line$, Len(Line$), @Start, @Parameter), "MID", "in the inner call")
  Assert(Start = 9 And Parameter = 2, Str(Start) + "," + Str(Parameter))
  
  Line$ = ~"Debug(\"a(b, c\", "
  AssertString(FindEnclosingFunction(Line$, Len(Line$), @Start, @Parameter), "DEBUG", "strings are ignored")
  Assert(Parameter = 2)
  
  Line$ = "x = Sin(1) + 2"
  AssertString(FindEnclosingFunction(Line$, Len(Line$), @Start, @Parameter), "", "not inside a call")
  Assert(Start = 0 And Parameter = 0)
EndProcedureUnit

; The folding state is saved in the source settings: 6 states per char, the bits set for expanded folds
ProcedureUnit DecodeNextLineState_Bits()
  Protected i, Result$
  
  DecodeNextLineState("Bg") ; B = 1 (only the first expanded), g = 32 (only the 12th)
  For i = 1 To 14
    Result$ + Str(DecodeNextLineState(""))
  Next i
  AssertString(Result$, "10000000000111", "after the saved states, the folds are expanded: " + Result$)
  
  DecodeNextLineState(" A" + #CRLF$ + "-") ; invalid chars are removed, - = 63 (all expanded)
  Result$ = ""
  For i = 1 To 12
    Result$ + Str(DecodeNextLineState(""))
  Next i
  AssertString(Result$, "000000111111", Result$)
EndProcedureUnit

; Is the Occurrence-th Match$ in Line$ a whole word for the selection repeat? (ASCII line: chars = bytes)
Procedure WholeWordRangeAt(Line$, Match$, Occurrence = 1)
  Protected Position = 0, i
  For i = 1 To Occurrence
    Position = FindString(Line$, Match$, Position + 1)
  Next i
  ProcedureReturn IsWholeWordRange(Position - 1, Len(Match$))
EndProcedure

Procedure SetEditorText(Gadget, Text$)
  Protected *Text = UTF8(Text$)
  ScintillaSendMessage(Gadget, #SCI_SETTEXT, 0, *Text)
  FreeMemory(*Text)
EndProcedure

; Double-click at Offset chars into the Occurrence-th Match$ in Line$: Scintilla selects the whole word, then the IDE reduces it.
; Returns the selection with the chars around it: "prev|selection|next"
Procedure.s DoubleClickAt(Gadget, Line$, Match$, Offset, Occurrence = 1)
  Protected Position = 0, i, selStart, selEnd
  For i = 1 To Occurrence
    Position = FindString(Line$, Match$, Position + 1)
  Next i
  Position - 1 + Offset
  ScintillaSendMessage(Gadget, #SCI_SETSEL, ScintillaSendMessage(Gadget, #SCI_WORDSTARTPOSITION, Position, #True), ScintillaSendMessage(Gadget, #SCI_WORDENDPOSITION, Position, #True))
  SelectOperandOnDoubleClick(Position)
  selStart = ScintillaSendMessage(Gadget, #SCI_GETSELECTIONSTART)
  selEnd = ScintillaSendMessage(Gadget, #SCI_GETSELECTIONEND)
  ProcedureReturn Mid(Line$, selStart, 1) + "|" + Mid(Line$, selStart + 1, selEnd - selStart) + "|" + Mid(Line$, selEnd + 1, 1)
EndProcedure

; '*' is a Scintilla word char (for pointer names), so a multiplication like 'a*b' is a single Scintilla word
; https://www.purebasic.fr/english/viewtopic.php?t=65191
ProcedureUnit SelectionRepeat_Multiplication()
  Protected Source.SourceFile, *OldActiveSource = *ActiveSource, Window, *Text, Result$
  Protected Line$ = "NewVariable + Variable*Variable*2 + (Variable)*Variable + *Variable"
  
  Window = OpenWindow(#PB_Any, 0, 0, 400, 200, "", #PB_Window_Invisible)
  Assert(Window, "window for the editor")
  Source\EditorGadget = ScintillaGadget(#PB_Any, 0, 0, 400, 200, 0)
  *Text = Ascii("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_" + #WORDCHARS_Default)
  ScintillaSendMessage(Source\EditorGadget, #SCI_SETWORDCHARS, 0, *Text)
  FreeMemory(*Text)
  SetEditorText(Source\EditorGadget, Line$)
  *ActiveSource = @Source
  
  Assert(WholeWordRangeAt(Line$, "NewVariable"), "a plain word")
  Assert(WholeWordRangeAt(Line$, "Variable") = #False, "the end of NewVariable")
  Assert(WholeWordRangeAt(Line$, "Variable", 2), "before a multiplication '*'")
  Assert(WholeWordRangeAt(Line$, "Variable", 3), "after a multiplication '*'")
  Assert(WholeWordRangeAt(Line$, "Variable", 4), "inside parentheses")
  Assert(WholeWordRangeAt(Line$, "Variable", 5), "after ')*'")
  Assert(WholeWordRangeAt(Line$, "Variable", 6) = #False, "the name of the pointer *Variable")
  Assert(WholeWordRangeAt(Line$, "*Variable") = #False, "'*' after an operand is a multiplication, not a pointer")
  Assert(WholeWordRangeAt(Line$, "*Variable", 2) = #False, "')*Variable' is not a pointer either")
  Assert(WholeWordRangeAt(Line$, "*Variable", 3), "the pointer *Variable")
  Assert(WholeWordRangeAt(Line$, "Variable*Variable") = #False, "two operands")
  
  ; not a single operand, even if a '*' follows
  Line$ = "Procedure Foo(*p) : a = Foo(*p) + Variable(i)*2"
  SetEditorText(Source\EditorGadget, Line$)
  Assert(WholeWordRangeAt(Line$, "Foo(") = #False, "'Foo(' before a pointer")
  Assert(WholeWordRangeAt(Line$, "*p"), "the pointer *p")
  Assert(WholeWordRangeAt(Line$, "Variable(i)") = #False, "'Variable(i)' before a multiplication")
  
  ; the modulo '%' is a scintilla word char too (for binary numbers)
  Line$ = "x = Index%Count + %1010"
  SetEditorText(Source\EditorGadget, Line$)
  Assert(WholeWordRangeAt(Line$, "Index"), "before a modulo '%'")
  Assert(WholeWordRangeAt(Line$, "Count"), "after a modulo '%'")
  Assert(WholeWordRangeAt(Line$, "%Count") = #False, "'%' after an operand is a modulo")
  Assert(WholeWordRangeAt(Line$, "%1010"), "a binary number")
  
  ; spaces before the operator
  Line$ = "Total = Price *Quantity : ProcedureReturn *Quantity : Protected.i *Index"
  SetEditorText(Source\EditorGadget, Line$)
  Assert(WholeWordRangeAt(Line$, "Quantity"), "after ' *'")
  Assert(WholeWordRangeAt(Line$, "*Quantity") = #False, "' *' after an operand is a multiplication")
  Assert(WholeWordRangeAt(Line$, "*Quantity", 2), "a pointer after a keyword")
  Assert(WholeWordRangeAt(Line$, "Quantity", 2) = #False, "the name of the pointer after a keyword")
  Assert(WholeWordRangeAt(Line$, "*Index"), "a pointer after a typed keyword")
  
  ; double-click: only select the operand under the mouse
  Line$ = "NewVariable + Variable*Variable*2 + *Variable : x = Index%Count + %1010 + Price *Quantity : Debug *Quantity"
  SetEditorText(Source\EditorGadget, Line$)
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "Variable*Variable", 2)
  AssertString(Result$, " |Variable|*", "before a multiplication")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "Variable*Variable", 12)
  AssertString(Result$, "*|Variable|*", "between 2 multiplications")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "Variable*2", 9)
  AssertString(Result$, "*|2| ", "after a multiplication")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "Variable*Variable", 8)
  AssertString(Result$, " |Variable|*", "right before the '*'")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "*Variable", 3, 2)
  AssertString(Result$, " |*Variable| ", "a pointer")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "Count", 2)
  AssertString(Result$, "%|Count| ", "after a modulo")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "%1010", 2)
  AssertString(Result$, " |%1010| ", "a binary number")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "*Quantity", 0)
  AssertString(Result$, "*|Quantity| ", "on the '*' of ' *'")
  Result$ = DoubleClickAt(Source\EditorGadget, Line$, "*Quantity", 3, 2)
  AssertString(Result$, " |*Quantity|", "a pointer after a keyword")
  
  *ActiveSource = *OldActiveSource
  CloseWindow(Window)
EndProcedureUnit


;- Block selection (Edit / Select block)

; The keyword item of Line in *Parser
Procedure BlockKeywordItem(*Parser.ParserData, Line, Keyword)
  Protected *Item.SourceItem = *Parser\SourceItemArray\Line[Line]\First
  While *Item
    If *Item\Type = #ITEM_Keyword And *Item\Keyword = Keyword
      ProcedureReturn *Item
    EndIf
    *Item = *Item\Next
  Wend
  Fail("No keyword " + Str(Keyword) + " on line " + Str(Line))
EndProcedure

; The block positions are Scintilla positions (bytes): in a UTF-8 source, the non-ASCII chars before the
; block keyword take more than one byte each
ProcedureUnit BlockSelect_UTF8Line()
  Protected Source.SourceFile, *OldActiveSource = *ActiveSource, Window, *Text, *If.SourceItem, *EndIf.SourceItem
  Protected Code$ = ~"x$ = \"éé\" : If a : b = 1" + #LF$ + "EndIf"
  ; (bytes: each é is 2 bytes, If at byte 14, the 2nd ':' at byte 19, EndIf at byte 27)
  
  Window = OpenWindow(#PB_Any, 0, 0, 400, 200, "", #PB_Window_Invisible)
  Assert(Window, "window for the editor")
  Source\EditorGadget = ScintillaGadget(#PB_Any, 0, 0, 400, 200, 0)
  Source\IsCode = #True
  ScintillaSendMessage(Source\EditorGadget, #SCI_SETCODEPAGE, #SC_CP_UTF8)
  *Text = UTF8(Code$)
  ScintillaSendMessage(Source\EditorGadget, #SCI_SETTEXT, 0, *Text)
  FreeMemory(*Text)
  
  ScanFile(WriteTestSource(Code$), @Source\Parser)
  Assert(Source\Parser\Encoding = 1, "UTF-8 source")
  *ActiveSource = @Source
  *If    = BlockKeywordItem(@Source\Parser, 0, #KEYWORD_If)
  *EndIf = BlockKeywordItem(@Source\Parser, 1, #KEYWORD_EndIf)
  
  ; with the keywords: from the If to the end of the EndIf
  ClearList(BlockSelectionStack())
  BlockSelect_AddBlock(*If, 0, #True, *EndIf, 1, #True)
  Assert(BlockSelectionStack()\StartPosition = 14, "starts on the If: " + Str(BlockSelectionStack()\StartPosition))
  Assert(BlockSelectionStack()\EndPosition = 27 + 5, "ends after the EndIf: " + Str(BlockSelectionStack()\EndPosition))
  
  ; without the keywords: from the ':' after "If a" to the end of the If line
  ClearList(BlockSelectionStack())
  BlockSelect_AddBlock(*If, 0, #False, *EndIf, 1, #False)
  Assert(BlockSelectionStack()\StartPosition = 19, "starts on the ':' after the If condition: " + Str(BlockSelectionStack()\StartPosition))
  Assert(BlockSelectionStack()\EndPosition = 27, "ends after the newline of the If line: " + Str(BlockSelectionStack()\EndPosition))
  
  *ActiveSource = *OldActiveSource
  ClearList(BlockSelectionStack())
  FreeSourceItemArray(@Source\Parser)
  CloseWindow(Window)
EndProcedureUnit

; Main:: is the global scope (since PB 6.60)
ProcedureUnit QuickHelp_MainPrefix()
  Protected Line$ = "    Main::Init(Init(1)) : Call.Main::Proto : Call(1)"
  Protected Line = 8
  
  OpenTestSource("Procedure Init(Global1) : EndProcedure" + #LF$ +
                 "Prototype Proto(Global2)" + #LF$ +
                 "DeclareModule Geo" + #LF$ +
                 "  Declare Init(Module1)" + #LF$ +
                 "EndDeclareModule" + #LF$ +
                 "Module Geo" + #LF$ +
                 "  Procedure Init(Module1) : EndProcedure" + #LF$ +
                 "  Procedure Test()" + #LF$ +
                 Line$ + #LF$ +
                 "  EndProcedure" + #LF$ +
                 "EndModule")
  
  AssertString(GenerateQuickHelpText(Line$, "Init", Line, FindString(Line$, "Init(") - 1), "Init(Global1)", "with Main::")
  AssertString(GenerateQuickHelpText(Line$, "Init", Line, FindString(Line$, "Init(1") - 1), "Init(Module1)", "without prefix in the same line")
  AssertString(GenerateQuickHelpText(Line$, "Call", Line, FindString(Line$, "Call(") - 1), "Proto(Global2)", "a prototype of the global scope")
  
  CloseTestSource()
EndProcedureUnit

; A module can have its own version of a PB function (since PB 6.60)
ProcedureUnit QuickHelp_ModuleOverridesPBFunction()
  Protected Line$ = ~"    \"é\" + MyPBStr(1) + Main::MyPBStr(2) + Geo::MyPBStr(3)"
  Protected Outside$ = "MyPBStr(1) + Geo::MyPBStr(2)"
  
  SetTestPBFunction("MyPBStr", "(Value) - PB help")
  OpenTestSource("DeclareModule Geo" + #LF$ +
                 "  Declare.s MyPBStr(Module1)" + #LF$ +
                 "EndDeclareModule" + #LF$ +
                 "Module Geo" + #LF$ +
                 "  Procedure.s MyPBStr(Module1) : EndProcedure" + #LF$ +
                 "  Procedure Test()" + #LF$ +
                 Line$ + #LF$ +
                 "  EndProcedure" + #LF$ +
                 "EndModule" + #LF$ +
                 Outside$ + #LF$ +
                 "DeclareModule Other : EndDeclareModule" + #LF$ +
                 "Module Other" + #LF$ +
                 "UseModule Geo" + #LF$ +
                 Outside$ + #LF$ +
                 "EndModule")
  
  AssertString(GenerateQuickHelpText(Line$, "MyPBStr", 6, FindString(Line$, "MyPBStr(1") - 1), "MyPBStr(Module1)", "inside the module")
  AssertString(GenerateQuickHelpText(Line$, "MyPBStr", 6, FindString(Line$, "MyPBStr(2") - 1), "MyPBStr(Value) - PB help", "Main:: is the PB function")
  AssertString(GenerateQuickHelpText(Line$, "MyPBStr", 6, FindString(Line$, "MyPBStr(3") - 1), "MyPBStr(Module1)", "with the module prefix")
  
  AssertString(GenerateQuickHelpText(Outside$, "MyPBStr", 9, 0), "MyPBStr(Value) - PB help", "outside the module")
  AssertString(GenerateQuickHelpText(Outside$, "MyPBStr", 9, FindString(Outside$, "MyPBStr(2") - 1), "MyPBStr(Module1)", "outside, with the module prefix")
  AssertString(GenerateQuickHelpText(Outside$, "MyPBStr", 13, 0), "MyPBStr(Value) - PB help", "UseModule doesn't replace the PB function")
  
  CloseTestSource()
EndProcedureUnit

; The PB function is used until the procedure or macro of the module is declared
ProcedureUnit QuickHelp_PBFunctionBeforeDeclare()
  Protected Call$ = "MyPBStr(1)", SameLine$ = "Procedure MyPBStr(x) : ProcedureReturn MyPBStr(1) : EndProcedure"
  
  SetTestPBFunction("MyPBStr", "(Value) - PB help")
  OpenTestSource("Module Geo" + #LF$ +
                 Call$ + #LF$ +
                 "Procedure.s MyPBStr(x, y) : EndProcedure" + #LF$ +
                 Call$ + #LF$ +
                 "EndModule" + #LF$ +
                 "Module Other" + #LF$ +
                 Call$ + #LF$ +
                 SameLine$ + #LF$ +
                 "EndModule" + #LF$ +
                 "Module Third" + #LF$ +
                 Call$ + #LF$ +
                 "Declare.s MyPBStr(z)" + #LF$ +
                 Call$ + #LF$ +
                 "EndModule" + #LF$ +
                 "Module Fourth" + #LF$ +
                 Call$ + #LF$ +
                 "Macro MyPBStr(m)" + #LF$ +
                 "EndMacro" + #LF$ +
                 Call$ + #LF$ +
                 "EndModule")
  
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 1, 0), "MyPBStr(Value) - PB help", "before the procedure")
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 3, 0), "MyPBStr(x, y)", "after the procedure")
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 6, 0), "MyPBStr(Value) - PB help", "before the one-line procedure")
  AssertString(GenerateQuickHelpText(SameLine$, "MyPBStr", 7, FindString(SameLine$, "MyPBStr(1") - 1), "MyPBStr(x)", "a recursive call in the same line")
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 10, 0), "MyPBStr(Value) - PB help", "before the Declare")
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 12, 0), "MyPBStr(z)", "after the Declare")
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 15, 0), "MyPBStr(Value) - PB help", "before the macro")
  AssertString(GenerateQuickHelpText(Call$, "MyPBStr", 18, 0), "MyPBStr(m)", "after the macro")
  
  CloseTestSource()
EndProcedureUnit

; A macro of a DeclareModule is mostly used from outside of the module
; (https://github.com/fantaisie-software/purebasic/pull/656)
ProcedureUnit QuickHelp_MacroInDeclareModule()
  Protected Line$ = "    Init(1) : Position(1) : MyPBStr(1)"
  
  SetTestPBFunction("MyPBStr", "(Value) - PB help")
  OpenTestSource("Procedure Init(Global1) : EndProcedure" + #LF$ +
                 "DeclareModule Geo" + #LF$ +
                 "  Declare Position(Module1)" + #LF$ +
                 "  Declare.s MyPBStr(Module1)" + #LF$ +
                 "  Macro Show()" + #LF$ +
                 Line$ + #LF$ +
                 "  EndMacro" + #LF$ +
                 "EndDeclareModule")
  
  AssertString(GenerateQuickHelpText(Line$, "Init", 5, FindString(Line$, "Init(") - 1), "Init(Global1)", "a procedure of the global scope")
  AssertString(GenerateQuickHelpText(Line$, "Position", 5, FindString(Line$, "Position(") - 1), "Position(Module1)", "a procedure of the module")
  AssertString(GenerateQuickHelpText(Line$, "MyPBStr", 5, FindString(Line$, "MyPBStr(") - 1), "MyPBStr(Value) - PB help", "the PB function")
  
  CloseTestSource()
EndProcedureUnit
