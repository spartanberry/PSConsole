param([ValidateSet('Core','Options','Service','Check')][string]$Mode)
$ErrorActionPreference = 'Stop'
function Read-Host([string]$Prompt,[switch]$AsSecureString) {
    [Wizard]::Ask($Prompt,[bool]$AsSecureString)
}
function Write-Host {
    param([Parameter(Position=0,ValueFromPipeline=$true)]$Object,[string]$ForegroundColor)
    process { [Wizard]::Note([string]$Object) }
}
function Write-Warning([string]$Message) { [Wizard]::Note($Message) }

$account = 'NT SERVICE\PSConsole'
$data = Join-Path $PSScriptRoot 'data'
$setup = Join-Path $PSScriptRoot 'Setup-PSConsole.ps1'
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
    if ($Mode -eq 'Options') { & $setup -AddOnsOnly }
    else { & $setup }
    return
}
if (!(Test-Path "$data\users.json") -or !(Test-Path "$data\config.json")) {
    throw 'Complete administrator configuration first.'
}
$dns = (Read-Host 'Enter the DNS name on the HTTPS certificate, for example console.example.org').Trim()
if ([uri]::CheckHostName($dns) -ne 'Dns') { throw 'Enter a DNS name without a port or path.' }
if ($Mode -eq 'Service') {
    $svc = Get-Service PSConsole
    if ($svc.Status -ne 'Stopped') { throw 'Stop the PSConsole service before changing TLS.' }
    Write-Host 'Choose an installed machine certificate or enter the absolute path of a PFX file to import.'
    $pfx = Read-Host 'PFX file (leave blank to select an installed certificate)'
    if ((Read-Host "Apply TLS for $dns, grant $account key access and start automatically on port 443? [y/N]") -notmatch '^(y|yes)$') { return }
    & "$PSScriptRoot\graph-setup\Set-TlsCertificate.ps1" -ServiceAccount $account -Hostname $dns -PfxPath $pfx -NoRestart
    Start-Service PSConsole
    Set-Service PSConsole -StartupType Automatic
    Write-Host 'Service started. Run Check HTTPS sign-in after startup.'
    return
}
$url = "https://$dns/login"
$response = Invoke-WebRequest -UseBasicParsing -Uri $url -MaximumRedirection 0 -TimeoutSec 15
if ($response.StatusCode -ne 200 -or $response.Content -notmatch 'action="/login"' -or
    (Get-Service PSConsole).Status -ne 'Running') { throw 'Check the service status and HTTPS binding.' }
Write-Host "The HTTPS sign-in page responded at $url. Open this address in your browser to verify your account."
