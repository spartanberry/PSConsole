# Called by Setup-PSConsole.ps1 after preflight. Helpers own all masked secret prompts.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$DataDir,[switch]$Graphical)
$ErrorActionPreference = 'Stop'

function RequiredText($Label, $Pattern = '.+') {
    do {
        $answer = (Read-Host $Label).Trim()
        if ($answer -match $Pattern) { return $answer }
        if ($Graphical) { Write-Warning 'Check the format and try again, or select Cancel.' }
        else { Write-Warning 'Enter a valid value or press Ctrl+C to stop.' }
    } while ($true)
}
function Confirm-Step($Label) { return (Read-Host "$Label [y/N]") -match '^(y|yes)$' }
function Read-Identifier($Label) {
    RequiredText "$Label (GUID)" '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
}
function Show-Registration($Name, $Api) {
    Write-Host "At https://entra.microsoft.com open Entra ID > App registrations > New registration."
    Write-Host "Use a separate single-tenant app named $Name. Leave redirect URI blank and register."
    Write-Host "Overview: copy Directory (tenant) ID and Application (client) ID."
    Write-Host "API permissions > Add a permission > $Api > Application permissions."
}
function Invoke-SetupHelper($RelativePath, [hashtable]$Options) {
    $helper = Join-Path $PSScriptRoot $RelativePath
    if (!(Test-Path -LiteralPath $helper -PathType Leaf)) { throw "Restore $RelativePath from the release." }
    & $helper @Options -OutFile $stage 6>$null
}

