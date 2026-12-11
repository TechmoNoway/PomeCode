[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Bundle,
    [string]$InnoSetup,
    [ValidatePattern('\A[0-9A-Za-z][0-9A-Za-z.-]*\z')]
    [string]$AppVersion
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$bundlePath = (Resolve-Path -LiteralPath $Bundle).Path
if (-not $InnoSetup) {
    $command = Get-Command 'ISCC.exe' -ErrorAction SilentlyContinue
    if ($command) { $InnoSetup = $command.Source }
}
if (-not $InnoSetup) {
    $InnoSetup = @(($env:LOCALAPPDATA + '\Programs'), ${env:ProgramFiles(x86)}, $env:ProgramFiles) |
        ForEach-Object { Join-Path $_ 'Inno Setup 6/ISCC.exe'; Join-Path $_ 'Inno Setup 7/ISCC.exe' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1
}
if (-not $InnoSetup) { throw 'Install Inno Setup 6.3+ or pass the path to ISCC.exe with -InnoSetup.' }

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Install the Visual Studio Desktop development with C++ workload.' }
$redist = Get-ChildItem -LiteralPath (Join-Path $vs 'VC/Redist/MSVC') -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    ForEach-Object {
        Get-ChildItem -LiteralPath (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue
    } | Select-Object -First 1
if (-not $redist) { throw 'Could not locate the x64 Visual C++ redistributable DLLs.' }

if (-not $AppVersion) {
    $pubspec = Get-Content -LiteralPath (Join-Path $root 'desktop/pubspec.yaml') -Raw
    if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)(?:\+\d+)?\s*$') { throw 'Could not read the app version from pubspec.yaml.' }
    $AppVersion = $Matches[1]
}
$output = Join-Path $root 'dist'
New-Item -ItemType Directory -Path $output -Force | Out-Null
& $InnoSetup "/DBundle=$bundlePath" "/DRedist=$($redist.FullName)" "/DAppVersion=$appVersion" "/O$output" (Join-Path $PSScriptRoot 'PomeCode.iss')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Get-Item -LiteralPath (Join-Path $output "PomeCode-$appVersion-Windows-x64-Setup.exe")
