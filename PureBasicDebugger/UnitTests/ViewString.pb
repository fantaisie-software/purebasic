; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the 'View String' tab of the variable viewer (VariableDebug.pb): which items it accepts,
; and the text it displays for them.

PureUnitOptions(MainCode)

Global SourcePath$ ; a global of the IDE, which includes the debugger files
XIncludeFile "DebuggerTestHost.pbi"

Global ViewStringWindow, *ViewStringDebugger.DebuggerData

; Adds a variable to the used VariableGadget, with a string value given in external debugger format
;
Procedure AddStringItem(Type, DynamicType, Name$, Value$)
  VariableGadget_Add(Type, DynamicType, 0, "", Name$, "", @Value$, #True)
EndProcedure

; Text of the 'View String' tab's Scintilla gadget
;
Procedure.s ViewedString()
  Protected Gadget = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringContent]
  Protected Length = ScintillaSendMessage(Gadget, #SCI_GETLENGTH)
  Protected *Buffer = AllocateMemory(Length + 1)
  Protected Text$

  ScintillaSendMessage(Gadget, #SCI_GETTEXT, Length + 1, *Buffer)
  Text$ = PeekS(*Buffer, -1, #PB_UTF8)
  FreeMemory(*Buffer)
  ProcedureReturn Text$
EndProcedure

Procedure ShowItem(Gadget, Index, Name$)
  *ViewStringDebugger\StringSourceGadget = Gadget
  *ViewStringDebugger\StringIndex        = Index
  *ViewStringDebugger\StringName$        = Name$
  VariableWindow_ShowString(*ViewStringDebugger)
EndProcedure

ProcedureUnitStartup ViewStringStartup()
  Protected Gadget, Long.l = 1234
  Shared *VariableGadget_Used.VariableGadget

  ViewStringWindow = OpenWindow(#PB_Any, 0, 0, 400, 300, "View String", #PB_Window_Invisible)
  Assert(ViewStringWindow, "the window opens")

  *ViewStringDebugger = AllocateStructure(DebuggerData)
  *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global] = VariableGadget_Create(#PB_Any, 0, 0, 400, 100, "Scope", #True, #False)
  *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Local] = VariableGadget_Create(#PB_Any, 0, 0, 400, 100, "Scope", #True, #False)
  *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringName] = TextGadget(#PB_Any, 0, 100, 400, 20, "")
  *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringContent] = ScintillaGadget(#PB_Any, 0, 120, 400, 180, #Null)
  ScintillaSendMessage(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringContent], #SCI_SETCODEPAGE, #SC_CP_UTF8)
  ScintillaSendMessage(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringContent], #SCI_SETREADONLY, 1)

  Gadget = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global]
  VariableGadget_Allocate(Gadget, 6)
  VariableGadget_Lock(Gadget)
  VariableGadget_Use(Gadget)
  AddStringItem(#TYPE_STRING | #PARAMMASK, 0, "Param$", "été €")      ; 0: a procedure parameter
  VariableGadget_Add(#TYPE_ARRAY, #TYPE_STRING, 0, "", "Array$", "", ToAscii("10"), #True) ; 1: a string array
  VariableGadget_Add(#TYPE_LONG, 0, 0, "", "Long", "", @Long, #True) ; 2: not a string
  AddStringItem(#TYPE_FIXEDSTRING, 0, "Fixed$", #DQUOTE$ + "a" + #DQUOTE$) ; 3: quotes in the string
  AddStringItem(#TYPE_STRING, 0, "Long$", Space(#DEBUGGER_MaxStringLength)) ; 4: as long as the debugger sends
  AddStringItem(#TYPE_STRING, 0, "Empty$", "")                       ; 5
  VariableGadget_Unlock(Gadget)
  
  Gadget = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Local]
  VariableGadget_Allocate(Gadget, 1)
  VariableGadget_Lock(Gadget)
  VariableGadget_Use(Gadget)
  AddStringItem(#TYPE_STRING, 0, "Local$", "local")
  VariableGadget_Unlock(Gadget)
EndProcedureUnit

ProcedureUnitShutdown ViewStringShutdown()
  VariableGadget_Free(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global])
  VariableGadget_Free(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Local])
  CloseWindow(ViewStringWindow)
  FreeStructure(*ViewStringDebugger)
EndProcedureUnit

ProcedureUnit ViewString_IsStringItem()
  Protected *items.VariableGadget_ItemList
  Shared *VariableGadget_Used.VariableGadget

  VariableGadget_Use(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global])
  *items = *VariableGadget_Used\Items
  Assert(VariableWindow_IsStringItem(*items, 0), "a string parameter")
  Assert(VariableWindow_IsStringItem(*items, 1) = #False, "a string array")
  Assert(VariableWindow_IsStringItem(*items, 2) = #False, "a long")
  Assert(VariableWindow_IsStringItem(*items, 3), "a fixed string")
EndProcedureUnit

ProcedureUnit ViewString_Content()
  Protected Gadget = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global]

  ShowItem(Gadget, 0, "Param$")
  AssertString(ViewedString(), "été €", "without the quotes of the list, with its non-ASCII characters")
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_OK)
  Assert(FindString(GetGadgetText(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringName]), "Param$"), "the name is displayed")
  Assert(ScintillaSendMessage(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringContent], #SCI_GETREADONLY), "still read-only")

  ShowItem(Gadget, 3, "Fixed$")
  AssertString(ViewedString(), #DQUOTE$ + "a" + #DQUOTE$, "the string's own quotes are kept")

  ShowItem(Gadget, 5, "Empty$")
  AssertString(ViewedString(), "")
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_OK)
EndProcedureUnit

ProcedureUnit ViewString_Status()
  Protected Gadget = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global]

  ShowItem(Gadget, 4, "Long$")
  Assert(Len(ViewedString()) = #DEBUGGER_MaxStringLength)
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_Truncated, "the debugger's limit is reached")

  ; After an update, the item at this index is another variable (other procedure for the locals)
  ShowItem(Gadget, 0, "Other$")
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_Missing, "another name at this index")
  AssertString(ViewedString(), "", "the old value is not displayed")

  ShowItem(Gadget, 2, "Long")
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_NotString, "not a string")
  AssertString(GetGadgetText(*ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_StringName]), Language("Debugger","SelectString"))

  ShowItem(Gadget, 6, "Param$")
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_Missing, "index out of the list")

  ShowItem(0, 0, "Param$")
  Assert(*ViewStringDebugger\StringStatus = #STRINGSTATUS_Missing, "no list")
EndProcedureUnit

; Selects the item with this real index in a VariableGadget, as a click does (Other: the other list
; of the tab), or as GTK does by itself when the list is not focused
;
Procedure SelectItem(Gadget, Index, Other, ByUser = #True)
  Protected i
  
  For i = 0 To CountGadgetItems(Gadget) - 1
    If GetGadgetItemData(Gadget, i) = Index
      SetGadgetState(Gadget, i)
      If VariableWindow_UserSelection(*ViewStringDebugger, Gadget, Other, ByUser)
        VariableWindow_SelectionChanged(*ViewStringDebugger, Gadget)
      EndIf
      Break
    EndIf
  Next i
EndProcedure

ProcedureUnit ViewString_Selection()
  Protected GlobalList = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Global]
  Protected LocalList  = *ViewStringDebugger\Gadgets[#DEBUGGER_GADGET_Variable_Local]
  
  SelectItem(GlobalList, 3, LocalList)
  Assert(*ViewStringDebugger\StringSourceGadget = GlobalList And *ViewStringDebugger\StringIndex = 3)
  AssertString(*ViewStringDebugger\StringName$, "Fixed$")
  
  SelectItem(LocalList, 0, GlobalList)
  AssertString(*ViewStringDebugger\StringName$, "Local$")
  Assert(GetGadgetState(GlobalList) = -1, "selecting a local unselects the global")
  
  SelectItem(GlobalList, 0, LocalList)
  AssertString(*ViewStringDebugger\StringName$, "Param$")
  Assert(GetGadgetState(LocalList) = -1, "selecting a global unselects the local")
  
  ; The list is filled again (the update requested by the tab): the selection comes back
  SetGadgetState(GlobalList, -1)
  VariableWindow_SelectionChanged(*ViewStringDebugger, GlobalList) ; the event of an empty selection
  AssertString(*ViewStringDebugger\StringName$, "Param$", "an empty selection keeps the item")
  VariableWindow_RestoreSelection(*ViewStringDebugger)
  Assert(VariableGadget_GetState(GlobalList) = 0, "selected again")
  
  ; GTK selects a row of the other list by itself when its tab is shown: not taken, and removed
  SelectItem(LocalList, 0, GlobalList, #False)
  Assert(GetGadgetState(LocalList) = -1, "the automatic selection is removed")
  AssertString(*ViewStringDebugger\StringName$, "Param$", "the displayed item does not change")
  Assert(VariableGadget_GetState(GlobalList) = 0, "the selected item stays")
EndProcedureUnit
