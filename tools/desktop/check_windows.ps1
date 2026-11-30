# CI only: the packages work. Runs the portable zip's app; installs silently, checks the
# Start menu shortcut and its AppUserModelID, starts the installed app, installs again
# over it, uninstalls, and checks that the app is gone and the data is still there.
#   check_windows.ps1 -Out <folder with the two files> -Work <scratch folder> [-Arch x64|arm64]
param([Parameter(Mandatory)] [string] $Out, [Parameter(Mandatory)] [string] $Work,
  [ValidateSet('x64', 'arm64')] [string] $Arch = 'x64')
$ErrorActionPreference = 'Stop'

$version = (& bash (Join-Path $PSScriptRoot 'version.sh').Replace('\', '/')).Trim()
$setup = (Resolve-Path (Join-Path $Out "encore-desktop-$version-windows-$Arch-setup.exe")).Path
$zip = (Resolve-Path (Join-Path $Out "encore-desktop-$version-windows-$Arch.zip")).Path
New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$dir = Join-Path $env:LOCALAPPDATA 'Programs\Encore'
$exe = Join-Path $dir 'encore.exe'
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Encore.lnk'
$data = Join-Path $env:APPDATA 'Encore'
$entry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{7C1F3E52-8A4B-4D6E-9B2A-5E0C4F1D8A37}_is1'

function Test-App([string] $path) {
  $process = Start-Process -FilePath $path -PassThru
  for ($i = 0; $i -lt 120; $i++) {
    Start-Sleep -Milliseconds 500
    $process.Refresh()
    if ($process.HasExited) { throw "The app ended with code $($process.ExitCode)" }
    if ($process.MainWindowHandle -ne [IntPtr]::Zero) { break }
  }
  if ($process.MainWindowHandle -eq [IntPtr]::Zero) { $process.Kill(); throw 'The app showed no window' }
  # Long enough for the core to open its data folder; it must still be running.
  Start-Sleep -Seconds 6
  $process.Refresh()
  if ($process.HasExited) { throw "The app ended with code $($process.ExitCode)" }
  $null = $process.CloseMainWindow()
  if (-not $process.WaitForExit(20000)) { $process.Kill(); throw 'The app did not close' }
  "Started and closed: $path"
}

function Invoke-Silently([string] $path, [string] $log) {
  $run = Start-Process -FilePath $path -PassThru -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=`"$log`""
  if (-not $run.WaitForExit(180000)) { $run.Kill(); throw "$path did not finish" }
  if ($run.ExitCode -ne 0) {
    if (Test-Path $log) { Get-Content $log -Tail 30 }
    throw "$path ended with $($run.ExitCode)"
  }
}

$portable = Join-Path $Work 'portable'
& 7z x -bso0 -bsp0 "-o$portable" $zip
if ($LASTEXITCODE -ne 0) { throw '7z failed' }
Test-App (Join-Path $portable 'Encore\encore.exe')

if (Test-Path $dir) { throw "$dir is there before the install" }
Invoke-Silently $setup (Join-Path $Work 'install.log')
foreach ($path in $exe, (Join-Path $dir 'LICENSE.txt'), $shortcut) {
  if (-not (Test-Path $path)) { throw "$path is missing after the install" }
}
$folder = (New-Object -ComObject Shell.Application).Namespace((Split-Path $shortcut))
$id = $folder.ParseName((Split-Path $shortcut -Leaf)).ExtendedProperty('System.AppUserModel.ID')
if ($id -ne 'uk.gcartee.encore') { throw "The shortcut's AppUserModelID is '$id'" }
$shown = (Get-ItemProperty -LiteralPath $entry).DisplayVersion
if ($shown -ne $version) { throw "Installed apps shows version '$shown', not $version" }
$file = (Get-Item $exe).VersionInfo.ProductVersion
if (-not $file.StartsWith($version)) { throw "encore.exe says version '$file', not $version" }
Test-App $exe

# The same installer over itself, as an update goes.
Invoke-Silently $setup (Join-Path $Work 'update.log')
Test-App $exe

if (-not (Test-Path $data)) { throw "The app made no data folder at $data" }
$mark = Join-Path $data 'kept-by-uninstall'
Set-Content -Path $mark -Value 'ci'
Invoke-Silently (Join-Path $dir 'unins000.exe') (Join-Path $Work 'uninstall.log')
# The uninstaller finishes from a copy of itself: wait for it.
for ($i = 0; $i -lt 60 -and ((Test-Path $dir) -or (Test-Path -LiteralPath $entry)); $i++) { Start-Sleep -Seconds 1 }
foreach ($path in $dir, $shortcut, $entry) {
  if (Test-Path -LiteralPath $path) { throw "$path is still there after the uninstall" }
}
if (-not (Test-Path $mark)) { throw 'The uninstall removed the data folder' }
'Installed, updated and uninstalled; the data folder was left alone.'
