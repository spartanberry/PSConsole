# Exercise the actual hosted PowerShell adapter with synthetic form responses.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
Add-Type -TypeDefinition @'
using System;
using System.Collections;
using System.Security;
public static class Wizard {
    public static bool directory;
    public static string pages="";
    public static void Note(string text){}
    public static object Ask(string caption, bool secret){
        if(caption.Contains("Enable AD/LDAP")) return directory?"y":"n";
        if(caption.Contains("Continue with local")) return "y";
        throw new Exception("Unexpected prompt: "+caption);
    }
    public static Hashtable Collect(string title,string hint,string[] labels,string[] kinds,string[] defaults){
        pages+=title+"|";
        var values=new Hashtable();
        for(int i=0;i<labels.Length;i++){
            string value=defaults[i];
            if(labels[i]=="Directory domain") value="example.org";
            if(labels[i]=="Intune reports" || kinds[i]=="consent") value="y";
            if(kinds[i]=="guid") value=Guid.NewGuid().ToString();
            if(kinds[i]=="secret"){
                var sec=new SecureString();
                foreach(char c in "synthetic-only") sec.AppendChar(c);
                values[i]=sec;
            } else values[i]=value;
        }
        if(title=="Graph read access" && !hint.Contains("DeviceManagementManagedDevices.Read.All"))
            throw new Exception("Missing grant details");
        return values;
    }
}
'@
try {
    $src = Split-Path $PSScriptRoot
    foreach ($item in 'app/Start-PSConsole.ps1','app/lib/PSConsoleLib.psm1','modules/Pode/Pode.psd1',
        'modules/Pode/Pode.psm1','modules/Pode/Pode.Internal.psm1','graph-setup/Set-TlsCertificate.ps1') {
        New-Item -ItemType File -Path (Join-Path $root $item) -Force | Out-Null
    }
    Copy-Item "$src/Setup-AddOns.ps1" $root
    Copy-Item "$src/graph-setup/Set-IntuneConfig.ps1" "$root/graph-setup"
    Set-Content "$root/graph-setup/Set-GraphCredential.ps1" @'
param($TenantId,$ClientId,$OutFile)
$sec = Read-Host -AsSecureString "Paste the PSConsole (Graph read) client secret VALUE"
if ($sec -isnot [securestring]) { throw 'Unmasked' }
@{tenantId=$TenantId;clientId=$ClientId;secret='fixture'} | ConvertTo-Json | Set-Content $OutFile
'@
    $setup = Join-Path $root 'Setup-PSConsole.ps1'
    (Get-Content "$src/Setup-PSConsole.ps1" -Raw).Replace('-WindowsPowerShell51 $desktop51','-WindowsPowerShell51 $true') | Set-Content $setup
    $adapter = Get-Content "$src/installer/Configure.ps1" -Raw
    . ([scriptblock]::Create($adapter.Substring(0,$adapter.IndexOf('$account ='))))
    & $setup -Graphical
    if ([Wizard]::pages -ne 'Local administrator|') { throw 'Local-only path requested extra pages' }
    $hash = (Get-FileHash "$root/data/users.json").Hash
    & $setup -Graphical
    if ($hash -ne (Get-FileHash "$root/data/users.json").Hash) { throw 'Replaced account' }
    [Wizard]::directory=$true
    & $setup -Graphical -DataDir "$root/ad"
    if (!(Get-Content "$root/ad/config.json" -Raw | ConvertFrom-Json).ldapEnabled) { throw 'Missing directory' }
    Remove-Item "$root/ad/provision.json"
    [Wizard]::pages = ''
    & $setup -Graphical -DataDir "$root/ad"
    if ([Wizard]::pages -ne 'Provisioning defaults|') { throw 'Failed to resume directory setup' }
    & $setup -Graphical -AddOnsOnly
    if (!(Test-Path "$root/data/intune.config.json")) { throw 'Missing integration' }
    [Wizard]::pages
    'Graphical setup adapter checks passed'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}
