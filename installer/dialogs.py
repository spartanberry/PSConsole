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
        dialogs.append((name,50,50,365,205,3,'PSConsole Setup',buttons[0][0],buttons[0][0],buttons[-1][0]))
        controls.extend([
            (name,'Brand','Text',18,12,330,14,3,'','{\\BrandFont}PSCONSOLE    /    WINDOWS SERVER','',''),
            (name,'Heading','Text',18,32,330,25,3,'','{\\HeadingFont}'+title,'',''),
            (name,'Body','Text',18,65,328,86,3,'',message,'','')])
        for i,(label,action) in enumerate(buttons):
            controls.append((name,label,'PushButton',350-85*(len(buttons)-i),166,78,24,3,'',label,
                             buttons[(i+1)%len(buttons)][0],''))
            if label in ('Repair','Remove'):
                events.append((name,label,'[REINSTALL]' if label=='Repair' else '[REMOVE]','ALL','1',1))
            events.append((name,label,'EndDialog',action,'1',2))

    dialog('Welcome','Install PSConsole [ProductVersion]',
           'Install the server in [INSTALLDIR]. On a new installation, the service stays stopped until you configure HTTPS. '
           'After installation, open PSConsole Configuration from Start to configure accounts, optional integrations and HTTPS.',
           [('Install','Return'),('Cancel','Exit')])
    dialog('Maintain','Manage PSConsole',
           'Repair reinstalls application files. Remove uninstalls the service and program files. '
           'Both operations preserve the data folder. Verify service startup after repair.',
           [('Repair','Return'),('Remove','Return'),('Cancel','Exit')])
    dialog('Done','PSConsole setup finished',
           'For a new installation, open Start > PSConsole Configuration. Set up the administrator, select optional integrations, then configure HTTPS and check sign-in. '
           'After removal, any existing data remains on disk.', [('Finish','Return')])
    dialog('UserExit','Setup cancelled','Run setup again when ready.',[('Close','Return')])
    dialog('FatalError','Setup failed','Check the Windows Application event log and prerequisites before retrying.',[('Close','Return')])
    dialogs.append(('Progress',50,50,365,100,1,'PSConsole Setup','Status','',''))
    controls.append(('Progress','Brand','Text',18,12,330,14,3,'','{\\BrandFont}PSCONSOLE    /    WINDOWS SERVER','',''))
    controls.append(('Progress','Status','Text',18,38,330,45,3,'','Updating PSConsole files and service. Please wait.','',''))
    dialogs.append(('ErrorDlg',50,50,365,165,65539,'PSConsole Setup','ErrorText','',''))
    controls.append(('ErrorDlg','ErrorText','Text',12,10,340,105,3,'','','',''))
    for label in ('Yes','No','Abort','Retry','Ignore','OK','Cancel'):
        control = label[0]
        controls.append(('ErrorDlg',control,'PushButton',150,125,65,20,3,'',label,'',''))
        events.append(('ErrorDlg',control,'EndDialog','Error'+label.capitalize(),'1',1))
    table('Error','Error Message','i2 L0','Error',[
        (1709,'[2]'),(1920,'Service [2] could not start. Check the service identity and Windows Application log.'),
        (1923,'Service [2] could not be installed. Check service registration and administrator privileges.')])
    table('TextStyle' ,'TextStyle FaceName Size Color StyleBits','s72 l32 i2 I4 I2','TextStyle',
          [('BodyFont','Segoe UI',9,'',0),('HeadingFont','Segoe UI',15,'',1),
           ('BrandFont','Segoe UI',9,'',1)])
    table('Dialog','Dialog HCentering VCentering Width Height Attributes Title Control_First Control_Default Control_Cancel',
          's72 i2 i2 i2 i2 I4 L128 s50 S50 S50','Dialog',dialogs)
    table('Control','Dialog_ Control Type X Y Width Height Attributes Property Text Control_Next Help',
          's72 s50 s20 i2 i2 i2 i2 I4 S50 L0 S50 L50','Dialog_ Control',controls)
    table('ControlEvent','Dialog_ Control_ Event Argument Condition Ordering','s72 s50 s50 s255 S255 I2',
          'Dialog_ Control_ Event Argument Condition',events)
    sequence = check_output(['msiinfo','export','package.msi','InstallUISequence'],cwd=tmp,text=True)
    rows = [line.split('\t') for line in sequence.splitlines()[3:]]
    rows.extend([('Welcome','NOT Installed',1250),('Maintain','Installed AND NOT REMOVE AND NOT REINSTALL',1251),
                 ('Progress','1',1290),('Done','1',-1),('UserExit','1',-2),('FatalError','1',-3)])
    table('InstallUISequence','Action Condition Sequence','s72 S255 I2','Action',rows)

    # Keep the registered identity and startup setting across removal of the old product.
    seq = check_output(['msiinfo','export','package.msi','InstallExecuteSequence'],cwd=tmp,text=True)
    actions = [line.split('\t') for line in seq.splitlines()[3:]]
    for row in actions:
        if row[0] == 'RemoveExistingProducts':
            row[2] = '1501'
        if row[0] == 'DeleteServices':
            row[1] = 'VersionNT AND NOT UPGRADINGPRODUCTCODE'
        if row[0] == 'InstallServices':
            row[1] = 'VersionNT AND NOT EXISTINGSERVICE'
        if row[0] == 'StartServices':
            row[1] = 'VersionNT AND (Installed OR WIX_UPGRADE_DETECTED) AND SERVICE_START = "#2" AND NOT REMOVE'
    table('InstallExecuteSequence','Action Condition Sequence','s72 S255 I2','Action',actions)
