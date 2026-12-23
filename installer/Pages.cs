using System;
using System.Text.RegularExpressions;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Security;
using System.Windows.Forms;

public static partial class Wizard {
    static readonly Color Ink=Color.FromArgb(18,43,67);
    static readonly Color Accent=Color.FromArgb(0,105,102);
    static readonly Color Canvas=Color.FromArgb(239,244,248);

    static void StylePage(Form page,string title,int height) {
        bool contrast=SystemInformation.HighContrast;
        page.BackColor=contrast ? SystemColors.Control : Canvas;
        page.ForeColor=contrast ? SystemColors.ControlText : Ink;
        page.Controls.Add(new Label {Text=title,Left=0,Top=0,Width=page.ClientSize.Width,Height=height,
            Anchor=AnchorStyles.Top|AnchorStyles.Left|AnchorStyles.Right,Padding=new Padding(22,0,0,0),
            TextAlign=ContentAlignment.MiddleLeft,Font=new Font("Segoe UI",16,FontStyle.Bold),
            BackColor=contrast ? SystemColors.Highlight : Ink,ForeColor=contrast ? SystemColors.HighlightText : Color.White});
    }

    static void StyleButton(Button button,bool primary=false) {
        if(SystemInformation.HighContrast) return;
        button.FlatStyle=FlatStyle.Flat;
        button.BackColor=primary ? Accent : Color.White;
        button.ForeColor=primary ? Color.White : Ink;
        button.FlatAppearance.BorderColor=primary ? Accent : Color.FromArgb(190,205,217);
        button.FlatAppearance.MouseOverBackColor=primary ? Color.FromArgb(0,83,82) : Color.FromArgb(222,241,243);
        button.FlatAppearance.MouseDownBackColor=primary ? Ink : Color.FromArgb(198,229,233);
    }

    static Button ActionButton(string text,int x,int y,int width=120) {
        var button=new Button {Text=text,Left=x,Top=y,Width=width,Height=35,FlatStyle=FlatStyle.System};
        StyleButton(button);
        return button;
    }

    static Button GuideButton(Form parent,int x,int y,string context="") {
        var help=ActionButton("Azure setup guide",x,y,168);
        help.Click+=(s,e)=>ShowGuide(parent,context);
        return help;
    }

