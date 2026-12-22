<#
.SYNOPSIS
    First-run setup for a new PSConsole install. Fills in the pieces that don't ship in the package:
    the local admin login, directory (LDAP/AD) auth + role groups, and the user-provisioning basics.

    Run this on the server, from the folder this script lives in, after unzipping PSConsole.
    It writes data\users.json, data\config.json and data\provision.json (backing up any that exist).
    It does NOT touch the certificate, cloud apps, or the Windows service - those have their own
    guided helpers. Optional integrations can be configured now or with -AddOnsOnly.

.DESCRIPTION
    The local admin password is stored only as a PBKDF2 hash
    (never in plain text) - the same scheme the app uses. Directory passwords are never stored; AD
    login validates against your domain controller at sign-in time. Optional add-on helpers use
    machine-bound DPAPI for stored secrets. Restrict the data directory before adding credentials.

.PARAMETER DataDir
    Where to write the config. Default: the data\ folder next to this script.

.PARAMETER AddOnsOnly
    Configure optional integrations without running the core wizard.

.PARAMETER Preflight
    Check configuration prerequisites without prompting or writing files.

.PARAMETER Force
    Overwrite existing data files without prompting (a timestamped .bak is still made first).

.EXAMPLE
    .\Setup-PSConsole.ps1
#>
[CmdletBinding()]
param(
    [string]$DataDir = (Join-Path $PSScriptRoot 'data'),
    [switch]$Force,
    [switch]$Graphical,
    [switch]$AddOnsOnly,
    [switch]$Preflight
)
$ErrorActionPreference = 'Stop'

function Info($m) { Write-Host $m -ForegroundColor Cyan }
function Ok($m)   { Write-Host $m -ForegroundColor Green }
function Warn($m) { Write-Host $m -ForegroundColor Yellow }
function Head($m) { Write-Host "`n=== $m ===" -ForegroundColor White }

# --- input helpers -----------------------------------------------------------------------------
function Ask([string]$Prompt, [string]$Default = '') {
    $sfx = if ($Default -ne '') { " [$Default]" } else { '' }
    $v = Read-Host ("  " + $Prompt + $sfx)
    if ([string]::IsNullOrWhiteSpace($v)) { return $Default } else { return $v.Trim() }
}
function AskBool([string]$Prompt, [bool]$Default) {
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $v = Read-Host ("  " + $Prompt + " ($d)")
    if ([string]::IsNullOrWhiteSpace($v)) { return $Default }
    return ($v.Trim() -match '^(y|yes|true|1)$')
}
function AskList([string]$Prompt, [string]$Default = '') {
    $v = Ask $Prompt $Default
    if ([string]::IsNullOrWhiteSpace($v)) { return @() }
    return @($v -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
function Read-Plain([string]$Prompt) {
    $sec  = Read-Host -AsSecureString ("  " + $Prompt)
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# PBKDF2 hash - identical to the app's Auth.ps1 (120k iterations, SHA-256, 16-byte salt, 32-byte key).
function New-PasswordHash([string]$Password) {
    $salt = New-Object byte[] 16
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($salt)
    $kdf  = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, 120000, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $hash = $kdf.GetBytes(32)
    "{0}:{1}:{2}" -f 120000, [Convert]::ToBase64String($salt), [Convert]::ToBase64String($hash)
}

function Save-File([string]$Path, [string]$Json) {
    if (Test-Path -LiteralPath $Path) {
        if (-not $Force) {
            if (-not (AskBool "  $([IO.Path]::GetFileName($Path)) exists - overwrite?" $false)) { Warn "  skipped $Path"; return $false }
        }
        $bak = "$Path.bak-" + (Get-Date -Format 'yyyyMMddHHmmss')
        Copy-Item -LiteralPath $Path -Destination $bak -Force
        Warn "  backed up existing -> $([IO.Path]::GetFileName($bak))"
    }
    Set-Content -LiteralPath $Path -Value $Json -Encoding UTF8
    Ok "  wrote $Path"
    return $true
}

function Test-SetupPrerequisites {
    param([string]$Root, [string]$Target, [bool]$WindowsPowerShell51)

    if (-not $WindowsPowerShell51) {
        'Run Setup-PSConsole.ps1 with Windows PowerShell 5.1 (powershell.exe) on Windows Server.'
    }
    foreach ($file in 'Setup-AddOns.ps1','app/Start-PSConsole.ps1','app/lib/PSConsoleLib.psm1',
        'modules/Pode/Pode.psd1','modules/Pode/Pode.psm1','modules/Pode/Pode.Internal.psm1','graph-setup/Set-TlsCertificate.ps1') {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $file) -PathType Leaf)) {
            "Missing $file. Extract the complete PSConsole release and retry."
        }
    }
    if (Test-Path -LiteralPath $Target -PathType Leaf) {
        'DataDir points to a file. Choose a directory with -DataDir.'
        return
    }
    foreach ($name in 'users.json','config.json','provision.json') {
        $path = Join-Path $Target $name
        if (Test-Path -LiteralPath $path -PathType Container) {
            "$name is a directory. Back it up and resolve the name conflict before setup."
        } elseif (Test-Path -LiteralPath $path -PathType Leaf) {
            try {
                $raw = Get-Content -LiteralPath $path -Raw -ErrorAction Stop
                if ([string]::IsNullOrWhiteSpace($raw)) { throw 'Empty file' }
                $null = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
                Info "  Existing $name found. Keep it when prompted to preserve current settings."
            } catch {
                "Cannot read or parse $name. Check permissions or restore a valid JSON backup."
            }
        }
    }
}

