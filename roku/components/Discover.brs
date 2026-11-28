sub init()
    m.top.functionName = "search"
end sub

' Asks the whole network first; some routers don't pass that on, so then each address
' of this network is asked in turn, as the phone does for TVs (ADR android-0007).
sub search()
    port = CreateObject("roMessagePort")
    socket = CreateObject("roDatagramSocket")
    socket.SetMessagePort(port)
    socket.SetBroadcast(true)
    socket.NotifyReadable(true)
    found = []
    Send(socket, "255.255.255.255")
    Listen(socket, port, found, 2500)
    if found.Count() = 0 then
        info = CreateObject("roDeviceInfo")
        for each key in info.GetIPAddrs()
            own = info.GetIPAddrs()[key]
            parts = own.Split(".")
            if parts.Count() = 4 then
                for host = 1 to 254
                    address = parts[0] + "." + parts[1] + "." + parts[2] + "." + host.ToStr()
                    if address <> own then Send(socket, address)
                end for
            end if
        end for
        Listen(socket, port, found, 3000)
    end if
    socket.Close()
    m.top.found = found
    m.top.done = true
end sub

sub Send(socket as Object, host as String)
    address = CreateObject("roSocketAddress")
    address.SetAddress(host + ":7359")
    socket.SetSendToAddress(address)
    socket.SendStr("who is JellyfinServer?")
end sub

sub Listen(socket as Object, port as Object, found as Object, forMs as Integer)
    clock = CreateObject("roTimespan")
    while clock.TotalMilliseconds() < forMs
        event = wait(250, port)
        if type(event) = "roSocketEvent" then
            while socket.IsReadable()
                text = socket.ReceiveStr(2048)
                if text = "" then exit while
                reply = ParseJson(text)
                if reply <> invalid then
                    if reply.DoesExist("Address") and reply.DoesExist("Name") then
                        known = false
                        for each server in found
                            if server.address = reply.Address then known = true
                        end for
                        if not known then found.Push({ name: reply.Name, address: reply.Address })
                    end if
                end if
            end while
            if found.Count() > 0 then return
        end if
    end while
end sub
