; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the IDE toolbar (ToolbarManagement.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The relative path of an external icon was relative to the current directory
; https://www.purebasic.fr/english/viewtopic.php?t=90001
ProcedureUnit Toolbar_ExternalIconPath()
  CompilerIf #CompileWindows
    PureBasicPath$ = "C:\PureBasic\"
    AssertString(ExternalToolbarIconPath("External:Icons\Run.png"), "C:\PureBasic\Icons\Run.png")
    AssertString(ExternalToolbarIconPath("External:Run.png"), "C:\PureBasic\Run.png")
    AssertString(ExternalToolbarIconPath("External:D:\Icons\Run.png"), "D:\Icons\Run.png", "already absolute")
    AssertString(ExternalToolbarIconPath("External:D:/Icons/Run.png"), "D:\Icons\Run.png", "already absolute, with /")
  CompilerElse
    PureBasicPath$ = "/opt/purebasic/"
    AssertString(ExternalToolbarIconPath("External:Icons/Run.png"), "/opt/purebasic/Icons/Run.png")
    AssertString(ExternalToolbarIconPath("External:Run.png"), "/opt/purebasic/Run.png")
    AssertString(ExternalToolbarIconPath("External:/home/user/Run.png"), "/home/user/Run.png", "already absolute")
  CompilerEndIf
EndProcedureUnit

CompilerIf #CompileMac
  ; The changes made with the mouse in the native toolbar were lost when the IDE quits
  ; https://www.purebasic.fr/english/viewtopic.php?t=82280
  
  ; Create the toolbar with these items: '|' is a separator, '_' a space, '<' a flexible space, '?' a removed tool, and the
  ; letters are buttons (A: New, B: Open, C: Save, D: Close)
  Procedure CreateTestToolbar(Items$)
    Protected i, Name$, Action$
    
    If IsWindow(#WINDOW_Main) = 0
      OpenWindow(#WINDOW_Main, 0, 0, 900, 200, "", #PB_Window_Invisible)
    EndIf
    
    FreeIDEToolbar()
    ToolbarItemCount = Len(Items$)
    For i = 1 To ToolbarItemCount
      Action$ = ""
      Select Mid(Items$, i, 1)
        Case "|": Name$ = "Separator"
        Case "_": Name$ = "Space"
        Case "<": Name$ = "FlexibleSpace"
        Case "?": Name$ = "Menu:New": Action$ = "Tool:Removed"
        Case "A": Name$ = "Menu:New": Action$ = Name$
        Case "B": Name$ = "Menu:Open": Action$ = Name$
        Case "C": Name$ = "Menu:Save": Action$ = Name$
        Case "D": Name$ = "Menu:Close": Action$ = Name$
      EndSelect
      Toolbar(i)\Name$   = Name$
      Toolbar(i)\Action$ = Action$
    Next i
    CreateIDEToolBar()
  EndProcedure
  
  Procedure.s ToolbarItemLetter(*Item.ToolbarItem)
    If *Item\Action$ = "Tool:Removed"
      ProcedureReturn "?"
    EndIf
    Select *Item\Name$
      Case "Separator"    : ProcedureReturn "|"
      Case "Space"        : ProcedureReturn "_"
      Case "FlexibleSpace": ProcedureReturn "<"
      Case "Menu:New"     : ProcedureReturn "A"
      Case "Menu:Open"    : ProcedureReturn "B"
      Case "Menu:Save"    : ProcedureReturn "C"
      Case "Menu:Close"   : ProcedureReturn "D"
    EndSelect
    ProcedureReturn "!"
  EndProcedure
  
  ; The settings, after reading the native toolbar
  Procedure.s ReadTestToolbar()
    Protected i, Items$
    
    ReadNativeToolbar()
    For i = 1 To ToolbarItemCount
      Items$ + ToolbarItemLetter(@Toolbar(i))
    Next i
    ProcedureReturn Items$
  EndProcedure
  
  Procedure.s PreferencesTestToolbar()
    Protected i, Items$
    
    For i = 1 To PreferenceToolbarCount
      Items$ + ToolbarItemLetter(@PreferenceToolbar(i))
    Next i
    ProcedureReturn Items$
  EndProcedure
  
  ; What the user does with the mouse. The index is the one of the native item, from 0
  Procedure InsertNativeItem(Identifier$, Index)
    CocoaMessage(0, ToolBarID(#TOOLBAR), "insertItemWithItemIdentifier:$", @Identifier$, "atIndex:", Index)
  EndProcedure
  
  Procedure RemoveNativeItem(Index)
    CocoaMessage(0, ToolBarID(#TOOLBAR), "removeItemAtIndex:", Index)
  EndProcedure
  
  Procedure MoveNativeItem(Index, NewIndex)
    Protected Identifier$ = NativeItemIdentifier(Index)
    RemoveNativeItem(Index)
    InsertNativeItem(Identifier$, NewIndex)
  EndProcedure
  
  ProcedureUnit Toolbar_NativeChanges()
    CreateTestToolbar("A|B_C")
    AssertString(ReadTestToolbar(), "A|B_C", "unchanged")
    Assert(CountString(NativeToolbarOrder(), #LF$) = 5, "the items added by macOS are removed")
    
    MoveNativeItem(0, 4)
    AssertString(ReadTestToolbar(), "|B_CA", "moved to the end")
    CreateTestToolbar("|B_CA")
    AssertString(ReadTestToolbar(), "|B_CA", "no space added by the next start")
    
    RemoveNativeItem(1)
    AssertString(ReadTestToolbar(), "|_CA", "removed")
    InsertNativeItem("NSToolbarSpaceItem", 4)
    AssertString(ReadTestToolbar(), "|_CA_", "space added at the end")
    
    CreateTestToolbar("AB")
    RemoveNativeItem(0)
    RemoveNativeItem(0)
    AssertString(ReadTestToolbar(), "AB", "an empty toolbar isn't saved")
  EndProcedureUnit
  
  ProcedureUnit Toolbar_NativeFlexibleSpace()
    CreateTestToolbar("ABC")
    InsertNativeItem("NSToolbarFlexibleSpaceItem", 1)
    AssertString(ReadTestToolbar(), "A<BC")
    
    CreateTestToolbar("<A?<|B<")
    AssertString(NativeItemIdentifier(0), "NSToolbarFlexibleSpaceItem")
    AssertString(NativeItemIdentifier(2), "NSToolbarFlexibleSpaceItem")
    AssertString(NativeItemIdentifier(5), "NSToolbarFlexibleSpaceItem")
    Assert(CountString(NativeToolbarOrder(), #LF$) = 6)
    MoveNativeItem(4, 0)
    AssertString(ReadTestToolbar(), "B<A?<|<")
  EndProcedureUnit
  
  ProcedureUnit Toolbar_NativeHiddenItem()
    CreateTestToolbar("AB?CD")
    MoveNativeItem(2, 3)
    AssertString(ReadTestToolbar(), "AB?DC", "keeps its position")
    RemoveNativeItem(1)
    AssertString(ReadTestToolbar(), "A?DC", "the item before it is removed")
    RemoveNativeItem(0)
    AssertString(ReadTestToolbar(), "?DC", "all the items before it are removed")
    
    CreateTestToolbar("?A|??BC")
    MoveNativeItem(2, 3)
    AssertString(ReadTestToolbar(), "?A|??CB")
  EndProcedureUnit
  
  ProcedureUnit Toolbar_NativePreferences()
    CreateTestToolbar("ABC")
    OpenPreferencesWindow()
    Assert(IsWindow(#WINDOW_Preferences) <> 0)
    AssertString(PreferencesTestToolbar(), "ABC")
    
    MoveNativeItem(0, 2)
    AssertString(ReadTestToolbar(), "BCA")
    AssertString(PreferencesTestToolbar(), "BCA", "changed with the mouse only")
    Assert(CountGadgetItems(#GADGET_Preferences_ToolbarList) = 3)
    
    Swap PreferenceToolbar(1)\Name$, PreferenceToolbar(2)\Name$
    Swap PreferenceToolbar(1)\Action$, PreferenceToolbar(2)\Action$
    RemoveNativeItem(2)
    AssertString(ReadTestToolbar(), "BC")
    AssertString(PreferencesTestToolbar(), "CBA", "changed in the preferences too")
  EndProcedureUnit
CompilerEndIf
