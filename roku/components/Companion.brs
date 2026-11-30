sub init()
    m.top.functionName = "work"
end sub

' One job with the companion server. Access keys last an hour; a new one is fetched with
' the refresh key, which the server replaces each time.
sub work()
    job = m.top.request
    result = { ok: false, code: 0, data: invalid, access: job.access, refresh: "", url: job.url, device: "", signedOut: false }
    if job.kind = "check" then
        ' What is at a typed address: no key goes with the question.
        reply = Exchange(job.url, "GET", job.path, "", "")
        result.code = reply.code
        result.ok = reply.ok
        result.data = reply.data
    else if job.kind = "connect" then
        ' An announced https address first, then the one that answered.
        for each url in job.urls
            reply = Exchange(url, "POST", job.path, job.body, "")
            result.code = reply.code
            if reply.ok and reply.data <> invalid then
                result.ok = true
                result.url = url
                result.access = Text(reply.data, "access_token")
                result.refresh = Text(reply.data, "refresh_token")
                result.device = Text(reply.data, "device_id")
            end if
            if reply.code > 0 then exit for
        end for
    else
        key = job.refresh
        fresh = false
        if result.access = "" then
            fresh = Renew(job.url, key, result)
            if not fresh then
                m.top.result = result
                return
            end if
        end if
        ' Leaving: what waits goes first.
        method = job.method
        body = job.body
        if job.kind = "leave" then
            if body <> "" then Exchange(job.url, "POST", "/tv/plays", body, result.access)
            body = ""
        end if
        reply = Exchange(job.url, method, job.path, body, result.access)
        if reply.code = 401 and not fresh then
            if result.refresh <> "" then key = result.refresh
            if not Renew(job.url, key, result) then
                m.top.result = result
                return
            end if
            reply = Exchange(job.url, method, job.path, body, result.access)
        end if
        result.code = reply.code
        result.ok = reply.ok
        result.data = reply.data
        if reply.code = 401 then result.signedOut = true
    end if
    m.top.result = result
end sub

function Renew(url as String, key as String, result as Object) as Boolean
    reply = Exchange(url, "POST", "/auth/refresh", FormatJson({ "refresh_token": key }), "")
    result.code = reply.code
    result.access = ""
    if reply.code = 401 then result.signedOut = true
    if not reply.ok or reply.data = invalid then return false
    result.access = Text(reply.data, "access_token")
    result.refresh = Text(reply.data, "refresh_token")
    return result.access <> ""
end function

function Text(data as Object, key as String) as String
    if data = invalid then return ""
    if not data.DoesExist(key) then return ""
    if data[key] = invalid then return ""
    return data[key].ToStr()
end function

function Exchange(base as String, method as String, path as String, body as String, access as String) as Object
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.SetUrl(base + path)
    transfer.AddHeader("Accept", "application/json")
    if access <> "" then transfer.AddHeader("Authorization", "Bearer " + access)
    transfer.RetainBodyOnError(true)
    answer = { ok: false, code: 0, data: invalid }
    sent = false
    if method = "GET" then
        sent = transfer.AsyncGetToString()
    else
        transfer.AddHeader("Content-Type", "application/json")
        transfer.SetRequest(method)
        sent = transfer.AsyncPostFromString(body)
    end if
    if sent then
        reply = wait(15000, port)
        if type(reply) = "roUrlEvent" then
            answer.code = reply.GetResponseCode()
            answer.ok = answer.code >= 200 and answer.code < 300
            said = reply.GetString()
            if answer.ok and said <> "" then answer.data = ParseJson(said)
        else
            transfer.AsyncCancel()
        end if
    end if
    return answer
end function