Head 'Setup prerequisites'
$desktop51 = $PSVersionTable.PSEdition -eq 'Desktop' -and
    $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1
$problems = @(Test-SetupPrerequisites -Root $PSScriptRoot -Target $DataDir -WindowsPowerShell51 $desktop51)
foreach ($problem in $problems) { Warn "  $problem" }
$serviceXml = Join-Path $PSScriptRoot 'service/PSConsole.xml'
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'service/PSConsole.exe') -PathType Leaf) -or
    -not (Test-Path -LiteralPath $serviceXml -PathType Leaf)) {
    Warn '  WinSW files missing. Restore service/PSConsole.exe and PSConsole.xml before service registration.'
} else {
    Info '  Before registering WinSW, verify the installation path, port and certificate in service/PSConsole.xml.'
}
if ($problems.Count) { throw 'Setup prerequisites failed. Resolve the items above and rerun -Preflight.' }
Ok '  Configuration prerequisites passed. TLS and service startup still require verification.'
if ($Preflight) { return }

# --- start -------------------------------------------------------------------------------------
Info "`nPSConsole first-run setup"
Info "Config folder: $DataDir"
if (-not (Test-Path -LiteralPath $DataDir)) { New-Item -ItemType Directory -Path $DataDir -Force | Out-Null; Ok "created $DataDir" }

$DataDir = (Get-Item -LiteralPath $DataDir).FullName
if ($AddOnsOnly) {
    & (Join-Path $PSScriptRoot 'Setup-AddOns.ps1') -DataDir $DataDir -Graphical:$Graphical
    return
}

