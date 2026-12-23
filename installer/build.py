"""Build a self-contained MSI from a clean, tracked commit using wixl."""
from pathlib import Path
from dialogs import add_dialogs
from verify import verify
from subprocess import check_output, run
from tempfile import TemporaryDirectory
import hashlib
import os
import re
import shutil
import uuid
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
os.chdir(root)
def output(*args):
    return check_output(args, text=True).strip()

def ident(prefix, name):
    return prefix + hashlib.sha256(name.encode()).hexdigest()[:28]

def add(parent, tag, **attrs):
    return ET.SubElement(parent, tag, **attrs)

def build(tmp):
    if output('git','status','--porcelain','--untracked-files=no'):
        raise ValueError('Build from a clean commit')
    version = (root/'VERSION').read_text().strip()
    assert re.fullmatch(r'\d+\.\d+\.\d+', version)
    paths = output('git','ls-files','--','app','modules/Pode','graph-setup','unifi-setup',
                   'sdp-setup','service','Setup-PSConsole.ps1','Setup-AddOns.ps1','VERSION').splitlines()
    payload = tmp/'payload'
    for path in paths:
        src = root/path
        if src.suffix == '.pdb':
            continue
        allowed = (path in ('VERSION','service/PSConsole.exe','service/PSConsole.xml')
                   or src.suffix in ('.ps1','.psm1','.psd1','.js','.css','.pode')
                   or (path.startswith('modules/Pode/') and
                       (src.suffix in ('.txt','.dll','.ico') or src.name == 'Pode.deps.json')))
        if not allowed or src.is_symlink() or 'data' in src.parts:
            raise ValueError(path)
        dst = payload/path
        dst.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(src,dst)
    service = payload/'service/PSConsole.xml'
    xml = ET.parse(service)
    xml.find('arguments').text = r'-NoProfile -File "%BASE%\..\app\Start-PSConsole.ps1" -Port 443'
    xml.find('executable').text = r'%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe'
    add(xml.getroot(),'logpath').text = r'%BASE%\..\data\logs'
    xml.write(service,encoding='utf-8')
    run(['dotnet','build','installer/Configure.csproj','-c','Release','--no-incremental'], check=True)
    exe = 'PSConsole.Configuration.exe'
    for f in (exe,exe+'.config'):
        shutil.copyfile(root/'installer/bin/Release/net48'/f,payload/f)
    shutil.copyfile(root/'installer/Configure.ps1',payload/'Configure.ps1')
    wix = ET.Element('Wix', xmlns='http://schemas.microsoft.com/wix/2006/wi')
    family = uuid.UUID('feff19b8-a271-4e7c-89dc-2fbe24841021')
    product = add(wix,'Product',Id=str(uuid.uuid5(family,version)),Name='PSConsole',Language='1033',
                  Version=version,Manufacturer='PSConsole',UpgradeCode=str(family).upper())
    add(product,'Package',InstallerVersion='500',Compressed='yes',InstallScope='perMachine')
    add(product,'MajorUpgrade',DowngradeErrorMessage='A newer PSConsole is installed.')
    add(product,'Property',Id='DefaultUIFont',Value='BodyFont')
    add(product,'Property',Id='ErrorDialog',Value='ErrorDlg')
    for prop, key, value in [
        ('SERVICE_START',r'SYSTEM\CurrentControlSet\Services\PSConsole','Start'),
        ('EXISTINGSERVICE',r'SYSTEM\CurrentControlSet\Services\PSConsole','ImagePath'),
        ('NETRELEASE',r'SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full','Release')]:
        search = add(product,'Property',Id=prop)
        add(search,'RegistrySearch',Id=prop+'Search',Root='HKLM',Key=key,Name=value,Type='raw',Win64='yes')
    add(product,'Condition',Message='A PSConsole service already exists. Back up and migrate the existing installation first.').text = 'Installed OR WIX_UPGRADE_DETECTED OR NOT EXISTINGSERVICE'
    add(product,'Condition',Message='Install .NET Framework 4.8 or later before installing PSConsole.').text = 'Installed OR NETRELEASE >= "#528040"'
    add(product,'Media',Id='1',Cabinet='psconsole.cab',EmbedCab='yes')
    target = add(product,'Directory',Id='TARGETDIR',Name='SourceDir')
    add(target,'Directory',Id='ProgramMenuFolder')
    pf = add(target,'Directory',Id='ProgramFiles64Folder')
    dirs = {'.':add(pf,'Directory',Id='INSTALLDIR',Name='PSConsole')}
    feature = add(product,'Feature',Id='Server',Title='PSConsole',Level='1')
    for src in sorted(payload.rglob('*')):
        name = src.relative_to(payload).as_posix()
        parent = dirs[str(Path(name).parent)]
        if src.is_dir():
            dirs[name] = add(parent,'Directory',Id=ident('D',name),Name=src.name)
            continue
        cid = ident('C',name)
        component = add(parent,'Component',Id=cid,Guid=str(uuid.uuid5(family,name)),Win64='yes')
        file = add(component,'File',Id=ident('F',name),Name=src.name,Source='payload/'+name,KeyPath='yes')
        add(feature,'ComponentRef',Id=cid)
        if name == exe:
            add(file,'Shortcut',Id='ConfigureShortcut',Directory='ProgramMenuFolder',
                Name='PSConsole Configuration',WorkingDirectory='INSTALLDIR',Advertise='yes')
        if name == 'service/PSConsole.exe':
            add(component,'ServiceInstall',Id='PSConsoleService',Name='PSConsole',DisplayName='PSConsole',
                Type='ownProcess',Start='demand',ErrorControl='normal',Account=r'NT SERVICE\PSConsole',Vital='yes')
            add(component,'ServiceControl',Id='PSConsoleControl',Name='PSConsole',Start='install',Stop='both',Remove='uninstall',Wait='yes')
    ET.ElementTree(wix).write(tmp/'package.wxs',encoding='utf-8')
    run(['wixl','-a','x64','-o','package.msi','package.wxs'],cwd=tmp,check=True)
    add_dialogs(tmp)
    msi = tmp/'package.msi'
    verify(msi)
    extracted = tmp/'verify'
    run(['msiextract','-C',extracted,msi],check=True,stdout=-1)
    base = next(extracted.rglob(exe)).parent
    expected = {p.relative_to(payload) for p in payload.rglob('*') if p.is_file()}
    actual = {p.relative_to(base) for p in extracted.rglob('*') if p.is_file()}
    if expected != actual or any((base/f).read_bytes() != (payload/f).read_bytes() for f in expected):
        raise ValueError('MSI payload verification failed')
    dest = root/'dist'/('PSConsole-'+version+'-x64.msi')
    dest.parent.mkdir(exist_ok=True)
    shutil.copyfile(msi,dest)
    print('Verified',len(expected),'files in',dest)
    print(hashlib.sha256(dest.read_bytes()).hexdigest())

with TemporaryDirectory() as directory:
    build(Path(directory))
