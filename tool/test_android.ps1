param(
    [Parameter(Mandatory = $true)][string]$Device,
    [string]$Test = 'integration_test/realtime_preview_test.dart',
    [string]$DeviceUser = '0'
)
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $workspace
try {
    # A separate application ID keeps test cleanup away from personal drafts.
    & flutter test $Test -d $Device --device-user $DeviceUser --flavor integration --no-uninstall --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Android integration tests failed.' }
} finally {
    Pop-Location
}
