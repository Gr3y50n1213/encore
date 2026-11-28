sub init()
    m.top.functionName = "fetch"
end sub

sub fetch()
    request = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    request.SetMessagePort(port)
    request.SetUrl(m.top.url)
    result = { ok: false, data: invalid, url: m.top.url }
    if request.AsyncGetToString() then
        reply = wait(8000, port)
        if type(reply) = "roUrlEvent" then
            code = reply.GetResponseCode()
            result.ok = code >= 200 and code < 300
            body = reply.GetString()
            if result.ok and body <> "" then result.data = ParseJson(body)
        else
            request.AsyncCancel()
        end if
    end if
    m.top.result = result
end sub
