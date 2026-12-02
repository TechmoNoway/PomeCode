$ErrorActionPreference = 'Stop'

Push-Location -LiteralPath $PSScriptRoot
try {
    go build -trimpath -o pome.exe .
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Push-Location -LiteralPath (Join-Path $PSScriptRoot 'desktop')
    try {
        flutter build windows --release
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
} finally {
    Pop-Location
}