# 1) Local admin account ------------------------------------------------------------------------
if (!$Graphical -or !(Test-Path -LiteralPath (Join-Path $DataDir 'users.json'))) {
if ($Graphical) {
    Show-SetupFields 'Local administrator' 'Create a local sign-in for PSConsole. Use at least eight characters. Directory sign-in is optional.' ([ordered]@{
        'Admin username [admin]' = @('Username','required','admin')
        'Password' = @('Password','secret','')
        'Confirm password' = @('Confirm password','secret','')
    })
}
Head "1. Local admin account"
Write-Host "  A built-in login so you can reach the app before AD auth is configured."
$adminUser = Ask 'Admin username' 'admin'
$pw = $null
while ($true) {
    $p1 = Read-Plain 'Password'
    $p2 = Read-Plain 'Confirm password'
    if ($p1 -cne $p2)      { Warn '  passwords do not match - try again'; continue }
    if ($p1.Length -lt 8) { Warn '  use at least 8 characters - try again'; continue }
    $pw = $p1; break
}
$userObj = [ordered]@{ username = $adminUser; type = 'local'; role = 'admin'; hash = (New-PasswordHash $pw) }
$pw = $null; $p1 = $null; $p2 = $null
# users.json is a top-level ARRAY - wrap explicitly (WinPS 5.1 unrolls a piped single-element array).
$usersJson = "[`r`n" + ($userObj | ConvertTo-Json -Depth 8) + "`r`n]"
Save-File (Join-Path $DataDir 'users.json') $usersJson | Out-Null

}
if (!$Graphical -or !(Test-Path -LiteralPath (Join-Path $DataDir 'config.json'))) {
# 2) Directory (AD/LDAP) auth + role groups -----------------------------------------------------
Head "2. Directory login and roles"
Write-Host "  Optional now - you can leave AD off and configure it later in the app under Config."
$ldapEnabled = AskBool 'Enable AD/LDAP login now?' $false
if ($Graphical -and $ldapEnabled) {
    Show-SetupFields 'Directory sign-in' 'Use a directory server DNS name. Separate group names with commas. Administrators have full access.' ([ordered]@{
        'AD domain FQDN (LDAP server), e.g. example.org [example.org]' = @('Directory domain','required','')
        'LDAP port [636]' = @('LDAP port','port','636')
        'Use LDAPS (SSL)? (Y/n)' = @('Use LDAPS','check','y')
        'Admin AD group name(s), comma-separated [PSConsole-Admin]' = @('Administrator groups','required','PSConsole-Admin')
        'HelpDesk AD group name(s), comma-separated' = @('Helpdesk groups (optional)','text','')
    })
}
if (!$Graphical -or $ldapEnabled) {
$ldapServer  = Ask 'AD domain FQDN (LDAP server), e.g. example.org' 'example.org'
$ldapPort    = [int](Ask 'LDAP port' '636')
$ldapSsl     = AskBool 'Use LDAPS (SSL)?' $true
Write-Host "  Roles map to AD groups (by group name/CN). Admin = full access; HelpDesk = run + decommission."
$adminGroups = AskList 'Admin AD group name(s), comma-separated' 'PSConsole-Admin'
$hdGroups    = AskList 'HelpDesk AD group name(s), comma-separated' ''
} else {
    $ldapServer = ''; $ldapPort = 636; $ldapSsl = $true; $adminGroups = @(); $hdGroups = @()
}
$certThumb = if ($Graphical) { '' } else { Ask 'TLS cert thumbprint (blank = set later with Set-TlsCertificate.ps1)' '' }
$config = [ordered]@{
    ldapEnabled    = $ldapEnabled
    ldapServer     = $ldapServer
    ldapPort       = $ldapPort
    ldapUseSsl     = $ldapSsl
    ldapBaseDn     = ''
    certThumbprint = $certThumb
    roleMap        = [ordered]@{ admin = $adminGroups; helpdesk = $hdGroups }
    logoFile       = $null
}
Save-File (Join-Path $DataDir 'config.json') ($config | ConvertTo-Json -Depth 8) | Out-Null

}
if (!$Graphical -or !(Test-Path -LiteralPath (Join-Path $DataDir 'provision.json'))) {
# 3) User provisioning basics -------------------------------------------------------------------
Head "3. User provisioning basics"
Write-Host "  Left OFF until you've set up AD create-delegation and your department map (do that in the"
Write-Host "  app under Config > Department mapping). This just seeds the domain-wide values."
if ($Graphical) {
    $upn = ''; $disabledOu = ''
    $savedDirectory = Get-Content -LiteralPath (Join-Path $DataDir 'config.json') -Raw | ConvertFrom-Json
    $ldapServer = $savedDirectory.ldapServer
    if ($savedDirectory.ldapEnabled) {
        Show-SetupFields 'Provisioning defaults' 'Optional. Leave blank to configure later. Provisioning stays disabled until enabled in PSConsole.' ([ordered]@{
            'UPN suffix' = @('UPN / email suffix','text',$ldapServer)
            'Disabled OU' = @('Disabled accounts OU','text','')
        })
        $upn = Read-Host 'UPN suffix'
        $disabledOu = Read-Host 'Disabled OU'
    }
} else {
$upn        = Ask 'UPN / email suffix for new users, e.g. example.com' 'example.com'
$disabledOu = Ask 'Disabled Accounts OU (full DN)' 'OU=Disabled Accounts,DC=example,DC=org'
}
$prov = [ordered]@{
    enabled                 = $false
    upnSuffix               = $upn
    supervisorGroup         = 'Supervisors'
    supervisorGroups        = @('Supervisors')
    licenseSkuId            = ''
    usageLocation           = 'US'
    onboardingAutoRun       = $false
    disabledOu              = $disabledOu
    baseGroups              = @()
    onCallGroup             = ''
    onCallExceptDepartments = @()
    departments             = @()
}
Save-File (Join-Path $DataDir 'provision.json') ($prov | ConvertTo-Json -Depth 8) | Out-Null

}
if ($Graphical) {
    Write-Host 'Core setup complete. Choose optional integrations from the home screen. Configure HTTPS before sign-in. Provisioning remains off on new installs.'
    return
}
Head '4. Optional integrations'
if (AskBool 'Choose add-ons now?' $false) {
    & (Join-Path $PSScriptRoot 'Setup-AddOns.ps1') -DataDir $DataDir -Graphical:$Graphical
}
Head 'Next steps'
Info 'Run Setup-PSConsole.ps1 -AddOnsOnly to add integrations later.'
Info 'Configure HTTPS using graph-setup/Set-TlsCertificate.ps1. Verify the service XML path and certificate.'
Info 'Register WinSW with a read-only account, service logon rights and certificate key access.'
Info 'Start PSConsole, open https://<host> and sign in with the configured local admin.'
Info 'For provisioning, finish Config > Department mapping before enabling it.'
