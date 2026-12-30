;
; ------------------------------------------------------------
;
;   PureBasic - WebSocket (Server) example file
;
;    (c) Fantaisie Software
;
; ------------------------------------------------------------
;
; Note: run the WebSocketClient.pb file to send some messages to this server
;

#Server = 0
Port = 8080

NewMap Clients()

If CreateWebSocketServer(#Server, Port, #PB_WebSocket_IPv4, "127.0.0.1")

  Debug "Server created (port " + Port + ")"

  Repeat

    Select WebSocketServerEvent(#Server, 100)

      Case #PB_WebSocketEvent_Connect
        Clients(Str(EventWebSocket())) = EventWebSocket()
        Debug "New client from " + WebSocketInfo(EventWebSocket(), #PB_WebSocket_IP)

      Case #PB_WebSocketEvent_String
        Message$ = EventWebSocketString()
        Debug "Received: " + Message$

        If Message$ = "quit"
          Quit = #True
        Else
          ; Send the message to all the connected clients
          ForEach Clients()
            SendWebSocketString(Clients(), Message$)
          Next
        EndIf

      Case #PB_WebSocketEvent_Disconnect
        DeleteMapElement(Clients(), Str(EventWebSocket()))
        Debug "A client has closed the connection (code " + EventWebSocketCloseCode() + ")"

    EndSelect

  Until Quit

  CloseWebSocketServer(#Server)
Else
  MessageRequester("Error", "Can't create the server (port in use ?).")
EndIf
