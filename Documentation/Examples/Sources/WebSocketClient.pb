;
; ------------------------------------------------------------
;
;   PureBasic - WebSocket (Client) example file
;
;    (c) Fantaisie Software
;
; ------------------------------------------------------------
;
; Note: run the WebSocketServer.pb file before this one
;

#WebSocket = 0
#Window    = 0
#Messages  = 0
#Input     = 1
#Send      = 2

If OpenWebSocket(#WebSocket, "ws://127.0.0.1:8080/")

  OpenWindow(#Window, 100, 100, 400, 300, "WebSocket client", #PB_Window_SystemMenu | #PB_Window_ScreenCentered)
  ListViewGadget(#Messages, 10, 10, 380, 240)
  StringGadget(#Input, 10, 260, 280, 30, "Hello !")
  ButtonGadget(#Send, 300, 260, 90, 30, "Send")
  AddWindowTimer(#Window, 0, 50)

  Repeat

    Select WaitWindowEvent()

      Case #PB_Event_Gadget
        If EventGadget() = #Send
          SendWebSocketString(#WebSocket, GetGadgetText(#Input))
        EndIf

      Case #PB_Event_Timer
        ; Handle all the pending WebSocket events
        Repeat
          Event = WebSocketEvent(#WebSocket)

          Select Event
            Case #PB_WebSocketEvent_String
              AddGadgetItem(#Messages, -1, EventWebSocketString())

            Case #PB_WebSocketEvent_Disconnect
              AddGadgetItem(#Messages, -1, "Disconnected from the server")
              DisableGadget(#Send, #True)
              RemoveWindowTimer(#Window, 0)
              Break
          EndSelect
        Until Event = #PB_WebSocketEvent_None

      Case #PB_Event_CloseWindow
        Quit = #True

    EndSelect

  Until Quit

  CloseWebSocket(#WebSocket)
Else
  MessageRequester("Error", "Can't connect to the server.")
EndIf
