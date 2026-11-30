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
}
'@

function Start-App {
  $process = Start-Process -FilePath $App -PassThru
  for ($i = 0; $i -lt 120; $i++) {
    Start-Sleep -Milliseconds 500
    $process.Refresh()
    if ($process.HasExited) { throw "The app ended with code $($process.ExitCode)" }
    if ($process.MainWindowHandle -ne [IntPtr]::Zero) { Start-Sleep -Seconds 4; $process.Refresh(); return $process }
  }
  throw 'The app showed no window'
}

function Stop-App($process) {
  # WM_CLOSE
  $null = [Win]::PostMessage($process.MainWindowHandle, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
  if (-not $process.WaitForExit(20000)) { $process.Kill(); throw 'The app did not close' }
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
Stop-App $first

$second = Start-App
$rect = New-Object Win+Rect
$null = [Win]::GetWindowRect($second.MainWindowHandle, [ref] $rect)
Stop-App $second
$width = $rect.Right - $rect.Left
$height = $rect.Bottom - $rect.Top
"Second start: ${width}x${height} at $($rect.Left),$($rect.Top)"
if ($width -ne 900 -or $height -ne 640 -or $rect.Left -ne 40 -or $rect.Top -ne 30) {
  throw 'The window was not where it was left'
}