$InventoryColumns = 'title','owner','dateIssued','deploymentStatus','computerStatus','intuneStatus','serial','model','comment','warranty','purchaseDate','brand','os','purchasePrice','physicalStatus'
$menu = [ordered]@{
    graph='Entra reports and dashboard'
    onboarding='Cloud onboarding (groups and licenses)'
    exo='Exchange Online for onboarding'
    intune='Intune reports'
    defender='Defender for Endpoint'
    xdr='Defender XDR alerts'
    inventory='SharePoint computer inventory'
    veeam='Veeam backup reports and VB365'
    sharepoint='Veeam SharePoint tracking'
    hyperv='Hyper-V read-only reports'
    smtp='Email notifications'
    teams='Teams notifications'
    sdp='ServiceDesk Plus'
    unifi='UniFi Network and optional Protect'
}
$names = @($menu.Keys)
if ($Graphical) { $choice = Select-SetupFeatures $menu } else {
for ($i=0; $i -lt $names.Count; $i++) { Write-Host ("{0,2}. {1}" -f ($i+1),$menu[$names[$i]]) }
$choice = Read-Host 'Choose numbers separated by commas, or Enter for none'
}
if ([string]::IsNullOrWhiteSpace($choice)) { Write-Host 'No integrations selected.'; return }
$selected = foreach ($item in $choice.Split(',')) {
    if ($item.Trim() -notmatch '^[1-9][0-9]?$' -or [int]$item -gt $names.Count) { throw 'Invalid selection. Rerun -AddOnsOnly.' }
    $names[[int]$item-1]
}
$selected = @($selected)
if ($selected -contains 'exo') { $selected += 'onboarding' }
if ($selected -contains 'sharepoint') { $selected += 'veeam' }
$read = @()
$write = @()
if ($selected -contains 'graph') { $read += 'User.Read.All','Group.Read.All','Directory.Read.All','AuditLog.Read.All' }
if ($selected -contains 'onboarding') {
    $read += 'User.Read.All','Group.Read.All'
    $write += 'GroupMember.ReadWrite.All','User.ReadWrite.All'
}
if ($selected -contains 'inventory') {
    $read += 'User.Read.All','DeviceManagementManagedDevices.Read.All'
}
$intunePath = Join-Path $DataDir 'intune.config.json'
$usesIntune = $selected -contains 'intune'
if (!$usesIntune -and $selected -contains 'onboarding' -and (Test-Path -LiteralPath $intunePath -PathType Leaf)) {
    try { $usesIntune = [bool](Get-Content -LiteralPath $intunePath -Raw | ConvertFrom-Json).enabled }
    catch { throw 'Repair intune.config.json before adding onboarding.' }
}
if ($selected -contains 'inventory' -or ($selected -contains 'onboarding' -and $usesIntune)) {
    Write-Host 'Assigning an Intune primary user during onboarding or computer swaps requires an additional write grant. If skipped, leave the onboarding device blank.'
    if (Confirm-Step 'Include device reassignment permission guidance?') { $write += 'DeviceManagementManagedDevices.ReadWrite.All' }
}
if ($selected -contains 'intune') {
    $read += 'DeviceManagementManagedDevices.Read.All','DeviceManagementConfiguration.Read.All','DeviceManagementServiceConfig.Read.All'
}
if ($selected -contains 'xdr') { $read += 'SecurityAlert.Read.All' }
if ($selected -contains 'inventory' -or $selected -contains 'sharepoint') { $write += 'Sites.Selected' }
$plan = @()
if ($read.Count -or $selected -contains 'defender') { $plan += 'graph' }
if ($write.Count) { $plan += 'graph-write' }
$plan += @($names | Where-Object { $selected -contains $_ -and $_ -notin 'graph','onboarding','xdr' })
Write-Host "Features: $(($selected | Sort-Object -Unique) -join ', ')"
Write-Host "Configuration files (including dependencies): $($plan -join ', ')"
Write-Host 'Existing files are preserved. Only paste secrets at masked prompts. Restrict data folder access to the service and administrators.'
if (!(Confirm-Step 'Continue with local configuration?')) { Write-Host 'No integrations changed.'; return }
$guidance = 'Grant admin consent for your tenant. Confirm the status shows Granted.'
$ids = @()
$knownTenant = $null
if ($plan -contains 'graph' -or $plan -contains 'graph-write') {
    foreach ($appName in 'graph','graph-write','exo') {
        $existingPath = Join-Path $DataDir "$appName.config.json"
        if (!(Test-Path -LiteralPath $existingPath -PathType Leaf)) { continue }
        try { $existing = Get-Content -LiteralPath $existingPath -Raw | ConvertFrom-Json }
        catch { throw "Repair $appName.config.json before adding cloud features." }
        if ($appName -eq 'exo') { $ids += $existing.appId; continue }
        if (!$existing.clientId -or !$existing.tenantId -or !$existing.secret) { throw "Incomplete $appName.config.json." }
        if ($knownTenant -and $knownTenant -ne $existing.tenantId) { throw 'Existing Graph apps use different tenants.' }
        $knownTenant = $existing.tenantId
        $ids += $existing.clientId
    }
    if (@($ids | Sort-Object -Unique).Count -ne $ids.Count) { throw 'Use separate application registrations.' }
}
foreach ($key in $plan) {
    $dest = Join-Path $DataDir "$key.config.json"
    $exists = Test-Path -LiteralPath $dest -PathType Leaf
    Write-Host "=== $key ==="
    if ($key -in 'graph','graph-write') {
        $permissions = if ($key -eq 'graph') { $read } else { $write }
        if ($exists) {
            Write-Host 'Open the existing app in Entra > App registrations > API permissions. Review application permissions.'
        } else {
            Show-Registration "PSConsole-$key" 'Microsoft Graph or the API shown below'
        }
        if ($permissions) { Write-Host "Microsoft Graph: $(($permissions | Sort-Object -Unique) -join ', ')" }
        if ($key -eq 'graph' -and $selected -contains 'defender') {
            Write-Host 'APIs my organization uses > WindowsDefenderATP: Machine.Read.All, Alert.Read.All'
        }
        Write-Host $guidance
        if ($permissions -contains 'Sites.Selected') {
            Write-Host 'Also grant this app write access only to the required SharePoint site(s). See the SharePoint tab in the Azure setup guide or Admin Guide 8d.'
        }
        if ($Graphical) {
            $details = if ($permissions) { 'Microsoft Graph: ' + (($permissions | Sort-Object -Unique) -join ', ') } else { '' }
            if ($key -eq 'graph' -and $selected -contains 'defender') { $details += ' WindowsDefenderATP: Machine.Read.All, Alert.Read.All.' }
            if ($permissions -contains 'Sites.Selected') { $details += ' Grant write access on the selected sites separately.' }
            Show-IntegrationFields $key $knownTenant $details $exists
        }
        if (!(Confirm-Step 'Are the required grants in place?')) { throw 'Finish grants and rerun -AddOnsOnly.' }
    }
    if ($exists) {
        Write-Host "Preserved $key.config.json. Check existing settings and enabled state separately."
        continue
    }
    if (Test-Path -LiteralPath $dest) { throw "Resolve the path conflict for $key.config.json." }
    if ($Graphical -and $key -notin 'graph','graph-write') { Show-IntegrationFields $key $knownTenant '' $false }
    $stage = Join-Path $DataDir ([guid]::NewGuid().ToString() + '.tmp')
    try {
        switch ($key) {
            { $_ -in 'graph','graph-write' } {
                $tenant = Read-Identifier 'Directory (tenant) ID'
                if ($knownTenant -and $tenant -ne $knownTenant) { throw 'Use the same tenant for both Graph apps.' }
                $knownTenant = $tenant
                $client = Read-Identifier 'Application (client) ID'
                if ($client -in $ids) { throw 'Use separate read and write registrations.' }
                $ids += $client
                Write-Host 'Certificates & secrets > Client secrets > New client secret. Set expiry, add, then copy Value (not Secret ID).'
                $file = if ($key -eq 'graph') { 'Set-GraphCredential.ps1' } else { 'Set-GraphWriteCredential.ps1' }
                Invoke-SetupHelper "graph-setup/$file" @{TenantId=$tenant;ClientId=$client}
            }
            exo {
                Show-Registration 'PSConsole-EXO-Write' 'Office 365 Exchange Online'
                Write-Host "Exchange.ManageAsApp. $guidance"
                Write-Host 'Assign appropriate Exchange RBAC for group management. Upload the public certificate under Certificates & secrets > Certificates.'
                Write-Host 'Install ExchangeOnlineManagement and the matching certificate in LocalMachine/My. Give the service account private key read access.'
                $app = Read-Identifier 'EXO application ID'
                if ($app -in $ids) { throw 'Use a separate Exchange registration.' }
                $org = RequiredText 'Initial tenant domain (example.onmicrosoft.com)' '^[a-z0-9-]+\.onmicrosoft\.com$'
                $thumb = RequiredText 'Certificate thumbprint' '^[a-f0-9]{40}$'
                if (!(Test-Path -LiteralPath "Cert:\LocalMachine\My\$thumb")) { throw 'Certificate not found in Local Computer > Personal. Check the thumbprint.' }
                $cert = Get-Item -LiteralPath "Cert:\LocalMachine\My\$thumb"
                if (!$cert.HasPrivateKey -or $cert.NotAfter -le (Get-Date)) { throw 'Install a valid certificate with its private key.' }
                Invoke-SetupHelper 'graph-setup/Set-ExoConfig.ps1' @{AppId=$app;Organization=$org;CertThumbprint=$thumb}
            }
            intune { Invoke-SetupHelper 'graph-setup/Set-IntuneConfig.ps1' @{} }
            defender { @{enabled=$true;apiBase='https://api.securitycenter.microsoft.com'} | ConvertTo-Json | Set-Content -LiteralPath $stage -Encoding UTF8 }
            inventory {
                Write-Host 'See Admin Guide 8f. Supply the internal column names from your existing list.'
                $site = RequiredText 'Site ID'
                $list = Read-Identifier 'List ID'
                $fields = @{}
                foreach ($column in $InventoryColumns) {
                    $fields[$column] = RequiredText "Internal name for $column"
                }
                @{enabled=$true;siteId=$site;listId=$list;fields=$fields} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $stage -Encoding UTF8
            }
            sharepoint {
                Write-Host 'Prepare the tracking list first (Admin Guide 8e).'
                Invoke-SetupHelper 'graph-setup/Set-SharePointConfig.ps1' @{
                    SiteHostname=(RequiredText 'SharePoint hostname');SitePath=(RequiredText 'Site path');ListName=(RequiredText 'Tracking list name')
                }
            }
            hyperv {
                Write-Host 'Arrange read access on each host separately. Migration stays disabled.'
                $hosts = (RequiredText 'Hosts separated by commas' '^[a-z0-9.-]+(, *[a-z0-9.-]+)*$') -split ', *'
                @{enabled=$true;hosts=@($hosts);cluster=(Read-Host 'Cluster (optional)');migrationEnabled=$false} | ConvertTo-Json | Set-Content -LiteralPath $stage -Encoding UTF8
            }
            veeam {
                Invoke-SetupHelper 'graph-setup/Set-VeeamConfig.ps1' @{
                    Server=(RequiredText 'Veeam server');Username=(Read-Host 'Username (blank for service identity)');UseSsl=(Confirm-Step 'Use WinRM HTTPS?')
                }
            }
            teams { Invoke-SetupHelper 'graph-setup/Set-TeamsConfig.ps1' @{SkipTest=$true} }
            smtp {
                $server = RequiredText 'SMTP server'
                $port = [int](RequiredText 'SMTP port' '^[0-9]{1,5}$')
                if ($port -lt 1 -or $port -gt 65535) { throw 'Invalid SMTP port.' }
                $from = RequiredText 'From address'
                $to = (RequiredText 'Recipient addresses separated by commas') -split ', *'
                $ssl = Confirm-Step 'Use STARTTLS?'
                $user = if ($ssl) { Read-Host 'SMTP username (blank for relay)' } else { '' }
                Invoke-SetupHelper 'graph-setup/Set-SmtpConfig.ps1' @{Server=$server;Port=$port;From=$from;To=$to;UseSsl=$ssl;Username=$user}
            }
            sdp {
                Invoke-SetupHelper 'sdp-setup/Set-SdpConfig.ps1' @{
                    Server=(RequiredText 'SQL server');Database=(RequiredText 'Database');Username=(Read-Host 'SQL username (blank for Windows authentication)');TrustServerCertificate=$false
                }
            }
            unifi {
                $name = RequiredText 'Console label'
                $url = RequiredText 'Console HTTPS origin' '^https://[a-z0-9.-]+(:[0-9]+)?/?$'
                Invoke-SetupHelper 'unifi-setup/Set-UnifiConfig.ps1' @{Name=$name;BaseUrl=$url;SkipTest=$true}
                if (Confirm-Step 'Add a Protect API key for this console?') {
                    Invoke-SetupHelper 'unifi-setup/Set-UnifiConfig.ps1' @{Name=$name;ProtectKey=$true;SkipTest=$true}
                }
            }
        }
        $saved = Get-Content -LiteralPath $stage -Raw | ConvertFrom-Json
        if (!$saved -or ($saved.username -and !$saved.secret -and $key -in 'smtp','veeam','sdp')) { throw 'Missing configuration or credential.' }
        [IO.File]::Move($stage,$dest)
        Write-Host "Saved $key.config.json"
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Force }
    }
}
Write-Host 'Configuration saved or preserved. Restart the service when ready and verify each integration. No connectivity tests were run.'
