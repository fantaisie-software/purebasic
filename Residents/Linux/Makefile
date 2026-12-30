# Small makefile to build the residents easily

all: resident
	

resident:
	pbcompiler -q PureBasic.pb -r "$(PUREBASIC_HOME)/residents/purebasic.res" -ir purebasic.res
	pbcompiler -q PureBasic.pb -r "$(PUREBASIC_HOME)/subsystems/qt/residents/purebasic.res" -ir purebasic.res -s qt
	pbcompiler -q ../expat.pb -r "$(PUREBASIC_HOME)/residents/expat.res" -ir expat.res
	pbcompiler -q ../Scintilla.pb -r "$(PUREBASIC_HOME)/residents/scintilla.res" -ir scintilla.res
	pbcompiler -q ../OpenGL.pb -r "$(PUREBASIC_HOME)/residents/opengl.res" -ir opengl.res
	pbcompiler -q ../Network.pb -r "$(PUREBASIC_HOME)/residents/network.res" -ir network.res
	cd gtk2/gtk/; pbcompiler -q PureBasic.pb -r "$(PUREBASIC_HOME)/residents/gtk.res" -ir gtk.res
	cd SDL/; pbcompiler -q PB_SDL.pb -r "$(PUREBASIC_HOME)/residents/sdl.res" -ir sdl.res

# GTK4 subsystem: built by AutomaticBuild with the GTK4 libraries (skipped on distributions without GTK 4.12+)
resident_gtk4:
	pbcompiler -q PureBasic.pb -r "$(PUREBASIC_HOME)/subsystems/gtk4/residents/purebasic.res" -ir purebasic.res -s gtk4
