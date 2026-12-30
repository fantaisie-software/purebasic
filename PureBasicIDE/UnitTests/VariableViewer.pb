; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the Variables tool code (VariableViewer.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; Fill the items of the tool from Code$ (several files: separated by Chr(1))
Procedure CollectItems(Code$, Type)
  Protected i
  Protected Viewer.VariableViewerData
  Protected *OldViewer = *VariableViewer
  Protected NewList Parsers.ParserData()
  
  Viewer\Type = Type
  *VariableViewer = @Viewer
  ClearList(VariableViewerItems())
  ClearMap(VariableViewerModuleItems())
  
  For i = 1 To CountString(Code$, Chr(1)) + 1
    AddElement(Parsers())
    ScanFile(WriteTestSource(StringField(Code$, i, Chr(1))), @Parsers())
    SortParserData(@Parsers())
    VariableViewer_AddFromParser(@Parsers())
  Next i
  
  *VariableViewer = *OldViewer
EndProcedure

; The private items of a module are inserted without prefix, the public ones always with it, even when the
; implementation uses them (https://www.purebasic.fr/english/viewtopic.php?t=77432)
ProcedureUnit VariableViewer_ModuleItems()
  Protected Declare$ = "DeclareModule M" + #LF$ +
                       "  Global Counter.i" + #LF$ +
                       "  Global NewList Items.i()" + #LF$ +
                       "EndDeclareModule" + #LF$
  Protected Module$  = "Module M" + #LF$ +
                       "  Global Hidden.i" + #LF$ +
                       "  counter = 5" + #LF$ +
                       "  Procedure Test()" + #LF$ +
                       "    Shared Items()" + #LF$ +
                       "  EndProcedure" + #LF$ +
                       "EndModule" + #LF$
  
  CollectItems(Declare$ + Module$, #ITEM_Variable)
  AssertString(VariableViewerModuleItems("M::COUNTER"), "M::Counter")
  AssertString(VariableViewerModuleItems("M::HIDDEN"), "Hidden")
  
  CollectItems(Declare$ + Module$, #ITEM_LinkedList)
  AssertString(VariableViewerModuleItems("M::ITEMS"), "M::Items")
  
  ; the implementation is read before the declaration
  CollectItems(Module$ + Chr(1) + Declare$, #ITEM_Variable)
  AssertString(VariableViewerModuleItems("M::COUNTER"), "M::Counter")
  AssertString(VariableViewerModuleItems("M::HIDDEN"), "Hidden")
EndProcedureUnit
