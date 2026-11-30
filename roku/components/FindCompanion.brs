sub init()
    m.top.functionName = "search"
end sub

' The Encore server's own search (ADR core-0032): UDP 8097, asked of the multicast and
' broadcast addresses and then of each address of this network.
sub search()
    port = CreateObject("roMessagePort")
    socket = CreateObject("roDatagramSocket")
    socket.SetMessagePort(port)
    socket.SetBroadcast(true)
    socket.NotifyReadable(true)
    found = []
    Send(socket, "239.255.255.250")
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
    address.SetAddress(host + ":8097")
    socket.SetSendToAddress(address)
    line = Chr(13) + Chr(10)
    asked = "M-SEARCH * HTTP/1.1" + line + "HOST: 239.255.255.250:8097" + line
    asked = asked + "MAN: " + Chr(34) + "ssdp:discover" + Chr(34) + line + "MX: 1" + line
    socket.SendStr(asked + "ST: urn:encore-music:service:companion:1" + line + line)
end sub

sub Listen(socket as Object, port as Object, found as Object, forMs as Integer)
    clock = CreateObject("roTimespan")
    while clock.TotalMilliseconds() < forMs
        event = wait(250, port)
        if type(event) = "roSocketEvent" then
            while socket.IsReadable()
                said = socket.ReceiveStr(1024)
                if said = "" then exit while
                from = socket.GetReceivedFromAddress()
                if from <> invalid then Take(said, from.GetAddress().Split(":")[0], found)
            end while
            if found.Count() > 0 then return
        end if
    end while
end sub

' An answer: {name, urls}. Only from the home network; an announced address only if https.
sub Take(said as String, host as String, found as Object)
    home = CreateObject("roRegex", "^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.)[0-9.]+$", "")
    if not home.IsMatch(host) or Left(said, 12) <> "HTTP/1.1 200" then return
    headers = {}
    for each line in said.Split(Chr(10))
        at = Instr(1, line, ":")
        if at > 1 then headers[LCase(Left(line, at - 1).Trim())] = Mid(line, at + 1).Trim()
    end for
    if headers["st"] <> "urn:encore-music:service:companion:1" then return
    where = headers["encore-port"]
    if where = invalid then return
    number = Int(Val(where))
    if number <= 0 or number > 65535 then return
    urls = []
    announced = headers["location"]
    if announced <> invalid then
        plain = CreateObject("roRegex", "^https://[^@ ]+$", "")
        if plain.IsMatch(announced) then
            if Right(announced, 1) = "/" then announced = Left(announced, Len(announced) - 1)
            urls.Push(announced)
        end if
    end if
    urls.Push("http://" + host + ":" + number.ToStr())
    name = headers["encore-name"]
    if name = invalid or name = "" then name = "Encore server"
    for each server in found
        if server.urls.Peek() = urls.Peek() then return
    end for
    found.Push({ name: Left(name, 60), urls: urls })
end sub
