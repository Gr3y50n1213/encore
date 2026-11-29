sub init()
    m.top.functionName = "cutCorners"
end sub

sub cutCorners()
    if m.top.stale <> invalid then
        for each old in m.top.stale
            DeleteFile(old)
        end for
    end if
    source = m.top.source
    result = { source: source, path: "" }
    ' Drawn half as large again as it is shown, so the TV's own scaling smooths the edge.
    side = 720
    radius = 82
    request = CreateObject("roUrlTransfer")
    request.SetCertificatesFile("common:/certs/ca-bundle.crt")
    request.SetUrl(source)
    info = CreateObject("roDeviceInfo")
    stamp = info.GetRandomUUID()
    got = "tmp:/art-" + stamp
    if request.GetToFile(got) = 200 then
        picture = CreateObject("roBitmap", got)
        canvas = CreateObject("roBitmap", { width: side, height: side, AlphaEnable: false })
        if picture <> invalid and canvas <> invalid then
            wide = picture.GetWidth()
            tall = picture.GetHeight()
            short = wide
            if tall < short then short = tall
            if short > 0 then
                grow = side / short
                canvas.DrawScaledObject(Int((side - wide * grow) / 2), Int((side - tall * grow) / 2), grow, grow, picture)
                ' Outside each corner's circle, nothing: written as it is, not blended.
                for y = 0 to radius - 1
                    dy = radius - y - 0.5
                    cut = Int(radius - Sqr(radius * radius - dy * dy) + 0.5)
                    if cut > 0 then
                        canvas.DrawRect(0, y, cut, 1, &h00000000)
                        canvas.DrawRect(side - cut, y, cut, 1, &h00000000)
                        canvas.DrawRect(0, side - 1 - y, cut, 1, &h00000000)
                        canvas.DrawRect(side - cut, side - 1 - y, cut, 1, &h00000000)
                    end if
                end for
                canvas.Finish()
                png = canvas.GetPng(0, 0, side, side)
                path = "tmp:/round-" + stamp + ".png"
                if png <> invalid then
                    if png.WriteFile(path) then result.path = path
                end if
            end if
        end if
        DeleteFile(got)
    end if
    m.top.result = result
end sub
