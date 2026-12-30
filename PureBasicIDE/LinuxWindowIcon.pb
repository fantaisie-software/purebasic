; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------


;
; All this is much easier with 4.40 where a PB image is actually a GdkPixbuf with
; full alpha information, so we can just use the gtk function directly.
;

CompilerIf #CompileLinux
  
  CompilerIf #CompileLinuxQt
    ImportC #BuildDirectory + "QtHelpers.a"
      QT_SetDefaultWindowIcon(*Image)
    EndImport
  CompilerEndIf
  
  CompilerIf #CompileLinuxGtk4
    ImportC ""
      IDE_gdk_display_get_default() As "gdk_display_get_default"
      IDE_gtk_icon_theme_get_for_display(*Display) As "gtk_icon_theme_get_for_display"
      IDE_gtk_icon_theme_add_search_path(*Theme, Path.p-utf8) As "gtk_icon_theme_add_search_path"
      IDE_gtk_window_set_default_icon_name(Name.p-utf8) As "gtk_window_set_default_icon_name"
    EndImport
    
    UsePNGImageEncoder()
  CompilerEndIf
  
  UsePNGImageDecoder()

  If CatchImage(#IMAGE_LinuxWindowIcon, ?Image_LinuxWindowIcon)
    ; This applies the icon to all new windows, so no need to patch the OpenWindow() even
    
    CompilerIf #CompileLinuxGtk4
      ; GTK4 only has icon names from the icon theme: the icon is saved in a directory added to the theme search path
      ; (a PNG directly in a search path directory is found by its name)
      Define IconPath$ = GetHomeDirectory() + ".cache/purebasic/icons/"
      CreateDirectory(GetHomeDirectory() + ".cache")
      CreateDirectory(GetHomeDirectory() + ".cache/purebasic")
      CreateDirectory(IconPath$)
      
      CompilerIf #SpiderBasic
        #IDE_IconName = "spiderbasic-ide"
      CompilerElse
        #IDE_IconName = "purebasic-ide"
      CompilerEndIf
      
      If SaveImage(#IMAGE_LinuxWindowIcon, IconPath$ + #IDE_IconName + ".png", #PB_ImagePlugin_PNG) And IDE_gdk_display_get_default()
        IDE_gtk_icon_theme_add_search_path(IDE_gtk_icon_theme_get_for_display(IDE_gdk_display_get_default()), IconPath$)
        IDE_gtk_window_set_default_icon_name(#IDE_IconName)
      EndIf
    CompilerElseIf #CompileLinuxGtk
      gtk_window_set_default_icon_(ImageID(#IMAGE_LinuxWindowIcon))
    CompilerElse
      QT_SetDefaultWindowIcon(ImageID(#IMAGE_LinuxWindowIcon))
    CompilerEndIf
  EndIf
  
  
  DataSection
    Image_LinuxWindowIcon:
    CompilerIf #SpiderBasic
      IncludeBinary "../PureBasicIDE/data/SpiderBasic/Logo_48x48.png"
    CompilerElse
      IncludeBinary "../PureBasicIDE/data/logo/PBLogoLinux.png"
    CompilerEndIf
  EndDataSection
  
CompilerEndIf

