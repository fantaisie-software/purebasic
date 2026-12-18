; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Cross-platform help tool: reads the documentation sources (.txt, DocMaker format) directly
; and renders them in a WebViewGadget.
;
; When this file is compiled directly (main file), it runs as a standalone tool (own window,
; HelpTool.ini settings). When included in the IDE, it's embedded in the tools panel via XmlDialogGadget().
;

DeclareModule HelpTool
  #Standalone = #PB_Compiler_IsMainFile

  ; SpiderBasic IDE (compiled with '/CONSTANT SpiderBasic=1', which is visible in the module)
  CompilerIf Defined(SpiderBasic, #PB_Constant)
    CompilerIf #SpiderBasic
      #HelpProduct$ = "SpiderBasic"
    CompilerElse
      #HelpProduct$ = "PureBasic"
    CompilerEndIf
  CompilerElse
    #HelpProduct$ = "PureBasic"
  CompilerEndIf

  ; Callbacks used by the IDE to load/run the examples and edit the help sources
  Prototype ProtoOpenCode(File$, Code$, Run) ; File$ is a real file to load, or Code$ is the code to put in a new tab
  Prototype ProtoEditFile(File$, Line)
  Prototype ProtoApplyColors(Gadget)         ; IDE colors/font for the contents tree and the search gadgets
  Prototype.s ProtoColorCode(Code$)          ; IDE syntax highlighting of an example: returns the html code (special characters escaped)
  Prototype ProtoClose()                     ; Escape in the help: the IDE gives the focus back to the editor
  Prototype ProtoFirstPageReady()            ; the tool is hidden until its first page is loaded
  Global OpenCodeCallback.ProtoOpenCode, EditFileCallback.ProtoEditFile, ApplyColorsCallback.ProtoApplyColors, ColorCodeCallback.ProtoColorCode, CloseCallback.ProtoClose
  Global FirstPageReadyCallback.ProtoFirstPageReady

  ; Standalone tool
  Declare RunStandalone(HelpLanguage$, HelpOS$)
  Declare CheckSources()
  Declare.s BuildHelp(Source$, Destination$)
  Declare.s BuildHelpZip(Source$, Destination$)

  ; IDE embedding
  Declare Setup(HelpLanguage$, HelpOS$, Source$, UserLibraries$, Examples$)
  Declare SetImages(Back, Forward, Home, Favorite, Edit, Contents, Branch, Leaf, LoadCode$, RunCode$, CopyCode$ = "")
  Declare SetColors(Css$, Color = $008800)
  Declare EnableDarkMode(Enable = #True) ; dark colors for the pages (they win over the SetColors() ones), can be called at any time
  Declare Create(Window)
  Declare Destroy()
  Declare Resize(Width, Height)
  Declare GadgetEvent(Gadget, Type)
  Declare Timer()
  Declare ShowPage(Name$)
  Declare SetZoom(Value.f)  ; page zoom: restored from the preferences (also used for the fonts of the gadgets)
  Declare.f GetZoom()       ; page zoom: saved in the preferences ([HelpTool] group)
  Declare SetChipsHeight(Value) ; height of the search filters: restored from the preferences
  Declare GetChipsHeight()      ; height of the search filters: saved in the preferences ([HelpTool] group)
  Declare SetFavorites(Names$)  ; favorite pages: restored from the preferences
  Declare.s GetFavorites()      ; favorite pages: saved in the preferences ([HelpTool] group)
  Declare ResetZoom()       ; back to 100% if the page has the focus (returns #True), see #MENU_ZoomDefault
  Declare SetBaseFont(Name$, Size, Style = 0) ; IDE: tools panel font, base of the gadgets zoom (empty name: system font)
EndDeclareModule


Module HelpTool
  EnableExplicit

  #ForceIEMode      = #False ; Windows: #True to test the degraded mode (WebGadget/Internet Explorer) even if WebView2 is available
  #Languages$       = "English,French,German"
  #TagSeparators$   = " .,;:()[]{}>@/" + #LF$ + #DQUOTE$ + Chr(160)
  #IdentifierChars$ = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"
  #IEMessageScheme$ = "helptool:" ; IE mode: jsmessage() calls are sent as a navigation to this url scheme
  #FirstPageTimeout = 15000       ; ms
  #EVENTTYPE_JsMessage = #PB_EventType_FirstCustomValue + 500
  #MinZoom          = 0.5  ; page zoom limits (Ctrl+wheel, Ctrl +/-, Ctrl+0: back to 100%)
  #MaxZoom          = 3.0
  #FavoritesSeparator$ = "|" ; in the preferences
  #ChipsHeight      = 150   ; default height of the filters area (it scrolls only if the chips do not fit)
  #ChipsListMinimum = 50    ; minimum height of the results list above the filters
  #GroupReference$  = "Reference" ; group of the pages outside a library

  #MinFontSize      = 6    ; smallest zoomed font size (gadgets and filters)

  CompilerSelect #PB_Compiler_OS
    CompilerCase #PB_OS_Windows
      #DefaultFontName$ = "Segoe UI"   ; gadgets font at 100%: system font (standalone, or no tools panel font in the IDE)
      #DefaultFontSize  = 9
      #ChipFontName$ = "Segoe UI"      ; IDE default font, size 10 -> chips 8 (or a little smaller: 7)
      #ChipFontSize  = 8
    CompilerCase #PB_OS_MacOS
      #DefaultFontName$ = "Lucida Grande"
      #DefaultFontSize  = 13
      #ChipFontName$ = "Lucida Grande" ; IDE default font, size 13 -> chips 10 (or 9)
      #ChipFontSize  = 10
    CompilerDefault
      #DefaultFontName$ = "DejaVu Sans"
      #DefaultFontSize  = 10
      #ChipFontName$ = "DejaVu Sans"   ; IDE default font, size 10 -> chips 8 (or 7)
      #ChipFontSize  = 8
  CompilerEndSelect

  Structure HelpPage
    Title$
    Name$            ; lowercase: function name, 'lib_' + library file name, or file name
    File$            ; source file, relative to the language (or user library) folder. Empty for the generated pages
    Position.l       ; position of the page in its source file
    Source$          ; page source (DocMaker format)
    Navigation$      ; library function: links to the previous/next functions and to the library index
    List SubPages.i() ; library: its functions (*HelpPage)
    ContentsItem.w   ; item in the contents tree
    UserLib$         ; user library: its name
    LibDestination$  ; user library function: library where it is listed (@LibraryDestination)
    ExampleFile$     ; example page: name of the example file ("" for the other pages)
    Group$           ; library of the page, for the search filters (see ChipsBuild())
  EndStructure

  Structure ChipInfo ; one search filter (one per library, plus All)
    Name$            ; group name (library)
    Caption$
    Gadget.i
    Width.l
    IsAll.b          ; 1: the All chip
  EndStructure

  Structure HelpTag
    Html$            ; html code. $p1, $p2: tag parameters, $lg: rest of the line, $ex: example number, $im: image, $ose: example OS, $lt: rest of the line, trimmed
    ParameterType.b  ; 1: parameter, 2: optional parameter, 3: end of the parameters
    IsTitle.b        ; title tag: the line feeds around it are removed
    Preformatted.w   ; 1: opens a <pre> block, -1: closes it
  EndStructure

  Structure SearchResult
    Key$             ; sort key: rank, lowercase title, page name (see SearchPages())
    *Page.HelpPage
  EndStructure

  Declare DisplayPage(Name$)

  Global NewMap Tags.HelpTag()
  Global NewList ExamplePages.HelpPage() ; pages of the example files, created when they are displayed
  Global NewList Pages.HelpPage()
  Global NewMap *PageMap.HelpPage()      ; pages by name
  Global NewMap UserLibDestination$()    ; user library function -> library where it is listed
  Global NewList OSSpecificList$()       ; platform-dependant functions: "Function TAB OS TAB Info"
  Global NewMap OSSpecific$()            ; platform-dependant functions: function -> info
  Global NewMap PackFiles()              ; help archive: file -> uncompressed size
  Global NewList History$()
  Global NewMap Favorites()              ; favorite pages, by page name
  Global NewList FavoriteItems$()        ; page names of the items of the Favorites tab
  Global NewList JsMessages$()

  Global Language$, OS$
  Global HelpSource$                     ; help folder, or .zip archive
  Global HelpPath$                       ; help folder (or archive path without the extension), with a final separator
  Global LanguagePath$                   ; language folder ("English/"), relative to HelpPath$
  Global UserLibPath$                    ; user libraries help folder
  Global ExamplesPath$                   ; IDE: examples folder
  Global IsArchive, Pack
  Global *CurrentPage.HelpPage, CurrentPageName$
  Global LastReloadDate.q
  Global IEMode                          ; Windows: WebView2 not available, degraded display in a WebGadget (Internet Explorer)
  Global Zoom.f = 1.0                    ; page zoom, kept from page to page (see SetPageHtml()) and used for the gadgets fonts
  Global ZoomFont, ZoomFontSize          ; zoomed font of the contents, search and favorites gadgets
  Global BaseFontName$ = #DefaultFontName$, BaseFontSize = #DefaultFontSize, BaseFontStyle ; gadgets font at 100% (see SetBaseFont())
  Global WaitingFirstPage, WaitingFirstPageTime.q

  ; Page rendering state (see PageToHtml())
  Global RenderHtml$, RenderErrors$, RenderLineBreaks, RenderPreformatted

  ; User interface
  Global HostWindow, Dialog, DialogXML   ; HostWindow: window which contains the help (for the deferred events)
  Global GadgetPanel, GadgetContents, GadgetSearch, GadgetSearchList, GadgetWeb, GadgetHome, GadgetBack, GadgetForward
  Global GadgetLanguage, GadgetOS, GadgetEdit, GadgetSplitter, GadgetRoot, GadgetShowContents = -1
  Global GadgetFavorite = -1, GadgetFavoritesList = -1
  Global GadgetChips = -1, GadgetChipsSplitter = -1, ChipFont, ChipFontSize, ChipHeight ; search filters: scroll area of the dialog, its splitter, font and height of the chips
  Global ChipsAreaHeight = #ChipsHeight, ChipsHeightPending, ChipsScrollbarWidth ; height of the scroll area (user defined), not applied yet to the splitter, width of a vertical scrollbar
  Global NewList Chips.ChipInfo()
  Global ImageBack, ImageForward, ImageHome, ImageFavorite, ImageEdit, ImageContents, ImageBranch, ImageLeaf
  Global LoadCodeIcon$ = "&#128194;", RunCodeIcon$ = "&#9654;", CopyCodeIcon$ = "&#128203;" ; example buttons (replaced by the IDE icons)
  Global ContentsVisible, SplitterPosition, SplitterBarWidth = -1 ; IDE: contents tree displayed, splitter position, width of its bar (-1: not measured yet)
  Global StandaloneWindow, StandaloneX, StandaloneY, StandaloneWidth, StandaloneHeight

  ; Translations (see InitLanguage())
  Global Text_CommandList$, Text_ReturnValue$, Text_None$, Text_Remarks$, Text_Example$, Text_SeeAlso$, Text_Syntax$, Text_Description$
  Global Text_Overview$, Text_Parameters$, Text_Deprecated$, Text_DeprecatedInfo$, Text_CommandIndex$, Text_Constants$, Text_OSFunctions$
  Global Text_Help$, Text_Contents$, Text_Search$, Text_Home$, Text_Back$, Text_Forward$, Text_Edit$, Text_ShowContents$, Text_Load$, Text_Run$, Text_Copy$, Text_All$, Text_Reference$

  Global Text_Favorites$, Text_ToggleFavorite$

  ; Page colors (CSS variables), replaced by the IDE theme ones (SetColors())
  Global UserLibColor = $008800 ; user libraries in the contents tree
  Global PageColors$ = ":root {color-scheme: light; --bg:#fed; --text:#000; --titlebg:#ff8; --codebg:#edc; --tablebg:#fff; --optbg:#eee; --border:#0002;" +
                       " --notebg:#f80; --link:#00f; --constant:#a00; --function:#088; --keyword:#088; --userlib:#080;}"
  Global ThemeColors$ = PageColors$ ; light colors: the default ones, then the IDE theme ones (SetColors())
  Global DarkMode                   ; #True: the dark colors are used for the pages (EnableDarkMode())
  Global PageColorsDark$ = ":root {color-scheme: dark; --bg:#1f2023; --text:#e0e0e0; --titlebg:#5a5a1e; --codebg:#2c2e33; --tablebg:#26282c; --optbg:#303338; --border:#ffffff33;" +
                           " --notebg:#a05a00; --link:#7db7ff; --constant:#ff8f8f; --function:#4fd1c5; --keyword:#4fd1c5; --userlib:#7ddf7d;}" +
                           " pre .s1, pre .s8, pre .s10, pre .s11, pre .s12, pre .s13, pre .s15 {color:var(--text);} pre .s2, pre .s7 {color:var(--keyword);} pre .s3 {color:#8fbf8f;}" +
                           " pre .s4 {color:var(--constant);} pre .s5 {color:#e0b070;} pre .s6, pre .s9 {color:var(--function);} pre .s14 {color:var(--userlib);} pre .s16 {color:#ff6b6b;}"

  ; Layout: the page scrolls, not the code blocks; the text wraps to the visible width. The title bar (h2 .t) and the example buttons (.butcode)
  ; stay in the visible part of the page: --vw is the visible width and --sw the width of the whole page, set by the script of SetPageHtml().
  ; '.nav' is a block: as inline text after the 20pt title, WebKitGTK misses the clicks on its links in a narrow page
  Global PageStyle$ = "body {background-color: var(--bg); color: var(--text); font-family: Arial, Helvetica, sans-serif; font-size: 10pt;margin-left:30px}" +
                      "h2 {position: sticky;z-index: 10;font-size:20pt; font-weight: normal; top:0; text-align: center; background-color:var(--titlebg);padding: 5px; margin:-8px -8px 8px -30px; box-shadow: 0px 5px 5px #00000088; min-width: calc(var(--sw, 0px) - 10px);}" +
                      "h3 {margin-left:-20px;}" +
                      "a, a:visited, a:active {font-size: 10pt; color: var(--link);}" +
                      ".nav, .nav a {color: var(--link); font-size: 13px;} .nav {display: block;}" +
                      ".cst {color: var(--constant);} .fct {color: var(--function);} .kw {color: var(--keyword); font-weight: bold;} .ul {color: var(--userlib);}" +
                      ".opt {background-color: var(--optbg);}" +
                      ".note {background-color: var(--notebg);} div.note {font-size: 16px;}" +
                      ".deprecated {padding: 5px; margin: 5px 0px 10px; border: 1px solid var(--border);} .deprecated b {color: #e00;}" +
                      ".found {background-color: #ff0; color: #000;}" +
                      "img {box-shadow: 2px 2px 5px #0008;}" +
                      "button img {box-shadow: none; width: 16px; height: 16px; vertical-align: middle;}" +
                      "pre {overflow: visible; width: max-content; min-width: 100%; box-sizing: border-box; font-family:consolas, Courier, monospace; font-size: 9pt;}" +
                      "pre.ex {padding: 5px; margin-top: 0; background-color:var(--codebg);border-style: solid; border-width:1px; border-color:var(--border);}" +
                      "button {box-shadow: 2px 2px 2px #0008;}" +
                      ".cb {width: max-content; min-width: 100%;}" +
                      ".butcode {display: flex; gap: 5px; width: fit-content; margin: 8px 0 4px auto; position: sticky; right: 5px;}" +
                      "h2 .t {position: sticky; left: 0; width: calc(var(--vw, 100%) - 10px);}" +
                      "table {box-shadow: 2px 2px 3px #0008;background-color: var(--tablebg);}" +
                      "table, th, td {border-collapse: collapse;padding:2px 10px 2px;font-size: 10pt;border-color:var(--border);}" +
                      "table.param {width:100%;  border-spacing: 0px; border-style: none; }" +
                      "table.param td { border-width: 1px; padding: 6px; border-style: solid;  vertical-align: top;}" +
                      ".themed [bgcolor], table.themed[bgcolor] {background-color: var(--tablebg);}" + ; html tables with fixed light colors (ascii.txt, number_tab.txt), not the color table
                      ".themed [bgcolor='#FFFFCC'], .themed [bgcolor='#ffffcc'], .themed [bgcolor='#dddddd'] {background-color: var(--optbg);}"


  ;- ----- Translations

  Procedure.s Translate(English$, French$, German$)
    Select Language$
      Case "French"
        ProcedureReturn French$
      Case "German"
        ProcedureReturn German$
      Default
        ProcedureReturn English$
    EndSelect
  EndProcedure


  Procedure InitLanguage()
    ; Pages
    Text_CommandList$    = Translate("Command index", "Sommaire des commandes", "Befehlsübersicht")
    Text_ReturnValue$    = Translate("Return value", "Valeur de retour", "Rückgabewert")
    Text_None$           = Translate("None", "Aucune", "Keine")
    Text_Remarks$        = Translate("Remarks", "Remarques", "Bemerkungen")
    Text_Example$        = Translate("Example", "Exemple", "Beispiel")
    Text_SeeAlso$        = Translate("See also", "Voir aussi", "Siehe auch")
    Text_Syntax$         = Translate("Syntax", "Syntaxe", "Syntax")
    Text_Description$    = Translate("Description", "Description", "Beschreibung")
    Text_Overview$       = Translate("General", "Généralités", "Allgemeines")
    Text_Parameters$     = Translate("Parameters", "Paramètres", "Parameter")
    Text_Deprecated$     = Translate("Deprecated", "Dépréciée", "Veraltet")
    Text_DeprecatedInfo$ = Translate("This function is deprecated and may be removed in a future version. It should not be used in newly written code.",
                                     "Cette fonction est dépréciée et sera peut-être supprimée dans une future version. Elle ne doit pas être utilisée dans du nouveau code.",
                                     "Diese Funktion ist veraltet und könnte in späteren Versionen entfernt werden. Sie sollte in neuem Code nicht mehr verwendet werden.")
    Text_CommandIndex$   = Translate("Commands Index", "Index des commandes", "Befehlsindex")
    Text_Constants$      = Translate(#HelpProduct$ + " Constants", "Constantes " + #HelpProduct$, #HelpProduct$ + "-Konstanten")
    Text_OSFunctions$    = Translate("Platform-dependant Functions", "Fonctions dépendantes de la plateforme", "Plattformabhängige Funktionen")

    ; User interface
    Text_Help$           = Translate("Help", "Aide", "Hilfe")
    Text_Contents$       = Translate("Contents", "Sommaire", "Inhaltsverzeichnis")
    Text_Search$         = Translate("Search", "Recherche", "Suche")
    Text_Home$           = Translate("Home", "Accueil", "Startseite")
    Text_Back$           = Translate("Back", "Précédent", "Zurück")
    Text_Forward$        = Translate("Forward", "Suivant", "Vorwärts")
    Text_Edit$           = Translate("Edit help source", "Editer la source de l'aide", "Hilfequelle bearbeiten")
    Text_ShowContents$   = Translate("Show/hide the index", "Afficher/masquer le sommaire", "Inhaltsverzeichnis ein-/ausblenden")
    Text_Load$           = Translate("Open", "Ouvrir", "öffnen")
    Text_Run$            = Translate("Run", "Executer", "ausführen")
    Text_Copy$           = Translate("Copy", "Copier", "Kopieren")
    Text_Favorites$      = Translate("Favorites", "Favoris", "Favoriten")
    Text_ToggleFavorite$ = Translate("Add/remove this page from the favorites", "Ajouter/retirer cette page des favoris", "Diese Seite zu den Favoriten hinzufügen/daraus entfernen")
    Text_All$            = Translate("All", "Tous", "Alle")
    Text_Reference$      = Translate("Reference", "Référence", "Referenz")
  EndProcedure


  ;- ----- Strings and files

  ; Mid() reading directly in the string buffer: no copy of the (big) source string
  ;
  Procedure.s PeekMid(*String, Position, Length)
    ProcedureReturn PeekS(*String + (Position - 1) * SizeOf(Character), Length)
  EndProcedure


  Procedure FindStringReverse(String$, StringToFind$, StartPosition = 0)
    Protected Length = Len(StringToFind$), Position = StartPosition

    If Position = 0
      Position = Len(String$)
    EndIf
    While Position > 0 And PeekMid(@String$, Position, Length) <> StringToFind$
      Position - 1
    Wend

    ProcedureReturn Position
  EndProcedure


  ; Returns the text between Before$ and After$, searched after StartPosition (up to the end of the string if After$ isn't found)
  ;
  Procedure.s ExtractBetween(String$, Before$, After$, StartPosition = 0)
    Protected Start, Stop

    Start = FindString(String$, Before$, StartPosition + 1)
    If Start = 0
      ProcedureReturn ""
    EndIf

    Stop = FindString(String$, After$, Start + 1)
    If Stop = 0
      Stop = Len(String$)
    EndIf
    Start + Len(Before$)

    ProcedureReturn PeekMid(@String$, Start, Stop - Start)
  EndProcedure


  Procedure WriteTextFile(FileName$, Text$)
    Protected File

    If FileSize(FileName$) >= 0
      DeleteFile(FileName$)
    EndIf

    File = CreateFile(#PB_Any, FileName$, #PB_UTF8)
    If File = 0
      ProcedureReturn #False
    EndIf
    WriteStringFormat(File, #PB_UTF8) ; BOM: the IDE opens the files without BOM as ascii (help edition, examples)
    WriteString(File, Text$)
    CloseFile(File)

    ProcedureReturn #True
  EndProcedure


  ; The text is returned with #LF$ line endings only: the parsing splits the lines on #LF$, and a file
  ; edited on Windows (ie: a user library help) can use #CRLF$ (https://www.purebasic.fr/english/viewtopic.php?t=89946)
  ;
  Procedure.s ReadTextFile(FileName$, ShowError = #True)
    Protected File, Text$

    File = ReadFile(#PB_Any, FileName$, #PB_UTF8 | #PB_File_SharedRead | #PB_File_BOM) ; BOM: skipped and format set (UTF-8 or UTF-16), else UTF-8
    If File
      Text$ = RemoveString(ReadString(File, #PB_File_IgnoreEOL), #CR$) ; no format: the file one
      CloseFile(File)
    ElseIf ShowError
      MessageRequester(Text_Help$, "Can't load the file: " + FileName$)
    EndIf

    ProcedureReturn Text$
  EndProcedure


  ; Extensions$: ",ext1,ext2," (",," for all the files)
  ;
  Procedure MatchExtension(FileName$, Extensions$)
    If Extensions$ = ",," Or FindString(Extensions$, "," + LCase(GetExtensionPart(FileName$)) + ",")
      ProcedureReturn #True
    EndIf
    ProcedureReturn #False
  EndProcedure


  Procedure ListFilesRecursive(List Files$(), Directory$, SubDirectory$, Extensions$)
    Protected Directory, Name$

    Directory = ExamineDirectory(#PB_Any, Directory$ + SubDirectory$, "")
    If Directory
      While NextDirectoryEntry(Directory)
        Name$ = DirectoryEntryName(Directory)
        If DirectoryEntryType(Directory) = #PB_DirectoryEntry_Directory
          If Name$ <> "." And Name$ <> ".."
            ListFilesRecursive(Files$(), Directory$, SubDirectory$ + Name$ + "/", Extensions$)
          EndIf
        ElseIf MatchExtension(Name$, Extensions$)
          AddElement(Files$())
          Files$() = SubDirectory$ + Name$
        EndIf
      Wend
      FinishDirectory(Directory)
    EndIf
  EndProcedure


  ; List the files of a directory and its sub-directories, relative to Directory$ ('/' separator)
  ; Extensions$: "txt,html" (empty for all the files)
  ;
  Procedure ListFiles(List Files$(), Directory$, Extensions$ = "")
    ClearList(Files$())
    If Right(Directory$, 1) <> "/" And Right(Directory$, 1) <> "\"
      Directory$ + "/"
    EndIf
    ListFilesRecursive(Files$(), Directory$, "", "," + LCase(Extensions$) + ",")
  EndProcedure


  Procedure MakePath(Path$) ; creates the directory and its parents
    Path$ = RTrim(ReplaceString(Path$, "\", "/"), "/")
    If Path$ = "" Or FileSize(Path$) = -2
      ProcedureReturn #True
    EndIf

    MakePath(GetPathPart(Path$))
    ProcedureReturn CreateDirectory(Path$)
  EndProcedure


  Procedure.s EscapeHtml(Text$, ConvertLineFeeds = #False)
    Text$ = ReplaceString(Text$, "<", "&lt;")
    Text$ = ReplaceString(Text$, ">", "&gt;")
    If ConvertLineFeeds
      Text$ = ReplaceString(Text$, #LF$, "<br>" + #LF$)
    EndIf
    ProcedureReturn Text$
  EndProcedure


  ;- ----- Help source (folder or .zip archive)

  Procedure ReadPackFiles()
    ClearMap(PackFiles())
    If ExaminePack(Pack)
      While NextPackEntry(Pack)
        If PackEntryType(Pack) = #PB_Packer_File
          PackFiles(PackEntryName(Pack)) = PackEntrySize(Pack, #PB_Packer_UncompressedSize)
        EndIf
      Wend
    EndIf
  EndProcedure


  Procedure OpenSource(Source$)
    If IsArchive
      ClosePack(Pack)
      IsArchive = #False
    EndIf

    If LCase(GetExtensionPart(Source$)) = "zip" And FileSize(Source$) > 0
      HelpPath$ = Left(Source$, Len(Source$) - 4)
      UseZipPacker()
      Pack = OpenPack(#PB_Any, Source$)
      If Pack
        IsArchive = #True
        ReadPackFiles()
      EndIf
    Else
      HelpPath$ = Source$
    EndIf

    If Right(HelpPath$, 1) <> "/" And Right(HelpPath$, 1) <> "\"
      HelpPath$ + "/"
    EndIf
  EndProcedure


  ; Name$ is relative to the help root
  ;
  Procedure.s ReadHelpFile(Name$, ShowError = #True)
    Protected *Buffer, Text$

    If IsArchive = #False
      ProcedureReturn ReadTextFile(HelpPath$ + Name$, ShowError)
    EndIf

    If FindMapElement(PackFiles(), Name$) = 0
      If ShowError
        MessageRequester(Text_Help$, "Can't load the file: " + Name$)
      EndIf
      ProcedureReturn ""
    EndIf

    ; The search by name uses the index of the zip, so reading the files in any order is fast
    *Buffer = AllocateMemory(PackFiles() + 2) ; +2: string end for PeekS()
    If *Buffer
      UncompressPackMemory(Pack, *Buffer, PackFiles(), Name$)
      Text$ = PeekS(*Buffer, -1, #PB_UTF8)
      If Left(Text$, 1) = Chr($FEFF) ; skip the BOM, like ReadStringFormat() does for the files
        Text$ = Mid(Text$, 2)
      EndIf
      Text$ = RemoveString(Text$, #CR$) ; #LF$ line endings only, like ReadTextFile()
      FreeMemory(*Buffer)
    EndIf

    ProcedureReturn Text$
  EndProcedure


  Procedure ReadHelpBinaryFile(Name$)
    Protected *Buffer, File, Length

    If IsArchive
      If FindMapElement(PackFiles(), Name$)
        Length = PackFiles()
        *Buffer = AllocateMemory(Length)
        If *Buffer
          UncompressPackMemory(Pack, *Buffer, Length, Name$)
        EndIf
      EndIf

    Else
      File = ReadFile(#PB_Any, HelpPath$ + Name$)
      If File
        Length = Lof(File)
        *Buffer = AllocateMemory(Length)
        If *Buffer
          ReadData(File, *Buffer, Length)
        EndIf
        CloseFile(File)
      EndIf
    EndIf

    ProcedureReturn *Buffer
  EndProcedure


  Procedure ListHelpFiles(List Files$(), Directory$, Extensions$)
    Protected Length, Name$

    If IsArchive = #False
      ListFiles(Files$(), HelpPath$ + Directory$, Extensions$)
      ProcedureReturn
    EndIf

    ClearList(Files$())
    Extensions$ = "," + LCase(Extensions$) + ","
    Length = Len(Directory$)
    ForEach PackFiles()
      Name$ = MapKey(PackFiles())
      If Left(Name$, Length) = Directory$ And MatchExtension(Name$, Extensions$)
        AddElement(Files$())
        Files$() = Mid(Name$, Length + 1)
      EndIf
    Next
  EndProcedure


  ;- ----- Help pages

  Procedure.s JsCall(Message$)
    ProcedureReturn "jsmessage(" + #DQUOTE$ + Message$ + #DQUOTE$ + ")"
  EndProcedure


  Procedure AddTag(Name$, ParameterType, IsTitle, Html$)
    Protected *Tag.HelpTag = AddMapElement(Tags(), Name$)

    *Tag\Html$         = Html$
    *Tag\ParameterType = ParameterType
    *Tag\IsTitle       = IsTitle
    If FindString(Html$, "<pre")
      *Tag\Preformatted = 1
    ElseIf FindString(Html$, "</pre")
      *Tag\Preformatted = -1
    EndIf
  EndProcedure


  ; DocMaker tags and their html code
  ;
  Procedure InitTags()
    Protected LoadButton$, CopyButton$, RunButton$

    ClearMap(Tags())

    AddTag("linebreak",     0, 0, "<br>")
    AddTag("red",           0, 0, "<font color=Red>$p1</font>")
    AddTag("green",         0, 0, "<font color=Green>$p1</font>")
    AddTag("blue",          0, 0, "<font color=Blue>$p1</font>")
    AddTag("orange",        0, 0, "<font color=Orange>$p1</font>")
    AddTag("bold",          0, 0, "<b>$p1</b>")
    AddTag("underline",     0, 0, "<u>$p1</u>")
    AddTag("constantcolor", 0, 0, "<font class='cst'>$p1</font>")
    AddTag("functioncolor", 0, 0, "<font class='fct'>$p1</font>")
    AddTag("formatif",      0, 0, "$lg")
    AddTag("formatelse",    0, 0, "")
    AddTag("formatendif",   0, 0, "")
    AddTag("html",          0, 0, "")
    AddTag("endhtml",       0, 0, "")
    LoadButton$ = "<button title='" + Text_Load$ + "' onclick='" + JsCall("co:$ex") + "'>" + LoadCodeIcon$ + "</button>"
    RunButton$  = "<button title='" + Text_Run$  + "' onclick='" + JsCall("cr:$ex") + "'>" + RunCodeIcon$  + "</button>"
    CopyButton$ = "<button title='" + Text_Copy$ + "' onclick='" + JsCall("cc:$ex") + "'>" + CopyCodeIcon$ + "</button>"
    AddTag("code",          0, 0, "<div class='cb'><div class='butcode'>" + LoadButton$ + CopyButton$ + RunButton$ + "</div><pre class='ex'>")
    AddTag("endcode",       0, 0, "</pre></div>")
    AddTag("os",            0, 0, "")
    AddTag("endos",         0, 0, "")
    AddTag("fixedfont",     0, 0, "<pre>")
    AddTag("endfixedfont",  0, 0, "</pre>")
    AddTag("indent",        0, 1, "<blockquote>")
    AddTag("endindent",     0, 1, "</blockquote>")
    AddTag("keyword",       0, 0, "<font class='kw'>$p1</font>")
    AddTag("image",         0, 0, "$im<br>")
    AddTag("examplefile",   3, 0, "$ose<a href='#' onclick='" + JsCall("ef:$lt") + "'>$lt</a>") ; the example is shown as a page of the help (with the Open, Copy, Run buttons)

    AddTag("library",           0, 1, "")
    AddTag("section",           0, 1, "<h3>$lg</h3>")
    AddTag("overview",          0, 1, "<h3>" + Text_Overview$ + "</h3>")
    AddTag("commandlist",       0, 1, "<h3>" + Text_CommandList$ + "</h3>")
    AddTag("returnvalue",       3, 1, "<h3>" + Text_ReturnValue$ + "</h3>")
    AddTag("noreturnvalue",     3, 1, "<h3>" + Text_ReturnValue$ + "</h3>" + Text_None$ + ".")
    AddTag("remarks",           3, 1, "<h3>" + Text_Remarks$ + "</h3>")
    AddTag("example",           3, 1, "<h3>" + Text_Example$ + "</h3>")
    AddTag("seealso",           3, 1, "<h3>" + Text_SeeAlso$ + "</h3>")
    AddTag("supportedos",       3, 1, "")
    AddTag("function",          0, 1, "<h3>" + Text_Syntax$ + "</h3><pre>$p1")
    AddTag("syntax",            0, 1, "<h3>" + Text_Syntax$ + "</h3><pre>")
    AddTag("description",       0, 1, "</pre><h3>" + Text_Description$ + "</h3>")
    AddTag("deprecated",        0, 0, "<div class='deprecated'><b>" + Text_Deprecated$ + "</b><br>" + Text_DeprecatedInfo$ + "</div>")
    AddTag("parameter",         1, 1, "")
    AddTag("optionalparameter", 2, 1, "")
    AddTag("noparameters",      3, 1, "")

    AddTag("internetlink",  0, 0, "<a href='$p1'>$p2</a>")
    ; $lk: page of the link, from the first parameter (see LinkPageName())
    AddTag("link",          0, 0, "<a href='#' onclick='" + JsCall("lk:$lk") + "'>$p2</a>")
    AddTag("librarylink",   0, 0, "<a href='#' onclick='" + JsCall("lk:$lk") + "'>$p2 </a>")
    AddTag("fastlink",      0, 0, "<a href='#' onclick='" + JsCall("lk:$lk") + "'>$p1 </a>")
    AddTag("referencelink", 0, 0, "<a href='#' onclick='" + JsCall("lk:$lk") + "'>$p2 </a>")
    AddTag("mainguidelink", 0, 0, "<a href='#' onclick='" + JsCall("lk:$lk") + "'>$p2 </a>")
  EndProcedure


  Procedure FindPage(Name$)
    If FindMapElement(*PageMap(), Name$)
      ProcedureReturn *PageMap()
    EndIf
    ProcedureReturn 0
  EndProcedure


  ; Reference pages which have the name of a function (Ascii(), Unicode()) are renamed by BuildHelp()
  ;
  Procedure.s ReferencePageName(Name$)
    Select LCase(Name$)
      Case "ascii"
        ProcedureReturn "asciitable"
      Case "unicode"
        ProcedureReturn "unicodetopic"
    EndSelect
    ProcedureReturn LCase(Name$)
  EndProcedure


  ; Page of a link target. Like DocMaker, a link to a function can name its library ('@Link "Screen/OpenScreen"')
  ; and end with '()' ('@FastLink "FreeArray()"')
  ;
  Procedure.s LinkPageName(Tag$, Target$)
    Protected Name$ = LCase(Trim(Target$))

    Name$ = StringField(Name$, CountString(Name$, "/") + 1, "/")
    If Right(Name$, 2) = "()"
      Name$ = Left(Name$, Len(Name$) - 2)
    EndIf

    Select LCase(Tag$)
      Case "librarylink"
        Name$ = "lib_" + Name$
      Case "referencelink"
        Name$ = ReferencePageName(Name$)
    EndSelect

    ProcedureReturn Name$
  EndProcedure


  Procedure.s ImageToHtml(Name$) ; the image is embedded in base64
    Protected *Buffer, Html$

    *Buffer = ReadHelpBinaryFile("HelpPictures/" + Name$)
    If *Buffer = 0
      *Buffer = ReadHelpBinaryFile(LanguagePath$ + "Reference/Images/" + Name$)
    EndIf

    If *Buffer
      Html$ = "<img src ='Data:image/" + GetExtensionPart(Name$) + ";base64," + Base64Encoder(*Buffer, MemorySize(*Buffer)) + "' />"
      FreeMemory(*Buffer)
    EndIf

    ProcedureReturn Html$
  EndProcedure


  ; Text$: link text, '$' is replaced by the page title
  ;
  Procedure.s PageLink(Name$, Text$ = "$")
    Protected *Page.HelpPage, Title$

    Name$ = LCase(Name$)
    *Page = FindPage(Name$)
    If *Page
      Title$ = *Page\Title$
    EndIf

    ProcedureReturn "<a href='#' onclick='" + JsCall("lk:" + Name$) + "'>" + ReplaceString(Text$, "$", Title$) + "</a>"
  EndProcedure


  ; Extracts the pages of a source file: a library file is split in one page per function
  ;
  Procedure ExtractPages(File$, IsUserLib = #False)
    Protected Text$, Page$, BaseName$, Name$, Title$, Prefix$, Line$, Function$, FunctionList$, Navigation$, Destination$
    Protected PageCount, Index, Position, Start, Stop, PageStart, PageEnd, IsLastPage
    Protected *LibraryPage.HelpPage, *Page.HelpPage
    NewList Functions$()

    BaseName$ = GetFilePart(File$, #PB_FileSystem_NoExtension)
    If IsUserLib
      Text$ = ReadTextFile(UserLibPath$ + File$)
    Else
      Text$ = ReadHelpFile(LanguagePath$ + File$)
    EndIf

    Start = FindString(Text$, "@Title ")
    If Start = 0
      Start = FindString(Text$, "@Library ")
      Prefix$ = "lib_"
    EndIf
    If Start = 0 ; not a help file (ie: a readme in the user libraries folder)
      ProcedureReturn
    EndIf

    Start = FindString(Text$, " ", Start) + 1
    Stop  = FindString(Text$, #LF$, Start)
    Title$ = Trim(PeekMid(@Text$, Start, Stop - Start))
    PageEnd = Stop + 1

    Repeat
      PageStart = PageEnd
      PageEnd = FindString(Text$, #LF$ + "@Function ", PageStart) ; at a line start: not in a comment (ie: '; @Function' of a function not supported yet)
      If PageEnd = 0
        PageEnd = Len(Text$) + 1
        IsLastPage = #True
      Else
        PageEnd + 1
      EndIf
      Page$ = Mid(Text$, PageStart, PageEnd - PageStart)

      AddElement(Pages())
      If PageCount = 0 ; file header (or the whole file)
        Name$ = Prefix$ + LCase(BaseName$)
        *LibraryPage = @Pages()

      Else ; function: '@Function Result = Name(Parameters)'
        Line$ = Left(Page$, FindString(Page$, #LF$))
        Line$ = ReplaceString(Line$, "(d)", "")
        Line$ = ReplaceString(Line$, "(.d)", "") ; Math library
        Stop  = FindString(Line$, "(")
        Start = FindStringReverse(Line$, " ", Stop)
        Function$ = Mid(Line$, Start + 1, Stop - Start - 1)
        If FindString(Function$, ".")
          Debug "HelpTool: invalid function name: " + Function$
        EndIf
        Title$ = Function$
        Name$  = LCase(Function$)

        Position = FindString(Page$, "@LibraryDestination")
        If Position
          Destination$ = ExtractBetween(Page$, "tion", #LF$, Position)
          Page$ = ReplaceString(Page$, "@LibraryDestination" + Destination$ + #LF$, "")
          UserLibDestination$(Name$) = LCase(Trim(Destination$))
        Else
          Destination$ = ""
        EndIf

        AddElement(Functions$())
        Functions$() = Name$
      EndIf

      Pages()\Title$    = Title$
      Pages()\File$     = File$
      Pages()\Position  = PageStart
      Pages()\Source$   = Page$
      Pages()\Name$     = Name$
      If IsUserLib
        Pages()\UserLib$        = BaseName$
        Pages()\LibDestination$ = Destination$
      EndIf
      *PageMap(Name$) = @Pages()

      PageCount + 1
    Until IsLastPage

    ; Function list of the library, with the user library functions listed in it
    ForEach UserLibDestination$()
      If UserLibDestination$() = LCase(BaseName$)
        AddElement(Functions$())
        Functions$() = MapKey(UserLibDestination$())
      EndIf
    Next
    SortList(Functions$(), #PB_Sort_Ascending)
    ForEach Functions$()
      FunctionList$ + "@@" + Functions$() + #LF$
      AddElement(*LibraryPage\SubPages())
      *LibraryPage\SubPages() = FindPage(Functions$())
    Next
    *LibraryPage\Source$ = ReplaceString(*LibraryPage\Source$, "@CommandList", "@CommandList" + #LF$ + FunctionList$)

    ; Navigation between the functions
    ForEach Functions$()
      Index + 1
      Navigation$ = ""
      If Index > 1
        Navigation$ + "< " + PageLink(Mid(StringField(FunctionList$, Index - 1, #LF$), 3))
      EndIf
      Navigation$ + " | " + PageLink("lib_" + BaseName$, "$ Index") + " | "
      If Index < PageCount - 1
        Navigation$ + PageLink(Mid(StringField(FunctionList$, Index + 1, #LF$), 3)) + " >"
      EndIf

      *Page = FindPage(Functions$())
      If *Page
        *Page\Navigation$ = Navigation$
      EndIf
    Next
  EndProcedure


  Procedure.s IEHtml(Html$) ; IE mode: no CSS variables, no javascript callback
    Protected Variable$, Name$, Value$, i

    ; CSS variables are replaced by their value
    For i = 1 To CountString(PageColors$, ";") + 1
      Variable$ = Trim(StringField(PageColors$, i, ";"))
      If Left(Variable$, 2) = "--"
        Name$  = Trim(StringField(Variable$, 1, ":"))
        Value$ = Trim(RemoveString(StringField(Variable$, 2, ":"), "}"))
        Html$  = ReplaceString(Html$, "var(" + Name$ + ")", Value$)
      EndIf
    Next i

    ; jsmessage() is sent as a navigation to a 'helptool:' url, caught by the navigation callback
    Html$ = ReplaceString(Html$, "onclick='jsmessage(", "onclick='return jsmessage(")
    Html$ = ReplaceString(Html$, "<head>", "<head><meta http-equiv='X-UA-Compatible' content='IE=edge'>" +
                                           "<script>function jsmessage(m) {window.location.href='" + #IEMessageScheme$ + "'+encodeURIComponent(m); return false;}</script>", #PB_String_CaseSensitive, 1, 1)

    ProcedureReturn "<!DOCTYPE html>" + Html$
  EndProcedure


  Declare ChipsZoomChanged()

  ; font size for the current zoom (rounded to the nearest size: #PB_Round_Down could give 10 for 10 * 1.1, float)
  Procedure ZoomedSize(Size)
    Size = Round(Size * Zoom, #PB_Round_Nearest)
    If Size < #MinFontSize
      Size = #MinFontSize
    EndIf
    ProcedureReturn Size
  EndProcedure


  ; The dialog doesn't update the height of the search field when its font changes: sets the required height and moves the splitter below.
  ; A new layout of the dialog gives back the previous height, so it's also called by ChipsPlace() on every resize.
  Procedure SearchFit()
    Protected Required, Delta

    If IsGadget(GadgetSearch) = 0 Or IsGadget(GadgetChipsSplitter) = 0
      ProcedureReturn
    EndIf
    Required = GadgetHeight(GadgetSearch, #PB_Gadget_RequiredSize)
    Delta = Required - GadgetHeight(GadgetSearch)
    If Delta <> 0 And GadgetHeight(GadgetChipsSplitter) > Delta ; < 0: zoom out
      ResizeGadget(GadgetSearch, #PB_Ignore, #PB_Ignore, #PB_Ignore, Required)
      ResizeGadget(GadgetChipsSplitter, #PB_Ignore, GadgetY(GadgetChipsSplitter) + Delta, #PB_Ignore, GadgetHeight(GadgetChipsSplitter) - Delta)
    EndIf
  EndProcedure


  ; Zoom of the contents, search, favorites gadgets and panel tabs (the page zoom is done by the page): new font, then the previous one is freed
  Procedure ApplyZoomFont()
    Protected Size, NewFont

    If IsDialog(Dialog) = 0 Or IsGadget(GadgetContents) = 0
      ProcedureReturn
    EndIf

    Size = ZoomedSize(BaseFontSize)

    ; 100% and never zoomed: the gadgets keep their font (the IDE one, see ApplyColorsCallback)
    If Size <> ZoomFontSize And (ZoomFont <> 0 Or Abs(Zoom - 1.0) > 0.001)
      NewFont = LoadFont(#PB_Any, BaseFontName$, Size, BaseFontStyle)
      If NewFont
        SetGadgetFont(GadgetContents, FontID(NewFont))
        SetGadgetFont(GadgetSearch, FontID(NewFont))
        SetGadgetFont(GadgetSearchList, FontID(NewFont))
        SetGadgetFont(GadgetFavoritesList, FontID(NewFont))
        SetGadgetFont(GadgetPanel, FontID(NewFont))
        If IsFont(ZoomFont)
          FreeFont(ZoomFont)
        EndIf
        ZoomFont = NewFont
        ZoomFontSize = Size
        RefreshDialog(Dialog)
        SearchFit()
      EndIf
    EndIf

    ChipsZoomChanged() ; filters: own font
  EndProcedure


  Procedure SetZoom(Value.f) ; the zoom is kept between #MinZoom and #MaxZoom
    If Value < #MinZoom
      Value = #MinZoom
    ElseIf Value > #MaxZoom
      Value = #MaxZoom
    EndIf
    Zoom = Value
    ApplyZoomFont() ; nothing until the dialog is created (preferences are loaded first)
  EndProcedure


  ; IDE: same font as the other tools (ToolsPanelFont*), called before Create()
  Procedure SetBaseFont(Name$, Size, Style = 0)
    If Name$ = "" Or Size <= 0 ; no tools panel font: system font
      Name$ = #DefaultFontName$
      Size  = #DefaultFontSize
      Style = 0
    EndIf
    BaseFontName$ = Name$
    BaseFontSize  = Size
    BaseFontStyle = Style
  EndProcedure


  Procedure.f GetZoom()
    ProcedureReturn Zoom
  EndProcedure


  Procedure ResetZoom() ; GTK: the IDE shortcut gets Ctrl+0 before the page
    If GadgetWeb And IsGadget(GadgetWeb) And IEMode = #False And GetActiveGadget() = GadgetWeb
      WebViewExecuteScript(GadgetWeb, "zoomset(1)")
      ProcedureReturn #True
    EndIf
    ProcedureReturn #False
  EndProcedure


  CompilerIf #Standalone = #False ; IDE only
    Declare PlaceHiddenContents()
  CompilerEndIf

  Procedure FirstPageReady() ; IDE: the tool is hidden until its first page is loaded
    If WaitingFirstPage
      WaitingFirstPage = #False
      HideGadget(GadgetRoot, #False)
      CompilerIf #Standalone = #False ; IDE only
        PlaceHiddenContents()
      CompilerEndIf
      If FirstPageReadyCallback
        FirstPageReadyCallback()
      EndIf
    EndIf
  EndProcedure


  Procedure SetPageHtml(Html$)
    Protected ReadyScript$

    Html$ = ReplaceString(Html$, "<head>", "<head><meta charset='utf-8'>", #PB_String_CaseSensitive, 1, 1) ; explicit encoding (accents, umlauts)

    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      If IEMode
        SetGadgetItemText(GadgetWeb, #PB_Web_HtmlCode, IEHtml(Html$))
        FirstPageReady() ; no load notification in this mode
        ProcedureReturn
      EndIf
    CompilerEndIf

    ; Zoom (Ctrl+wheel, Ctrl +/-/0) is done by the page (CSS zoom): the native zoom of the WebView is lost when another page is loaded.
    ; The factor is sent to the tool (zm:) and injected in the next pages. IE mode: no zoom (degraded display).
    Html$ = ReplaceString(Html$, "<head>", "<head><script>" +
                                           "var pbzoom=" + StrF(Zoom, 2) + ";document.documentElement.style.zoom=pbzoom;" +
                                           "function zoomset(v) {pbzoom=Math.min(" + StrF(#MaxZoom, 2) + ",Math.max(" + StrF(#MinZoom, 2) + ",Math.round(v*100)/100)); document.documentElement.style.zoom=pbzoom; jsmessage('zm:'+pbzoom); window.dispatchEvent(new Event('resize'));}" +
                                           "window.addEventListener('wheel', function(e) {if (e.ctrlKey) {e.preventDefault(); zoomset(e.deltaY<0 ? pbzoom*1.1 : pbzoom/1.1);}}, {passive:false});" +
                                           "window.addEventListener('keydown', function(e) {if (e.ctrlKey && !e.altKey) {if (e.key=='+' || e.key=='=') {e.preventDefault(); zoomset(pbzoom*1.1);} else if (e.key=='-') {e.preventDefault(); zoomset(pbzoom/1.1);} else if (e.key=='0' || e.code=='Digit0') {e.preventDefault(); zoomset(1);}}});" +
                                           "</script>", #PB_String_CaseSensitive, 1, 1)

    If WaitingFirstPage
      ReadyScript$ = "window.addEventListener('load', function() {jsmessage('rd:');});"
    EndIf

    ; Mouse back/forward buttons and Alt+arrows: use our history, not the WebView one (which goes back to an old page, sometimes empty)
    Html$ = ReplaceString(Html$, "<head>", "<head><script>" +
                                           "function nav(e,s) {e.preventDefault(); jsmessage('lk:'+s);}" +
                                           "window.addEventListener('mousedown', function(e) {if (e.button==3 || e.button==4) e.preventDefault();});" +
                                           "window.addEventListener('mouseup', function(e) {if (e.button==3) nav(e,'-'); else if (e.button==4) nav(e,'+');});" +
                                           "window.addEventListener('keydown', function(e) {if ((e.altKey && e.key=='ArrowLeft') || e.key=='BrowserBack') nav(e,'-'); else if ((e.altKey && e.key=='ArrowRight') || e.key=='BrowserForward') nav(e,'+'); else if (e.key=='Escape') {e.preventDefault(); jsmessage('es:');}});" +
                                           ReadyScript$ +
                                           "</script>", #PB_String_CaseSensitive, 1, 1)

    ; --vw: visible width of the page (without the scrollbar), --sw: width of the whole page, for the title bar and the example buttons (see PageStyle$).
    ; Both are in CSS pixels of the page: the fixed probe gives the width whatever the zoom is.
    Html$ = ReplaceString(Html$, "<head>", "<head><script>" +
                                           "function setvw() {var r=document.documentElement, p=document.createElement('div'); p.style.cssText='position:fixed;left:0;right:0;height:0'; r.style.setProperty('--sw','0px'); r.appendChild(p); var w=p.offsetWidth, s=r.clientWidth ? r.scrollWidth*w/r.clientWidth : w; r.removeChild(p); r.style.setProperty('--vw',w+'px'); r.style.setProperty('--sw',s+'px');}" +
                                           "setvw(); window.addEventListener('resize', setvw); window.addEventListener('load', setvw);" +
                                           "</script>", #PB_String_CaseSensitive, 1, 1)
    SetGadgetItemText(GadgetWeb, #PB_WebView_HtmlCode, Html$)
  EndProcedure


  Procedure AddGeneratedPage(Name$, Title$, Source$)
    LastElement(Pages())
    AddElement(Pages())
    Pages()\Name$   = Name$
    Pages()\Title$  = Title$
    Pages()\Source$ = Source$
    *PageMap(Name$) = @Pages()
  EndProcedure


  Procedure.s OSColor(OSList$, OSName$)
    If FindString(OSList$, "(" + OSName$ + ")")
      ProcedureReturn "bgcolor=#fb0"
    ElseIf FindString(OSList$, OSName$)
      ProcedureReturn "bgcolor=#0f0"
    Else
      ProcedureReturn "bgcolor=#f00"
    EndIf
  EndProcedure


  ; Pages built from the other pages (like DocMaker does)
  ;
  Procedure CreateGeneratedPages()
    Protected Text$, Line$, Key$, Value$, Info$, OSList$, Function$, Library$, Letter$, Constant$, Source$, Char$
    Protected Position, LineStart, Separator, ConstantEnd, *SubPage.HelpPage
    NewList Entries$()
    NewMap ConstantPages$()
    NewMap Seen()

    ; Platform-dependant functions (OSSpecificFunctions.txt)
    ClearList(OSSpecificList$())
    ClearMap(OSSpecific$())
    Text$ = RemoveString(ReadHelpFile("OSSpecificFunctions.txt"), #CR$) + #LF$
    Repeat
      LineStart = Position
      Position = FindString(Text$, #LF$, Position + 1)
      If Position = 0
        Break
      EndIf

      Line$ = Trim(Trim(PeekMid(@Text$, LineStart + 1, Position - LineStart - 1)), #TAB$)
      If Len(Line$) > 0 And Left(Line$, 1) <> ";"
        Separator = FindString(Line$ + ":", ":")
        Key$   = Trim(Left(Line$, Separator - 1))
        Value$ = Trim(Mid(Line$, Separator + 1))
        Select LCase(Key$)
          Case "#library", "#endgroup"
          Case "#startgroup"
            Info$ = Value$
          Default ; 'Function: OS - Info', or 'Function' in a group
            If Value$ <> ""
              Info$ = Value$
            EndIf
            AddElement(OSSpecificList$())
            OSSpecificList$() = Key$ + #TAB$ + ReplaceString(Info$, "-", #TAB$)
            OSSpecific$(LCase(Key$)) = Info$
        EndSelect
      EndIf
    ForEver

    SortList(OSSpecificList$(), #PB_Sort_Ascending | #PB_Sort_NoCase)
    Text$ = "@<table border=1>" + #LF$
    ForEach OSSpecificList$()
      Function$ = StringField(OSSpecificList$(), 1, #TAB$)
      OSList$   = StringField(OSSpecificList$(), 2, #TAB$)
      Info$     = StringField(OSSpecificList$(), 3, #TAB$)
      Text$ + " @<tr> @<td> " + "@@" + Function$ + " @</td> " +
              "@<td " + OSColor(OSList$, "Windows") + "> windows @</td> " +
              "@<td " + OSColor(OSList$, "Linux") + "> Linux @</td> " +
              "@<td " + OSColor(OSList$, "MacOS") + "> Mac @</td> " +
              "@<td> " + Info$ + " @</td> @</tr>" + #LF$
    Next
    Text$ + "@</table>"

    ; Command index, and the PureBasic constants with the pages which use them
    ForEach Pages()
      If Pages()\UserLib$ <> ""
        Continue
      EndIf

      If Left(Pages()\Name$, 4) = "lib_"
        Library$ = Pages()\Title$
        ForEach Pages()\SubPages()
          *SubPage = Pages()\SubPages()
          If *SubPage\UserLib$ = ""
            AddElement(Entries$())
            Entries$() = *SubPage\Title$ + #TAB$ + *SubPage\Name$ + #TAB$ + Library$
          EndIf
        Next
      EndIf

      ; '@#PB_xxx' constants
      Position = 0
      Source$ = Pages()\Source$
      Repeat
        Position = FindString(Source$, "@#PB_", Position + 1)
        If Position = 0
          Break
        EndIf

        ConstantEnd = Position + 1
        Repeat
          ConstantEnd + 1
          Char$ = PeekMid(@Source$, ConstantEnd, 1)
        Until Char$ = "" Or FindString(#IdentifierChars$, Char$) = 0
        Constant$ = PeekMid(@Source$, Position + 1, ConstantEnd - Position - 1)

        If FindMapElement(Seen(), Constant$ + #TAB$ + Pages()\Name$) = 0
          Seen(Constant$ + #TAB$ + Pages()\Name$) = 1
          If FindMapElement(ConstantPages$(), Constant$)
            ConstantPages$() + ", "
          Else
            AddMapElement(ConstantPages$(), Constant$)
          EndIf
          ConstantPages$() + "@@" + Pages()\Name$
        EndIf
      ForEver
    Next

    AddGeneratedPage("osspecific", Text_OSFunctions$, Text$)

    SortList(Entries$(), #PB_Sort_Ascending | #PB_Sort_NoCase)
    Text$ = ""
    Letter$ = ""
    ForEach Entries$()
      If UCase(Left(Entries$(), 1)) <> Letter$
        Letter$ = UCase(Left(Entries$(), 1))
        Text$ + "@Section " + Letter$ + #LF$
      EndIf
      Text$ + "@@" + StringField(Entries$(), 2, #TAB$) + " - " + StringField(Entries$(), 3, #TAB$) + #LF$
    Next
    AddGeneratedPage("commandindex", Text_CommandIndex$, Text$)

    ClearList(Entries$())
    ForEach ConstantPages$()
      AddElement(Entries$())
      Entries$() = MapKey(ConstantPages$())
    Next
    SortList(Entries$(), #PB_Sort_Ascending | #PB_Sort_NoCase)
    Text$ = ""
    Letter$ = ""
    ForEach Entries$()
      If UCase(Mid(Entries$(), 5, 1)) <> Letter$ ; '#PB_x'
        Letter$ = UCase(Mid(Entries$(), 5, 1))
        Text$ + "@Section " + Letter$ + #LF$
      EndIf
      Text$ + "@" + Entries$() + " : " + ConstantPages$(Entries$()) + #LF$
    Next
    AddGeneratedPage("pbconstants", Text_Constants$, Text$)
  EndProcedure


  ; *Parent: parent page of a sub-item (library function)
  ;
  Procedure AddContentsItem(Level, Text$, *Page.HelpPage, *Parent.HelpPage = 0)
    Protected Item, IsUserLib, IsBranch, Icon

    IsUserLib = Bool(*Parent And *Page\UserLib$ <> "")
    IsBranch = Bool(Level = 0 Or (*Page And ListSize(*Page\SubPages()) > 0))
    If IsBranch ; no image in the standalone tool (SetImages() is called by the IDE): no icon
      If IsImage(ImageBranch)
        Icon = ImageID(ImageBranch)
      EndIf
    ElseIf IsImage(ImageLeaf)
      Icon = ImageID(ImageLeaf)
    EndIf
    
    If IsUserLib
      If *Page\UserLib$ = *Parent\UserLib$
        If *Page\LibDestination$
          Text$ + " (" + *Page\LibDestination$ + ")"
        EndIf
      Else
        Text$ + " (" + *Page\UserLib$ + ")"
      EndIf
    EndIf

    Item = CountGadgetItems(GadgetContents)
    AddGadgetItem(GadgetContents, -1, Text$, Icon, Level)
    SetGadgetItemData(GadgetContents, Item, *Page)
    If IsUserLib ; else the gadget color (IDE theme)
      SetGadgetItemColor(GadgetContents, Item, #PB_Gadget_FrontColor, UserLibColor)
    EndIf
  EndProcedure


  ; Loads all the help pages, and fills the contents tree
  ;
  Declare ChipsBuild()
  Declare FavoritesRefresh()

  Procedure LoadHelp(EnableUI = #True)
    Protected Text$, Title$, Link$, UserLibLinks$, Position, Level, *Page.HelpPage, *SubPage.HelpPage, *Reference.HelpPage
    NewList Files$()
    NewList UserLibFiles$()
    NewList Contents$()

    ClearMap(*PageMap())
    ClearList(Pages())
    ClearList(ExamplePages())
    CurrentPageName$ = ""
    LanguagePath$ = Language$ + "/"

    InitTags()

    ; User libraries
    If UserLibPath$ <> "" And FileSize(UserLibPath$) = -2
      ListFiles(Files$(), UserLibPath$, "txt")
      ForEach Files$()
        ExtractPages(Files$(), #True)
      Next
      CopyList(Files$(), UserLibFiles$())
    EndIf

    ; Help sources
    ListHelpFiles(Files$(), LanguagePath$, "txt")
    ForEach Files$()
      ExtractPages(Files$())
    Next

    *Reference = FindPage("reference") ; home page, with the contents
    If *Reference = 0
      If EnableUI
        ClearGadgetItems(GadgetContents)
        SetPageHtml("<html><head><style>" + PageColors$ + PageStyle$ + "</style></head><body><h2>" + Text_Help$ + "</h2>" +
                    "Help source not found: <b>" + EscapeHtml(HelpPath$ + LanguagePath$) + "</b></body></html>")
        FavoritesRefresh()
      EndIf
      ProcedureReturn
    EndIf

    CreateGeneratedPages() ; before the contents, which links to them

    ForEach UserLibFiles$()
      Title$ = GetFilePart(UserLibFiles$(), #PB_FileSystem_NoExtension)
      UserLibLinks$ + "@Link lib_" + LCase(Title$) + " " + #DQUOTE$ + Title$ + #DQUOTE$ + #LF$
    Next
    If UserLibLinks$ = "" ; no user library: no empty section
      *Reference\Source$ = ReplaceString(*Reference\Source$, "@Section User library" + #LF$, "")
    EndIf
    *Reference\Source$ = ReplaceString(*Reference\Source$, "$userlib" + #LF$, UserLibLinks$)

    ; Contents: '@Section Title' and '@Link Page "Title"'
    Text$ = *Reference\Source$
    Repeat
      Position = FindString(Text$, "@", Position + 1)
      If Position = 0
        Break
      EndIf

      Select ExtractBetween(Text$, "@", " ", Position - 1)
        Case "Section"
          AddElement(Contents$())
          Contents$() = ExtractBetween(Text$, "Section ", #LF$, Position)
        Case "Link"
          AddElement(Contents$())
          Contents$() = ExtractBetween(Text$, " " + #DQUOTE$, #DQUOTE$ + #LF$, Position) + #TAB$ + ExtractBetween(Text$, "Link ", " " + #DQUOTE$, Position)
      EndSelect
    ForEver

    If EnableUI
      ClearGadgetItems(GadgetContents)
      HideGadget(GadgetContents, #True)
      ForEach Contents$()
        Title$ = StringField(Contents$(), 1, #TAB$)
        Link$  = StringField(Contents$(), 2, #TAB$)
        *Page = 0
        If Link$ = "" ; section
          Level = 0
        Else
          Level = 1
          *Page = FindPage(Link$)
          If *Page
            *Page\ContentsItem = CountGadgetItems(GadgetContents)
          EndIf
        EndIf
        AddContentsItem(Level, Title$, *Page)

        If *Page
          ForEach *Page\SubPages()
            *SubPage = *Page\SubPages()
            If *SubPage\ContentsItem = 0
              *SubPage\ContentsItem = CountGadgetItems(GadgetContents)
            EndIf
            AddContentsItem(Level + 1, *SubPage\Title$, *SubPage, *Page)
          Next
        EndIf
      Next
      HideGadget(GadgetContents, #False)

      DisplayPage("reference")
      ChipsBuild()
      FavoritesRefresh()
    EndIf
  EndProcedure


  ; Highlights the search in the body text, without touching the html tags (links) and the case.
  ; Done in a single pass (FindString() goes through the whole string on each call: too slow on big pages)
  ;
  Procedure.s HighlightSearch(Html$, Search$)
    Protected Result$, LowerHtml$, LowerSearch$, *Start, *Cursor.Character, Position, Copied, Length, InTag

    Search$ = EscapeHtml(Search$)
    Length = Len(Search$)
    If Length = 0
      ProcedureReturn Html$
    EndIf

    Position = FindString(Html$, "<body")
    If Position = 0
      ProcedureReturn Html$
    EndIf

    LowerHtml$   = LCase(Html$) ; case insensitive search, but the original text is kept
    LowerSearch$ = LCase(Search$)
    *Start = @LowerHtml$
    *Cursor = *Start + (Position - 1) * SizeOf(Character)
    Copied = 1 ; start of the part not yet copied
    While *Cursor\c
      If *Cursor\c = '<'
        InTag = #True
      ElseIf *Cursor\c = '>'
        InTag = #False
      ElseIf InTag = #False And CompareMemoryString(*Cursor, @LowerSearch$, #PB_String_CaseSensitive, Length) = #PB_String_Equal ; Search$ has no '<' (escaped): can't overlap a tag
        Position = (*Cursor - *Start) / SizeOf(Character) + 1
        If Position > Copied
          Result$ + PeekMid(@Html$, Copied, Position - Copied)
        EndIf
        Result$ + "<font class='found'>" + PeekMid(@Html$, Position, Length) + "</font>"
        Copied = Position + Length
        *Cursor + (Length - 1) * SizeOf(Character)
      EndIf
      *Cursor + SizeOf(Character)
    Wend

    ProcedureReturn Result$ + PeekS(@Html$ + (Copied - 1) * SizeOf(Character))
  EndProcedure


  ;- ----- Page rendering (DocMaker format -> html)

  Procedure AddError(Message$)
    RenderHtml$   + "<font class='note'>" + Message$ + "</font>"
    RenderErrors$ + Message$ + #LF$
  EndProcedure


  Procedure AppendText(Text$)
    RenderHtml$ + EscapeHtml(Text$, Bool(RenderLineBreaks And RenderPreformatted = 0))
  EndProcedure


  Procedure AppendHtml(Html$)
    RenderHtml$ + Html$
  EndProcedure


  ; Html from a @FormatIf or @HTML block: the images are embedded and the links go through jsmessage()
  ;
  Procedure AppendBlockHtml(Html$)
    Protected Position, Path$, Image$, Link$

    Position = 0
    Repeat
      Position = FindString(Html$, "<img", Position + 1)
      If Position = 0
        Break
      EndIf

      Path$  = ExtractBetween(Html$, "src=", ">", Position)
      Image$ = ImageToHtml(GetFilePart(Path$))
      If Image$ <> ""
        Html$ = ReplaceString(Html$, "src=" + Path$ + ">", Image$)
        Position + Len(Image$) - Len(Path$)
      Else
        AddError("image not found:* " + Path$)
      EndIf
    ForEver

    Position = 0
    Repeat
      Position = FindString(Html$, "<a", Position + 1)
      If Position = 0
        Break
      EndIf

      Path$ = ExtractBetween(Html$, "href=", ">", Position)
      If FindString(Path$, "#") = 0
        Link$ = LCase(GetFilePart(Path$, #PB_FileSystem_NoExtension))
        If Link$ = "index" ; library index: 'Library/index.html'
          Link$ = "lib_" + LCase(GetFilePart(RTrim(GetPathPart(Path$), "/")))
        EndIf
        Html$ = ReplaceString(Html$, "href=" + Path$ + ">", "href='#' onclick='" + JsCall("lk:" + Link$) + "'>")
      EndIf
    ForEver

    RenderHtml$ + Html$
  EndProcedure


  ; Reads a tag parameter: a word up to one of the Separators$, or a quoted string
  ;
  Procedure.s ReadTagParameter(*Text, *Position.Integer, Separators$ = #TagSeparators$)
    Protected Position = *Position\i, Start, IsQuoted, Parameter$

    While PeekMid(*Text, Position, 1) = " "
      Position + 1
    Wend

    If PeekMid(*Text, Position, 1) = #DQUOTE$
      IsQuoted = #True
      Separators$ = #DQUOTE$
    EndIf

    Start = Position
    Position + 1
    While PeekMid(*Text, Position, 1) <> "" And FindString(Separators$, PeekMid(*Text, Position, 1)) = 0
      Position + 1
    Wend

    If IsQuoted
      Position + 1
      Parameter$ = PeekMid(*Text, Start + 1, Position - Start - 2)
    Else
      Parameter$ = PeekMid(*Text, Start, Position - Start)
    EndIf

    *Position\i = Position
    ProcedureReturn Parameter$
  EndProcedure


  Procedure.s PageToHtml(Name$)
    Protected Text$, LowerText$, Tag$, TagHtml$, Parameter$, Char$, Link$, LinkName$, Image$, OSNote$, Html$, Line$, *Page.HelpPage
    Protected Position, TextStart, TagStart, ParameterStart, Found, BlockEnd, i
    Protected ParameterCount, ExampleNumber, ExampleTitleDone, IsTitle, WasTitle, SyntaxHtml$

    *CurrentPage = FindPage(LCase(Name$))
    If *CurrentPage = 0
      ProcedureReturn ""
    EndIf

    Text$ = *CurrentPage\Source$
    If Right(Text$, 1) <> #LF$ ; the tags read up to the end of the line ($lg) need it (ie: @ExampleFile at the end of the file)
      Text$ + #LF$
    EndIf

    RenderHtml$ = ""
    RenderErrors$ = ""
    RenderLineBreaks = #False
    RenderPreformatted = 0

    ; Remove the comments (not in an example page: it's the code of a file, its comments are kept)
    If *CurrentPage\ExampleFile$ = ""
      Repeat
        Position = FindString(Text$, #LF$ + ";")
        If Position = 0 And Left(Text$, 1) <> ";"
          Break
        EndIf
        Text$ = Left(Text$, Position) + Mid(Text$, FindString(Text$ + #LF$, #LF$, Position + 1) + 1)
      ForEver
    EndIf

    Position = 1
    Repeat
      TextStart = Position
      TagStart = FindString(Text$, "@", Position)
      If TagStart = 0
        AppendText(Mid(Text$, Position))
        Break
      EndIf

      ; Tag name: up to the next separator ('@</td>' is a closing html tag)
      Position = TagStart + 1
      Tag$ = ""
      Char$ = PeekMid(@Text$, Position, 1)
      Repeat
        Position + 1
        Tag$ + Char$
        Char$ = PeekMid(@Text$, Position, 1)
      Until (FindString(#TagSeparators$, Char$) And Tag$ + Char$ <> "</") Or Char$ = ""

      Char$ = PeekMid(@Text$, TagStart + 1, 1)
      If Char$ = "@" Or Char$ = "#" ; @@Function and @#Constant: like DocMaker, only letters, digits and '_' (ie: "@@RGB-Funktion", "@@SetGadgetText!")
        Position = TagStart + 2
        While PeekMid(@Text$, Position, 1) <> "" And FindString(#IdentifierChars$, PeekMid(@Text$, Position, 1))
          Position + 1
        Wend
        Tag$ = PeekMid(@Text$, TagStart + 1, Position - TagStart - 1)
      EndIf

      ; Remove the line feeds around the title tags (and @Indent)
      WasTitle = IsTitle
      If FindString("#@<", Char$)
        IsTitle = #False
      EndIf
      If FindMapElement(Tags(), LCase(Tag$))
        IsTitle = Tags()\IsTitle
      EndIf
      If WasTitle And PeekMid(@Text$, TextStart, 1) = #LF$
        TextStart + 1
      EndIf
      If IsTitle And PeekMid(@Text$, TagStart - 1, 1) = #LF$
        TagStart - 1
      EndIf
      If TagStart > TextStart ; TagStart < TextStart when 2 title tags follow each other (PeekS() would read up to the end with a negative length)
        AppendText(PeekMid(@Text$, TextStart, TagStart - TextStart))
      EndIf

      RenderLineBreaks = #True
      Select Char$
        Case "#" ; constant
          AppendHtml("<font class='cst'>" + Tag$ + "</font>")

        Case "@" ; link to a function
          LinkName$ = LCase(Mid(Tag$, 2))
          *Page = FindPage(LinkName$)
          If *Page
            Link$ = *Page\Title$
            If *Page\UserLib$
              Link$ = "<font class='ul'>" + Link$ + "</font>"
            EndIf
            AppendHtml("<a href='#' onclick='" + JsCall("lk:" + LinkName$) + "'>" + Link$ + "</a>")
          Else
            AddError("ref not found: " + LinkName$)
          EndIf

        Case "<" ; html tag
          RenderLineBreaks = #False
          ParameterStart = Position
          Position = FindString(Text$, ">", Position)
          AppendHtml("<" + Mid(Tag$, 2) + " " + Mid(Text$, ParameterStart, Position - ParameterStart) + ">")
          Position + 1

        Default
          If FindMapElement(Tags(), LCase(Tag$)) = 0 ; unknown tag
            AppendText("@" + Tag$)

          Else
            RenderPreformatted + Tags()\Preformatted
            If RenderPreformatted < 0 ; @Description without @Syntax/@Function before (ie: Reference pages): the line feeds would be ignored
              RenderPreformatted = 0
            EndIf

            TagHtml$ = ""
            Select Tags()\ParameterType
              Case 1, 2
                ParameterCount + 1
                If ParameterCount = 1
                  TagHtml$ = "<h3>" + Text_Parameters$ + "</h3><table class='param'>" + #LF$
                Else
                  TagHtml$ = "</td></tr>"
                EndIf
                If Tags()\ParameterType = 2
                  TagHtml$ + "<tr class='opt'>"
                Else
                  TagHtml$ + "<tr>"
                EndIf
                TagHtml$ + "<td width='10%'><i>$p1</i></td><td width='90%'>"

              Case 3 ; end of the parameters (appended now: the @ExampleFile html can be emptied below)
                If ParameterCount
                  AppendHtml("</td></tr></table>")
                  ParameterCount = 0
                EndIf
            EndSelect

            If Tag$ = "ExampleFile" And ExampleTitleDone = #False
              ExampleTitleDone = #True
              TagHtml$ = "<h3>" + Text_Example$ + "</h3>"
            EndIf

            TagHtml$ + Tags()\Html$

            ; @Function: the syntax is plain code up to @Description, colored like the examples (appended after the '$' replacements below)
            SyntaxHtml$ = ""
            If LCase(Tag$) = "function" And ColorCodeCallback
              BlockEnd = FindString(Text$, #LF$ + "@Description", Position, #PB_String_NoCase)
              If BlockEnd
                TagHtml$ = RemoveString(TagHtml$, "$p1")
                SyntaxHtml$ = ColorCodeCallback(Trim(Trim(Trim(RemoveString(PeekMid(@Text$, Position, BlockEnd - Position), #CR$)), #LF$)))
                Position = BlockEnd
              EndIf
            EndIf

            If FindString(TagHtml$, "$")
              If FindString(TagHtml$, "$ose") ; example OS
                Parameter$ = ReadTagParameter(@Text$, @Position, " " + #LF$)
                If Parameter$ = "All" Or Parameter$ = OS$
                  TagHtml$ = ReplaceString(TagHtml$, "$ose", "")
                Else
                  TagHtml$ = ""
                  Position = FindString(Text$, #LF$, Position)
                EndIf
              EndIf
              If FindString(TagHtml$, "$lk") ; link to a page
                Parameter$ = ReadTagParameter(@Text$, @Position)
                LinkName$ = LinkPageName(Tag$, Parameter$)
                If FindPage(LinkName$) = 0
                  AddError("link not found: " + Parameter$)
                EndIf
                TagHtml$ = ReplaceString(TagHtml$, "$lk", EscapeHtml(LinkName$))
                TagHtml$ = ReplaceString(TagHtml$, "$p1", EscapeHtml(Parameter$)) ; @FastLink: the target is the text
              EndIf
              If FindString(TagHtml$, "$p1")
                TagHtml$ = ReplaceString(TagHtml$, "$p1", EscapeHtml(ReadTagParameter(@Text$, @Position)))
              EndIf
              If FindString(TagHtml$, "$p2")
                TagHtml$ = ReplaceString(TagHtml$, "$p2", EscapeHtml(ReadTagParameter(@Text$, @Position)))
              EndIf
              If FindString(TagHtml$, "$im")
                Parameter$ = ReadTagParameter(@Text$, @Position, " " + #LF$)
                Image$ = ImageToHtml(Parameter$)
                If Image$ <> ""
                  TagHtml$ = ReplaceString(TagHtml$, "$im", Image$)
                Else
                  AddError("image Not found: " + Parameter$)
                EndIf
              EndIf
              If FindString(TagHtml$, "$ex")
                Position + 1
                TagHtml$ = ReplaceString(TagHtml$, "$ex", Str(ExampleNumber))
                ExampleNumber + 1
              EndIf
              If FindString(TagHtml$, "$lg") Or FindString(TagHtml$, "$lt") ; rest of the line, with / without the spaces around
                ParameterStart = Position
                Position = FindString(Text$, #LF$, Position)
                Line$ = Mid(Text$, ParameterStart, Position - ParameterStart)
                TagHtml$ = ReplaceString(TagHtml$, "$lg", Line$)
                TagHtml$ = ReplaceString(TagHtml$, "$lt", Trim(Line$))
              EndIf
            EndIf

            If LCase(Tag$) = "os"
              ; Like DocMaker: the block of another OS is skipped up to the next @OS, @EndOS, @CommandList, @SupportedOS or @Function
              ParameterStart = Position
              Position = FindString(Text$ + #LF$, #LF$, Position)
              If LCase(Trim(Mid(Text$, ParameterStart, Position - ParameterStart))) <> LCase(OS$)
                LowerText$ = LCase(Text$)
                BlockEnd = 0
                For i = 1 To 5
                  Found = FindString(LowerText$, #LF$ + StringField("@os ,@endos,@commandlist,@supportedos,@function ", i, ","), Position)
                  If Found And (BlockEnd = 0 Or Found < BlockEnd)
                    BlockEnd = Found
                  EndIf
                Next i
                If BlockEnd
                  Position = BlockEnd
                Else
                  Position = Len(Text$) + 1
                EndIf
              EndIf
            EndIf

            AppendHtml(TagHtml$ + SyntaxHtml$)

            ; Blocks
            If Tag$ = "Code"
              TextStart = Position
              Position = FindString(Text$, "@EndCode", Position, #PB_String_NoCase) - 1
              If Position = -1
                AddError("missing : @EndCode")
                Break
              EndIf
              RenderLineBreaks = #False
              If ColorCodeCallback
                AppendHtml(ColorCodeCallback(PeekMid(@Text$, TextStart, Position - TextStart)))
              Else
                AppendText(PeekMid(@Text$, TextStart, Position - TextStart))
              EndIf
            EndIf

            If Tag$ = "FormatIf"
              TextStart = Position
              Position = FindString(Text$, "@FormatEndIf", Position, #PB_String_NoCase) - 1
              If Position = -1
                AddError("missing : @FormatEndIf")
                Break
              EndIf
              AppendBlockHtml(PeekMid(@Text$, TextStart, Position - TextStart))
            EndIf

            If Tag$ = "HTML"
              TextStart = Position
              Position = FindString(Text$, "@EndHTML", Position, #PB_String_NoCase) - 1
              If Position = -1
                AddError("missing : @EndHTML")
                Break
              EndIf
              RenderLineBreaks = #False
              AppendBlockHtml(PeekMid(@Text$, TextStart, Position - TextStart))
            EndIf
          EndIf
      EndSelect

      If Position < TextStart
        AddError("undefined error (maybe line feed missing)")
        Break
      EndIf
    ForEver

    If RenderErrors$
      RenderHtml$ = "<font class='note'>" + ReplaceString(RenderErrors$, #LF$, "<br>") + "</font>" + RenderHtml$
    EndIf

    If FindMapElement(OSSpecific$(), *CurrentPage\Name$)
      OSNote$ = "<div class='note'>" + OSSpecific$() + "</div>"
    EndIf

    Html$ = "<html><head><title>" + EscapeHtml(*CurrentPage\Title$) + "</title><style>" + PageColors$ + PageStyle$ + "</style></head><body>" +
            "<h2><div class='t'>" + OSNote$ + *CurrentPage\Title$ + "<br><font class='nav'>" + *CurrentPage\Navigation$ + "</font></div></h2>" + #LF$ +
            RenderHtml$ + "</body></html>"
    RenderHtml$ = ""

    If IsGadget(GadgetSearch) And GetGadgetState(GadgetPanel) = 1 ; the highlight only in the Search tab (not after F1, in the Contents tab)
      Html$ = HighlightSearch(Html$, GetGadgetText(GadgetSearch))
    EndIf

    ProcedureReturn Html$
  EndProcedure


  ;- ----- Help building (from the documentation sources)

  ; Converts reference.html (contents of the html help) to the help format
  ;
  Procedure.s ContentsHtmlToSource(Html$)
    Protected Line$, Tag$, Attributes$, Text$, Link$, Result$, Char$
    Protected LineStart, LineEnd, Position

    Html$ = RemoveString(Html$, #CR$)
    Html$ = RemoveString(Html$, #TAB$)
    Repeat
      LineStart = LineEnd + 1
      LineEnd = FindString(Html$, #LF$, LineStart)
      If LineEnd = 0
        Break
      EndIf

      Line$ = Trim(Mid(Html$, LineStart, LineEnd - LineStart))
      If Left(Line$, 1) = "<"
        Position = 1
        Repeat
          Position + 1
          Char$ = PeekMid(@Line$, Position, 1)
        Until Char$ = "" Or FindString(" >", Char$)
        Tag$        = LCase(PeekMid(@Line$, 2, Position - 2))
        Attributes$ = PeekMid(@Line$, Position, FindString(Line$, ">") - Position)
        Text$       = ExtractBetween(Line$, ">", "<")

        Select Tag$
          Case "table", "tr", "td", "/table", "/tr", "/td"
            Result$ + "@<" + Tag$ + Attributes$ + ">" + #LF$

          Case "b"
            Result$ + "@Section " + Text$ + #LF$

          Case "a"
            If FindString(Line$, "href")
              If FindString(Line$, "/index") ; library index: 'Library/index.html'
                Link$ = "lib_" + ExtractBetween(Line$, "/", "/")
              Else
                Link$ = ExtractBetween(Line$, #DQUOTE$, ".")
              EndIf
              Result$ + "@Link " + Link$ + " " + #DQUOTE$ + Text$ + #DQUOTE$ + #LF$
            EndIf
        EndSelect
      EndIf
    ForEver

    ProcedureReturn ReplaceString(Result$, "<table", "<table style='all: unset;'")
  EndProcedure


  Procedure.s ContentsLink(Page$, English$, French$, German$)
    ProcedureReturn "@Link " + Page$ + " " + #DQUOTE$ + Translate(English$, French$, German$) + #DQUOTE$ + #LF$
  EndProcedure


  ; The MainGuide pages aren't in reference.html: DocMaker hard-codes them in the contents of the CHM (same captions)
  ;
  Procedure.s MainGuideContents()
    ProcedureReturn "@Section " + Translate("General", "Général", "Allgemein") + #LF$ +
                    ContentsLink("intro",   "Introduction",       "Introduction",  "Einführung") +
                    ContentsLink("avertis", "Terms & Conditions", "Conditions",    "Rechtliches") +
                    ContentsLink("system",  "Requirements",       "Prérequis",     "Systemvoraussetzungen") +
                    ContentsLink("install", "Installation",       "Installation",  "Installation") +
                    ContentsLink("order",   "Ordering",           "Commande",      "Bestellen") +
                    ContentsLink("contact", "Contact Us",         "Contacts",      "Kontakt zu uns") +
                    ContentsLink("greats",  "Acknowledgements",   "Remerciements", "Danksagungen") +
                    ContentsLink("history", "History",            "Historique",    "Geschichte")
  EndProcedure


  ; Converts a documentation source file (DocMaker format) to the help format: the lines are joined, and the
  ; @FormatIf blocks become @HTML blocks (without their @FormatElse part)
  ;
  Procedure ConvertSourceFile(Source$, Destination$)
    Protected File, IsPreformatted, IsText, WasText, IsEnabled, Position
    Protected Line$, FirstChar$, Char$, Tag$, Result$

    File = ReadFile(#PB_Any, Source$, #PB_UTF8 | #PB_File_BOM) ; sources without BOM: UTF-8
    If File = 0
      ProcedureReturn #False
    EndIf

    IsEnabled = #True
    Repeat
      Line$ = ReadString(File)
      FirstChar$ = Left(Line$, 1)
      If IsPreformatted = #False And LCase(Left(LTrim(Line$), 13)) = "@examplefile " ; often indented: stays on its own line (read up to the end of the line)
        Line$ = LTrim(Line$)
        FirstChar$ = "@"
      EndIf
      If FirstChar$ <> "@" ; indented block tag (accepted by DocMaker): handled like at the line start, or the block formatting is lost
        Select LCase(StringField(Trim(ReplaceString(Line$, #TAB$, " ")), 1, " "))
          Case "@code", "@endcode", "@fixedfont", "@endfixedfont", "@syntax", "@description"
            Line$ = Trim(ReplaceString(Line$, #TAB$, " "))
            FirstChar$ = "@"
        EndSelect
      EndIf
      If Trim(Line$) = "@LineBreak"
        FirstChar$ = " "
      EndIf

      If FirstChar$ = "@"
        Position = 1
        Tag$ = ""
        Char$ = ""
        Repeat
          Position + 1
          Tag$ + Char$
          Char$ = PeekMid(@Line$, Position, 1)
        Until (FindString(#TagSeparators$, Char$) And Tag$ + Char$ <> "</") Or Char$ = ""

        Select LCase(Tag$)
          Case "code", "fixedfont", "function", "syntax"
            IsPreformatted = #True
          Case "endcode", "endfixedfont", "description"
            IsPreformatted = #False
          Case "formatif"
            Line$ = "@HTML"
            IsPreformatted = #True
          Case "formatelse"
            IsEnabled = #False
          Case "formatendif"
            Line$ = "@EndHTML"
            IsEnabled = #True
            IsPreformatted = #False
        EndSelect
      EndIf

      WasText = IsText
      IsText = Bool(FindString("@;", FirstChar$) = 0)
      If IsPreformatted = #False
        Line$ = Trim(Line$)
      EndIf
      If LCase(Trim(Line$)) = "@indent"
        Line$ + #LF$
      EndIf
      If LCase(Trim(Line$)) = "@endindent"
        Line$ = #LF$ + Line$
      EndIf

      If IsPreformatted Or IsText = #False Or WasText = #False
        Line$ = #LF$ + Line$
      Else
        Line$ = " " + Trim(Line$) ; text lines are joined
      EndIf
      Line$ = ReplaceString(Line$, "@LineBreak", #LF$)

      If IsEnabled
        Result$ + Line$
      EndIf
    Until Eof(File)
    CloseFile(File)

    Result$ = ReplaceString(Result$, " " + #LF$, #LF$)
    If IsEnabled = #False
      Debug "HelpTool: @FormatEndIf missing in " + Source$
    EndIf

    ProcedureReturn WriteTextFile(Destination$, Result$)
  EndProcedure


  ; --init: builds the help folder from the documentation sources. Returns the errors
  ;
  Procedure.s BuildHelp(Source$, Destination$)
    Protected File$, Path$, Text$, Errors$, i
    NewList Files$()

    Source$ = ReplaceString(Source$, "\", "/")
    If Right(Source$, 1) <> "/"
      Source$ + "/"
    EndIf
    Destination$ = ReplaceString(Destination$, "\", "/")
    If Right(Destination$, 1) <> "/"
      Destination$ + "/"
    EndIf

    If FileSize(Source$) <> -2
      ProcedureReturn "Help source not found: " + Source$ + #LF$
    EndIf
    If MakePath(Destination$) = 0
      ProcedureReturn "Can't create: " + Destination$ + #LF$
    EndIf

    For i = 1 To CountString(#Languages$, ",") + 1
      Language$ = StringField(#Languages$, i, ",")
      If FileSize(Source$ + Language$) <> -2
        Continue
      EndIf
      InitLanguage()

      ; Source files (ascii.txt is renamed asciitable.txt, unicode.txt unicodetopic.txt: see ReferencePageName())
      ListFiles(Files$(), Source$ + Language$, "txt")
      ForEach Files$()
        File$ = Files$()
        If LCase(GetPathPart(File$)) = "reference/"
          File$ = GetPathPart(File$) + ReferencePageName(GetFilePart(File$, #PB_FileSystem_NoExtension)) + ".txt"
        EndIf
        MakePath(GetPathPart(Destination$ + Language$ + "/" + File$))
        If ConvertSourceFile(Source$ + Language$ + "/" + Files$(), Destination$ + Language$ + "/" + File$) = 0
          Errors$ + "Can't convert: " + Source$ + Language$ + "/" + Files$() + #LF$
        EndIf
      Next

      ; Contents (home page), with the user libraries section
      Path$ = Source$ + Language$ + "/Reference/reference.html"
      If FileSize(Path$) > 0
        Text$ = "@Title " + Text_Home$ + #LF$ + ContentsHtmlToSource(ReadTextFile(Path$, #False))
        Text$ = InsertString(Text$, "@Section User library" + #LF$ + "$userlib" + #LF$, FindString(Text$, "@Section", FindString(Text$, "lib_texture")))
        Text$ = InsertString(Text$, MainGuideContents(), FindString(Text$, "@Section"))
        Text$ = ReplaceString(Text$, "@Link ascii ", "@Link asciitable ")
        Text$ = ReplaceString(Text$, "@Link unicode ", "@Link unicodetopic ")
        If WriteTextFile(Destination$ + Language$ + "/Reference/reference.txt", Text$) = 0
          Errors$ + "Can't write: " + Destination$ + Language$ + "/Reference/reference.txt" + #LF$
        EndIf
      Else
        Errors$ + "Not found: " + Path$ + #LF$
      EndIf

      ; Images
      Path$ = Source$ + Language$ + "/Reference/Images"
      If FileSize(Path$) = -2 And CopyDirectory(Path$, Destination$ + Language$ + "/Reference/Images", "", #PB_FileSystem_Recursive | #PB_FileSystem_Force) = 0
        Errors$ + "Can't copy: " + Path$ + #LF$
      EndIf
    Next i

    If FileSize(Source$ + "HelpPictures") = -2 And CopyDirectory(Source$ + "HelpPictures", Destination$ + "HelpPictures", "", #PB_FileSystem_Recursive | #PB_FileSystem_Force) = 0
      Errors$ + "Can't copy: " + Source$ + "HelpPictures" + #LF$
    EndIf
    If CopyFile(Source$ + "OSSpecificFunctions.txt", Destination$ + "OSSpecificFunctions.txt") = 0
      Errors$ + "Can't copy: " + Source$ + "OSSpecificFunctions.txt" + #LF$
    EndIf

    ProcedureReturn Errors$
  EndProcedure


  ; --initzip: like BuildHelp(), but in the 'Destination$' .zip archive. Returns the errors
  ;
  Procedure.s BuildHelpZip(Source$, Destination$)
    Protected TempPath$, Errors$, Pack
    NewList Files$()

    ; The help is built in a temporary folder, then compressed (relative paths with '/', at the archive root)
    TempPath$ = GetTemporaryDirectory() + "HelpTool_" + Str(ElapsedMilliseconds()) + "/"
    Errors$ = BuildHelp(Source$, TempPath$)
    If FileSize(TempPath$) = -2
      UseZipPacker()
      MakePath(GetPathPart(Destination$))
      Pack = CreatePack(#PB_Any, Destination$, #PB_PackerPlugin_Zip)
      If Pack
        ListFiles(Files$(), TempPath$)
        ForEach Files$()
          If AddPackFile(Pack, TempPath$ + Files$(), Files$()) = 0
            Errors$ + "Can't add to the archive: " + Files$() + #LF$
          EndIf
        Next
        ClosePack(Pack)
      Else
        Errors$ + "Can't create: " + Destination$ + #LF$
      EndIf
      DeleteDirectory(TempPath$, "", #PB_FileSystem_Recursive | #PB_FileSystem_Force)
    EndIf

    ProcedureReturn Errors$
  EndProcedure


  ;- ----- User interface

  Procedure.s PageDirectory(*Page.HelpPage) ; folder of the page source file
    If *Page\UserLib$
      ProcedureReturn UserLibPath$
    EndIf
    ProcedureReturn HelpPath$ + LanguagePath$
  EndProcedure


  ;- ----- Favorites

  Procedure SetFavorites(Names$) ; Names$: page names (they don't depend on the language)
    Protected Name$, i

    ClearMap(Favorites())
    For i = 1 To CountString(Names$, #FavoritesSeparator$) + 1
      Name$ = StringField(Names$, i, #FavoritesSeparator$)
      If Name$ <> ""
        Favorites(Name$) = 1
      EndIf
    Next i
  EndProcedure


  Procedure.s GetFavorites()
    Protected Names$

    ForEach Favorites()
      Names$ + MapKey(Favorites()) + #FavoritesSeparator$
    Next
    ProcedureReturn RTrim(Names$, #FavoritesSeparator$)
  EndProcedure


  ; The star button and the selection in the Favorites tab follow the displayed page. An example page can't be a favorite: it only exists once displayed.
  ;
  Procedure UpdateFavoriteState()
    Protected *Page.HelpPage = FindPage(CurrentPageName$)
    Protected Item = -1

    If IsGadget(GadgetFavorite) = 0
      ProcedureReturn
    EndIf

    If *Page And *Page\ExampleFile$ = ""
      DisableGadget(GadgetFavorite, #False)
      SetGadgetState(GadgetFavorite, Bool(FindMapElement(Favorites(), CurrentPageName$) <> 0))
    Else
      DisableGadget(GadgetFavorite, #True)
      SetGadgetState(GadgetFavorite, #False)
    EndIf

    ForEach FavoriteItems$()
      If FavoriteItems$() = CurrentPageName$
        Item = ListIndex(FavoriteItems$())
        Break
      EndIf
    Next
    SetGadgetState(GadgetFavoritesList, Item)
  EndProcedure


  ; Fills the Favorites tab, sorted by title. A page which doesn't exist anymore (removed user library) is not listed, but stays in the favorites.
  ;
  Procedure FavoritesRefresh()
    Protected *Page.HelpPage
    NewList Sorted.SearchResult()

    If IsGadget(GadgetFavoritesList) = 0
      ProcedureReturn
    EndIf

    ForEach Favorites()
      *Page = FindPage(MapKey(Favorites()))
      If *Page
        AddElement(Sorted())
        Sorted()\Page = *Page
        Sorted()\Key$ = LCase(*Page\Title$) + #LF$ + *Page\Name$
      EndIf
    Next
    SortStructuredList(Sorted(), #PB_Sort_Ascending, OffsetOf(SearchResult\Key$), #PB_String)

    ClearList(FavoriteItems$())
    ClearGadgetItems(GadgetFavoritesList)
    ForEach Sorted()
      AddGadgetItem(GadgetFavoritesList, -1, Sorted()\Page\Title$)
      AddElement(FavoriteItems$())
      FavoriteItems$() = Sorted()\Page\Name$
    Next

    UpdateFavoriteState()
  EndProcedure


  Procedure ToggleFavorite() ; star button: adds or removes the displayed page
    If GetGadgetState(GadgetFavorite)
      Favorites(CurrentPageName$) = 1
    Else
      DeleteMapElement(Favorites(), CurrentPageName$)
    EndIf
    FavoritesRefresh()
  EndProcedure


  ; Name$: page name, or "-"/"+" to go back/forward in the history
  ;
  Procedure DisplayPage(Name$)
    Protected *Page.HelpPage, HistoryPosition

    If Len(Name$) <> 1 And FindPage(Name$) = 0
      MessageRequester(Text_Help$, "Page not found: " + Name$)
      ProcedureReturn
    EndIf

    Select Name$
      Case "-"
        If ListIndex(History$()) <= 0
          ProcedureReturn
        EndIf
        PreviousElement(History$())
        Name$ = History$()

      Case "+"
        If ListIndex(History$()) >= ListSize(History$()) - 1
          ProcedureReturn
        EndIf
        NextElement(History$())
        Name$ = History$()

      Default ; a new page drops the forward history
        While NextElement(History$())
          DeleteElement(History$())
        Wend
        AddElement(History$())
        History$() = Name$
    EndSelect

    If Name$ = CurrentPageName$
      ProcedureReturn
    EndIf
    CurrentPageName$ = Name$

    SetPageHtml(PageToHtml(Name$))
    HistoryPosition = ListIndex(History$())
    DisableGadget(GadgetBack, Bool(HistoryPosition = 0))
    DisableGadget(GadgetForward, Bool(HistoryPosition = ListSize(History$()) - 1))
    HideGadget(GadgetEdit, Bool(IsArchive And *CurrentPage And *CurrentPage\UserLib$ = ""))
    UpdateFavoriteState()

    *Page = FindPage(Name$)
    If *Page
      CompilerIf #Standalone ; in the IDE, don't steal the focus from the editor
        SetActiveGadget(GadgetContents)
      CompilerEndIf
      If *Page\ContentsItem >= 0 ; example pages are not in the contents: the selection stays
        SetGadgetState(GadgetContents, *Page\ContentsItem)
      EndIf
    EndIf
  EndProcedure


  Procedure.s FindExampleFile(Name$) ; IDE: path of the real example file (so the relative paths to its data are working)
    Protected Path$, i

    For i = 1 To 2
      If i = 1
        Path$ = HelpPath$
      Else
        Path$ = ExamplesPath$
      EndIf
      If Path$ = "" Or (i = 1 And IsArchive)
        Continue
      EndIf

      If FileSize(Path$ + "Examples/Sources/" + Name$) > 0
        ProcedureReturn Path$ + "Examples/Sources/" + Name$
      EndIf
      If FileSize(Path$ + "Examples/3D/" + Name$) > 0
        ProcedureReturn Path$ + "Examples/3D/" + Name$
      EndIf
      If FileSize(Path$ + "Examples/" + Name$) > 0 ; SpiderBasic: the examples aren't in sub-folders
        ProcedureReturn Path$ + "Examples/" + Name$
      EndIf
      If i = 2
        If FileSize(Path$ + Name$) > 0 ; SpiderBasic install
          ProcedureReturn Path$ + Name$
        EndIf
        If FileSize(Path$ + "sources/" + Name$) > 0 ; lowercase: the Linux install (Windows and macOS are not case sensitive)
          ProcedureReturn Path$ + "sources/" + Name$
        EndIf
        If FileSize(Path$ + "3d/" + Name$) > 0
          ProcedureReturn Path$ + "3d/" + Name$
        EndIf
      EndIf
    Next i

    ProcedureReturn ""
  EndProcedure


  ; Shows an example file as a page of the help: the code, with the Open, Copy and Run buttons.
  ; The page is created the first time (name 'ex_' + file name); its link goes back to the page it comes from.
  ;
  Procedure ShowExamplePage(Name$)
    Protected PageName$ = "ex_" + LCase(Name$)
    Protected File$, Code$, From$, *Page.HelpPage

    If FindPage(PageName$) = 0
      CompilerIf Not #Standalone
        File$ = FindExampleFile(Name$)
      CompilerEndIf
      If File$ <> ""
        Code$ = ReadTextFile(File$, #False)
      Else
        Code$ = ReadHelpFile("Examples/Sources/" + Name$, #False)
        If Code$ = ""
          Code$ = ReadHelpFile("Examples/3D/" + Name$, #False)
        EndIf
        If Code$ = ""
          Code$ = ReadHelpFile("Examples/" + Name$, #False) ; SpiderBasic
        EndIf
      EndIf
      If Code$ = ""
        MessageRequester(Text_Help$, "Example not found: " + Name$)
        ProcedureReturn
      EndIf

      From$ = CurrentPageName$
      AddElement(ExamplePages()) ; not in Pages(): an example must not appear in the search results once visited
      *Page = @ExamplePages()
      *Page\Name$   = PageName$
      *Page\Title$  = Name$
      *Page\Source$ = "@Code" + #LF$ + Code$ + #LF$ + "@EndCode" + #LF$
      *PageMap(PageName$) = *Page
      *Page\ExampleFile$  = Name$
      *Page\ContentsItem  = -1
      If From$ <> "" And FindPage(From$)
        *Page\Navigation$ = "< " + PageLink(From$)
      EndIf
    EndIf
    DisplayPage(PageName$)
  EndProcedure


  ; Message$: '["xy:Value"]' (json parameters of the WebView callback)
  ;   lk: link to a page
  ;   cc, fc: copy the example code number 'Value' of the page / the example file 'Value'
  ;   ef: example file 'Value', shown as a page of the help
  ;   co, cr: load/run the example code number 'Value' of the page
  ;   fo, fr: load/run the example file 'Value'
  ;   es: Escape key
  ;
  Procedure HandleJsMessage(Message$)
    Protected Type$, Value$, File$, Code$, FileName$, Source$, Position, i

    Message$ = Mid(Message$, 3, Len(Message$) - 4)
    Type$  = Left(Message$, 2)
    Value$ = Trim(Mid(Message$, 4))

    If Left(Type$, 1) = "c" And *CurrentPage And *CurrentPage\ExampleFile$ <> "" ; buttons of an example page: they work on the file (IDE: the real file)
      Type$  = "f" + Mid(Type$, 2)
      Value$ = *CurrentPage\ExampleFile$
    EndIf

    If Type$ = "lk"
      DisplayPage(LCase(Value$))
      ProcedureReturn
    ElseIf Type$ = "rd" ; first page loaded
      FirstPageReady()
      ProcedureReturn
    EndIf
    
    If Type$ = "es" ; Escape: close the help (standalone), or let the IDE go back to the editor
      CompilerIf #Standalone
        PostEvent(#PB_Event_CloseWindow, HostWindow, 0)
      CompilerElse
        If CloseCallback
          CloseCallback()
        EndIf
      CompilerEndIf
      ProcedureReturn
    EndIf
    
    Select Left(Type$, 1)
      Case "c" ; code in the page
        Source$ = *CurrentPage\Source$
        For i = 0 To Val(Value$)
          Position = FindString(Source$, "@Code", Position + 1)
        Next i
        Code$ = ExtractBetween(Source$, "@Code", "@EndCode", Position - 5)
        FileName$ = *CurrentPage\Name$ + "_ex" + Value$ + ".pb"

      Case "z" ; zm: zoom changed in the page (Ctrl+wheel, Ctrl +/-): kept for the next pages
        SetZoom(ValF(Value$))
        ProcedureReturn

      Case "f" ; example file
        CompilerIf Not #Standalone
          File$ = FindExampleFile(Value$)
        CompilerEndIf
        If File$ = ""
          Code$ = ReadHelpFile("Examples/Sources/" + Value$, #False)
          If Code$ = ""
            Code$ = ReadHelpFile("Examples/3D/" + Value$, #False)
          EndIf
          If Code$ = ""
            Code$ = ReadHelpFile("Examples/" + Value$, #False) ; SpiderBasic
          EndIf
        EndIf
        FileName$ = Value$

      Case "e" ; ef: example file shown as a page of the help
        ShowExamplePage(Value$)
        ProcedureReturn
    EndSelect

    If Mid(Type$, 2, 1) = "c" ; Copy: the code goes to the clipboard
      If Code$ = "" And File$ <> ""
        Code$ = ReadTextFile(File$, #False)
      EndIf
      If Code$ <> ""
        SetClipboardText(Trim(Code$, #LF$))
      EndIf
      ProcedureReturn
    EndIf

    CompilerIf #Standalone
      If Code$ <> ""
        File$ = GetTemporaryDirectory() + FileName$
        WriteTextFile(File$, Code$)
        Select Mid(Type$, 2, 1)
          Case "o"
            RunProgram(#PB_Compiler_Home + "PureBasic", #DQUOTE$ + File$ + #DQUOTE$, GetTemporaryDirectory(), #PB_Program_Hide)
          Case "r"
            RunProgram(#DQUOTE$ + #PB_Compiler_Home + "Compilers\pbcompiler" + #DQUOTE$, #DQUOTE$ + File$ + #DQUOTE$, GetTemporaryDirectory(), #PB_Program_Hide)
        EndSelect
      EndIf

    CompilerElse ; IDE: loaded in a new tab (and run if asked)
      If OpenCodeCallback And (File$ <> "" Or Code$ <> "")
        OpenCodeCallback(File$, Code$, Bool(Mid(Type$, 2, 1) = "r"))
      EndIf
    CompilerEndIf
  EndProcedure


  Procedure OnJsMessage(Message$)
    ; The javascript is blocked during the callback: the action is deferred to the event loop
    LastElement(JsMessages$())
    AddElement(JsMessages$())
    JsMessages$() = Message$
    PostEvent(#EVENTTYPE_JsMessage, HostWindow, 0)
  EndProcedure


  Procedure ProcessJsMessages()
    Protected Message$

    While FirstElement(JsMessages$())
      Message$ = JsMessages$()
      DeleteElement(JsMessages$())
      HandleJsMessage(Message$)
    Wend
  EndProcedure


  CompilerIf #PB_Compiler_OS = #PB_OS_Windows

    Procedure IsWebViewAvailable() ; WebView2 usable? (tested only once, in an invisible window)
      Static Result = -1
      Protected OldGadgetList, Window, Gadget

      If Result = -1
        Result = #True
        OldGadgetList = UseGadgetList(0)
        Window = OpenWindow(#PB_Any, 0, 0, 10, 10, "", #PB_Window_Invisible)
        If Window
          Gadget = WebViewGadget(#PB_Any, 0, 0, 10, 10)
          If Gadget
            FreeGadget(Gadget)
          Else
            Result = #False
          EndIf
          CloseWindow(Window)
        EndIf
        If OldGadgetList
          UseGadgetList(OldGadgetList)
        EndIf
      EndIf

      ProcedureReturn Result
    EndProcedure


    Procedure IENavigationCallback(Gadget, Url$) ; IE mode: the jsmessage() calls come as a 'helptool:' url
      If LCase(Left(Url$, Len(#IEMessageScheme$))) = #IEMessageScheme$
        OnJsMessage("[" + #DQUOTE$ + URLDecoder(Mid(Url$, Len(#IEMessageScheme$) + 1)) + #DQUOTE$ + "]") ; same format as the WebView callback
        ProcedureReturn #False
      EndIf
      ProcedureReturn #True
    EndProcedure

  CompilerEndIf


  ; Search: all the words must be found in the title or in the page source (3 characters minimum), filtered by the chips of the libraries.
  ; The results are sorted by relevance:
  ;   0 exact name, 1 name starts with the text, 2 name contains it, 3 all the words are in the name,
  ;   4 @Keyword of the page, 5 the rest (description and page text). Same rank: alphabetical order.
  ; Without text (or too short) the chips alone list the pages of the selected libraries. Clear: nothing to search, clears the list.
  ;
  Procedure SearchPages(Clear = #False)
    Protected Search$, Title$, Phrase$, Word$, FirstWord$, Item, Rank, IsMatch, AllInTitle, i
    NewList Words$()
    NewList Results.SearchResult()
    NewMap SelectedGroups()

    Search$ = GetGadgetText(GadgetSearch)
    If Clear = #False And CurrentPageName$ <> "" ; updates (or removes) the highlighting in the displayed page. Not on a chip click: the text didn't change
      SetPageHtml(PageToHtml(CurrentPageName$))
    EndIf
    Search$ = Trim(Search$)
    If Len(Search$) < 3 ; too short: only the chips filter, no search in the sources
      Search$ = ""
    EndIf
    ForEach Chips()
      If Chips()\IsAll = #False And GetGadgetState(Chips()\Gadget)
        SelectedGroups(Chips()\Name$) = 1
      EndIf
    Next
    If Search$ = "" And MapSize(SelectedGroups()) = 0 ; nothing to search or filter: the list is kept (cleared if Clear)
      If Clear
        ClearGadgetItems(GadgetSearchList)
      EndIf
      ProcedureReturn
    EndIf

    ; the words (all required) and the normalized text
    For i = 1 To CountString(Search$, " ") + 1
      Word$ = LCase(StringField(Search$, i, " "))
      If Word$ <> ""
        AddElement(Words$())
        Words$() = Word$
        Phrase$ + Word$ + " "
      EndIf
    Next i
    Phrase$ = Trim(Phrase$)
    If FirstElement(Words$())
      FirstWord$ = Words$()
    EndIf

    ForEach Pages()
      If MapSize(SelectedGroups()) And FindMapElement(SelectedGroups(), Pages()\Group$) = 0
        Continue
      EndIf

      Title$  = LCase(Pages()\Title$)
      IsMatch = #True
      ForEach Words$()
        If FindString(Title$, Words$()) = 0 And FindString(Pages()\Source$, Words$(), 1, #PB_String_NoCase) = 0
          IsMatch = #False
          Break
        EndIf
      Next

      If IsMatch
        Rank = 5 ; the rest (description and page text), or the chips alone (alphabetical order)
        If ListSize(Words$())
          If Title$ = Phrase$
            Rank = 0
          ElseIf Left(Title$, Len(Phrase$)) = Phrase$
            Rank = 1
          ElseIf FindString(Title$, Phrase$)
            Rank = 2
          Else
            AllInTitle = #True
            ForEach Words$()
              If FindString(Title$, Words$()) = 0
                AllInTitle = #False
                Break
              EndIf
            Next
            If AllInTitle
              Rank = 3
            ElseIf FindString(Pages()\Source$, "@Keyword " + FirstWord$, 1, #PB_String_NoCase)
              Rank = 4
            EndIf
          EndIf
        EndIf

        AddElement(Results())
        Results()\Page = @Pages()
        Results()\Key$ = Str(Rank) + Title$ + #LF$ + Pages()\Name$
      EndIf
    Next
    SortStructuredList(Results(), #PB_Sort_Ascending, OffsetOf(SearchResult\Key$), #PB_String)

    HideGadget(GadgetSearchList, #True)
    ClearGadgetItems(GadgetSearchList)
    ForEach Results()
      AddGadgetItem(GadgetSearchList, -1, Results()\Page\Title$)
      SetGadgetItemData(GadgetSearchList, Item, Results()\Page)
      Item + 1
    Next
    HideGadget(GadgetSearchList, #False)
  EndProcedure


  ;- ----- Search filters (chips)

  Procedure SetChipsHeight(Value)
    If Value > 0
      ChipsAreaHeight = Value
    EndIf
  EndProcedure


  Procedure GetChipsHeight()
    ProcedureReturn ChipsAreaHeight
  EndProcedure


  ; Places the chips line by line (vertical scrollbar only if they do not fit).
  Procedure ChipsLayout()
    Protected x, y, Pass, AreaWidth, AreaHeight, InnerWidth, InnerHeight, MaxRight
    Protected Pad = 2, Gap = 2

    If IsGadget(GadgetChips) = 0
      ProcedureReturn
    EndIf

    AreaWidth  = GadgetWidth(GadgetChips)
    AreaHeight = GadgetHeight(GadgetChips)
    For Pass = 0 To 1 ; pass 0: no vertical scrollbar, pass 1: room reserved for it
      InnerWidth = AreaWidth - 2 * Pad - 4 - Pass * ChipsScrollbarWidth
      x = Pad
      y = Pad
      MaxRight = 0
      ForEach Chips()
        If x + Chips()\Width > InnerWidth And x > Pad
          x = Pad
          y + ChipHeight + Gap
        EndIf
        ResizeGadget(Chips()\Gadget, x, y, Chips()\Width, ChipHeight)
        If x + Chips()\Width > MaxRight
          MaxRight = x + Chips()\Width
        EndIf
        x + Chips()\Width + Gap
      Next
      InnerHeight = y + ChipHeight + Pad
      If InnerHeight <= AreaHeight
        Break
      EndIf
    Next
    If MaxRight - Pad > InnerWidth ; a chip wider than the area: horizontal scrollbar, so that it can be read
      InnerWidth = MaxRight - Pad
    EndIf
    SetGadgetAttribute(GadgetChips, #PB_ScrollArea_InnerWidth, InnerWidth + 2 * Pad)
    SetGadgetAttribute(GadgetChips, #PB_ScrollArea_InnerHeight, InnerHeight)
  EndProcedure


  ; Lays out the chips again when the size of the area (resized by the dialog) has changed: called on every possible resize.
  Procedure ChipsPlace(Force = #False)
    Protected w, h, Height, Bar, Applied
    Static ChipsW, ChipsH

    SearchFit()
    If IsGadget(GadgetChips) = 0
      ProcedureReturn
    EndIf

    If ChipsHeightPending And IsGadget(GadgetChipsSplitter) ; the user defined height, as soon as the splitter is big enough
      Height = GadgetHeight(GadgetChipsSplitter)
      If Height >= ChipsAreaHeight + #ChipsListMinimum
        Bar = Height - GetGadgetState(GadgetChipsSplitter) - GadgetHeight(GadgetChips)
        If Bar < 0 Or Bar > 20 ; not laid out yet
          Bar = 8
        EndIf
        SetGadgetState(GadgetChipsSplitter, Height - ChipsAreaHeight - Bar)
        ChipsHeightPending = #False
        Applied = #True
      EndIf
    EndIf

    w = GadgetWidth(GadgetChips)
    h = GadgetHeight(GadgetChips)
    If w < 20 Or h < 10 ; panel not shown yet
      ChipsW = -1
      ProcedureReturn
    EndIf
    If ChipsHeightPending = #False And Applied = #False ; moved by the user (Applied: the new size is only known after the next layout)
      ChipsAreaHeight = h
    EndIf
    If Force Or w <> ChipsW Or h <> ChipsH
      ChipsW = w
      ChipsH = h
      ChipsLayout()
    EndIf
  EndProcedure


  ; (Re)creates the chips: one per library, plus Reference (pages outside a library) and All.
  Procedure ChipsBuild()
    Protected Dummy, LibName$, Selected
    NewMap LibraryOfFile$()
    NewMap LibraryNames()
    NewMap PreviousSelection()

    If IsGadget(GadgetChips) = 0
      ProcedureReturn
    EndIf
    ClearGadgetItems(GadgetSearchList) ; the previous results point to pages which are freed
    ForEach Chips() ; only the buttons: the scroll area belongs to the dialog
      If IsGadget(Chips()\Gadget)
        If Chips()\IsAll = #False And GetGadgetState(Chips()\Gadget) ; selection kept when the help is reloaded
          PreviousSelection(Chips()\Name$) = 1
        EndIf
        FreeGadget(Chips()\Gadget)
      EndIf
    Next
    ClearList(Chips())
    If ChipFont And ChipFontSize <> ZoomedSize(#ChipFontSize) ; zoom changed: the buttons are freed, the font can be replaced
      FreeFont(ChipFont)
      ChipFont = 0
    EndIf

    ; library of a file = title of its lib_ page
    ForEach Pages()
      If Left(Pages()\Name$, 4) = "lib_" And Pages()\UserLib$ = ""
        LibraryOfFile$(Pages()\File$) = Pages()\Title$
      EndIf
    Next
    ForEach Pages()
      If Pages()\UserLib$ <> ""
        Pages()\Group$ = Pages()\UserLib$
      ElseIf FindMapElement(LibraryOfFile$(), Pages()\File$)
        Pages()\Group$ = LibraryOfFile$()
      Else
        Pages()\Group$ = #GroupReference$
      EndIf
      LibraryNames(Pages()\Group$) = 1
    Next

    ; order: All, Reference, then the libraries alphabetically
    ForEach LibraryNames()
      LibName$ = MapKey(LibraryNames())
      If LibName$ <> #GroupReference$
        AddElement(Chips())
        Chips()\Name$ = LibName$
      EndIf
    Next
    SortStructuredList(Chips(), #PB_Sort_Ascending | #PB_Sort_NoCase, OffsetOf(ChipInfo\Name$), #PB_String)
    If FindMapElement(LibraryNames(), #GroupReference$)
      AddElement(Chips())
      MoveElement(Chips(), #PB_List_First)
      Chips()\Name$ = #GroupReference$
    EndIf
    AddElement(Chips())
    MoveElement(Chips(), #PB_List_First)
    Chips()\Name$ = "All"
    Chips()\IsAll = #True

    ForEach Chips()
      If Chips()\IsAll
        Chips()\Caption$ = Text_All$
      ElseIf Chips()\Name$ = #GroupReference$
        Chips()\Caption$ = Text_Reference$
      Else
        Chips()\Caption$ = Chips()\Name$
      EndIf
    Next

    OpenGadgetList(GadgetChips)
    ; chip size = required size of a button with the small font
    If ChipFont = 0
      ChipFontSize = ZoomedSize(#ChipFontSize)
      ChipFont = LoadFont(#PB_Any, #ChipFontName$, ChipFontSize)
    EndIf
    Dummy = ButtonGadget(#PB_Any, 0, 0, 0, 0, "Abc")
    If ChipFont
      SetGadgetFont(Dummy, FontID(ChipFont))
    EndIf
    ChipHeight = GadgetHeight(Dummy, #PB_Gadget_RequiredSize)
    ForEach Chips()
      SetGadgetText(Dummy, Chips()\Caption$)
      Chips()\Width = GadgetWidth(Dummy, #PB_Gadget_RequiredSize)
    Next
    FreeGadget(Dummy)
    If ChipsScrollbarWidth = 0 ; required width of a vertical scrollbar (logical units), measured here: a gadget list must be open
      Dummy = ScrollBarGadget(#PB_Any, -10, 0, 0, 100, 0, 1, 1, #PB_ScrollBar_Vertical)
      ChipsScrollbarWidth = GadgetWidth(Dummy, #PB_Gadget_RequiredSize)
      FreeGadget(Dummy)
    EndIf

    ForEach Chips() ; the buttons go inside the scroll area created by the dialog
      Chips()\Gadget = ButtonGadget(#PB_Any, 0, 0, Chips()\Width, ChipHeight, Chips()\Caption$, #PB_Button_Toggle)
      If ChipFont
        SetGadgetFont(Chips()\Gadget, FontID(ChipFont))
      EndIf
      If Chips()\IsAll = #False And FindMapElement(PreviousSelection(), Chips()\Name$)
        SetGadgetState(Chips()\Gadget, 1)
        Selected + 1
      EndIf
    Next
    ForEach Chips()
      If Chips()\IsAll
        SetGadgetState(Chips()\Gadget, Bool(Selected = 0)) ; All pressed: no library selected
      EndIf
    Next
    CloseGadgetList()
    If ApplyColorsCallback
      ApplyColorsCallback(GadgetChips)
    EndIf
    ChipsPlace(#True)
    SearchPages(#True) ; the list has been emptied above: fills it again for the current text and selection
  EndProcedure


  ; Zoom changed: the chips are rebuilt only if their font size changes (before the first ChipsBuild(), it will use the current zoom).
  Procedure ChipsZoomChanged()
    If IsGadget(GadgetChips) And ListSize(Chips()) > 0 And ChipFontSize <> ZoomedSize(#ChipFontSize)
      ChipsBuild()
    EndIf
  EndProcedure


  ; Click on a chip: All clears the selection, otherwise All is pressed only if nothing is selected.
  Procedure ChipClick(Gadget)
    Protected Found, IsAll, Selected

    ForEach Chips()
      If Chips()\Gadget = Gadget
        Found = #True
        IsAll = Chips()\IsAll
        Break
      EndIf
    Next
    If Found = #False
      ProcedureReturn
    EndIf
    If IsAll
      ForEach Chips()
        If Chips()\IsAll = #False
          SetGadgetState(Chips()\Gadget, 0)
        EndIf
      Next
    EndIf
    ForEach Chips()
      If Chips()\IsAll = #False And GetGadgetState(Chips()\Gadget)
        Selected + 1
      EndIf
    Next
    ForEach Chips()
      If Chips()\IsAll
        SetGadgetState(Chips()\Gadget, Bool(Selected = 0))
      EndIf
    Next
    SearchPages(#True)
  EndProcedure


  Procedure CreateUserInterface()
    Protected Xml$, Tabs$, ButtonSize, i

    InitLanguage()

    Tabs$ = "        <tab text='" + Text_Contents$ + "'>" +
            "          <tree name='contents' flags='#PB_Tree_AlwaysShowSelection'/>" +
            "          </tab>" +
            "        <tab text='" + Text_Search$ + "'>" +
            "          <vbox expand='item:2'>" +
            "            <string name='search'/>" +
            "            <splitter name='chipssplitter' flags='#PB_Splitter_SecondFixed' firstmin='" + Str(#ChipsListMinimum) + "' secondmin='32'>" +
            "              <listview name='searchlist'/>" +
            "              <scrollarea name='chips' flags='#PB_ScrollArea_BorderLess'/>" +
            "              </splitter>" +
            "            </vbox>" +
            "          </tab>" +
            "        <tab text='" + Text_Favorites$ + "'>" +
            "          <listview name='favorites'/>" +
            "          </tab>"

    CompilerIf #Standalone
      Xml$ = "<window id='#PB_Any' name='help' text='PureBasic' minwidth='500' minheight='400' flags='#PB_Window_ScreenCentered | #PB_Window_SystemMenu | #PB_Window_SizeGadget'>" +
             "  <hbox>" +
             "    <splitter name='splitter' flags='#PB_Splitter_Vertical' firstmin='20' secondmin='auto'>" +
             "      <panel name='panel' maxwidth='150'>" +
             Tabs$ +
             "        </panel>" +
             "      <container margin='0'>" +
             "        <vbox expand='item:2'>" +
             "          <hbox expand='no'>" +
             "            <button name='back' text='&#9664;' />" +
             "            <button name='forward' text='&#9654;' />" +
             "            <button name='home' text='&#8962;' />" +
             "            <button name='favorite' text='&#9733;' flags='#PB_Button_Toggle' />" +
             "            <combobox name='language' width='100' />" +
             "            <combobox name='os' width='100' />" +
             "            <button name='edit' text='&#9998;' />" +
             "            </hbox>" +
             "          <webview name='web' />" +
             "          </vbox>" +
             "        </container>" +
             "      </splitter>" +
             "    </hbox>" +
             "  </window>"

    CompilerElse ; IDE: the button bar is on top, the contents (hidden by default) on the left of the page
      ButtonSize = 28 ; icon + margin
      If IsImage(ImageBack)
        ButtonSize = DesktopUnscaledX(ImageWidth(ImageBack)) + 12
      EndIf
      Xml$ = "<window id='#PB_Any' name='help' margin='0'>" +
             "  <vbox expand='item:2'>" +
             "    <hbox expand='no'>" +
             "      <buttonimage name='showcontents' width='" + ButtonSize + "' height='" + ButtonSize + "' flags='#PB_Button_Toggle' />" +
             "      <buttonimage name='back' width='" + ButtonSize + "' height='" + ButtonSize + "' />" +
             "      <buttonimage name='forward' width='" + ButtonSize + "' height='" + ButtonSize + "' />" +
             "      <buttonimage name='home' width='" + ButtonSize + "' height='" + ButtonSize + "' />" +
             "      <buttonimage name='favorite' width='" + ButtonSize + "' height='" + ButtonSize + "' flags='#PB_Button_Toggle' />" +
             "      <buttonimage name='edit' width='" + ButtonSize + "' height='" + ButtonSize + "' />" +
             "      </hbox>" +
             "    <splitter name='splitter' flags='#PB_Splitter_Vertical' firstmin='0' secondmin='auto'>" +
             "      <panel name='panel' invisible='yes'>" +
             Tabs$ +
             "        </panel>" +
             "      <webview name='web' />" +
             "      </splitter>" +
             "    </vbox>" +
             "  </window>"
    CompilerEndIf

    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      IEMode = Bool(#ForceIEMode Or IsWebViewAvailable() = #False)
      If IEMode ; WebView2 not available: WebGadget (Internet Explorer), degraded display
        Xml$ = ReplaceString(Xml$, "<webview name='web' />", "<web name='web' />")
        UseDialogWebGadget()
      EndIf
    CompilerEndIf
    UseDialogWebViewGadget()

    DialogXML = ParseXML(#PB_Any, Xml$)
    Dialog = CreateDialog(#PB_Any)
    CompilerIf #Standalone
      OpenXMLDialog(Dialog, DialogXML, "help")
      StandaloneWindow = DialogWindow(Dialog)
    CompilerElse
      XmlDialogGadget(Dialog, DialogXML, "help")
      GadgetRoot = DialogGadget(Dialog, "help")
    CompilerEndIf

    GadgetPanel      = DialogGadget(Dialog, "panel")
    GadgetContents   = DialogGadget(Dialog, "contents")
    GadgetSearch     = DialogGadget(Dialog, "search")
    GadgetSearchList = DialogGadget(Dialog, "searchlist")
    GadgetChips      = DialogGadget(Dialog, "chips")
    GadgetChipsSplitter = DialogGadget(Dialog, "chipssplitter")
    ChipsHeightPending  = #True
    GadgetBack       = DialogGadget(Dialog, "back")
    GadgetForward    = DialogGadget(Dialog, "forward")
    GadgetHome       = DialogGadget(Dialog, "home")
    GadgetFavorite   = DialogGadget(Dialog, "favorite")
    GadgetFavoritesList = DialogGadget(Dialog, "favorites")
    GadgetEdit       = DialogGadget(Dialog, "edit")
    DisableGadget(GadgetContents, #False)

    CompilerIf #Standalone
      GadgetLanguage = DialogGadget(Dialog, "language")
      For i = 1 To CountString(#Languages$, ",") + 1
        AddGadgetItem(GadgetLanguage, -1, StringField(#Languages$, i, ","))
      Next i
      SetGadgetText(GadgetLanguage, Language$)

      GadgetOS = DialogGadget(Dialog, "os")
      AddGadgetItem(GadgetOS, -1, "Windows")
      AddGadgetItem(GadgetOS, -1, "MacOS")
      AddGadgetItem(GadgetOS, -1, "Linux")
      SetGadgetText(GadgetOS, OS$)

    CompilerElse ; the language and the OS are the IDE ones
      GadgetLanguage = -1
      GadgetOS = -1
      GadgetShowContents = DialogGadget(Dialog, "showcontents")
      GadgetToolTip(GadgetShowContents, Text_ShowContents$)
      If IsImage(ImageContents) : SetGadgetAttribute(GadgetShowContents, #PB_Button_Image, ImageID(ImageContents)) : EndIf
      If IsImage(ImageBack)     : SetGadgetAttribute(GadgetBack,         #PB_Button_Image, ImageID(ImageBack))     : EndIf
      If IsImage(ImageForward)  : SetGadgetAttribute(GadgetForward,      #PB_Button_Image, ImageID(ImageForward))  : EndIf
      If IsImage(ImageHome)     : SetGadgetAttribute(GadgetHome,         #PB_Button_Image, ImageID(ImageHome))     : EndIf
      If IsImage(ImageFavorite) : SetGadgetAttribute(GadgetFavorite,     #PB_Button_Image, ImageID(ImageFavorite)) : EndIf
      If IsImage(ImageEdit)     : SetGadgetAttribute(GadgetEdit,         #PB_Button_Image, ImageID(ImageEdit))     : EndIf
      If ApplyColorsCallback
        ApplyColorsCallback(GadgetContents)
        ApplyColorsCallback(GadgetSearch)
        ApplyColorsCallback(GadgetSearchList)
        ApplyColorsCallback(GadgetFavoritesList)
        ApplyColorsCallback(GadgetChips)
      EndIf
      RefreshDialog(Dialog)
    CompilerEndIf

    GadgetToolTip(GadgetBack, Text_Back$)
    GadgetToolTip(GadgetForward, Text_Forward$)
    GadgetToolTip(GadgetHome, Text_Home$)
    GadgetToolTip(GadgetFavorite, Text_ToggleFavorite$)
    GadgetToolTip(GadgetEdit, Text_Edit$)

    GadgetWeb = DialogGadget(Dialog, "web")
    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      If IEMode
        SetGadgetAttribute(GadgetWeb, #PB_Web_NavigationCallback, @IENavigationCallback())
      Else
        BindWebViewCallback(GadgetWeb, "jsmessage", @OnJsMessage())
      EndIf
    CompilerElse
      BindWebViewCallback(GadgetWeb, "jsmessage", @OnJsMessage())
    CompilerEndIf

    GadgetSplitter = DialogGadget(Dialog, "splitter")
    CompilerIf #Standalone
      SetGadgetState(GadgetSplitter, 150)
      If IsArchive ; the archive has only one language
        HideGadget(GadgetLanguage, #True)
        HideGadget(GadgetOS, #True)
      EndIf
      ResizeWindow(StandaloneWindow, StandaloneX, StandaloneY, StandaloneWidth, StandaloneHeight)
    CompilerElse
      SetGadgetState(GadgetSplitter, 0) ; contents hidden by default
    CompilerEndIf

    ApplyZoomFont() ; after ApplyColorsCallback(): the IDE font
  EndProcedure


  Procedure EditCurrentPage() ; edits the source of the current page
    Protected File$, Text$

    If *CurrentPage = 0 Or *CurrentPage\File$ = ""
      ProcedureReturn
    EndIf
    File$ = PageDirectory(*CurrentPage) + *CurrentPage\File$

    CompilerIf #PB_Compiler_OS = #PB_OS_Windows
      File$ = ReplaceString(File$, "/", "\")
    CompilerElse
      File$ = ReplaceString(File$, "\", "/")
    CompilerEndIf

    CompilerIf #Standalone
      RunProgram("notepad++.exe", #DQUOTE$ + File$ + #DQUOTE$ + " -p" + *CurrentPage\Position, "")
    CompilerElse ; IDE: opens the file in a tab, at the page line
      If EditFileCallback
        Text$ = ReadTextFile(File$, #False)
        EditFileCallback(File$, CountString(Left(Text$, *CurrentPage\Position), #LF$) + 1)
      EndIf
    CompilerEndIf
  EndProcedure


  CompilerIf #Standalone = #False ; IDE only: the hidden contents (the splitter of the standalone dialog is a normal one)

  Procedure SetSplitterPosition(Position) ; IDE
    Protected Width, Height

    SetGadgetState(GadgetSplitter, Position)
    CompilerIf #PB_Compiler_OS = #PB_OS_MacOS
      ; Cocoa: SetGadgetState() doesn't layout the dialog panels content again, a resize forces it
      Width  = GadgetWidth(GadgetRoot)
      Height = GadgetHeight(GadgetRoot)
      ResizeGadget(GadgetRoot, #PB_Ignore, #PB_Ignore, Width, Height - 1)
      ResizeGadget(GadgetRoot, #PB_Ignore, #PB_Ignore, Width, Height)
    CompilerEndIf
  EndProcedure


  Procedure MeasureSplitterBar() ; IDE: splitter bar width, in screen coordinates (independent of the real parent of the splitter gadgets)
    Protected Width = GadgetX(GadgetWeb, #PB_Gadget_ScreenCoordinate) - GadgetX(GadgetSplitter, #PB_Gadget_ScreenCoordinate) - GetGadgetState(GadgetSplitter)

    If Width > 0 And Width < 40 ; else the size isn't allocated yet (GTK)
      SplitterBarWidth = Width
    EndIf
  EndProcedure


  Procedure PlaceHiddenContents() ; IDE: hidden contents: the splitter bar is placed just on the left of the visible area
    Protected Width

    If ContentsVisible Or IsGadget(GadgetSplitter) = 0
      ProcedureReturn
    EndIf

    If GetGadgetState(GadgetSplitter) <> 0
      SetGadgetState(GadgetSplitter, 0)
    EndIf
    MeasureSplitterBar()
    Width = SplitterBarWidth
    If Width < 0
      Width = 8
    EndIf
    ResizeGadget(GadgetSplitter, -Width, #PB_Ignore, GadgetWidth(GadgetRoot) + Width, #PB_Ignore) ; the dialog puts the splitter on the whole root width
  EndProcedure


  Procedure ShowContents(Visible) ; IDE: shows/hides the contents on the left of the page
    If IsGadget(GadgetSplitter) = 0
      ProcedureReturn
    EndIf

    ContentsVisible = Visible
    SetGadgetState(GadgetShowContents, Visible)
    If Visible
      SetGadgetAttribute(GadgetSplitter, #PB_Splitter_FirstMinimumSize, 20)
      HideGadget(GadgetPanel, #False)
      RefreshDialog(Dialog) ; puts the splitter back in the visible area
      If SplitterPosition <= 0 ; first display: a third of the width, without being too narrow
        SplitterPosition = GadgetWidth(GadgetRoot) / 3
        If SplitterPosition < 150
          SplitterPosition = GadgetWidth(GadgetRoot) / 2
        EndIf
      EndIf
      SetSplitterPosition(SplitterPosition)
    Else
      If GetGadgetState(GadgetSplitter) > 0
        SplitterPosition = GetGadgetState(GadgetSplitter)
      EndIf
      SetGadgetAttribute(GadgetSplitter, #PB_Splitter_FirstMinimumSize, 0)
      HideGadget(GadgetPanel, #True)
      PlaceHiddenContents()
    EndIf
    ChipsPlace()
  EndProcedure

  CompilerEndIf


  Procedure Timer() ; reloads the help if the source of the current page has been modified
    Protected Name$, Width

    If WaitingFirstPage And ElapsedMilliseconds() - WaitingFirstPageTime > #FirstPageTimeout ; never stay hidden, whatever happened to the web engine
      FirstPageReady()
    EndIf

    ChipsPlace() ; catches the splitter moves (there is no resize event)
    CompilerIf #Standalone = #False ; IDE only
      If ContentsVisible = #False And IsGadget(GadgetSplitter) ; the splitter bar width is only known once the splitter is displayed (GTK, Cocoa)
        Width = SplitterBarWidth
        MeasureSplitterBar()
        If SplitterBarWidth <> Width
          PlaceHiddenContents()
        EndIf
      EndIf
    CompilerEndIf

    If *CurrentPage And *CurrentPage\File$ <> ""
      If GetFileDate(PageDirectory(*CurrentPage) + *CurrentPage\File$, #PB_Date_Modified) - LastReloadDate >= 2
        LastReloadDate = Date()
        Name$ = *CurrentPage\Name$
        LoadHelp()
        DisplayPage(Name$)
      EndIf
    EndIf
  EndProcedure


  Procedure GadgetEvent(Gadget, Type)
    Protected *Page.HelpPage

    If Type <> #PB_EventType_Change And Type <> #PB_EventType_LeftClick
      ProcedureReturn
    EndIf

    Select Gadget
      Case GadgetContents
        If GetGadgetState(GadgetContents) >= 0 And Type = #PB_EventType_Change
          *Page = GetGadgetItemData(GadgetContents, GetGadgetState(GadgetContents))
          If *Page
            DisplayPage(*Page\Name$)
          EndIf
        EndIf

      CompilerIf #Standalone = #False ; IDE only
        Case GadgetShowContents
          ShowContents(GetGadgetState(GadgetShowContents))
      CompilerEndIf

      Case GadgetHome
        DisplayPage("reference")

      Case GadgetBack
        DisplayPage("-")

      Case GadgetForward
        DisplayPage("+")

      Case GadgetPanel
        If GetGadgetState(GadgetPanel) = 1
          SetActiveGadget(GadgetSearch)
        EndIf
        If CurrentPageName$ <> "" And GetGadgetText(GadgetSearch) <> "" ; the page is drawn again: highlight in the Search tab only
          SetPageHtml(PageToHtml(CurrentPageName$))
        EndIf

      Case GadgetSearch
        If Type = #PB_EventType_Change
          SearchPages()
        EndIf

      Case GadgetSearchList
        If GetGadgetState(GadgetSearchList) >= 0
          *Page = GetGadgetItemData(GadgetSearchList, GetGadgetState(GadgetSearchList))
          DisplayPage(*Page\Name$)
        EndIf

      Case GadgetFavorite
        ToggleFavorite()

      Case GadgetFavoritesList
        If GetGadgetState(GadgetFavoritesList) >= 0 And SelectElement(FavoriteItems$(), GetGadgetState(GadgetFavoritesList))
          If FavoriteItems$() <> CurrentPageName$ ; click + change event for the same item: only one entry in the history
            DisplayPage(FavoriteItems$())
          EndIf
        EndIf

      Case GadgetEdit
        EditCurrentPage()

      Case GadgetLanguage
        Language$ = GetGadgetText(GadgetLanguage)
        InitLanguage()
        LoadHelp()

      Case GadgetOS
        OS$ = GetGadgetText(GadgetOS)

      Case GadgetChipsSplitter
        ChipsPlace()

      Default
        ChipClick(Gadget)
    EndSelect
  EndProcedure


  ;- ----- Standalone tool

  Procedure StandalonePreferences(Save)
    If Save
      If CreatePreferences(GetCurrentDirectory() + "HelpTool.ini")
        WritePreferenceLong("X", WindowX(StandaloneWindow))
        WritePreferenceLong("Y", WindowY(StandaloneWindow))
        WritePreferenceLong("Width", WindowWidth(StandaloneWindow))
        WritePreferenceLong("Height", WindowHeight(StandaloneWindow))
        WritePreferenceString("HelpSource", HelpSource$)
        PreferenceGroup("HelpTool")
        WritePreferenceFloat("Zoom", Zoom)
        WritePreferenceLong("ChipsHeight", ChipsAreaHeight)
        WritePreferenceString("Favorites", GetFavorites())
        ClosePreferences()
      EndIf
    Else
      OpenPreferences(GetCurrentDirectory() + "HelpTool.ini") ; default values if it doesn't exist
      StandaloneX      = ReadPreferenceLong("X", 50)
      StandaloneY      = ReadPreferenceLong("Y", 50)
      StandaloneWidth  = ReadPreferenceLong("Width", 800)
      StandaloneHeight = ReadPreferenceLong("Height", 600)
      HelpSource$      = ReadPreferenceString("HelpSource", "")
      PreferenceGroup("HelpTool")
      SetZoom(ReadPreferenceFloat("Zoom", 1.0))
      SetChipsHeight(ReadPreferenceLong("ChipsHeight", 0))
      SetFavorites(ReadPreferenceString("Favorites", ""))
      ClosePreferences()
    EndIf
  EndProcedure


  Procedure RunStandalone(HelpLanguage$, HelpOS$)
    Protected Event

    Language$ = HelpLanguage$
    OS$ = HelpOS$

    StandalonePreferences(#False)
    ; help source: a folder, or an existing .zip; else Help.zip next to the program, then Help.zip of PureBasic (compilation path)
    If FileSize(HelpSource$) <> -2 And (LCase(GetExtensionPart(HelpSource$)) <> "zip" Or FileSize(HelpSource$) < 0)
      HelpSource$ = GetPathPart(ProgramFilename()) + "Help/Help.zip"
      If FileSize(HelpSource$) < 0
        HelpSource$ = #PB_Compiler_Home + "Help/Help.zip"
      EndIf
    EndIf
    OpenSource(HelpSource$)
    UserLibPath$ = #PB_Compiler_Home + "purelibraries/userlibraries/" ; lowercase: the Linux install

    CreateUserInterface()
    HostWindow = StandaloneWindow
    BindEvent(#EVENTTYPE_JsMessage, @ProcessJsMessages(), HostWindow)
    AddWindowTimer(StandaloneWindow, 0, 1000)
    LoadHelp()
    LastReloadDate = Date()

    Repeat
      Event = WaitWindowEvent()
      If EventWindow() = StandaloneWindow
        Select Event
          Case #PB_Event_Gadget
            GadgetEvent(EventGadget(), EventType())
          Case #PB_Event_Timer
            Timer()
          Case #PB_Event_SizeWindow
            ChipsPlace()
        EndSelect
      EndIf
    Until Event = #PB_Event_CloseWindow

    StandalonePreferences(#True)
  EndProcedure


  ; Checks the help sources of all the languages, and displays the errors
  ;
  Procedure CheckSources()
    Protected Errors$, i

    StandalonePreferences(#False)
    OpenSource(HelpSource$)
    OS$ = "Windows"

    For i = 1 To CountString(#Languages$, ",") + 1
      Language$ = StringField(#Languages$, i, ",")
      Errors$ + "==== " + Language$ + " ====" + #LF$
      InitLanguage()
      LoadHelp(#False)
      ForEach Pages()
        PageToHtml(Pages()\Name$)
        If RenderErrors$
          Errors$ + "---- " + Pages()\File$ + " - " + Pages()\Name$ + #LF$ + RenderErrors$
        EndIf
      Next
      Errors$ + "==== " + Str(ListSize(Pages())) + " pages" + #LF$
    Next i

    Debug Errors$
    MessageRequester("Help sources check", Errors$)
  EndProcedure


  ;- ----- IDE embedding

  Procedure Setup(HelpLanguage$, HelpOS$, Source$, UserLibraries$, Examples$)
    Language$ = HelpLanguage$
    OS$ = HelpOS$
    HelpSource$ = Source$
    OpenSource(HelpSource$)
    UserLibPath$ = UserLibraries$
    ExamplesPath$ = Examples$
  EndProcedure


  Procedure SetImages(Back, Forward, Home, Favorite, Edit, Contents, Branch, Leaf, LoadCode$, RunCode$, CopyCode$ = "") ; LoadCode$, RunCode$, CopyCode$: png images in base64
    ImageBack     = Back
    ImageForward  = Forward
    ImageHome     = Home
    ImageFavorite = Favorite
    ImageEdit     = Edit
    ImageContents = Contents
    ImageBranch   = Branch
    ImageLeaf     = Leaf
    If LoadCode$ <> ""
      LoadCodeIcon$ = "<img src='data:image/png;base64," + LoadCode$ + "'>"
    EndIf
    If RunCode$ <> ""
      RunCodeIcon$ = "<img src='data:image/png;base64," + RunCode$ + "'>"
    EndIf
    If CopyCode$ <> ""
      CopyCodeIcon$ = "<img src='data:image/png;base64," + CopyCode$ + "'>"
    EndIf
  EndProcedure


  Procedure UpdatePageColors() ; dark mode first, else the theme colors
    If DarkMode
      PageColors$ = PageColorsDark$
    Else
      PageColors$ = ThemeColors$
    EndIf
  EndProcedure


  Procedure SetColors(Css$, Color = $008800) ; Css$: ":root {--bg:...}" (see PageColors$), Color: user libraries in the contents
    ThemeColors$ = Css$
    UserLibColor = Color
    UpdatePageColors()
  EndProcedure


  ; Dark colors for the pages (the IDE theme colors are not used while it is enabled).
  ; Can be called before the creation of the help, or while it is shown: the displayed page is drawn again.
  ;
  Procedure EnableDarkMode(Enable = #True)
    DarkMode = Bool(Enable)
    UpdatePageColors()
    If IsDialog(Dialog) And *CurrentPage And CurrentPageName$ <> ""
      SetPageHtml(PageToHtml(CurrentPageName$))
    EndIf
  EndProcedure


  Procedure Create(Window) ; creates the help in the current gadget list
    HostWindow = Window
    ClearList(History$())
    CreateUserInterface()
    CompilerIf Not #Standalone
      WaitingFirstPage = #True
      WaitingFirstPageTime = ElapsedMilliseconds()
      HideGadget(GadgetRoot, #True)
    CompilerEndIf
    BindEvent(#EVENTTYPE_JsMessage, @ProcessJsMessages(), HostWindow)
    LoadHelp()
    LastReloadDate = Date()
  EndProcedure


  Procedure Destroy()
    UnbindEvent(#EVENTTYPE_JsMessage, @ProcessJsMessages(), HostWindow)
    ClearList(JsMessages$())
    WaitingFirstPage = #False
    If IsDialog(Dialog)
      FreeDialog(Dialog)
    EndIf
    If IsXML(DialogXML)
      FreeXML(DialogXML)
    EndIf
    Dialog = 0
    DialogXML = 0
    GadgetRoot = 0
    GadgetShowContents = -1
    GadgetFavorite = -1
    GadgetFavoritesList = -1
    GadgetChips = -1 ; the chip buttons are freed with the dialog
    GadgetChipsSplitter = -1
    ChipsHeightPending = #False
    ClearList(Chips())
    If ChipFont And IsFont(ChipFont)
      FreeFont(ChipFont)
    EndIf
    ChipFont = 0
    ChipFontSize = 0
    If IsFont(ZoomFont) ; the gadgets are freed with the dialog
      FreeFont(ZoomFont)
    EndIf
    ZoomFont = 0
    ZoomFontSize = 0
    ContentsVisible = #False
    *CurrentPage = 0
  EndProcedure


  Procedure Resize(Width, Height)
    If IsGadget(GadgetRoot)
      ResizeGadget(GadgetRoot, 0, 0, Width, Height) ; layouts the dialog again, which puts the splitter on the whole width
      CompilerIf #Standalone = #False ; IDE only
        PlaceHiddenContents()
      CompilerEndIf
      ChipsPlace()
    EndIf
  EndProcedure


  Procedure ShowPage(Name$) ; displays a page if it exists (F1 contextual help)
    Name$ = LCase(Name$)
    If FindPage(Name$) = 0
      ProcedureReturn #False
    EndIf
    If IsGadget(GadgetPanel) And GetGadgetState(GadgetPanel) = 1 ; back to the Contents tab, where the page is selected in the tree
      SetGadgetState(GadgetPanel, 0)
      If Name$ = CurrentPageName$ And GetGadgetText(GadgetSearch) <> "" ; same page: DisplayPage() doesn't draw it again, removes the highlight here
        SetPageHtml(PageToHtml(CurrentPageName$))
      EndIf
    EndIf
    DisplayPage(Name$)
    ProcedureReturn #True
  EndProcedure
  
  
EndModule


CompilerIf #PB_Compiler_IsMainFile

  ; HelpTool --init <helpsourcepath> <helpdestinationpath>
  ;   builds the help folder used by the help tool from the documentation sources (the 'Documentation' folder)
  ; HelpTool --initzip <helpsourcepath> <helpdestinationzip>
  ;   same, but builds a zip archive (ie: 'Help/Help.zip', the default help source of the IDE)
  ;
  ; HelpTool::CheckSources() checks the help sources of all the languages for errors
  ;
  If ProgramParameter(0) = "--init" Or ProgramParameter(0) = "--initzip"
    If CountProgramParameters() <> 3
      Errors$ = "Usage: HelpTool --init <helpsourcepath> <helpdestinationpath>" + #LF$ +
                "       HelpTool --initzip <helpsourcepath> <helpdestinationzip>" + #LF$
    ElseIf ProgramParameter(0) = "--initzip"
      Errors$ = HelpTool::BuildHelpZip(ProgramParameter(1), ProgramParameter(2))
    Else
      Errors$ = HelpTool::BuildHelp(ProgramParameter(1), ProgramParameter(2))
    EndIf
    If Errors$ <> ""
      If OpenConsole()
        ConsoleError(RTrim(Errors$, #LF$))
      EndIf
      End 1
    EndIf
    End
  EndIf

  CompilerSelect #PB_Compiler_OS
    CompilerCase #PB_OS_Windows
      HelpTool::RunStandalone("English", "Windows")
    CompilerCase #PB_OS_Linux
      HelpTool::RunStandalone("English", "Linux")
    CompilerDefault
      HelpTool::RunStandalone("English", "MacOS")
  CompilerEndSelect

CompilerElse

  UsePNGImageEncoder()

  Global HelpToolSource$, Backup_HelpToolSource$
  Global HelpToolLanguage$, Backup_HelpToolLanguage$ ; "" (IDE language), "English", "German" or "French"
  Global HelpToolPreviousTool$, HelpToolIsSeparate, HelpToolWindow ; to go back with Escape: the tool shown before the help, and where the help is
  Global *HelpToolPendingEntry.ToolsPanelEntry       ; tool in the tools panel, not created until it's displayed (see Help_CreateFunction())
  Global HelpToolCreating                            ; the placeholder is displayed, the tool will be created by the timer
  Global HelpToolPlaceholder                         ; "Initializing..." text, until the first page is loaded
  Global HelpToolRequestedPage$                      ; page asked (F1) before the tool is created


  Procedure.s HelpTool_DefaultSource()
    ProcedureReturn PureBasicPath$ + "Help" + #Separator + "Help.zip"
  EndProcedure


  Procedure.s HelpTool_Language(Source$)
    Protected Language$
    
    Select HelpToolLanguage$
      Case "English", "German", "French" ; language forced in the preferences
        Language$ = HelpToolLanguage$
      Default
        Select UCase(CurrentLanguage$)
          Case "FRANCAIS"
            Language$ = "French"
          Case "DEUTSCH"
            Language$ = "German"
          Default
            Language$ = "English"
        EndSelect
    EndSelect

    ; Fallback to english if the help isn't available in the requested language
    If Right(Source$, 1) <> "/" And Right(Source$, 1) <> "\"
      Source$ + "/"
    EndIf
    If FileSize(Source$) = -2 And FileSize(Source$ + Language$) <> -2
      Language$ = "English"
    EndIf

    ProcedureReturn Language$
  EndProcedure


  ; Preferences combobox index <-> 'HelpLanguage' preference value
  ;
  Procedure HelpTool_LanguageIndex(Language$)
    Select Language$
      Case "English" : ProcedureReturn 1
      Case "German"  : ProcedureReturn 2
      Case "French"  : ProcedureReturn 3
    EndSelect
    ProcedureReturn 0 ; IDE language
  EndProcedure


  Procedure.s HelpTool_LanguageName(Index)
    Select Index
      Case 1 : ProcedureReturn "English"
      Case 2 : ProcedureReturn "German"
      Case 3 : ProcedureReturn "French"
    EndSelect
    ProcedureReturn ""
  EndProcedure


  Procedure.s HelpTool_ImageBase64(Image)
    Protected *Buffer, Result$
    
    If IsImage(Image)
      *Buffer = EncodeImage(Image, #PB_ImagePlugin_PNG)
      If *Buffer
        Result$ = Base64Encoder(*Buffer, MemorySize(*Buffer))
        FreeMemory(*Buffer)
      EndIf
    EndIf

    ProcedureReturn Result$
  EndProcedure


  Procedure.s HelpTool_HtmlColor(Color)
    ProcedureReturn "#" + RSet(Hex(Red(Color)), 2, "0") + RSet(Hex(Green(Color)), 2, "0") + RSet(Hex(Blue(Color)), 2, "0")
  EndProcedure


  ; Mix Color1 with Color2 (Ratio = 0.0 -> Color1, 1.0 -> Color2)
  ;
  Procedure HelpTool_MixColor(Color1, Color2, Ratio.f)
    ProcedureReturn RGB(Red(Color1)   + (Red(Color2)   - Red(Color1))   * Ratio,
                        Green(Color1) + (Green(Color2) - Green(Color1)) * Ratio,
                        Blue(Color1)  + (Blue(Color2)  - Blue(Color1))  * Ratio)
  EndProcedure


  ; Examples syntax highlighting, with the IDE highlighting engine
  ;
  Global *HelpTool_HtmlBuffer, HelpTool_HtmlSize, HelpTool_HtmlLength

  Procedure HelpTool_HtmlWrite(*Text.Ascii, Length, Escape)
    Protected *Output, *TextEnd
    
    If HelpTool_HtmlLength + Length * 5 > HelpTool_HtmlSize ; worst case: every char escaped as "&amp;"
      HelpTool_HtmlSize = (HelpTool_HtmlLength + Length * 5) * 2
      *HelpTool_HtmlBuffer = ReAllocateMemory(*HelpTool_HtmlBuffer, HelpTool_HtmlSize, #PB_Memory_NoClear)
    EndIf

    *Output = *HelpTool_HtmlBuffer + HelpTool_HtmlLength
    *TextEnd = *Text + Length
    While *Text < *TextEnd
      If Escape And *Text\a = '<'
        PokeS(*Output, "&lt;", -1, #PB_Ascii|#PB_String_NoZero) : *Output + 4
      ElseIf Escape And *Text\a = '>'
        PokeS(*Output, "&gt;", -1, #PB_Ascii|#PB_String_NoZero) : *Output + 4
      ElseIf Escape And *Text\a = '&'
        PokeS(*Output, "&amp;", -1, #PB_Ascii|#PB_String_NoZero) : *Output + 5
      Else
        PokeA(*Output, *Text\a) : *Output + 1
      EndIf
      *Text + 1
    Wend
    HelpTool_HtmlLength = *Output - *HelpTool_HtmlBuffer
  EndProcedure

  Procedure HelpTool_HtmlWriteTag(Tag$)
    Protected *Tag
    
    *Tag = Ascii(Tag$)
    HelpTool_HtmlWrite(*Tag, MemorySize(*Tag) - 1, #False)
    FreeMemory(*Tag)
  EndProcedure

  ; The buffer is UTF-8: the engine reports each byte of an accented letter in a name (ie: 'Höhe') separately, with
  ; an empty token in between. No tag for the empty tokens, as it would split the character.
  ;
  Procedure HelpTool_ColorCodeCallback(*StringStart, Length, *Color, IsBold, TextChanged)
    Protected Style
    
    Style = *Color
    If Style >= #STYLE_FirstIssue ; issue highlighting in comments (ie: 'TODO')
      Style = 3
    EndIf

    If Length > 0 And Style > 1 And Style <= 16
      HelpTool_HtmlWriteTag("<span class='s" + Str(Style) + "'>")
      HelpTool_HtmlWrite(*StringStart, Length, #True)
      HelpTool_HtmlWriteTag("</span>")
    Else
      HelpTool_HtmlWrite(*StringStart, Length, #True)
    EndIf
  EndProcedure

  Procedure.s HelpTool_ColorCode(Code$)
    Protected *Buffer, Result$
    
    *Buffer = UTF8(Code$)
    If *Buffer
      HelpTool_HtmlLength = 0
      HighlightingEngine(*Buffer, MemorySize(*Buffer) - 1, 0, @HelpTool_ColorCodeCallback(), #False, #True) ; no case correction
      FreeMemory(*Buffer)
      If *HelpTool_HtmlBuffer
        Result$ = PeekS(*HelpTool_HtmlBuffer, HelpTool_HtmlLength, #PB_UTF8|#PB_ByteLength)
      EndIf
    EndIf

    ProcedureReturn Result$
  EndProcedure

  CompilerIf #CompileMac
    Procedure HelpTool_IsDarkAppearance() ; the effective appearance of the application: follows the system, and DisplayDarkMode = 0 forces Aqua
      Protected Appearance, Name, *Utf8

      Appearance = CocoaMessage(0, CocoaMessage(0, 0, "NSApplication sharedApplication"), "effectiveAppearance")
      If Appearance ; macOS 10.14 and newer
        Name = CocoaMessage(0, Appearance, "name")
        If Name
          *Utf8 = CocoaMessage(0, Name, "UTF8String")
          If *Utf8
            ProcedureReturn Bool(FindString(PeekS(*Utf8, -1, #PB_UTF8), "Dark") > 0)
          EndIf
        EndIf
      EndIf
      ProcedureReturn #False
    EndProcedure
  CompilerEndIf

  DataSection
    HelpTool_StyleColors: ; Color for the Scintilla styles 1 to 16 (see SetUpHighlightingColors())
    Data.l #COLOR_NormalText, #COLOR_BasicKeyword, #COLOR_Comment, #COLOR_Constant, #COLOR_String, #COLOR_PureKeyword, #COLOR_ASMKeyword, #COLOR_Operator
    Data.l #COLOR_Structure, #COLOR_Number, #COLOR_Pointer, #COLOR_Separator, #COLOR_Label, #COLOR_CustomKeyword, #COLOR_Module, #COLOR_BadBrace
  EndDataSection


  ; Build the help page colors (CSS variables) from the current editor color scheme
  ;
  Procedure.s HelpTool_ThemeColors()
    Protected Background, Text, TitleBackground, TableBackground, ColorScheme$, Css$, Style
    Protected ColorIndex
    
    Background = Colors(#COLOR_GlobalBackground)\DisplayValue
    Text       = Colors(#COLOR_NormalText)\DisplayValue

    ; Title bar: current line color when it's used, or a darker/lighter shade of the background
    If Colors(#COLOR_CurrentLine)\Enabled And Colors(#COLOR_CurrentLine)\DisplayValue <> Background
      TitleBackground = Colors(#COLOR_CurrentLine)\DisplayValue
    Else
      TitleBackground = HelpTool_MixColor(Background, Text, 0.12)
    EndIf

    ; Tables are a bit brighter than the page on light themes (like the original white), and a bit lighter on dark themes
    If (Red(Background) + Green(Background) + Blue(Background)) / 3 >= 128
      TableBackground = HelpTool_MixColor(Background, $FFFFFF, 0.7)
      ColorScheme$ = "light"
    Else
      TableBackground = HelpTool_MixColor(Background, Text, 0.06)
      ColorScheme$ = "dark"
    EndIf

    ; 'color-scheme' is needed, or the webview uses the OS theme for the scrollbars and buttons (dark scrollbars on a light page)
    Css$ = ":root {color-scheme: " + ColorScheme$ + "; "
    Css$ + "--bg:"       + HelpTool_HtmlColor(Background) + "; "
    Css$ + "--text:"     + HelpTool_HtmlColor(Text) + "; "
    Css$ + "--titlebg:"  + HelpTool_HtmlColor(TitleBackground) + "; "
    Css$ + "--codebg:"   + HelpTool_HtmlColor(HelpTool_MixColor(Background, Text, 0.07)) + "; "
    Css$ + "--tablebg:"  + HelpTool_HtmlColor(TableBackground) + "; "
    Css$ + "--optbg:"    + HelpTool_HtmlColor(HelpTool_MixColor(TableBackground, Text, 0.07)) + "; "
    Css$ + "--border:"   + HelpTool_HtmlColor(HelpTool_MixColor(Background, Text, 0.25)) + "; "
    Css$ + "--notebg:"   + HelpTool_HtmlColor(HelpTool_MixColor(Background, RGB(255, 136, 0), 0.5)) + "; " ; orange note (platform-specific functions, errors), readable with the theme text color
    Css$ + "--link:"     + HelpTool_HtmlColor(Colors(#COLOR_BasicKeyword)\DisplayValue) + "; "
    Css$ + "--constant:" + HelpTool_HtmlColor(Colors(#COLOR_Constant)\DisplayValue) + "; "
    Css$ + "--function:" + HelpTool_HtmlColor(Colors(#COLOR_PureKeyword)\DisplayValue) + "; "
    Css$ + "--keyword:"  + HelpTool_HtmlColor(Colors(#COLOR_BasicKeyword)\DisplayValue) + "; "
    Css$ + "--userlib:"  + HelpTool_HtmlColor(Colors(#COLOR_CustomKeyword)\DisplayValue) + ";}"

    ; Examples and syntax lines highlighting (see HelpTool_ColorCode()): one class per Scintilla style (see SetUpHighlightingColors())
    If EnableColoring
      Restore HelpTool_StyleColors
      For Style = 1 To 16
        Read.l ColorIndex
        Css$ + " pre .s" + Str(Style) + " {color:" + HelpTool_HtmlColor(Colors(ColorIndex)\DisplayValue) + ";"
        If EnableKeywordBolding And (Style = 2 Or Style = 14)
          Css$ + " font-weight:bold;"
        EndIf
        Css$ + "}"
      Next Style
    EndIf

    ProcedureReturn Css$
  EndProcedure


  ; Called by the help when 'Load' or 'Run' is clicked on an example
  ;
  Procedure HelpTool_OpenCode(File$, Code$, Run)
    Protected TempFile$, File

    If File$ ; Real example file: load it directly, so relative paths to its data are working
      If LoadSourceFile(File$) = 0
        ProcedureReturn
      EndIf

    Else ; Code snippet: put it in a new source
      TempFile$ = GetTemporaryDirectory() + "PB_HelpExample.pb"
      File = CreateFile(#PB_Any, TempFile$, #PB_UTF8)
      If File = 0
        ProcedureReturn
      EndIf
      WriteStringFormat(File, #PB_UTF8)
      WriteString(File, Trim(Code$, #LF$))
      CloseFile(File)

      NewSource("", #False)
      LoadTempFile(TempFile$)
      DeleteFile(TempFile$)
      UpdateSourceStatus(1)
      HistoryEvent(*ActiveSource, #HISTORY_Create)
    EndIf

    If Run And *ActiveSource And *ActiveSource <> *ProjectInfo
      ForceDebugger = 0   ; use the source file setting
      ForceNoDebugger = 0
      CompileRun(#False)
    EndIf

  EndProcedure


  ; Called by the help when 'Edit' is clicked, to edit the help source of the current page
  ;
  Procedure HelpTool_EditFile(File$, Line)
    If LoadSourceFile(File$) And *ActiveSource And IsEqualFile(*ActiveSource\FileName$, File$)
      ChangeActiveLine(Line, -5)
    EndIf
  EndProcedure


  ; Display the given help page in the tool, opening the tool if needed (Page$ is a page name or a path as used
  ; in the html help, ie: "2DDrawing/Box.html"). Displays the home page and returns #False if the page doesn't exist
  ;
  Declare Help_StartCreation()
  Declare Help_FinishCreation()

  Procedure HelpTool_ShowPage(Page$)
    Protected Name$
    
    Page$ = ReplaceString(Page$, "\", "/")
    Name$ = LCase(GetFilePart(Page$, #PB_FileSystem_NoExtension))
    If Name$ = ""
      Name$ = "reference"
    ElseIf Name$ = "index" ; library index page: "2DDrawing/index.html"
      Name$ = "lib_" + LCase(GetFilePart(RTrim(GetPathPart(Page$), "/")))
    EndIf

    If HelpTool::ShowPage(Name$)
      ProcedureReturn #True
    EndIf

    HelpTool::ShowPage("reference")
    ProcedureReturn #False
  EndProcedure


  Procedure HelpTool_DisplayPage(Page$)
    Protected *ShownTool.ToolsPanelEntry

    ForEach UsedPanelTools() ; the tool of the panel shown before the help: Escape goes back to it
      If CurrentTool = UsedPanelTools()
        *ShownTool = UsedPanelTools()
        If UCase(*ShownTool\ToolID$) <> "HELPTOOL"
          HelpToolPreviousTool$ = *ShownTool\ToolID$
        EndIf
        Break
      EndIf
    Next UsedPanelTools()

    ActivateTool("HelpTool") ; switches to the tool, or opens it in its own window if it's not in the tools panel
    Help_StartCreation()     ; ActivateTool() doesn't resize the tool if it's already the current one
    If HelpToolCreating      ; displayed once the tool is created
      HelpToolRequestedPage$ = Page$
      ProcedureReturn #True
    EndIf
    If HelpToolOpen = #False
      ProcedureReturn #False
    EndIf

    ProcedureReturn HelpTool_ShowPage(Page$)
  EndProcedure


  CompilerIf #CompileWindows = 0 ; Windows has its own version, which also handles the API, ASM and user libraries help (WindowsHelp.pb)

    Procedure DisplayHelp(CurrentWord$)
      Protected Page$
      
      If CurrentWord$ = ""
        Page$ = ""
      ElseIf CheckPureBasicKeyWords(CurrentWord$) <> ""
        Page$ = CheckPureBasicKeyWords(CurrentWord$)
      Else
        Page$ = CurrentWord$ ; command name, which is the page name in the help tool
      EndIf

      HelpTool_DisplayPage(Page$)
    EndProcedure

  CompilerEndIf


  Procedure HelpTool_Timer()
    If HelpToolCreating
      Help_FinishCreation()
    Else
      HelpTool::Timer()
    EndIf
  EndProcedure


  ; Escape in the help: back to the tool shown before (help in the tools panel) or closes the tool window,
  ; then gives the focus back to the editor (or to the form)
  Procedure HelpTool_Close()
    If HelpToolIsSeparate
      HideWindow(HelpToolWindow, #True) ; the window of a tool is only hidden when closed
    ElseIf HelpToolPreviousTool$ <> ""
      ActivateTool(HelpToolPreviousTool$, #True)
    EndIf
    ActivateMainWindow()
  EndProcedure


  Procedure HelpTool_FreePlaceholder()
    If HelpToolPlaceholder And IsGadget(HelpToolPlaceholder)
      FreeGadget(HelpToolPlaceholder)
    EndIf
    HelpToolPlaceholder = 0
  EndProcedure


  Procedure HelpTool_CreatePlaceholder(*Entry.ToolsPanelEntry, Width, Height)
    HelpToolPlaceholder = TextGadget(#PB_Any, 0, 0, Width, Height, #LF$ + Language("Help","Initializing"), #PB_Text_Center)
    If *Entry\IsSeparateWindow = 0 Or NoIndependentToolsColors = 0
      ToolsPanel_ApplyColors(HelpToolPlaceholder)
    EndIf
  EndProcedure


  Procedure Help_CreateTool(*Entry.ToolsPanelEntry)
    Protected Source$, OS$, UserLibColor, UserLibraries$, Examples$

    Source$ = HelpToolSource$
    If Source$ = ""
      Source$ = HelpTool_DefaultSource()
    EndIf

    CompilerIf #CompileWindows
      OS$ = "Windows"
    CompilerElseIf #CompileLinux
      OS$ = "Linux"
    CompilerElse
      OS$ = "MacOS"
    CompilerEndIf

    HelpTool::OpenCodeCallback = @HelpTool_OpenCode()
    HelpTool::EditFileCallback = @HelpTool_EditFile()
    HelpTool::FirstPageReadyCallback = @HelpTool_FreePlaceholder()
    HelpTool::ColorCodeCallback = @HelpTool_ColorCode()
    HelpTool::CloseCallback = @HelpTool_Close()
    HelpToolIsSeparate = *Entry\IsSeparateWindow
    HelpToolWindow = *Entry\ToolWindowID
    ; User libraries in the contents tree: same color as in the help pages, when the tree uses the IDE colors
    If (*Entry\IsSeparateWindow = 0 Or NoIndependentToolsColors = 0) And ToolsPanelUseColors
      UserLibColor = Colors(#COLOR_CustomKeyword)\DisplayValue
    Else
      UserLibColor = $008800
    EndIf
    If *Entry\IsSeparateWindow = 0 Or NoIndependentToolsColors = 0
      HelpTool::ApplyColorsCallback = @ToolsPanel_ApplyColors()
    Else
      HelpTool::ApplyColorsCallback = 0
    EndIf
    ; Tools panel font: base of the gadgets zoom
    If (*Entry\IsSeparateWindow = 0 Or NoIndependentToolsColors = 0) And ToolsPanelFontID <> #PB_Default
      HelpTool::SetBaseFont(ToolsPanelFontName$, ToolsPanelFontSize, ToolsPanelFontStyle)
    Else
      HelpTool::SetBaseFont("", 0)
    EndIf
    HelpTool::SetColors(HelpTool_ThemeColors(), UserLibColor)
    CompilerIf #CompileMac ; only macOS has a system appearance here. Elsewhere the pages follow the IDE theme (SetColors()), and DisplayDarkMode isn't a Windows/Linux option
      HelpTool::EnableDarkMode(HelpTool_IsDarkAppearance())
    CompilerEndIf
    HelpTool::SetImages(#IMAGE_Help_Back, #IMAGE_Help_Forward, #IMAGE_Help_Home, #IMAGE_Help_Favorite, #IMAGE_Help_Edit, #IMAGE_Help_Index, #IMAGE_Help_Branch, #IMAGE_Help_Leaf, HelpTool_ImageBase64(#IMAGE_Help_LoadCode), HelpTool_ImageBase64(#IMAGE_Help_RunCode))
    ; Lowercase paths: the Linux install (Windows and macOS are not case sensitive)
    CompilerIf #SpiderBasic
      UserLibraries$ = PureBasicPath$ + "libraries/userlibraries/"
    CompilerElse
      UserLibraries$ = PureBasicPath$ + "purelibraries/userlibraries/"
    CompilerEndIf
    Examples$ = PureBasicPath$ + "examples/"
    CompilerIf #CompileWindows ; the installer puts the examples in ProgramData (ie: C:\ProgramData\SpiderBasic\Examples)
      If FileSize(PureBasicPath$ + "Examples") <> -2 And FileSize(GetEnvironmentVariable("ProgramData") + "\" + #ProductName$ + "\Examples") = -2
        Examples$ = GetEnvironmentVariable("ProgramData") + "\" + #ProductName$ + "\Examples\"
      EndIf
    CompilerEndIf
    HelpTool::Setup(HelpTool_Language(Source$), OS$, Source$, UserLibraries$, Examples$)

    If *Entry\IsSeparateWindow
      HelpTool::Create(*Entry\ToolWindowID)
    Else
      HelpTool::Create(#WINDOW_Main)
    EndIf

    ; Reload the help when its source is modified (help edition)
    AddWindowTimer(#WINDOW_Main, #TIMER_HelpTool, 1000)
    BindEvent(#PB_Event_Timer, @HelpTool_Timer(), #WINDOW_Main, #TIMER_HelpTool)

    HelpToolOpen = #True

  EndProcedure


  ; The web engine processes and the help sources are expensive (memory and startup time), so in the tools panel
  ; the tool is only created the first time it's displayed
  ;
  Procedure Help_CreateFunction(*Entry.ToolsPanelEntry)

    If *Entry\IsSeparateWindow
      HelpTool_CreatePlaceholder(*Entry, 0, 0) ; sized by the resize handler
      Help_CreateTool(*Entry)
    Else
      *HelpToolPendingEntry = *Entry
    EndIf

  EndProcedure


  Procedure Help_OpenToolPanelItem(*Entry.ToolsPanelEntry) ; returns the previous gadget list
    Protected PanelItem, OldGadgetList
    
    PushListPosition(UsedPanelTools())
    ForEach UsedPanelTools()
      If UsedPanelTools() = *Entry
        PanelItem = ListIndex(UsedPanelTools())
        Break
      EndIf
    Next UsedPanelTools()
    PopListPosition(UsedPanelTools())

    OldGadgetList = UseGadgetList(WindowID(#WINDOW_Main))
    OpenGadgetList(#GADGET_ToolsPanel, PanelItem)
    ProcedureReturn OldGadgetList
  EndProcedure


  ; Creating the tool blocks for a while, so the placeholder is displayed first and the tool is created
  ; by a timer, once the event loop has drawn it (this can be called from a bound event: no FlushEvents() here)
  ;
  Procedure Help_StartCreation()
    Protected OldGadgetList

    If *HelpToolPendingEntry And HelpToolCreating = #False
      HelpToolCreating = #True

      OldGadgetList = Help_OpenToolPanelItem(*HelpToolPendingEntry)
      HelpTool_CreatePlaceholder(*HelpToolPendingEntry, GetPanelWidth(#GADGET_ToolsPanel), GetPanelHeight(#GADGET_ToolsPanel))
      CloseGadgetList()
      UseGadgetList(OldGadgetList)

      AddWindowTimer(#WINDOW_Main, #TIMER_HelpTool, 50)
      BindEvent(#PB_Event_Timer, @HelpTool_Timer(), #WINDOW_Main, #TIMER_HelpTool)
    EndIf

  EndProcedure


  Procedure Help_FinishCreation()
    Protected *Entry.ToolsPanelEntry, OldGadgetList

    RemoveWindowTimer(#WINDOW_Main, #TIMER_HelpTool)
    UnbindEvent(#PB_Event_Timer, @HelpTool_Timer(), #WINDOW_Main, #TIMER_HelpTool)
    HelpToolCreating = #False

    *Entry.ToolsPanelEntry = *HelpToolPendingEntry
    *HelpToolPendingEntry = 0 ; first, as creating the web view can process events (which can call the resize handler)

    OldGadgetList = Help_OpenToolPanelItem(*Entry)
    Help_CreateTool(*Entry)
    CloseGadgetList()
    UseGadgetList(OldGadgetList)

    HelpTool::Resize(GetPanelWidth(#GADGET_ToolsPanel), GetPanelHeight(#GADGET_ToolsPanel))

    If HelpToolRequestedPage$ <> ""
      HelpTool_ShowPage(HelpToolRequestedPage$)
      HelpToolRequestedPage$ = ""
    EndIf

  EndProcedure


  Procedure Help_DestroyFunction(*Entry.ToolsPanelEntry)

    *HelpToolPendingEntry = 0
    HelpToolRequestedPage$ = ""
    HelpTool_FreePlaceholder()
    If HelpToolCreating
      HelpToolCreating = #False
      RemoveWindowTimer(#WINDOW_Main, #TIMER_HelpTool)
      UnbindEvent(#PB_Event_Timer, @HelpTool_Timer(), #WINDOW_Main, #TIMER_HelpTool)
    EndIf
    If HelpToolOpen = #False ; never displayed
      ProcedureReturn
    EndIf

    RemoveWindowTimer(#WINDOW_Main, #TIMER_HelpTool)
    UnbindEvent(#PB_Event_Timer, @HelpTool_Timer(), #WINDOW_Main, #TIMER_HelpTool)
    HelpTool::Destroy()

    HelpToolOpen = #False

  EndProcedure


  Procedure Help_ResizeHandler(*Entry.ToolsPanelEntry, PanelWidth, PanelHeight)

    ; Only called for the current tool, so if the tools panel is visible the tool is about to be displayed
    If *HelpToolPendingEntry And ToolsPanelVisible
      Help_StartCreation()
    EndIf
    If HelpToolPlaceholder And IsGadget(HelpToolPlaceholder)
      ResizeGadget(HelpToolPlaceholder, 0, 0, PanelWidth, PanelHeight)
    EndIf
    If HelpToolOpen
      HelpTool::Resize(PanelWidth, PanelHeight)
    EndIf

  EndProcedure

  Procedure Help_EventHandler(*Entry.ToolsPanelEntry, EventGadgetID)

    If HelpToolOpen
      HelpTool::GadgetEvent(EventGadgetID, EventType())
    EndIf

  EndProcedure


  Procedure Help_PreferenceLoad(*Entry.ToolsPanelEntry)

    PreferenceGroup("HelpTool")
    HelpToolSource$ = ReadPreferenceString("HelpSource", "")
    HelpTool::SetZoom(ReadPreferenceFloat("Zoom", 1.0))
    HelpTool::SetFavorites(ReadPreferenceString("Favorites", ""))
    HelpTool::SetChipsHeight(ReadPreferenceLong("ChipsHeight", 0))
    HelpToolLanguage$ = ReadPreferenceString("HelpLanguage", "")

  EndProcedure


  Procedure Help_PreferenceSave(*Entry.ToolsPanelEntry)

    PreferenceComment("")
    PreferenceGroup("HelpTool")
    WritePreferenceString("HelpSource", HelpToolSource$)
    WritePreferenceFloat("Zoom", HelpTool::GetZoom())
    WritePreferenceString("Favorites", HelpTool::GetFavorites())
    WritePreferenceLong("ChipsHeight", HelpTool::GetChipsHeight())
    WritePreferenceString("HelpLanguage", HelpToolLanguage$)

  EndProcedure


  Procedure HelpTool_ResetZoom()
    ProcedureReturn HelpTool::ResetZoom()
  EndProcedure


  Procedure Help_PreferenceStart(*Entry.ToolsPanelEntry)

    ; Use the backup variable during the PReferences changing
    Backup_HelpToolSource$ = HelpToolSource$
    Backup_HelpToolLanguage$ = HelpToolLanguage$

  EndProcedure


  Procedure Help_PreferenceApply(*Entry.ToolsPanelEntry)

    ; put the backup variable back
    HelpToolSource$ = Backup_HelpToolSource$
    HelpToolLanguage$ = Backup_HelpToolLanguage$

  EndProcedure



  Procedure Help_PreferenceCreate(*Entry.ToolsPanelEntry)
    Protected y, Height, Width

    y = 10

    TextGadget(#GADGET_Preferences_HelpSourceText, 10, y, 300, 25, Language("Help","HelpSource"))
    GetRequiredSize(#GADGET_Preferences_HelpSourceText, @Width, @Height)
    ResizeGadget(#GADGET_Preferences_HelpSourceText, 10, y, 300, Height)
    y + Height + 5

    ButtonGadget(#GADGET_Preferences_HelpSourceBrowse, 0, 0, 0, 0, "...")
    GetRequiredSize(#GADGET_Preferences_HelpSourceBrowse, @Width, @Height)
    StringGadget(#GADGET_Preferences_HelpSource, 10, y, 300-Width-5, Height, Backup_HelpToolSource$)
    ResizeGadget(#GADGET_Preferences_HelpSourceBrowse, 310-Width, y, Width, Height)
    y + Height + 15

    TextGadget(#GADGET_Preferences_HelpLanguageText, 10, y, 300, 25, Language("Help","HelpLanguage"))
    GetRequiredSize(#GADGET_Preferences_HelpLanguageText, @Width, @Height)
    ResizeGadget(#GADGET_Preferences_HelpLanguageText, 10, y, 300, Height)
    y + Height + 5

    ComboBoxGadget(#GADGET_Preferences_HelpLanguage, 10, y, 300, 25)
    AddGadgetItem(#GADGET_Preferences_HelpLanguage, -1, Language("Help","LanguageDefault"))
    AddGadgetItem(#GADGET_Preferences_HelpLanguage, -1, Language("Help","LanguageEnglish"))
    AddGadgetItem(#GADGET_Preferences_HelpLanguage, -1, Language("Help","LanguageGerman"))
    AddGadgetItem(#GADGET_Preferences_HelpLanguage, -1, Language("Help","LanguageFrench"))
    GetRequiredSize(#GADGET_Preferences_HelpLanguage, @Width, @Height)
    ResizeGadget(#GADGET_Preferences_HelpLanguage, 10, y, 300, Height)
    SetGadgetState(#GADGET_Preferences_HelpLanguage, HelpTool_LanguageIndex(Backup_HelpToolLanguage$))

    *Entry\PreferencesHeight = y + Height + 10 ; update the size (scroll area)

  EndProcedure


  Procedure Help_PreferenceDestroy(*Entry.ToolsPanelEntry)

    Backup_HelpToolSource$ = GetGadgetText(#GADGET_Preferences_HelpSource)
    Backup_HelpToolLanguage$ = HelpTool_LanguageName(GetGadgetState(#GADGET_Preferences_HelpLanguage))

  EndProcedure


  Procedure Help_PreferenceEvents(*Entry.ToolsPanelEntry, EventGadgetID)
    Protected Path$

    If EventGadgetID = #GADGET_Preferences_HelpSourceBrowse
      Path$ = GetGadgetText(#GADGET_Preferences_HelpSource)
      If Path$ = ""
        Path$ = HelpTool_DefaultSource()
      EndIf
      If LCase(GetExtensionPart(Path$)) = "zip" ; help archive: start in its folder
        Path$ = GetPathPart(Path$)
      EndIf

      Path$ = PathRequester(Language("Help","HelpSource"), Path$)
      If Path$
        SetGadgetText(#GADGET_Preferences_HelpSource, Path$)
      EndIf
    EndIf

  EndProcedure

  Procedure Help_PreferenceChanged(*Entry.ToolsPanelEntry, IsConfigOpen)

    If IsConfigOpen
      If HelpToolSource$ <> GetGadgetText(#GADGET_Preferences_HelpSource)
        ProcedureReturn 1
      EndIf
      If HelpToolLanguage$ <> HelpTool_LanguageName(GetGadgetState(#GADGET_Preferences_HelpLanguage))
        ProcedureReturn 1
      EndIf

    Else
      If HelpToolSource$ <> Backup_HelpToolSource$ Or HelpToolLanguage$ <> Backup_HelpToolLanguage$
        ProcedureReturn 1
      EndIf

    EndIf

    ProcedureReturn 0
  EndProcedure


  ;- Initialisation code
  ; This will make this Tool available to the editor
  ;
  Define Help_VT.ToolsPanelFunctions

  Help_VT\CreateFunction      = @Help_CreateFunction()
  Help_VT\DestroyFunction     = @Help_DestroyFunction()
  Help_VT\ResizeHandler       = @Help_ResizeHandler()
  Help_VT\EventHandler        = @Help_EventHandler()
  Help_VT\PreferenceLoad      = @Help_PreferenceLoad()
  Help_VT\PreferenceSave      = @Help_PreferenceSave()
  Help_VT\PreferenceStart     = @Help_PreferenceStart()
  Help_VT\PreferenceApply     = @Help_PreferenceApply()
  Help_VT\PreferenceCreate    = @Help_PreferenceCreate()
  Help_VT\PreferenceDestroy   = @Help_PreferenceDestroy()
  Help_VT\PreferenceEvents    = @Help_PreferenceEvents()
  Help_VT\PreferenceChanged   = @Help_PreferenceChanged()


  AddElement(AvailablePanelTools())

  AvailablePanelTools()\FunctionsVT          = @Help_VT
  AvailablePanelTools()\NeedPreferences      = 1 ; the help source is stored in the "HelpTool" group
  AvailablePanelTools()\NeedConfiguration    = 1
  AvailablePanelTools()\PreferencesWidth     = 320
  AvailablePanelTools()\PreferencesHeight    = 80
  AvailablePanelTools()\NeedDestroyFunction  = 1
  AvailablePanelTools()\PanelTabOrder        = 6 ; in the Tools Panel by default (last tab)
  AvailablePanelTools()\ToolID$              = "HelpTool"
  AvailablePanelTools()\PanelTitle$          = "HelpToolShort"
  AvailablePanelTools()\ToolName$            = "HelpToolLong"

CompilerEndIf
