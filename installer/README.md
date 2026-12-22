# PSConsole MSI preview

Use a disposable x64 Windows Server with Desktop Experience, .NET Framework 4.8,
Windows PowerShell 5.1 and a policy that permits the reviewed scripts. This
unsigned development build is for lab testing. Keep a snapshot and a backup of
data and service settings. Do not install over a manually registered service.

## Install and configure

1. Double-click the MSI and choose Install. Windows Installer puts the server
   under Program Files and registers a stopped PSConsole service.
2. Open **PSConsole Configuration** from Start as an administrator. Configure
   the local administrator, then optionally directory access and integrations.
   The [add-on guide](../docs/ADMIN-GUIDE.md#optional-add-on-wizard) covers
   application registrations and consent. Leave existing settings intact on reruns.
3. Use the HTTPS step to select a machine certificate or import a PFX. Confirm
   the DNS name and access for the virtual service account. Allow startup time,
   then check HTTPS and sign in from a browser. The service uses port 443.
4. Review access to the data directory and certificate key. The virtual account
   uses the computer identity for network access. Evaluate any AD group rights
   independently before connecting to production resources.

For software distribution, use `msiexec /i PSConsole-2.0.0-x64.msi /qn` to
install files and register the service only. Initial credentials and HTTPS
configuration remain interactive. Never pass credentials to MSI properties.

## Build and inspect

Use a clean checkout with Python 3.10+, the .NET 10 SDK and msitools 0.106
(including wixl, msibuild, msiinfo and msiextract). Run from the repository root.

```
python3 installer/build.py
python3 installer/verify.py dist/PSConsole-2.0.0-x64.msi
```

The build compiles a .NET Framework configuration app, embeds server files in
one cabinet and compares extracted files against the staging tree. Review the
payload before signing. Increase the three-part VERSION for each new MSI release.

## Disposable Windows validation

- Run setup on a fresh VM, cancel once and retry. Confirm no service starts
  before configuration. Verify file access as an ordinary user and service user.
- Use synthetic accounts and a lab CA. Test login, denied requests, a bad PFX,
  certificate access and reboot. Check that setup logs contain no credentials.
- Interrupt setup after the first completed file. Reopen configuration, decline
  replacement, and verify the previous file hash. Test optional integrations
  with lab resources. Check failed configuration can be retried.
- Test a higher version, repair and removal. Compare data hashes and confirm the
  previous service registration is removed. Verify startup type and restart the
  service after maintenance. Reapply HTTPS setup if needed. Test a blocked downgrade.
- Uninstall from Apps and Features. Retain data, logs and certificates for
  intentional recovery. Restore the snapshot for rollback. For a same-machine
  rebuild, reinstall the previous MSI and restore the matching protected data.
  Re-enter machine-bound secrets on a replacement host.

## Grouped setup and Azure help

For local-only setup, open **Configure administrator and directory**, enter the
username and password twice on one form, then answer **No** to directory login.
Skip optional integrations and go straight to HTTPS. Existing core files are
kept. To change an existing directory configuration, use Config in PSConsole.

**Choose optional integrations** opens a checklist. Select the services you
use and choose **Review** to see dependencies before saving. Identity details
and consent appear together for each Graph registration. Each app still needs
its own client ID. Secret fields are masked. If you cancel, existing files and
completed steps remain. Reopen the same section to resume.

Open **Azure setup guide** from the main window or a form. The guide is bundled
in the configuration application and works offline. The **This step** tab
shows the current form's guidance, including the permissions for the selected
Graph registration. Close the guide to return to the unchanged form.
The guide does not create apps, grant consent or test tenant access.

Microsoft references for administrators include
[app registration](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app),
[credentials](https://learn.microsoft.com/en-us/entra/identity-platform/how-to-add-credentials),
[Graph permissions](https://learn.microsoft.com/en-us/graph/permissions-reference),
[SharePoint selected permissions](https://learn.microsoft.com/en-us/graph/permissions-selected-overview)
and [Exchange app-only authentication](https://learn.microsoft.com/en-us/powershell/exchange/app-only-auth-powershell-v2).
