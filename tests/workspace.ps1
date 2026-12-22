# Run from the repository root. No service, store or directory access.
param([string]$OutputDir)
$ErrorActionPreference = 'Stop'
$pode = Import-Module ./modules/Pode/Pode.psd1 -PassThru -DisableNameChecking
. ./app/lib/Layout.ps1
. ./app/lib/Render.ps1
. ./app/lib/Auth.ps1
. ./app/lib/Catalog.ps1
function Clear-CompletedOnboarding {}
function Test-GraphWriteConfigured { $true }
function Test-ExoConfigured { $true }
function Get-ProvisionSettings { @{} }
function Test-VeeamConfigured { $false }
function Test-HyperVConfigured { $true }
function Test-InventoryConfigured { $true }
function Test-UnifiConfigured { $false }
function Test-SdpConfigured { $false }
function Test-DefenderConfigured { $false }
function Test-IntuneConfigured { $false }
function Get-HelpdeskFeatures { $features }
function Get-Store($Name) {
    if ($Name -eq 'onboarding') {
        if (!(Test-Authorized $user.role 'create-user')) { throw 'Unauthorized queue read' }
        @{cloudStatus='pending';displayName='Taylor';id='sample'}; @{cloudStatus='complete'}
    }
}
function Invoke-ManagedScript { @{ok=$true;data=@()} }
function Get-GraphToken { throw 'Offline test' }
function Get-AuditTail {
    if ($user.role -ne 'admin') { throw 'Unauthorized audit read' }
    @{ts='2026-04-10T12:01:00';user='demo';action='run';script='02-Get-PasswordsExpiring.ps1';status='success'}
}
function Write-PodeViewResponse($Path,$Data) {
    $view = Get-Content "app/web/views/$Path.pode" -Raw
    & $pode { param($html,$model) ConvertFrom-PodeFile -Content $html -Data $model } $view $Data
}
function Write-PodeJsonResponse($Value) { $Value }
function Set-PodeResponseStatus($Code) { $script:status = $Code }
function Write-PodeTextResponse($Value) {}
function Move-PodeResponseUrl($Url) { throw "Redirect $Url" }
if ((Get-ScriptMeta 'app/scripts/81-Get-SdpOpenRequests.ps1').Synopsis -notlike 'Open ServiceDesk*') { throw 'Multiline synopsis' }
$routes = @{}
foreach ($file in 'app/lib/Layout.ps1','app/lib/Catalog.ps1','app/Start-PSConsole.ps1') {
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file),[ref]$null,[ref]$errors)
    if ($errors) { throw $errors }
}
$require = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Require'},$true)
. ([scriptblock]::Create($require.Extent.Text))
foreach ($node in $ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Add-PodeRoute'},$true)) {
    $path = $node.CommandElements[4].Value
    if ($path -in '/audit','/admin/audit','/users/onboarding','/','/dashboard','/catalog','/dashboard/widgets','/run','/upload','/email-results') {
        $routes[$path] = [scriptblock]::Create($node.CommandElements[-1].ScriptBlock.Extent.Text.Replace('$using:ScriptDir',"'app/scripts'").Trim('{}'))
    }
}
foreach ($case in 'admin','helpdesk','restricted') {
    $features = if ($case -eq 'helpdesk') { 'run','create-user' } else { 'decommission-user' }
    $user = @{username="demo-$case"; role=$(if ($case -eq 'admin') {'admin'} else {'helpdesk'})}
    $WebEvent = @{Query=@{};Session=@{Data=@{user=$user}}}
    $status = 0
    $widgets = & $routes['/dashboard/widgets']
    if ($case -eq 'helpdesk') {
        if ($widgets.html -notmatch 'Offline test') { throw 'Missing helpdesk widgets' }
        foreach ($path in '/upload','/run') {
            $WebEvent.Data = @{script='28-Get-IntuneDevicePrimaryUser.ps1'}
            $status = 0
            & $routes[$path]
            if ($status -ne 403) { throw "Expected denial for $path" }
        }
    } elseif ($status -ne 403) { throw 'Widget gate' }
    foreach ($path in '/audit','/admin/audit','/users/onboarding') {
        $status = 0
        $page = & $routes[$path]
        if ($case -eq 'restricted' -or ($case -eq 'helpdesk' -and $path -ne '/users/onboarding')) {
            if ($status -ne 403) { throw "Expected denial for $path" }
        } elseif ($path -ne '/admin/audit') {
            if (!$page) { throw "Missing $path" }
            if ($OutputDir) { Set-Content "$OutputDir/$case-$(Split-Path $path -Leaf).html" $page -Encoding utf8 }
        }
    }
    $landing = & $routes['/dashboard']
    if ($landing -notmatch 'Quick actions' -or $landing -match 'href=.*/admin/veeam') { throw 'Dashboard or gate' }
    if ($case -ne 'admin' -and $landing -match 'href=.(/audit|/admin/config)') { throw 'Admin link' }
    if ($case -eq 'restricted') {
        if ($landing -match 'Pending onboarding|id="widgets"|Script Library') { throw 'Restricted data' }
        foreach ($path in '/','/catalog','/dashboard/widgets','/run','/upload','/email-results') {
            $status = 0
            & $routes[$path]
            if ($status -ne 403) { throw "Expected denial for $path" }
        }
    } else {
        $library = & $routes['/']
        if (($library -match 'id="upload"') -ne ($case -eq 'admin')) { throw 'Upload gate' }
        if ($landing -notmatch 'Pending onboarding<strong>1') { throw 'Queue count' }
        $catalog = (& $routes['/catalog']).scripts
        if (!$catalog.Count -or !($catalog | Where-Object Synopsis)) { throw 'Empty catalog' }
        if ($catalog | Where-Object { $_.Category -eq 'Intune' -or ($case -eq 'helpdesk' -and $_.Role -ne 'HelpDesk') }) { throw 'Unexpected script' }
        if ($OutputDir) { Set-Content "$OutputDir/$case-library.html" $library -Encoding utf8 }
    }
    if ($OutputDir) { Set-Content "$OutputDir/$case.html" $landing -Encoding utf8 }
}
'Workspace role checks passed'
