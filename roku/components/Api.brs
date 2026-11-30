sub init()
    m.top.functionName = "request"
end sub

sub request()
    server = m.top.server
    if server = "" then server = Saved("server")
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.SetUrl(server + m.top.path)
    transfer.AddHeader("Authorization", AuthHeader())
    transfer.AddHeader("Accept", "application/json")
    transfer.RetainBodyOnError(true)
    result = { ok: false, code: 0, data: invalid, tag: m.top.tag }
    sent = false
    if m.top.method = "GET" then
        sent = transfer.AsyncGetToString()
    else
        transfer.AddHeader("Content-Type", "application/json")
        transfer.SetRequest(m.top.method)
        sent = transfer.AsyncPostFromString(m.top.body)
    end if
    if sent then
        reply = wait(15000, port)
        if type(reply) = "roUrlEvent" then
            result.code = reply.GetResponseCode()
            result.ok = result.code >= 200 and result.code < 300
            text = reply.GetString()
            if result.ok and text <> "" then result.data = ParseJson(text)
        else
            transfer.AsyncCancel()
        end if
    end if
    m.top.result = result
end sub
