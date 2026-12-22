param([ValidateSet('Core','Options','Service','Check')][string]$Mode)
$ErrorActionPreference = 'Stop'
$wizardAnswers = @{}
function Show-SetupFields($Title,$Hint,$Fields) {
    $keys = @($Fields.Keys)
    $labels = foreach ($key in $keys) { $Fields[$key][0] }
    $kinds = foreach ($key in $keys) { $Fields[$key][1] }
    $defaults = foreach ($key in $keys) { [string]$Fields[$key][2] }
    $values = [Wizard]::Collect($Title,$Hint,$labels,$kinds,$defaults)
    $wizardAnswers.Clear()
    for ($i=0; $i -lt $keys.Count; $i++) { $wizardAnswers[$keys[$i]] = $values[$i] }
}
function Read-Host([string]$Prompt,[switch]$AsSecureString) {
    $key = $Prompt.Trim()
    if ($wizardAnswers.ContainsKey($key)) {
        $value = $wizardAnswers[$key]
        $wizardAnswers.Remove($key)
        if ([bool]$AsSecureString -ne ($value -is [securestring])) { throw 'Unexpected field type.' }
        return $value
    }
    [Wizard]::Ask($Prompt,[bool]$AsSecureString)
}
function Select-SetupFeatures($Menu) {
    $fields = [ordered]@{}
    foreach ($name in $Menu.Keys) { $fields[$name] = @($Menu[$name],'check','n') }
    Show-SetupFields 'Choose optional integrations' 'Select only what you use. Dependencies are included automatically. Leave all unchecked to skip. The Azure guide explains app registration and consent.' $fields
    $number = 0
    $selected = foreach ($name in $Menu.Keys) {
        $number++
        if ($wizardAnswers[$name] -eq 'y') { $number }
    }
    $wizardAnswers.Clear()
    return ($selected -join ',')
}
function Show-IntegrationFields($Key,$Tenant,$Permissions,$Existing) {
    $fields = [ordered]@{}
    $hint = 'Existing configuration files are preserved.'
    $title = $Key
    switch ($Key) {
        { $_ -in 'graph','graph-write' } {
            $title = if ($Key -eq 'graph') { 'Graph read access' } else { 'Graph write access' }
            $hint = "Open Azure setup guide for registration steps. Use a separate single-tenant app for each role.$([Environment]::NewLine)$Permissions"
            $fields['Are the required grants in place? [y/N]'] = @('An administrator has granted these application permissions','consent','n')
            if (!$Existing) {
                $fields['Directory (tenant) ID (GUID)'] = @('Directory (tenant) ID','guid',$Tenant)
                $fields['Application (client) ID (GUID)'] = @('Application (client) ID','guid','')
                $secret = if ($Key -eq 'graph') { 'Paste the PSConsole (Graph read) client secret VALUE' } else { 'Paste the PSConsole-Graph-Write client secret VALUE' }
                $fields[$secret] = @('Client secret value (not secret ID)','secret','')
            } else { $hint += ' Existing credentials will be preserved.' }
        }
        exo {
            $title = 'Exchange Online'
            $hint = 'Use a separate app with Exchange.ManageAsApp, admin consent and Exchange roles. See Azure setup guide > Exchange for certificate and module requirements.'
            $fields['EXO application ID (GUID)'] = @('Application ID','guid','')
            $fields['Initial tenant domain (example.onmicrosoft.com)'] = @('Initial .onmicrosoft.com domain','required','')
            $fields['Certificate thumbprint'] = @('Certificate thumbprint','required','')
        }
        inventory {
            $title = 'SharePoint inventory'
            $hint = 'Enter your list IDs and internal column names. Replace each suggested name with the actual internal name from your list.'
            $fields['Site ID'] = @('Site ID','required','')
            $fields['List ID (GUID)'] = @('List ID','guid','')
            foreach ($column in $InventoryColumns) {
                $fields["Internal name for $column"] = @($column,'required',$column)
            }
        }
        sharepoint {
            $title = 'SharePoint tracking'
            $hint = 'Prepare the tracking list and site grant first. See Azure setup guide > SharePoint.'
            $fields['SharePoint hostname'] = @('SharePoint hostname','required','')
            $fields['Site path'] = @('Site path','required','')
            $fields['Tracking list name'] = @('Tracking list name','required','Veeam Backup Status')
        }
        hyperv {
            $title = 'Hyper-V reports'
            $hint = 'Arrange read access separately. Migration stays disabled.'
            $fields['Hosts separated by commas'] = @('Hosts separated by commas','required','')
            $fields['Cluster (optional)'] = @('Cluster (optional)','text','')
        }
        veeam {
            $title = 'Veeam backup reports'
            $fields['Veeam server'] = @('Veeam server','required','')
            $fields['Username (blank for service identity)'] = @('Username (blank for service identity)','text','')
            $fields['Use WinRM HTTPS? [y/N]'] = @('Use WinRM HTTPS','check','y')
        }
        smtp {
            $title = 'Email notifications'
            $hint = 'Authentication requires STARTTLS. Leave the username blank for relay.'
            $fields['SMTP server'] = @('SMTP server','required','')
            $fields['SMTP port'] = @('Port','port','587')
            $fields['From address'] = @('From address','required','')
            $fields['Recipient addresses separated by commas'] = @('Recipients separated by commas','required','')
            $fields['Use STARTTLS? [y/N]'] = @('Use STARTTLS','check','y')
            $fields['SMTP username (blank for relay)'] = @('Username (optional)','text','')
        }
        sdp {
            $title = 'ServiceDesk Plus'
            $fields['SQL server'] = @('SQL server','required','')
            $fields['Database'] = @('Database','required','')
            $fields['SQL username (blank for Windows authentication)'] = @('SQL user (blank for Windows login)','text','')
        }
        unifi {
            $title = 'UniFi'
            $fields['Console label'] = @('Console label','required','')
            $fields['Console HTTPS origin'] = @('Console HTTPS origin','required','')
            $fields['Add a Protect API key for this console? [y/N]'] = @('Also configure Protect','check','n')
        }
    }
    if ($fields.Count) { Show-SetupFields $title $hint $fields }
}
function Write-Host {
    param([Parameter(Position=0,ValueFromPipeline=$true)]$Object,[string]$ForegroundColor)
    process { [Wizard]::Note([string]$Object) }
}
function Write-Warning([string]$Message) { [Wizard]::Note($Message) }

