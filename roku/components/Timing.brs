' The time on screen, part of MainScene. The player reports its position now and then
' (and can report an old one just after a change); between reports the time runs on by a
' stopwatch, so the bar and the lyrics move exactly with the music.

sub StartTiming()
    ' The last position known for certain.
    m.reported = 0.0
    ' Position minus the stopwatch while playing; invalid until known.
    m.offset = invalid
    m.watch = CreateObject("roTimespan")
    m.length = 0.0
    ' A new song not playing yet: what the player reports is still about the one before.
    m.fresh = false
    m.seekTarget = -1.0
    m.seekWatch = CreateObject("roTimespan")
    m.wasPlaying = false
end sub

function Stopwatch() as Float
    return m.watch.TotalMilliseconds() / 1000
end function

' Where the music is now.
function Playhead() as Float
    if not m.wasPlaying or m.fresh then return m.reported
    return Runon()
end function

function Runon() as Float
    if m.offset = invalid then return m.reported
    t = Stopwatch() + m.offset
    ' Never far past the last report: the player may have stalled.
    if t > m.reported + 1.5 then t = m.reported + 1.5
    if m.length > 0 and t > m.length then t = m.length
    if t < 0 then t = 0
    return t
end function

' The position is `at`, now.
sub Anchor(at as Float)
    m.reported = at
    m.offset = at - Stopwatch()
end sub

' A new song, starting `from` seconds in.
sub NewTiming(from as Float, known as Float)
    m.fresh = true
    m.wasPlaying = false
    m.reported = from
    m.offset = invalid
    m.seekTarget = -1.0
    ' The length the sender knows, until the player says its own.
    m.length = known
end sub

' The player started or stopped moving.
sub TimingState(playing as Boolean)
    if playing = m.wasPlaying then return
    if playing then
        m.fresh = false
        Anchor(m.reported)
        if m.seekTarget >= 0 then m.seekWatch.Mark()
    else if not m.fresh then
        m.reported = Runon()
    end if
    m.wasPlaying = playing
end sub

sub Seek(at as Float)
    ' Not started yet: it will start from here.
    if m.ready then
        m.startAt = at
    else
        m.playerNode.seek = at
        m.seekTarget = at
        m.seekWatch.Mark()
    end if
    Anchor(at)
    ShowTime(at)
end sub

sub onPosition()
    if m.fresh then
        ' A player that didn't say "playing" afresh shows it by reporting from the start.
        if m.playerNode.state <> "playing" or Abs(m.playerNode.position - m.reported) > 2 then return
        TimingState(true)
        m.beatNode.control = "start"
    end if
    p = m.playerNode.position
    if m.seekTarget >= 0 then
        ' Still from before the seek.
        if Abs(p - m.seekTarget) > 2 and m.seekWatch.TotalMilliseconds() < 2500 then return
        m.seekTarget = -1.0
    end if
    offset = p - Stopwatch()
    ' A report can arrive late or be rounded down, never early: the furthest one is the
    ' truest. A big difference is a jump.
    if m.offset = invalid then
        m.offset = offset
    else if offset > m.offset or Abs(offset - m.offset) > 1.2 then
        m.offset = offset
    end if
    m.reported = p
    ShowTime(Playhead())
end sub

sub onDuration()
    ShowTime(Playhead())
end sub

sub onBeat()
    ShowTime(Playhead())
end sub

sub ShowTime(at as Float)
    ' While rewind or fast forward is held, the bar shows where it will land.
    if m.moved then at = m.target
    length = m.length
    if length <= 0 and not m.fresh then length = m.playerNode.duration
    m.nowPlayingNode.duration = length
    m.nowPlayingNode.position = at
    if m.sleepNode.visible then m.sleepNode.position = at
end sub
