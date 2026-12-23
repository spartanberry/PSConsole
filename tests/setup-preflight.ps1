# Synthetic package only. No service, certificates or production data.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$setup = Join-Path $root 'Setup-PSConsole.ps1'
$data = Join-Path $root 'data'
function Assert-Check([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Invoke-Check([bool]$ExpectFailure, [bool]$CheckOnly = $true) {
    $failed = $false
    $output = & {
        try { & $setup -Preflight:$CheckOnly -Force }
        catch {
            if ($_.Exception.Message -notlike 'Setup prerequisites failed*') { throw }
            Set-Variable -Scope 1 -Name failed -Value $true
        }
    } 6>&1 | Out-String
    Assert-Check ($failed -eq $ExpectFailure) 'Unexpected setup result'
    Assert-Check ($output -notmatch 'SYNTHETIC_PRIVATE_VALUE') 'Configuration contents printed'
    return $output
}
try {
    foreach ($file in 'Setup-AddOns.ps1','app/Start-PSConsole.ps1','app/lib/PSConsoleLib.psm1',
        'modules/Pode/Pode.psd1','modules/Pode/Pode.psm1','modules/Pode/Pode.Internal.psm1',
        'graph-setup/Set-TlsCertificate.ps1') {
        New-Item -Path (Join-Path $root $file) -ItemType File -Force | Out-Null
    }
    $source = Get-Content (Join-Path $PSScriptRoot '../Setup-PSConsole.ps1') -Raw
    Set-Content $setup $source
    $unsupported = $PSVersionTable.PSEdition -ne 'Desktop'
    $null = Invoke-Check $unsupported
    # Simulate the supported shell only in the disposable copy for cross-platform checks.
    Set-Content $setup ($source.Replace('-WindowsPowerShell51 $desktop51','-WindowsPowerShell51 $true'))
    $report = Invoke-Check $false
    Assert-Check ($report -match 'WinSW files missing') 'Expected service warning'
    Assert-Check (!(Test-Path $data)) 'Preflight created data'
    New-Item $data -ItemType Directory | Out-Null
    $config = Join-Path $data 'config.json'
    Set-Content $config '{"example":"SYNTHETIC_PRIVATE_VALUE"}'
    $before = (Get-FileHash $config).Hash
    $null = Invoke-Check $false
    Assert-Check ((Get-FileHash $config).Hash -eq $before) 'Config changed'
    Set-Content $config '{"example":"SYNTHETIC_PRIVATE_VALUE"'
    Remove-Item (Join-Path $root 'modules/Pode/Pode.psd1')
    $report = Invoke-Check $true $false
    Assert-Check ($report -match 'parse config.json' -and $report -match 'Missing modules/Pode') 'Missing diagnostics'
    Assert-Check (@(Get-ChildItem $data).Count -eq 1) 'Unexpected setup writes'
    'Setup preflight checks passed'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}
