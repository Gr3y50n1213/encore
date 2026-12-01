# CI only: the release app remembers its window. Starts it, sizes it, closes it as the
# close button does, starts it again and reads the size. Also keeps one picture of the
# screen.
param([Parameter(Mandatory)] [string] $App, [string] $Shots = '')
$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Win {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
  [StructLayout(LayoutKind.Sequential)] public struct Point { public int X, Y; }
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr window, ref Point point);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr window, out Rect rect);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@

# Numbers about the release app on the CI computer, printed and kept with the pictures.
function Add-Metric([string] $line) {
  Write-Host "PERF $line"
  if ($Shots) {
    New-Item -ItemType Directory -Force $Shots | Out-Null
    Add-Content -Path (Join-Path $Shots 'windows-metrics.txt') -Value $line
  }
}

# The window shows with the first frame, so its handle times the start.
function Start-App {
  $watch = [System.Diagnostics.Stopwatch]::StartNew()
  $process = Start-Process -FilePath $App -PassThru
  while ($watch.Elapsed.TotalSeconds -lt 60) {
    Start-Sleep -Milliseconds 50
    $process.Refresh()
    if ($process.HasExited) { throw "The app ended with code $($process.ExitCode)" }
    if ($process.MainWindowHandle -ne [IntPtr]::Zero) {
      Add-Metric "start to first frame: $([int] $watch.Elapsed.TotalMilliseconds) ms"
      Start-Sleep -Seconds 4
      $process.Refresh()
      return $process
    }
  }
  throw 'The app showed no window'
}

# Processor time the app uses in 10 s, as a share of one core.
function Measure-Processor($process, [string] $what) {
  $process.Refresh()
  $before = $process.TotalProcessorTime.TotalMilliseconds
  Start-Sleep -Seconds 10
  $process.Refresh()
  $used = $process.TotalProcessorTime.TotalMilliseconds - $before
  Add-Metric ("{0}: {1:N1} % of one core, {2:N0} MB working set" -f $what, ($used / 100), ($process.WorkingSet64 / 1MB))
}

function Stop-App($process) {
  # WM_CLOSE
  $null = [Win]::PostMessage($process.MainWindowHandle, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
  if (-not $process.WaitForExit(20000)) { $process.Kill(); throw 'The app did not close' }
}

$null = [Win]::SetProcessDPIAware()

# What Windows is told is under a point of the app's window (WM_NCHITTEST).
function Get-Hit($window, [double] $x, [double] $y) {
  $point = New-Object Win+Point
  $point.X = [int] $x
  $point.Y = [int] $y
  $null = [Win]::ClientToScreen($window, [ref] $point)
  $where = [IntPtr] (($point.Y -shl 16) -bor ($point.X -band 0xffff))
  return [int] [Win]::SendMessage($window, 0x84, [IntPtr]::Zero, $where)
}

$first = Start-App
$null = [Win]::SetWindowPos($first.MainWindowHandle, [IntPtr]::Zero, 40, 30, 900, 640, 0x4)
Start-Sleep -Seconds 1
if ($Shots) {
  New-Item -ItemType Directory -Force $Shots | Out-Null
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $picture = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
  $graphics = [System.Drawing.Graphics]::FromImage($picture)
  $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
  $picture.Save((Join-Path $Shots 'windows-00-window.png'))
}
Measure-Processor $first 'welcome screen showing'
$null = [Win]::ShowWindow($first.MainWindowHandle, 6)
Start-Sleep -Seconds 2
Measure-Processor $first 'minimized'
$null = [Win]::ShowWindow($first.MainWindowHandle, 9)
Start-Sleep -Seconds 1
Stop-App $first

$second = Start-App
$rect = New-Object Win+Rect
$null = [Win]::GetWindowRect($second.MainWindowHandle, [ref] $rect)
$handle = $second.MainWindowHandle

# The app's own title bar: no strip of the system's above the page, the maximise
# button known to Windows (for Snap Layouts), and the top edge still resizes.
$origin = New-Object Win+Point
$null = [Win]::ClientToScreen($handle, [ref] $origin)
if ($origin.Y -ne $rect.Top) { throw "The page starts $($origin.Y - $rect.Top) px under the window's top" }
$client = New-Object Win+Rect
$null = [Win]::GetClientRect($handle, [ref] $client)
$scale = [Win]::GetDpiForWindow($handle) / 96.0
$hits = @(
  @{ What = 'the maximise button'; Want = 9; Got = Get-Hit $handle ($client.Right - 69 * $scale) (24 * $scale) },
  @{ What = 'the close button'; Want = 1; Got = Get-Hit $handle ($client.Right - 23 * $scale) (24 * $scale) },
  @{ What = 'the title bar'; Want = 1; Got = Get-Hit $handle (200 * $scale) (24 * $scale) },
  @{ What = 'the top edge'; Want = 12; Got = Get-Hit $handle (200 * $scale) 1 }
)
foreach ($hit in $hits) {
  "Hit test at $($hit.What): $($hit.Got)"
  if ($hit.Got -ne $hit.Want) { throw "At $($hit.What) Windows is told $($hit.Got), not $($hit.Want)" }
}

# A second start hands over to the first and ends.
$again = Start-Process -FilePath $App -PassThru
if (-not $again.WaitForExit(15000)) { $again.Kill(); $second.Kill(); throw 'A second copy of the app stayed open' }
$second.Refresh()
if ($second.HasExited) { throw 'The first copy ended when a second one started' }
"Second copy ended with code $($again.ExitCode); the first runs on"
Stop-App $second
$width = $rect.Right - $rect.Left
$height = $rect.Bottom - $rect.Top
"Second start: ${width}x${height} at $($rect.Left),$($rect.Top)"
if ($width -ne 900 -or $height -ne 640 -or $rect.Left -ne 40 -or $rect.Top -ne 30) {
  throw 'The window was not where it was left'
}
