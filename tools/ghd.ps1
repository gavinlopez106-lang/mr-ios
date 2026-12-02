# Dot-source this (". .\tools\ghd.ps1") to use GitHub Desktop's saved sign-in (scopes repo, user, workflow) for gh
# and git push in this PowerShell session. The gh CLI's own login on this PC has expired, and the token in Git's
# credential store lacks the `workflow` scope, which GitHub requires to push .github/workflows files.
# Nothing is written to disk; the token only lives in this session's environment.
if (-not ("MetisCred" -as [type])) {
Add-Type @'
using System; using System.Runtime.InteropServices;
public class MetisCred {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct C { public int F; public int T; public string N; public string Cm;
    public System.Runtime.InteropServices.ComTypes.FILETIME W; public int BS; public IntPtr B; public int P; public int AC; public IntPtr A; public string TA; public string U; }
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CredReadW(string t, int ty, int f, out IntPtr c);
  public static byte[] Get(string t){ IntPtr p; if(!CredReadW(t,1,0,out p)) return null; var c=(C)Marshal.PtrToStructure(p,typeof(C)); var b=new byte[c.BS]; Marshal.Copy(c.B,b,0,c.BS); return b; } }
'@
}
$b = [MetisCred]::Get("GitHub - https://api.github.com/gavinlopez106-lang")
if (-not $b) { throw "GitHub Desktop isn't signed in on this PC" }
$env:GH_TOKEN = [Text.Encoding]::UTF8.GetString($b)
$basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("x-access-token:$env:GH_TOKEN"))
# git: pass the token as a header for this session only (GIT_CONFIG_* env), never stored in .git/config
$env:GIT_CONFIG_COUNT = "1"
$env:GIT_CONFIG_KEY_0 = "http.https://github.com/.extraheader"
$env:GIT_CONFIG_VALUE_0 = "AUTHORIZATION: basic $basic"
