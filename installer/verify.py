"""Inspect the Windows Installer database without executing the package."""
from pathlib import Path
from subprocess import check_output
import sys


def verify(msi):
    def rows(name):
        lines = check_output(['msiinfo', 'export', msi, name], text=True).splitlines()
        return [dict(zip(lines[0].split('\t'), row.split('\t'))) for row in lines[3:]]

    def require(ok, message):
        if not ok:
            raise ValueError(message)

    props = {r['Property']: r['Value'] for r in rows('Property')}
    require(props['ALLUSERS'] == '1', 'Expected machine installation')
    require('x64;1033' in check_output(['msiinfo', 'suminfo', msi], text=True), 'Wrong architecture')
    require(all(int(c['Attributes']) & 256 for c in rows('Component')), 'Unexpected 32-bit component')
    files = {r['FileName'] for r in rows('File')}
    require({'PSConsole.Configuration.exe','PSConsole.exe','Configure.ps1','Setup-AddOns.ps1',
             'Setup-PSConsole.ps1','Start-PSConsole.ps1','PSConsole.xml'} <= files, 'Missing component')
    require(not any(f.endswith(('.config.json','.pfx','.pem','.log','.bak','.csv')) for f in files),
            'Local data in package')
    require(all(r['Cabinet'].startswith('#') for r in rows('Media')), 'External cabinet')
    service, = rows('ServiceInstall')
    require(service['StartName'] == r'NT SERVICE\PSConsole' and service['StartType'] == '3'
            and not service['Password'], 'Service must be manual with no password')
    control, = rows('ServiceControl')
    require(control['Event'] == '163' and control['Wait'] == '1', 'Unexpected service lifecycle')
    ui = {r['Action']:int(r['Sequence']) for r in rows('InstallUISequence')}
    require(ui['CostFinalize'] < ui['Welcome'] < ui['ExecuteAction'] and ui['Done'] == -1, 'Missing UI')
    require({r['Dialog'] for r in rows('Dialog')} >= {'Welcome','Maintain','Done'}, 'Missing dialog')
    require(any(r['Name']=='PSConsole Configuration' for r in rows('Shortcut')), 'Missing launcher')
    require(len(rows('Upgrade')) == 2, 'Expected upgrade and downgrade detection')
    require(ui['UserExit']==-2 and ui['FatalError']==-3 and props['ErrorDialog']=='ErrorDlg', 'Error UI missing')
    responses = sorted((r['Control_'], r['Argument']) for r in rows('ControlEvent')
                       if r['Dialog_'] == 'ErrorDlg' and r['Event'] == 'EndDialog')
    require(responses == [('A','ErrorAbort'), ('C','ErrorCancel'), ('I','ErrorIgnore'),
                          ('N','ErrorNo'), ('O','ErrorOk'), ('R','ErrorRetry'), ('Y','ErrorYes')],
            'Incorrect MSI error dialog responses')
    seq = {r['Action']:r for r in rows('InstallExecuteSequence')}
    require(int(seq['InstallInitialize']['Sequence']) < int(seq['RemoveExistingProducts']['Sequence'])
            and 'NOT UPGRADINGPRODUCTCODE' in seq['DeleteServices']['Condition']
            and 'NOT EXISTINGSERVICE' in seq['InstallServices']['Condition']
            and 'SERVICE_START = "#2"' in seq['StartServices']['Condition'], 'Unsafe maintenance sequence')
    print('MSI database checks passed')


if __name__ == '__main__':
    verify(Path(sys.argv[1]))
