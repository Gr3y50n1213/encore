' Encore for Roku. The phone starts the channel with
'   POST http://<roku>:8060/launch/dev?url=<relay address>&title=..&artist=..&album=..&art=..&pos=<ms>
' and drives it with
'   POST http://<roku>:8060/input?action=play|pause|stop|seek&pos=<ms>   or a new url=...
' Optional with a song: ms (its length), info (its lyrics and the queue, as JSON) and
' ctl (where the channel asks the phone for the next or previous song) and own
' ("<server>:<item>", which a TV signed in to that server plays itself); paused=1 makes
' the song ready at pos without playing it.
' action=attach&ctl=.. takes control of what the TV plays; action=free leaves it
' playing; action=sleep opens Sleep mode.
' The phone reads the playing state back with GET /query/media-player (Roku's own report).
' From a phone, addresses come only from its relay: a per-session pass that can only
' play the queue it was made for (ADR android-0007). Signed in on its own, the channel
' keeps the server's address, its own sign-in and the settings (ADR android-0010).

sub Main(args as Dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)

    ' What the channel keeps (the server, its sign-in, the settings): read here, on the
    ' main thread, and written back here whenever the screens change it.
    registry = CreateObject("roRegistrySection", "encore")
    shared = screen.GetGlobalNode()
    shared.AddFields({ kept: Load(registry) })
    shared.ObserveField("kept", port)

    scene = screen.CreateScene("MainScene")
    screen.Show()

    input = CreateObject("roInput")
    input.SetMessagePort(port)

    if args <> invalid then scene.command = Command(args)
    ' Opened by hand (no song from a phone): the channel decides where to start.
    scene.opening = true

    while true
        msg = wait(0, port)
        t = type(msg)
        if t = "roSGScreenEvent"
            if msg.IsScreenClosed() then return
        else if t = "roInputEvent"
            if msg.IsInput() then scene.command = Command(msg.GetInfo())
        else if t = "roSGNodeEvent"
            if msg.GetField() = "kept" then Store(registry, msg.GetData())
        end if
    end while
end sub

function Load(registry as Object) as Object
    kept = {}
    for each key in registry.GetKeyList()
        kept[LCase(key)] = registry.Read(key)
    end for
    ' A name for this TV on the server's Devices page: random, nothing personal.
    if not kept.DoesExist("device") then
        info = CreateObject("roDeviceInfo")
        kept["device"] = "encore-roku-" + info.GetRandomUUID()
        Store(registry, kept)
    end if
    return kept
end function

sub Store(registry as Object, kept as Object)
    for each key in registry.GetKeyList()
        if not kept.DoesExist(key) then registry.Delete(key)
    end for
    for each key in kept
        registry.Write(LCase(key), kept[key])
    end for
    registry.Flush()
end sub

' Only the fields the phone sends, as plain strings; anything else is dropped.
function Command(a as Object) as Object
    c = {}
    for each k in ["url", "title", "artist", "album", "art", "pos", "action", "from", "ms", "info", "ctl", "own", "paused"]
        if a.DoesExist(k) and a[k] <> invalid then c[k] = a[k].ToStr()
    end for
    return c
end function
