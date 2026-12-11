[CmdletBinding()]
param(
    [switch]$Installer,
    [switch]$NoPub,
    [string]$InnoSetup,
    [string]$InstallerVersion
)

$ErrorActionPreference = 'Stop'

Push-Location -LiteralPath $PSScriptRoot
try {
    go build -trimpath -o pome.exe .
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Push-Location -LiteralPath (Join-Path $PSScriptRoot 'desktop')
    try {
        $flutterFlags = @('build', 'windows', '--release')
        if ($NoPub) { $flutterFlags += '--no-pub' }
        flutter @flutterFlags
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } finally {
        Pop-Location
    }

    $bundle = Join-Path $PSScriptRoot 'desktop/build/windows/x64/runner/Release'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'pome.exe') -Destination $bundle
    $config = Join-Path $PSScriptRoot 'pome.json'
    $bundleConfig = Join-Path $bundle 'pome.json'
    if ((Test-Path -LiteralPath $config) -and -not (Test-Path -LiteralPath $bundleConfig)) {
        Copy-Item -LiteralPath $config -Destination $bundleConfig
    }
    Get-Item -LiteralPath (Join-Path $bundle 'PomeCode.exe')
    if ($Installer) {
        $installerOptions = @{ Bundle = $bundle; InnoSetup = $InnoSetup }
        if ($InstallerVersion) { $installerOptions.AppVersion = $InstallerVersion }
        & (Join-Path $PSScriptRoot 'tools/windows-installer/build.ps1') @installerOptions
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
} finally {
    Pop-Location
}
