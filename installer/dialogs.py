"""Native Windows Installer UI tables. No credentials are MSI properties."""
from subprocess import check_output, run


def add_dialogs(tmp):
    def table(name, columns, types, keys, rows):
        lines = [columns.replace(' ', '\t'), types.replace(' ', '\t'),
                 name + '\t' + keys.replace(' ', '\t')]
        lines.extend('\t'.join(map(str, row)) for row in rows)
        filename = name + '.idt'
        (tmp/filename).write_bytes(('\r\n'.join(lines)+'\r\n').encode('ascii'))
        run(['msibuild','package.msi','-i',filename], cwd=tmp, check=True)

    dialogs, controls, events = [], [], []
    def dialog(name, title, message, buttons):
        dialogs.append((name,50,50,365,185,3,'PSConsole Setup',buttons[0][0],buttons[0][0],buttons[-1][0]))
        controls.extend([
            (name,'Heading','Text',16,15,330,25,3,'','{\\HeadingFont}'+title,'',''),
            (name,'Body','Text',16,47,328,84,3,'',message,'','')])
        for i,(label,action) in enumerate(buttons):
            controls.append((name,label,'PushButton',350-85*(len(buttons)-i),148,78,22,3,'',label,
                             buttons[(i+1)%len(buttons)][0],''))
            if label in ('Repair','Remove'):
                events.append((name,label,'[REINSTALL]' if label=='Repair' else '[REMOVE]','ALL','1',1))
            events.append((name,label,'EndDialog',action,'1',2))

    dialog('Welcome','Install PSConsole [ProductVersion]',
           'Setup installs the server in [INSTALLDIR] and registers a stopped Windows service. '
           'After installation, open PSConsole Configuration from Start to configure accounts, optional integrations and HTTPS.',
           [('Install','Return'),('Cancel','Exit')])
    dialog('Maintain','Manage PSConsole',
           'Repair reinstalls application files. Remove uninstalls the service and program files. '
           'Both operations preserve the data folder. Verify service startup after repair.',
           [('Repair','Return'),('Remove','Return'),('Cancel','Exit')])
    dialog('Done','PSConsole setup finished',
           'For a new installation, open Start > PSConsole Configuration. Set up the administrator, select optional integrations, then configure HTTPS and check sign-in. '
           'After removal, any existing data remains on disk.', [('Finish','Return')])
    table('TextStyle','TextStyle FaceName Size Color StyleBits','s72 l32 i2 I4 I2','TextStyle',
          [('BodyFont','Segoe UI',9,0,0),('HeadingFont','Segoe UI',14,0,1)])
    table('Dialog','Dialog HCentering VCentering Width Height Attributes Title Control_First Control_Default Control_Cancel',
          's72 i2 i2 i2 i2 I4 L128 s50 S50 S50','Dialog',dialogs)
    table('Control','Dialog_ Control Type X Y Width Height Attributes Property Text Control_Next Help',
          's72 s50 s20 i2 i2 i2 i2 I4 S50 L0 S50 L50','Dialog_ Control',controls)
    table('ControlEvent','Dialog_ Control_ Event Argument Condition Ordering','s72 s50 s50 s255 S255 I2',
          'Dialog_ Control_ Event Argument Condition',events)
    sequence = check_output(['msiinfo','export','package.msi','InstallUISequence'],cwd=tmp,text=True)
    rows = [line.split('\t') for line in sequence.splitlines()[3:]]
    rows.extend([('Welcome','NOT Installed',1250),('Maintain','Installed AND NOT REMOVE AND NOT REINSTALL',1251),
                 ('Done','1',-1)])
    table('InstallUISequence','Action Condition Sequence','s72 S255 I2','Action',rows)
