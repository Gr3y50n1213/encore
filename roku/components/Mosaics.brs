sub init()
    m.top.functionName = "collect"
end sub

' One playlist after another, so a long list of them doesn't flood the server.
sub collect()
    for each id in m.top.ids
        request = CreateObject("roUrlTransfer")
        request.SetCertificatesFile("common:/certs/ca-bundle.crt")
        request.SetUrl(Saved("server") + "/Playlists/" + id + "/Items?userId=" + Escaped(Saved("user")) + "&Limit=1000")
        request.AddHeader("Authorization", AuthHeader())
        request.AddHeader("Accept", "application/json")
        text = request.GetToString()
        if text <> "" then
            songs = TilesIn(ParseJson(text))
            m.top.found = { id: id, covers: CoversOf(songs) }
        end if
    end for
end sub
