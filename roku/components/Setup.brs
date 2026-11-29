sub init()
    for each id in ["found", "typing", "foundNote", "serverName", "how", "code", "typed", "keyboard", "address", "again", "phone", "poll"]
        m[id + "Node"] = m.top.FindNode(id)
    end for
    m.pollNode.ObserveField("fire", "onPoll")
    m.keyboardNode.ObserveField("text", "onTyped")
    m.keyboardNode.ObserveField("action", "onKeyboard")
    m.top.ObserveField("focusedChild", "Ring")
    m.choices = ["address", "again", "phone"]
    m.choice = 0
    m.server = ""
    m.secret = ""
end sub

sub onActive()
    if m.top.active then
        Search()
    else
        m.pollNode.control = "stop"
        m.secret = ""
    end if
end sub

sub Search()
    m.pollNode.control = "stop"
    m.secret = ""
    m.foundNode.visible = true
    m.typingNode.visible = false
    m.foundNoteNode.text = "Looking for your music server…"
    m.serverNameNode.text = ""
    m.howNode.text = ""
    m.codeNode.text = ""
    m.finder = CreateObject("roSGNode", "Discover")
    m.finder.ObserveField("done", "onFound")
    m.finder.control = "RUN"
end sub

sub onFound()
    found = m.finder.found
    count = 0
    if found <> invalid then count = found.Count()
    if count = 0 then
        m.foundNoteNode.text = "No music server answered"
        m.howNode.text = "Check that Jellyfin is running and on the same network as this TV, then search again or type its address."
        return
    end if
    m.name = found[0].name
    StartCode(found[0].address)
end sub

' Asks the server for a code to approve on another device.
sub StartCode(address as String)
    m.server = address
    m.foundNode.visible = true
    m.typingNode.visible = false
    m.foundNoteNode.text = "Found on your network"
    m.serverNameNode.text = m.name
    m.howNode.text = "Asking for a code…"
    m.codeNode.text = ""
    Forget(["token"])
    Ask("/QuickConnect/Initiate", "onCode", "", "POST", "", m.server)
end sub

sub onCode(event as Object)
    result = event.GetData()
    if not result.ok or result.data = invalid then
        m.howNode.text = "This server didn't give a code. Check that Quick Connect is turned on in Jellyfin."
        ' No reply at all has no status (a Roku gives zero or less).
        if result.code <= 0 then
            m.foundNoteNode.text = "No answer"
            m.howNode.text = "Nothing answered at that address. Check that Jellyfin is running, then search again or type the address."
        end if
        return
    end if
    m.secret = result.data.Secret
    code = result.data.Code
    m.howNode.text = "On your phone, open Encore, then Settings, Servers, Sign in a TV (or Quick Connect in Jellyfin), and enter this code:"
    spaced = code
    if Len(code) = 6 then spaced = Left(code, 3) + " " + Right(code, 3)
    m.codeNode.text = spaced
    m.pollNode.control = "start"
end sub

sub onPoll()
    if m.secret = "" then return
    Ask("/QuickConnect/Connect?secret=" + Escaped(m.secret), "onApproved", "", "GET", "", m.server)
end sub

sub onApproved(event as Object)
    result = event.GetData()
    if m.secret = "" then return
    if result.code = 404 then
        ' The code ran out: a new one.
        m.pollNode.control = "stop"
        StartCode(m.server)
        return
    end if
    if not result.ok or result.data = invalid then return
    if not result.data.Authenticated then return
    m.pollNode.control = "stop"
    body = FormatJson({ Secret: m.secret })
    m.secret = ""
    Ask("/Users/AuthenticateWithQuickConnect", "onSession", "", "POST", body, m.server)
end sub

sub onSession(event as Object)
    result = event.GetData()
    if not result.ok or result.data = invalid then
        m.howNode.text = "Signing in didn't work. Search again."
        return
    end if
    Keep("server", m.server)
    Keep("servername", m.name)
    Keep("token", result.data.AccessToken)
    Keep("user", result.data.User.Id)
    Keep("username", result.data.User.Name)
    Keep("serverid", Field(result.data, "ServerId"))
    m.top.action = "signedin"
end sub

sub TypeAddress()
    m.pollNode.control = "stop"
    m.secret = ""
    m.foundNode.visible = false
    m.typingNode.visible = true
    m.keyboardNode.SetFocus(true)
    Ring()
end sub

sub onTyped()
    m.typedNode.text = m.keyboardNode.text
end sub

sub onKeyboard()
    a = m.keyboardNode.action
    if a = "done" then
        address = m.keyboardNode.text.Trim()
        if address = "" then return
        if Instr(1, address, "://") = 0 then address = "http://" + address
        if Right(address, 1) = "/" then address = Left(address, Len(address) - 1)
        m.name = "Your server"
        FromKeyboard()
        StartCode(address)
    else if a = "right" then
        FromKeyboard()
    end if
end sub

' The remote goes back to the buttons: the keyboard lets go of it first.
sub FromKeyboard()
    m.keyboardNode.SetFocus(false)
    m.top.SetFocus(true)
    Ring()
end sub

sub Ring()
    mine = m.top.HasFocus()
    for i = 0 to m.choices.Count() - 1
        m[m.choices[i] + "Node"].focused = mine and i = m.choice
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    if m.keyboardNode.IsInFocusChain() then
        if key = "back" then
            FromKeyboard()
            Search()
            return true
        end if
        return false
    end if
    if key = "up" and m.choice > 0 then
        m.choice = m.choice - 1
    else if key = "down" and m.choice < 2 then
        m.choice = m.choice + 1
    else if key = "left" and m.typingNode.visible then
        m.keyboardNode.SetFocus(true)
    else if key = "OK" then
        chosen = m.choices[m.choice]
        if chosen = "address" then
            TypeAddress()
        else if chosen = "again" then
            Search()
        else
            m.top.action = "phoneonly"
        end if
    else
        return false
    end if
    Ring()
    return true
end function
