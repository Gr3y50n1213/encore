# Packs the Windows app that `flutter build windows --release` made: a portable zip and
# the per-user installer (flutter/windows/installer/encore.iss). CI only: it downloads
# Inno Setup, pinned by version and SHA-256, and installs it into the work folder.
# Every program and library in the build must be for -Arch.
#   package_windows.ps1 -Out <folder for the two files> -Work <scratch folder> [-Arch x64|arm64]
param([Parameter(Mandatory)] [string] $Out, [Parameter(Mandatory)] [string] $Work,
  [ValidateSet('x64', 'arm64')] [string] $Arch = 'x64')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Inno Setup 6.7.4 (https://github.com/jrsoftware/issrc, tag is-6_7_4).
$innoUrl = 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_4/innosetup-6.7.4.exe'
$innoSum = 'a549929319f9120716677c685535ca4671e4b937b5fdc87e2585f32d8eb30e8c'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$version = (& bash (Join-Path $PSScriptRoot 'version.sh').Replace('\', '/')).Trim()
if ($LASTEXITCODE -ne 0 -or -not $version) { throw 'no version' }
$built = Join-Path $root "flutter\build\windows\$Arch\runner\Release"
foreach ($file in 'encore.exe', 'encore_dart.dll', 'flutter_windows.dll', 'vcruntime140.dll') {
  if (-not (Test-Path (Join-Path $built $file))) { throw "$file is not in the build" }
}
# The machine field of each PE header: one file for another processor would stop the app,
# or run it emulated.
$machine = @{ x64 = 0x8664; arm64 = 0xAA64 }[$Arch]
$binaries = @(Get-ChildItem $built -Recurse -File | Where-Object { $_.Extension -in '.exe', '.dll' })
foreach ($binary in $binaries) {
  $bytes = [IO.File]::ReadAllBytes($binary.FullName)
  $found = [BitConverter]::ToUInt16($bytes, [BitConverter]::ToInt32($bytes, 0x3C) + 4)
  if ($found -ne $machine) { throw ('{0} is for machine 0x{1:X4}, not {2}' -f $binary.Name, $found, $Arch) }
}
"$($binaries.Count) programs and libraries, all $Arch"

New-Item -ItemType Directory -Force $Out, $Work | Out-Null
$Out = (Resolve-Path $Out).Path
$Work = (Resolve-Path $Work).Path

# What both files hold: the app and the licences.
$app = Join-Path $Work 'Encore'
if (Test-Path $app) { Remove-Item -Recurse -Force $app }
Copy-Item -Recurse $built $app
Get-ChildItem $app -Recurse -Include *.pdb, *.lib, *.exp | Remove-Item -Force
Copy-Item (Join-Path $root 'LICENSE') (Join-Path $app 'LICENSE.txt')
Copy-Item (Join-Path $root 'flutter\THIRD_PARTY_LICENSES.md') (Join-Path $app 'THIRD-PARTY-LICENSES.md')
Copy-Item (Join-Path $root 'core\THIRD_PARTY_LICENSES.md') (Join-Path $app 'THIRD-PARTY-LICENSES-CORE.md')

$zip = Join-Path $Out "encore-desktop-$version-windows-$Arch.zip"
& 7z a -tzip -bso0 -bsp0 $zip $app
if ($LASTEXITCODE -ne 0) { throw '7z failed' }

$inno = Join-Path $Work 'innosetup.exe'
& curl.exe -fsSL --retry 5 --retry-all-errors -o $inno $innoUrl
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup did not download' }
$sum = (Get-FileHash $inno -Algorithm SHA256).Hash.ToLowerInvariant()
if ($sum -ne $innoSum) { throw "Inno Setup's SHA-256 is $sum, not the pinned one" }
$innoDir = Join-Path $Work 'inno'
$run = Start-Process -FilePath $inno -Wait -PassThru -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', "/DIR=`"$innoDir`""
if ($run.ExitCode -ne 0) { throw "Inno Setup's installer ended with $($run.ExitCode)" }

$script = Join-Path $root 'flutter\windows\installer\encore.iss'
& (Join-Path $innoDir 'ISCC.exe') /Q "/DAppVersion=$version" "/DArch=$Arch" "/DSourceDir=$app" "/DOutputDir=$Out" $script
if ($LASTEXITCODE -ne 0) { throw 'the installer did not compile' }
Get-ChildItem $Out | ForEach-Object { '{0}  {1:N0} bytes' -f $_.Name, $_.Length }
