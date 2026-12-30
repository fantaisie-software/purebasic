; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the preferences: the light/dark theme and its color sets (Preferences.pb, ColorSchemes.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The built-in default scheme of a set
Procedure FindDefaultColorScheme(Set)
  ForEach ColorScheme()
    If (Set = #COLORSET_Dark And ColorScheme()\IsDarkDefault) Or (Set = #COLORSET_Light And ColorScheme()\IsIDEDefault)
      ProcedureReturn @ColorScheme()
    EndIf
  Next
  ProcedureReturn #Null
EndProcedure

; Back to the default settings (the tests run in a random order)
Procedure ResetTestPreferences()
  DeleteFile(PreferencesFile$)
  LoadPreferences()
EndProcedure

ProcedureUnit Preferences_ThemeDefaults()
  Protected *Dark.ColorSchemeStruct, *Light.ColorSchemeStruct

  ResetTestPreferences()
  Assert(IDETheme = #PB_Theme_System, "the IDE follows the system by default")
  Assert(ActiveColorSet = ThemeColorSet(#PB_Theme_System))

  *Dark = FindDefaultColorScheme(#COLORSET_Dark)
  *Light = FindDefaultColorScheme(#COLORSET_Light)
  Assert(*Dark <> #Null, "the built-in dark scheme is in the scheme list")
  Assert(*Light <> #Null)
  If *Dark And *Light
    AssertString(*Dark\Name$, #DarkColorSchemeName$)
    Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = *Dark\ColorValue[#COLOR_GlobalBackground], "dark set: dark scheme")
    Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_NormalText] = *Dark\ColorValue[#COLOR_NormalText])
    Assert(ColorSets(#COLORSET_Dark)\ToolsPanelBackColor = *Dark\ColorValue[#COLOR_ToolsPanelBackColor])
    Assert(ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = *Light\ColorValue[#COLOR_GlobalBackground], "light set: IDE default scheme")
    Assert(ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] <> ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground])
  EndIf
EndProcedureUnit

ProcedureUnit Preferences_ThemeColorSet()
  Assert(ThemeColorSet(#PB_Theme_Light) = #COLORSET_Light)
  Assert(ThemeColorSet(#PB_Theme_Dark) = #COLORSET_Dark)
  Assert(ThemeColorSet(#PB_Theme_System) = Bool(IsDarkMode()) * #COLORSET_Dark, "System: the mode of the system")
EndProcedureUnit

; The colors in use (Colors() and the Tools Panel colors) are the ones of the selected set
ProcedureUnit Preferences_SelectColorSet()
  ResetTestPreferences()

  SelectColorSet(#COLORSET_Dark)
  Assert(ActiveColorSet = #COLORSET_Dark)
  Assert(Colors(#COLOR_GlobalBackground)\UserValue = ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground])
  Assert(ToolsPanelBackColor = ColorSets(#COLORSET_Dark)\ToolsPanelBackColor)

  SelectColorSet(#COLORSET_Light)
  Assert(ActiveColorSet = #COLORSET_Light)
  Assert(Colors(#COLOR_GlobalBackground)\UserValue = ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground])
  Assert(ToolsPanelBackColor = ColorSets(#COLORSET_Light)\ToolsPanelBackColor)
EndProcedureUnit

; Both sets and the theme are saved, and loaded back
ProcedureUnit Preferences_ThemeSaveLoad()
  ResetTestPreferences()

  IDETheme = #PB_Theme_Dark
  ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = $123456
  ColorSets(#COLORSET_Dark)\Enabled[#COLOR_CurrentLine]    = 0
  ColorSets(#COLORSET_Dark)\ToolsPanelFrontColor           = $654321
  ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = $ABCDEF
  ColorSets(#COLORSET_Light)\ToolsPanelBackColor            = $FEDCBA
  SelectColorSet(#COLORSET_Dark) ; the active set must not change what is saved for the light theme
  SavePreferences()

  ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground]  = 0
  ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = 0
  LoadPreferences()

  Assert(IDETheme = #PB_Theme_Dark)
  Assert(ActiveColorSet = #COLORSET_Dark)
  Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = $123456)
  Assert(ColorSets(#COLORSET_Dark)\Enabled[#COLOR_CurrentLine] = 0, "disabled color of the dark set")
  Assert(ColorSets(#COLORSET_Dark)\Enabled[#COLOR_LineNumber] = 1)
  Assert(ColorSets(#COLORSET_Dark)\ToolsPanelFrontColor = $654321)
  Assert(ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = $ABCDEF)
  Assert(ColorSets(#COLORSET_Light)\ToolsPanelBackColor = $FEDCBA)
  Assert(Colors(#COLOR_GlobalBackground)\UserValue = $123456, "the dark colors are used")
  Assert(Colors(#COLOR_GlobalBackground)\DisplayValue = $123456)
  Assert(ToolsPanelFrontColor = $654321)

  ; Light theme
  IDETheme = #PB_Theme_Light
  SavePreferences()
  LoadPreferences()
  Assert(IDETheme = #PB_Theme_Light)
  Assert(ActiveColorSet = #COLORSET_Light)
  Assert(Colors(#COLOR_GlobalBackground)\UserValue = $ABCDEF)
  Assert(ToolsPanelBackColor = $FEDCBA)

  ResetTestPreferences()
EndProcedureUnit

; macOS had a 'Enable Dark Mode appearance' option: when it was disabled, the theme is Light
ProcedureUnit Preferences_ThemeOldDarkModeOption()
  If CreatePreferences(PreferencesFile$)
    PreferenceGroup("Global")
    WritePreferenceLong("DisplayDarkMode", 0)
    ClosePreferences()
  EndIf
  LoadPreferences()
  CompilerIf #CompileMac
    Assert(IDETheme = #PB_Theme_Light)
  CompilerElse
    Assert(IDETheme = #PB_Theme_System, "the option only existed on macOS")
  CompilerEndIf

  If CreatePreferences(PreferencesFile$)
    PreferenceGroup("Global")
    WritePreferenceLong("Theme", 7)
    ClosePreferences()
  EndIf
  LoadPreferences()
  Assert(IDETheme = #PB_Theme_System, "invalid value")

  ResetTestPreferences()
EndProcedureUnit

; Preferences of a version without themes (no 'DarkColors' group): the user's own colors are kept for the dark
; theme too, the default colors give the built-in dark scheme
ProcedureUnit Preferences_ThemeUpgradeOwnColors()
  Protected *Dark.ColorSchemeStruct = FindDefaultColorScheme(#COLORSET_Dark)

  ; Default colors, saved by an old version
  ResetTestPreferences()
  SavePreferences()
  If OpenPreferences(PreferencesFile$)
    RemovePreferenceGroup("DarkColors")
    ClosePreferences()
  EndIf
  LoadPreferences()
  Assert(*Dark <> #Null)
  If *Dark
    Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = *Dark\ColorValue[#COLOR_GlobalBackground], "default colors: built-in dark scheme")
    Assert(ColorSets(#COLORSET_Dark)\ToolsPanelBackColor = *Dark\ColorValue[#COLOR_ToolsPanelBackColor])
  EndIf

  ; Own colors, saved by an old version
  ResetTestPreferences()
  ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = $102030
  ColorSets(#COLORSET_Light)\Value[#COLOR_NormalText]       = $F0E0D0
  ColorSets(#COLORSET_Light)\Enabled[#COLOR_CurrentLine]    = 0
  ColorSets(#COLORSET_Light)\ToolsPanelBackColor            = $203040
  SavePreferences()
  If OpenPreferences(PreferencesFile$)
    RemovePreferenceGroup("DarkColors")
    ClosePreferences()
  EndIf
  LoadPreferences()
  Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = $102030, "own colors: kept for the dark theme")
  Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_NormalText] = $F0E0D0)
  Assert(ColorSets(#COLORSET_Dark)\Enabled[#COLOR_CurrentLine] = 0)
  Assert(ColorSets(#COLORSET_Dark)\ToolsPanelBackColor = $203040)
  Assert(ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = $102030)

  ; Once saved with the 'DarkColors' group, the sets are independent
  ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = $000001
  SavePreferences()
  LoadPreferences()
  Assert(ColorSets(#COLORSET_Dark)\Value[#COLOR_GlobalBackground] = $000001)
  Assert(ColorSets(#COLORSET_Light)\Value[#COLOR_GlobalBackground] = $102030)

  ResetTestPreferences()
EndProcedureUnit

; A system theme change is only applied from the main loop (SystemThemeChanged() re-creates the Tools Panel, and
; DispatchEvent() is also called from FlushEvents(), before the GUI exists or inside a tool)
ProcedureUnit Preferences_ThemeChangedDeferred()
  SystemThemeChangePending = #False
  Assert(DispatchEvent(#PB_Event_ThemeChanged) = #PB_Event_ThemeChanged)
  Assert(SystemThemeChangePending, "only flagged")
  SystemThemeChangePending = #False

  ; No main window: nothing to do (and no crash)
  If IsWindow(#WINDOW_Main) = 0
    ResetTestPreferences()
    ActiveColorSet = 1 - ThemeColorSet(#PB_Theme_System)
    SystemThemeChanged()
    Assert(ActiveColorSet = 1 - ThemeColorSet(#PB_Theme_System), "not applied without the main window")
    ResetTestPreferences()
  EndIf
EndProcedureUnit

; Delay before the Tools Panel is hidden: saved and loaded back on every OS, 0 included (https://www.purebasic.fr/english/viewtopic.php?t=60053)
ProcedureUnit Preferences_ToolsPanelHideDelay()
  ResetTestPreferences()
  Assert(ToolsPanelHideDelay > 0, "default: not hidden as soon as the mouse leaves the panel")

  ToolsPanelHideDelay = 1234
  SavePreferences()
  ToolsPanelHideDelay = 1
  LoadPreferences()
  Assert(ToolsPanelHideDelay = 1234)

  ToolsPanelHideDelay = 0
  SavePreferences()
  ToolsPanelHideDelay = 1
  LoadPreferences()
  Assert(ToolsPanelHideDelay = 0, "chosen by the user")

  ; Older versions always saved 0 on Linux and macOS, where it couldn't be changed
  CompilerIf #CompileWindows = 0
    If CreatePreferences(PreferencesFile$)
      PreferenceGroup("ToolsPanel")
      WritePreferenceLong("AutoHide", 1)
      WritePreferenceLong("HideDelay", 0)
      ClosePreferences()
    EndIf
    LoadPreferences()
    Assert(ToolsPanelHideDelay > 0, "0 saved by an older version")
  CompilerEndIf

  ResetTestPreferences()
EndProcedureUnit

; Fills *ColorSet with the colors of the 'Accessibility' scheme, like when it's selected in the prefs window
Procedure AccessibilityTestColorSet(*ColorSet.ColorSet)
  Protected i, *Scheme.ColorSchemeStruct = FindAccessibilityColorScheme()

  For i = 0 To #COLOR_Last
    *ColorSet\Value[i]   = *Scheme\ColorValue[i]
    *ColorSet\Enabled[i] = 1
    If *ColorSet\Value[i] < 0
      *ColorSet\Value[i] = GuessColorSchemeColor(*Scheme, i)
    EndIf
  Next i
  *ColorSet\ToolsPanelFrontColor = *Scheme\ColorValue[#COLOR_ToolsPanelFrontColor]
  *ColorSet\ToolsPanelBackColor  = *Scheme\ColorValue[#COLOR_ToolsPanelBackColor]
EndProcedure

; The accessibility mode is turned off: its colors are replaced (https://www.purebasic.fr/english/viewtopic.php?t=82641)
ProcedureUnit Preferences_RemoveAccessibilityColors()
  Protected Set.ColorSet, User.ColorSet, DefaultSet.ColorSet

  ResetTestPreferences()
  DefaultColorSet(@DefaultSet, #COLORSET_Light)

  ; The saved colors are the accessibility ones too: default colors
  AccessibilityTestColorSet(@Set)
  AccessibilityTestColorSet(@User)
  Assert(ReplaceAccessibilityColorSet(@Set, @User, #COLORSET_Light))
  Assert(CompareMemory(@Set, @DefaultSet, SizeOf(ColorSet)), "default colors")

  ; The user's own colors are still known
  AccessibilityTestColorSet(@Set)
  CopyStructure(@DefaultSet, @User, ColorSet)
  User\Value[#COLOR_GlobalBackground] = $123456
  User\ToolsPanelBackColor = $654321
  Assert(ReplaceAccessibilityColorSet(@Set, @User, #COLORSET_Light))
  Assert(CompareMemory(@Set, @User, SizeOf(ColorSet)), "colors of the user")

  ; Other colors aren't changed
  Assert(ReplaceAccessibilityColorSet(@Set, @User, #COLORSET_Light) = #False)
  Assert(CompareMemory(@Set, @User, SizeOf(ColorSet)))
EndProcedureUnit

; The Tools Panel colors and the disabled colors set by the user are kept
ProcedureUnit Preferences_RemoveAccessibilityColorsKeepsUserSettings()
  Protected Set.ColorSet, User.ColorSet, DefaultSet.ColorSet

  ResetTestPreferences()
  DefaultColorSet(@DefaultSet, #COLORSET_Light)
  AccessibilityTestColorSet(@Set)
  Set\ToolsPanelBackColor = $123456
  Set\Enabled[#COLOR_CurrentLine] = 0
  CopyStructure(@Set, @User, ColorSet)

  Assert(ReplaceAccessibilityColorSet(@Set, @User, #COLORSET_Light))
  Assert(Set\Value[#COLOR_GlobalBackground] = DefaultSet\Value[#COLOR_GlobalBackground])
  Assert(Set\ToolsPanelBackColor = $123456)
  Assert(Set\ToolsPanelFrontColor = User\ToolsPanelFrontColor)
  Assert(Set\Enabled[#COLOR_CurrentLine] = 0)
EndProcedureUnit

; The accessibility mode is turned off, then on again before the preferences are applied
ProcedureUnit Preferences_RestoreAccessibilityColors()
  Protected Set.ColorSet, Before.ColorSet, After.ColorSet

  ResetTestPreferences()
  AccessibilityTestColorSet(@Before)
  CopyStructure(@Before, @Set, ColorSet)
  ReplaceAccessibilityColorSet(@Set, @Before, #COLORSET_Dark)
  CopyStructure(@Set, @After, ColorSet)
  Assert(CompareMemory(@Set, @Before, SizeOf(ColorSet)) = 0)

  RestoreAccessibilityColorSet(@Set, @Before, @After)
  Assert(CompareMemory(@Set, @Before, SizeOf(ColorSet)), "all the colors are back")

  ; The colors changed in between are kept
  CopyStructure(@After, @Set, ColorSet)
  Set\Value[#COLOR_NormalText] = $123456
  RestoreAccessibilityColorSet(@Set, @Before, @After)
  Assert(CompareMemory(@Set\Value[0], @After\Value[0], SizeOf(Long) * (#COLOR_Last + 1)) = 0)
  Assert(Set\Value[#COLOR_NormalText] = $123456)
  Assert(Set\Value[#COLOR_GlobalBackground] = After\Value[#COLOR_GlobalBackground])
  Assert(Set\ToolsPanelBackColor = Before\ToolsPanelBackColor)
EndProcedureUnit

; An 'Accessibility' scheme file which doesn't define all the colors
ProcedureUnit Preferences_AccessibilitySchemeUndefinedColor()
  Protected Set.ColorSet, *Scheme.ColorSchemeStruct, OldPlain, OldPanel

  ResetTestPreferences()
  *Scheme = FindAccessibilityColorScheme()
  OldPlain = *Scheme\ColorValue[#COLOR_PlainBackground]
  OldPanel = *Scheme\ColorValue[#COLOR_ToolsPanelBackColor]
  *Scheme\ColorValue[#COLOR_PlainBackground]     = #ColorSchemeValue_Undefined
  *Scheme\ColorValue[#COLOR_ToolsPanelBackColor] = #ColorSchemeValue_Undefined

  AccessibilityTestColorSet(@Set)
  Set\ToolsPanelBackColor = GuessColorSchemeColor(*Scheme, #COLOR_ToolsPanelBackColor)
  Assert(IsAccessibilityColorSet(@Set))
  Assert(IsAccessibilityToolsPanel(@Set))
  Set\Value[#COLOR_GlobalBackground] ! $FFFFFF
  Assert(IsAccessibilityColorSet(@Set) = #False)

  *Scheme\ColorValue[#COLOR_PlainBackground]     = OldPlain
  *Scheme\ColorValue[#COLOR_ToolsPanelBackColor] = OldPanel
EndProcedureUnit