$account = 'NT SERVICE\PSConsole'
$data = Join-Path $PSScriptRoot 'data'
$setup = Join-Path $PSScriptRoot 'Setup-PSConsole.ps1'
# Reject unsafe migrated data rather than rewriting customer permissions silently.
function Test-DataAccess($Path) {
    $serviceSid = [Security.Principal.NTAccount]::new($account).Translate([Security.Principal.SecurityIdentifier]).Value
    $allowed = @('S-1-5-18','S-1-5-32-544',$serviceSid)
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($Path)
    while ($pending.Count) {
        $item = Get-Item -LiteralPath $pending.Pop() -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Remove data folder links before continuing.' }
        $security = Get-Acl -LiteralPath $item.FullName
        $rules = $security.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])
        $canModify = $false
        foreach ($rule in $rules) {
            if ($rule.AccessControlType -ne 'Allow' -or $rule.IdentityReference.Value -notin $allowed) {
                throw 'Review data permissions. Only SYSTEM, Administrators and NT SERVICE\PSConsole should have access.'
            }
            $modify = [Security.AccessControl.FileSystemRights]::Modify
            if ($rule.IdentityReference.Value -eq $serviceSid -and ($rule.FileSystemRights -band $modify) -eq $modify) { $canModify = $true }
        }
        if (!$canModify) { throw 'Grant NT SERVICE\PSConsole Modify on the data folder and its contents.' }
        if ($item.PSIsContainer) {
            foreach ($child in Get-ChildItem -LiteralPath $item.FullName -Force) { $pending.Push($child.FullName) }
        }
    }
}
if (Test-Path -LiteralPath $data) { Test-DataAccess $data }
& $setup -Preflight
if ($Mode -in 'Core','Options') {
    if (!(Test-Path -LiteralPath $data)) {
        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true,$false)
        foreach ($sid in 'S-1-5-18','S-1-5-32-544') {
            $identity = [Security.Principal.SecurityIdentifier]::new($sid)
            $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
        }
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($account,'Modify','ContainerInherit,ObjectInherit','None','Allow'))
        [void][IO.Directory]::CreateDirectory($data,$acl)
    }
    [void][IO.Directory]::CreateDirectory((Join-Path $data 'logs'))
    if ($Mode -eq 'Options') { & $setup -AddOnsOnly -Graphical }
    else { & $setup -Graphical }
    return
}
if (!(Test-Path "$data\users.json") -or !(Test-Path "$data\config.json")) {
    throw 'Complete administrator configuration first.'
}
if ($Mode -eq 'Service') {
    Show-SetupFields 'HTTPS and startup' 'Use an existing machine certificate or supply a PFX path. You will confirm before setup changes the certificate or starts the service.' ([ordered]@{
        'Enter the DNS name on the HTTPS certificate, for example console.example.org' = @('DNS name on certificate','required','')
        'PFX file (leave blank to select an installed certificate)' = @('PFX path (optional)','text','')
    })
}
$dns = (Read-Host 'Enter the DNS name on the HTTPS certificate, for example console.example.org').Trim()
if ([uri]::CheckHostName($dns) -ne 'Dns') { throw 'Enter a DNS name without a port or path.' }
if ($Mode -eq 'Service') {
    $svc = Get-Service PSConsole
    if ($svc.Status -ne 'Stopped') { throw 'Stop the PSConsole service before changing TLS.' }
    Write-Host 'Choose an installed machine certificate or enter the absolute path of a PFX file to import.'
    $pfx = (Read-Host 'PFX file (leave blank to select an installed certificate)').Trim()
    if ((Read-Host "Apply TLS for $dns, grant $account key access and start automatically on port 443? [y/N]") -notmatch '^(y|yes)$') { Write-Host 'HTTPS setup skipped. No certificate or startup changes made.'; return }
    & "$PSScriptRoot\graph-setup\Set-TlsCertificate.ps1" -ServiceAccount $account -Hostname $dns -PfxPath $pfx -NoRestart -RequireKeyAccess
    Start-Service PSConsole
    $svc.WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
    Set-Service PSConsole -StartupType Automatic
    Write-Host 'Service started. Run Check HTTPS sign-in after startup.'
    return
}
$url = "https://$dns/login"
$response = Invoke-WebRequest -UseBasicParsing -Uri $url -MaximumRedirection 0 -TimeoutSec 15
if ($response.StatusCode -ne 200 -or $response.Content -notmatch 'action="/login"' -or
    (Get-Service PSConsole).Status -ne 'Running') { throw 'Check the service status and HTTPS binding.' }
Write-Host "The HTTPS sign-in page responded at $url. Open this address in your browser to verify your account."
