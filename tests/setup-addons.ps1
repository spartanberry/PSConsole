# Disposable fixtures only. No tenant, network or real secrets required.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$dir = Join-Path $root 'custom'
$wizard = Join-Path $root 'Setup-AddOns.ps1'
function Read-Host([string]$Prompt, [switch]$AsSecureString) {
    if ($AsSecureString) { return (ConvertTo-SecureString 'FAKE_PRIVATE_VALUE' -AsPlainText -Force) }
    if (!$answers.Count) { throw "Unexpected prompt: $Prompt" }
    return $answers.Dequeue()
}
function Run-Wizard([string[]]$Values, [string]$ExpectedError) {
    $answers = New-Object System.Collections.Queue
    foreach ($value in $Values) { $answers.Enqueue($value) }
    try { $log = & $wizard -DataDir $dir 6>&1 | Out-String }
    catch {
        if ($ExpectedError -and $_.Exception.Message -like $ExpectedError) { return }
        throw
    }
    if ($ExpectedError -or $answers.Count -or $log -match 'FAKE_PRIVATE_VALUE') { throw 'Unexpected wizard outcome' }
    return $log
}
try {
    New-Item $dir -ItemType Directory -Force | Out-Null
    Copy-Item "$PSScriptRoot/../Setup-AddOns.ps1" $wizard
    New-Item "$root/graph-setup" -ItemType Directory | Out-Null
    foreach ($name in 'Intune','Veeam','Smtp','SharePoint') {
        Copy-Item "$PSScriptRoot/../graph-setup/Set-${name}Config.ps1" "$root/graph-setup"
    }
    $stub = @'
param($TenantId,$ClientId,$OutFile)
$masked = Read-Host 'Synthetic secret' -AsSecureString
if ($masked -isnot [securestring]) { throw 'Expected masked input' }
@{tenantId=$TenantId;clientId=$ClientId;secret='fixture'} | ConvertTo-Json | Set-Content $OutFile
'@
    foreach ($file in 'Set-GraphCredential.ps1','Set-GraphWriteCredential.ps1') {
        Set-Content "$root/graph-setup/$file" $stub
    }
    $null = Run-Wizard @('')
    $null = Run-Wizard @('1,99') 'Invalid selection*'
    $null = Run-Wizard @('4','n')
    $null = Run-Wizard @('4','y','n') 'Finish grants*'
    if (@(Get-ChildItem $dir).Count) { throw 'Unexpected files' }
    $tenant = [guid]::NewGuid().ToString()
    $client = [guid]::NewGuid().ToString()
    $log = Run-Wizard @('4,5,6,4','y','y',$tenant,$client)
    foreach ($text in 'DeviceManagementManagedDevices.Read.All','Machine.Read.All','SecurityAlert.Read.All') {
        if (!$log.Contains($text)) { throw "Missing guidance for $text" }
    }
    if ($log.Contains('User.ReadWrite.All') -or @(Get-ChildItem $dir).Count -ne 3) { throw 'Unexpected dependency' }
    $before = (Get-FileHash "$dir/graph.config.json").Hash
    $null = Run-Wizard @('2','n','y','y','y',$tenant,$client) 'Use separate*'
    $log = Run-Wizard @('2','y','y','y','y',$tenant,[guid]::NewGuid().ToString())
    if (!$log.Contains('DeviceManagementManagedDevices.ReadWrite.All')) { throw 'Missing existing Intune guidance' }
    Remove-Item -LiteralPath "$dir/intune.config.json"
    $log = Run-Wizard @('2,4','y','y','y','y')
    if (!$log.Contains('DeviceManagementManagedDevices.ReadWrite.All')) { throw 'Missing new Intune guidance' }
    $log = Run-Wizard @('2,4','n','y','y','y')
    if ($log.Contains('DeviceManagementManagedDevices.ReadWrite.All')) { throw 'Unexpected Intune write grant' }
    $columns = 'title','owner','dateIssued','deploymentStatus','computerStatus','intuneStatus','serial','model','comment','warranty','purchaseDate','brand','os','purchasePrice','physicalStatus'
    $null = Run-Wizard (@('7','n','y','y','y','synthetic-site',[guid]::NewGuid().ToString()) + $columns)
    $inventory = Get-Content "$dir/inventory.config.json" -Raw | ConvertFrom-Json
    foreach ($column in $columns) {
        if ($inventory.fields.$column -ne $column) { throw "Missing mapping for $column" }
    }
    if ((Get-FileHash "$dir/graph.config.json").Hash -ne $before) { throw 'Read app replaced' }
    $null = Run-Wizard @('10,11','y','host1, host2','','relay.example.org','25','from@example.org','to@example.org','n')
    $hyper = Get-Content "$dir/hyperv.config.json" -Raw | ConvertFrom-Json
    if ($hyper.migrationEnabled -or $hyper.hosts.Count -ne 2 -or !(Test-Path "$dir/smtp.config.json")) { throw 'Local integrations' }
    $null = Run-Wizard @('9','y','y','backup.example.org','','n','example.sharepoint.com','/sites/Test','Tracking')
    if (!(Test-Path "$dir/veeam.config.json") -or !(Test-Path "$dir/sharepoint.config.json")) { throw 'Tracking dependencies' }
    if (Test-Path "$dir/*.tmp") { throw 'Staging files remain' }
    'Add-on wizard checks passed'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}
