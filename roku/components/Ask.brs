' Asks the server from a screen: `callback` gets the task's result event. Include
' Server.brs as well.

sub Ask(path as String, callback as String, tag = "" as String, method = "GET" as String, body = "" as String, server = "" as String)
    task = CreateObject("roSGNode", "Api")
    task.server = server
    task.path = path
    task.tag = tag
    task.method = method
    task.body = body
    task.ObserveField("result", callback)
    ' A task is kept while it runs.
    if m.asked = invalid then m.asked = []
    m.asked.Push(task)
    if m.asked.Count() > 12 then m.asked.Shift()
    task.control = "RUN"
end sub

function Me() as String
    return "userId=" + Escaped(Saved("user"))
end function
