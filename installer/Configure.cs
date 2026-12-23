using System;
using System.Drawing;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Security;
using System.Windows.Forms;
using System.Text;

public static partial class Wizard {
    static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;
    static readonly StringBuilder Notes = new StringBuilder();
    static Form owner;
    static bool cancelled;

    [STAThread]
    public static void Main() {
        Application.EnableVisualStyles();
        using (owner = new Form { Text="PSConsole configuration", ClientSize=new Size(620,462),
            StartPosition=FormStartPosition.CenterScreen, Font=new Font("Segoe UI",10), MaximizeBox=false,
            FormBorderStyle=FormBorderStyle.FixedDialog }) {
            StylePage(owner,"Set up PSConsole",64);
            string[] titles = {"01     Administrator and directory", "02     Integrations  (optional)",
                "03     HTTPS and service startup", "04     Check HTTPS sign-in"};
            string[] modes = {"Core","Options","Service","Check"};
            for(int i=0;i<modes.Length;i++) {
                var mode=modes[i];
                var button=new Button {Text=titles[i], AccessibleName="Step "+(i+1)+" "+titles[i].Substring(2).Trim(), Left=26, Top=82+i*59, Width=565, Height=47,
                    TextAlign=ContentAlignment.MiddleLeft, Padding=new Padding(12,0,0,0)};
                StyleButton(button);
                button.Click += (s,e) => Run(mode);
                owner.Controls.Add(button);
            }
            owner.Controls.Add(new Label {Left=28, Top=330, Width=560, Height=64,
                Text="Existing settings are retained. Set up HTTPS before checking sign-in. Add integrations later from Start > PSConsole Configuration."});
            owner.Controls.Add(GuideButton(owner,26,403));
            Application.Run(owner);
        }
    }

    static void Run(string mode) {
        Notes.Clear();
        cancelled=false;
        try {
            using(var rs=RunspaceFactory.CreateRunspace()) {
                rs.ThreadOptions=PSThreadOptions.UseCurrentThread;
                rs.ApartmentState=System.Threading.ApartmentState.STA;
                rs.Open();
                using(var ps=PowerShell.Create()) {
                    ps.Runspace=rs;
                    ps.AddCommand(Path.Combine(Root,"Configure.ps1")).AddParameter("Mode",mode);
                    ps.Invoke();
                    if(ps.HadErrors) throw new InvalidOperationException("Check the prerequisites and retry.");
                }
            }
            MessageBox.Show(owner, Notes.Length==0 ? "Step complete." : Notes.ToString(), "PSConsole");
        } catch(Exception ex) {
            if(cancelled) {
                MessageBox.Show(owner,"Cancelled. Previously saved settings are retained.","PSConsole");
                return;
            }
            var err = ex as RuntimeException;
            string detail = "Check file permissions, prerequisites and the Windows Application event log.";
            if(ex is PSSecurityException || err?.ErrorRecord?.CategoryInfo.Category == ErrorCategory.SecurityError)
                detail = "Windows policy blocked a script. Use an approved signed build or contact your administrator.";
            else if(err?.ErrorRecord?.FullyQualifiedErrorId == err?.Message && err != null &&
                    err.ErrorRecord?.InvocationInfo?.Line?.Contains("throw ") == true)
                detail = err.Message;
            MessageBox.Show(owner, "Step stopped. Completed files are retained.\n"+Notes+"\n"+detail,"PSConsole");
        } finally { Notes.Clear(); }
    }

    public static void Note(string text) { Notes.AppendLine(text); }
    public static object Ask(string caption,bool secret) {
        if(!secret && (caption.EndsWith("[y/N]") || caption.EndsWith("(y/N)") || caption.EndsWith("(Y/n)"))) {
            string message = Notes.ToString()+"\n"+caption.Substring(0,caption.Length-5).Trim();
            Notes.Clear();
            var choice = MessageBox.Show(owner,message,"PSConsole setup",MessageBoxButtons.YesNoCancel,
                MessageBoxIcon.Question,MessageBoxDefaultButton.Button2);
            if(choice==DialogResult.Cancel){cancelled=true;throw new OperationCanceledException();}
            return choice==DialogResult.Yes?"y":"n";
        }
        using(var page=new Form { Text="PSConsole setup", ClientSize=new Size(650,500),
            StartPosition=FormStartPosition.CenterParent, Font=owner.Font,
            FormBorderStyle=FormBorderStyle.FixedDialog, MaximizeBox=false, MinimizeBox=false }) {
            StylePage(page,"PSConsole setup",52);
            var help=new TextBox { BackColor=SystemColors.Window,Left=20,Top=66,Width=610,Height=237,ReadOnly=true,Multiline=true,
                ScrollBars=ScrollBars.Vertical,Text=Notes.ToString(),TabStop=true,AccessibleName="Setup instructions",ForeColor=SystemColors.WindowText };
            Notes.Clear();
            var field=new TextBox { Left=20,Top=375,Width=610,UseSystemPasswordChar=secret,ForeColor=SystemColors.WindowText,AccessibleName=caption,TabIndex=0 };
            var next=new Button { Left=510,Top=435,Width=120,Height=35,Text="Continue",DialogResult=DialogResult.OK };
            var cancel=new Button { Left=375,Top=435,Width=120,Height=35,Text="Cancel",DialogResult=DialogResult.Cancel };
            StyleButton(next,true);
            StyleButton(cancel);
            page.Controls.AddRange(new Control[]{help,new Label{Left=20,Top=316,Width=610,Height=55,Text=caption},field,next,cancel});
            page.Controls.Add(GuideButton(page,20,435,help.Text));
            page.AcceptButton=next;
            page.CancelButton=cancel;
            page.ActiveControl=field;
            if(page.ShowDialog(owner)!=DialogResult.OK) {
                field.Clear();
                cancelled=true;
                throw new OperationCanceledException();
            }
            if(!secret) return field.Text;
            var value=new SecureString();
            foreach(char c in field.Text) value.AppendChar(c);
            field.Clear();
            value.MakeReadOnly();
            return value;
        }
    }
}