    static void ShowGuide(Form parent,string context) {
        using(var guide=new Form {Text="Azure setup guide",Font=owner.Font,ClientSize=new Size(710,485),
                StartPosition=FormStartPosition.CenterParent,MinimizeBox=false,MinimumSize=new Size(520,410)}) {
            var tabs=new TabControl {Dock=DockStyle.Fill,Padding=new Point(8,6)};
            StylePage(guide,"Azure setup guide",52);
            guide.Controls[0].Dock=DockStyle.Top;
            var close=ActionButton("Close guide",0,0);
            close.Dock=DockStyle.Bottom;
            close.DialogResult=DialogResult.Cancel;
            guide.CancelButton=close;
            guide.Controls.Add(tabs);
            guide.Controls.Add(close);
            tabs.BringToFront();
            var chapters=new Dictionary<string,string> {
                {"Start here", @"Only configure the services you selected. No Azure account is needed for a local sign-in.

1. Open https://entra.microsoft.com in your browser. Switch to the directory that owns the servers' cloud services.

2. In Entra ID > App registrations, choose New registration. Use a separate app for each role requested by setup (Graph read, Graph write, Exchange). Select accounts in this organizational directory only. Leave redirect URI empty and register.

3. On Overview copy Directory (tenant) ID and Application (client) ID. Do not use Object ID. Both Graph apps use the same tenant.

Already registered? Open the existing app and review its grants. The wizard preserves existing files. Use the individual helpers for rotation."},
                {"Permissions", @"1. Select the app in App registrations > API permissions > Add a permission. Choose Microsoft Graph > Application permissions. Search for the exact names in the wizard. Add only those needed for this registration.

2. For Defender for Endpoint, choose APIs my organization uses > WindowsDefenderATP for Machine.Read.All and Alert.Read.All. XDR uses Microsoft Graph SecurityAlert.Read.All.

3. Have an authorized administrator review and grant tenant consent. Confirm Granted for your organization on each row. Return to setup only after consent. Setup cannot verify tenant grants.

Use separate read and write registrations. Device reassignment is optional. Leave the onboarding device blank if you skip device write access."},
                {"Client secrets", @"For each new Graph registration

1. Open Certificates & secrets > Client secrets > New client secret.
2. Enter a description and choose an expiry consistent with your rotation policy. Select Add.
3. Copy the Value immediately, not the Secret ID. Paste it only in the masked Client secret box for this app. If the value is no longer visible, create a replacement.
4. Record the expiry in your organization's credential manager. Clear the clipboard. Never include values in screenshots or logs.

The server protects these values with machine-scoped DPAPI. Restrict access to the data directory. A different server requires fresh credential entry."},
                {"Exchange", @"1. Create a separate Exchange registration. Add Office 365 Exchange Online > Application permissions > Exchange.ManageAsApp and grant tenant admin consent.
2. Have the Exchange administrator assign the app only the Exchange RBAC roles needed for managing the intended groups. Consent alone does not assign Exchange roles.
3. On the server install ExchangeOnlineManagement and a valid certificate with private key in Local Computer > Personal. Give the service identity read access to the key.
4. In the registration choose Certificates & secrets > Certificates > Upload certificate. Upload only the public .cer file.
5. Enter the application ID, initial tenant.onmicrosoft.com domain and certificate thumbprint in setup. No Exchange client secret is needed."},
                {"SharePoint", @"1. On the Graph write registration grant Microsoft Graph > Application permissions > Sites.Selected and obtain admin consent.
2. Ask a SharePoint administrator to grant this application's client ID write access on each specific inventory or tracking site. Tenant consent by itself gives no site access. In Microsoft Graph PowerShell, the administrator can use the following example after replacing the tenant, site and app ID. The full-control scope is for the administrator session only.

Connect-MgGraph -TenantId '<tenant-guid>' -Scopes Sites.FullControl.All
$site = Get-MgSite -SiteId 'contoso.sharepoint.com:/sites/ITOps'
New-MgSitePermission -SiteId $site.Id -BodyParameter @{
  roles = @('write')
  grantedToIdentities = @(@{application = @{id = '<graph-write-client-id>'; displayName = 'PSConsole-Graph-Write'}})
}
Get-MgSitePermission -SiteId $site.Id
Disconnect-MgGraph

Confirm the write grant matches the app ID. Use an existing list for this grant.
3. Prepare the list first. For inventory, collect its site ID, list ID and internal column names, which can differ from display labels. For tracking, collect the SharePoint host, site path and list name.
4. Verify the intended list opens after setup. Do not broaden permissions to all sites to resolve a missing site grant."}
            };
            if(!String.IsNullOrWhiteSpace(context)) chapters.Add("This step",context);
            foreach(var chapter in chapters) {
                var tab=new TabPage(chapter.Key) {BackColor=SystemColors.Window};
                tab.Controls.Add(new TextBox {Dock=DockStyle.Fill,Multiline=true,ReadOnly=true,
                    BackColor=SystemColors.Window,ForeColor=SystemColors.WindowText,ScrollBars=ScrollBars.Vertical,BorderStyle=BorderStyle.None,
                    Text=chapter.Value.Replace("\r\n","\n").Replace("\n","\r\n"),Font=new Font("Segoe UI",11)});
                tab.Padding=new Padding(16);
                tabs.TabPages.Add(tab);
            }
            if(chapters.ContainsKey("This step")) tabs.SelectedIndex=tabs.TabCount-1;
            guide.ShowDialog(parent);
        }
    }

    // Columns are caption, kind and initial value. Secrets never use initial values.
    public static Hashtable Collect(string title,string hint,string[] labels,string[] kinds,string[] defaults) {
        Notes.Clear();
        using(var page=new Form {Text="PSConsole configuration",Font=owner.Font,ClientSize=new Size(720,570),
            StartPosition=FormStartPosition.CenterParent,FormBorderStyle=FormBorderStyle.FixedDialog,MaximizeBox=false}) {
            var body=new Panel {Left=20,Top=78,Width=680,Height=419,AutoScroll=true,BackColor=SystemColors.Window};
            StylePage(page,title,58);
            var save=ActionButton("Continue",574,516);
            StyleButton(save,true);
            var cancel=ActionButton("Cancel",444,516);
            cancel.DialogResult=DialogResult.Cancel;
            page.Controls.AddRange(new Control[]{body,GuideButton(page,20,516,hint),cancel,save});
            page.CancelButton=cancel;
            var info=new Label {Text=hint,AutoSize=true,MinimumSize=new Size(616,0),MaximumSize=new Size(616,0),Left=16,Top=14,ForeColor=SystemInformation.HighContrast ? SystemColors.WindowText : Ink,BackColor=SystemInformation.HighContrast ? SystemColors.Window : Canvas,Padding=new Padding(10)};
            if(SystemInformation.HighContrast) body.ForeColor=SystemColors.WindowText;
            body.Controls.Add(info);
            int y=info.Top+info.GetPreferredSize(new Size(616,0)).Height+15;
            var controls=new List<Control>();
            for(int i=0;i<labels.Length;i++) {
                Control c;
                if(kinds[i]=="check" || kinds[i]=="consent") {
                    c=new CheckBox {Text=labels[i],Checked=defaults[i]=="y",Left=16,Top=y,Width=615,Height=34};
                } else {
                    body.Controls.Add(new Label {Text=labels[i],Left=16,Top=y,Width=285,Height=40,UseMnemonic=false});
                    c=new TextBox {Left=306,Top=y,Width=326,UseSystemPasswordChar=kinds[i]=="secret",
                        Text=kinds[i]=="secret"?"":defaults[i],AccessibleName=labels[i]};
                }
                c.TabIndex=i;
                controls.Add(c);
                body.Controls.Add(c);
                y+=kinds[i]=="check"?35:46;
            }
            var result=new Hashtable();
            save.Click+=(s,e)=>{
                for(int i=0;i<controls.Count;i++){
                    var c=controls[i];
                    string v=c.Text.Trim(), error=null;
                    int port;
                    Guid id;
                    switch(kinds[i]){
                        case "domain": if(!Regex.IsMatch(v,@"(?i)^[a-z0-9-]+\.onmicrosoft\.com$")) error="Use the initial tenant domain, for example contoso.onmicrosoft.com."; break;
                        case "thumb":
                            c.Text=Regex.Replace(v,@"[\s:\u200e\u200f]","");
                            if(!Regex.IsMatch(c.Text,"(?i)^[a-f0-9]{40}$")) error="Paste the 40 hexadecimal digits from the certificate thumbprint.";
                            break;
                        case "hosts": if(!Regex.IsMatch(v,"(?i)^[a-z0-9.-]+(, *[a-z0-9.-]+)*$")) error="Separate host names with commas, for example hv01, hv02."; break;
                        case "origin": if(!Regex.IsMatch(v,"(?i)^https://[a-z0-9.-]+(:[0-9]+)?/?$")) error="Use an HTTPS address without a path, for example https://console.example.org:8443."; break;
                        case "smtpUser": if(v!="" && !((CheckBox)controls[i-1]).Checked) error="Enable STARTTLS or clear the username to use a relay."; break;
                        case "dns": if(Uri.CheckHostName(v)!=UriHostNameType.Dns) error="Enter a DNS name without a port or path."; break;
                        case "required": if(v=="") error="Enter a value."; break;
                        case "guid": if(!Guid.TryParseExact(v,"D",out id)) error="Enter a GUID with hyphens."; break;
                        case "port": if(!Regex.IsMatch(v,"^[0-9]{1,5}$")||!int.TryParse(v,out port)||port<1||port>65535) error="Enter a port from 1 to 65535 using digits only."; break;
                        case "secret": if(v=="") error="Enter the secret value."; break;
                        case "consent": if(!((CheckBox)c).Checked) error="Confirm the grants or cancel and return later."; break;
                    }
                    if(labels[i]=="Password" && c.Text.Length<8) error="Use at least eight characters.";
                    if(labels[i]=="Confirm password" && c.Text!=controls[i-1].Text) error="Passwords must match.";
                    if(error!=null){c.Focus();MessageBox.Show(page,labels[i]+"\n"+error,"Check entry");return;}
                }
                for(int i=0;i<controls.Count;i++) {
                    var c=controls[i];
                    if(kinds[i]=="secret"){
                        var value=new SecureString();
                        foreach(char ch in c.Text) value.AppendChar(ch);
                        value.MakeReadOnly();
                        result[i]=value;
                    } else result[i]=c is CheckBox box ? (box.Checked?"y":"n") : c.Text.Trim();
                }
                page.DialogResult=DialogResult.OK;
            };
            if(title=="Choose optional integrations") save.Text="Review";
            page.AcceptButton=save;
            page.Shown+=(s,e)=>controls[0].Focus();
            var outcome=page.ShowDialog(owner);
            foreach(var c in controls) if(c is TextBox t && t.UseSystemPasswordChar) t.Clear();
            if(outcome!=DialogResult.OK){cancelled=true;throw new OperationCanceledException();}
            return result;
        }
    }
}
