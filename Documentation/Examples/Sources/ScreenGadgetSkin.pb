; ------------------------------------------------------------
;
;   PureBasic - ScreenGadgetSkin - ScreenVirtualSize
;
;    (c) Fantaisie Software
;
; ------------------------------------------------------------


InitSprite():InitKeyboard():InitMouse()

ExamineDesktops():dx=DesktopWidth(0)*0.8:dy=DesktopHeight(0)*0.8
OpenWindow(0, 0, 0, DesktopUnscaledX(dx),DesktopUnscaledY(dy), "[Escape] to quit", #PB_Window_BorderLess | #PB_Window_ScreenCentered)
OpenWindowedScreen(WindowID(0), 0, 0, dx, dy)
InitScreenGadgets()

UseJPEGImageDecoder()
LoadSprite(0,#PB_Compiler_Home + "examples/3d/Data/Textures/MRAMOR6X6.jpg",#PB_Sprite_AlphaBlending)
ZoomSprite(0,ScreenWidth()+200,ScreenWidth()+200)

Procedure frame(image,color1,color2)
  CreateImage(image,32,32,32,0)
  StartDrawing(ImageOutput(image))
  DrawingMode(#PB_2DDrawing_AllChannels|#PB_2DDrawing_Gradient)
  GradientColor(0,color1)
  GradientColor(1,color2)
  LinearGradient(0,0,0,32)
  Circle(16,16,16)
  StopDrawing()
  ProcedureReturn image
EndProcedure

ScreenGadgetSkin(#PB_ScreenGadget_FrameWindow,frame(0,$dd884488,$dd222222))
ScreenGadgetSkin(#PB_ScreenGadget_FrameRaised,frame(1,$cc88cc88,$cc004400))
ScreenGadgetSkin(#PB_ScreenGadget_FrameSunken,frame(2,$cc004400,$cc88cc88))
ScreenGadgetsOption(#PB_ScreenGadgetsOption_TitleBackColor,$440000ff)

fontratio.f=ScreenVirtualSize(2000,500)
SetScreenGadgetFont(#PB_Default,LoadFont(0,"Arial",24*fontratio))

For i=1 To 4
  OpenScreenWindow(i,100*i ,60*i ,500,200,"Window "+i,0):ScreenWindowAnimation(i,3,500+i*200,0,0,1,1,-90)
  ButtonScreenGadget(0+i,80, 50,340,50,"Button 1",0)
  ButtonScreenGadget(4+i,80,120,340,50,"Button 2",0)
Next

Repeat
  While WindowEvent():Wend
  ExamineMouse()
  ExamineKeyboard()
  
  ;back
  anglei.f+0.01
  color=RGB((Sin(anglei)+1)/2*255,(Sin(anglei+2)+1)/2*255,(Sin(anglei+4)+1)/2*255)
  ClearScreen(color)
  DisplayTransparentSprite(0,(Cos(anglei)-1)*100,(Sin(anglei*1.2)-1)*100,128)
  
  RenderScreenGadgets()
  FlipBuffers()
Until KeyboardReleased(#PB_Key_Escape) Or MouseButton(3)

; IDE Options = PureBasic 6.50 beta 7 (Windows - x64)
; CursorPosition = 34
; FirstLine = 7
; Folding = -
; EnableXP
; DPIAware