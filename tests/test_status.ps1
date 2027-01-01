# test_status.ps1 - headless test of the logic in Bluetti-Pie-Windows-Status.ps1 (no Pi, no ssh needed)
# Run on Linux with PowerShell 7 (needs python3 and bash):
#   pwsh ./test_status.ps1 ./Bluetti-Pie-Windows-Status.ps1
param([string]$Status = './Bluetti-Pie-Windows-Status.ps1')
$ErrorActionPreference = 'Stop'

$statusPath = (Resolve-Path $Status).Path
. $statusPath -NoRun -NoPause

$script:fail = 0
function Check([string]$name, [bool]$ok, [string]$detail = '') {
    if (-not $ok) { $script:fail++ }
    '{0,-5} {1} {2}' -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $name, $detail
}

# --- host name handling ------------------------------------------------------------------------
Check 'bare name gets .local' ((ConvertTo-MdnsHost 'bluetti-pie') -ceq 'bluetti-pie.local')
Check 'url, port and path stripped' ((ConvertTo-MdnsHost 'http://pi.local:8123/x') -ceq 'pi.local')
Check 'https prefix stripped' ((ConvertTo-MdnsHost 'https://Pi') -ceq 'Pi.local')
Check 'IPv4 address unchanged' ((ConvertTo-MdnsHost '192.168.0.151') -ceq '192.168.0.151')
Check 'whitespace trimmed' ((ConvertTo-MdnsHost '  pi.local  ') -ceq 'pi.local')

# --- why SSH login failed ----------------------------------------------------------------------
Check 'key-only server' ((Get-LoginProblem 'blue@pi: Permission denied (publickey).') -ceq 'keyonly')
Check 'password allowed' ((Get-LoginProblem 'blue@pi: Permission denied (publickey,password).') -ceq 'password')
Check 'keyboard-interactive allowed' ((Get-LoginProblem 'Permission denied (publickey,keyboard-interactive).') -ceq 'password')
Check 'changed host key' ((Get-LoginProblem '@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @') -ceq 'hostkey')
Check 'host key verification failed' ((Get-LoginProblem 'Host key verification failed.') -ceq 'hostkey')
Check 'no answer = unreachable' ((Get-LoginProblem 'ssh: connect to host pi port 22: Connection timed out') -ceq 'unreachable')
Check 'empty error = unreachable' ((Get-LoginProblem '') -ceq 'unreachable')

# --- network checks against a throwaway local web server ---------------------------------------
$web = 18123
$closed = 18124
$srv = Start-Process python3 -ArgumentList '-m', 'http.server', "$web", '--bind', '127.0.0.1' -PassThru -RedirectStandardOutput /tmp/test_status_web.out -RedirectStandardError /tmp/test_status_web.err
try {
    $up = $false
    for ($i = 0; $i -lt 20 -and -not $up; $i++) { Start-Sleep -Milliseconds 250; $up = Test-TcpPort '127.0.0.1' $web }
    Check 'open TCP port detected' $up
    $ha = Test-HaHttp '127.0.0.1' $web
    Check 'HTTP answer = Home Assistant up' ($ha.Up -and $ha.Message -match 'HTTP 200') $ha.Message
} finally {
    Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue
}
# an error page is an answer, but Home Assistant is not up; "not found" and the like still count as up
$errPy = Join-Path ([System.IO.Path]::GetTempPath()) 'test_status_answer.py'
Set-Content -Path $errPy -Value @'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(int(sys.argv[2]))
        self.end_headers()
    def log_message(self, *a):
        pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
'@
foreach ($case in 503, 404) {
    $p = 18125 + [int]($case -eq 404)
    $srv2 = Start-Process python3 -ArgumentList $errPy, "$p", "$case" -PassThru
    try {
        $up = $false
        for ($i = 0; $i -lt 20 -and -not $up; $i++) { Start-Sleep -Milliseconds 250; $up = Test-TcpPort '127.0.0.1' $p }
        $h = Test-HaHttp '127.0.0.1' $p
        if ($case -eq 503) { Check 'HTTP 503 = something answers, but not up' (-not $h.Up -and $h.Answered -and $h.Message -match 'HTTP 503') $h.Message }
        else { Check 'HTTP 404 = up' ($h.Up -and $h.Answered -and $h.Message -match 'HTTP 404') $h.Message }
    } finally {
        Stop-Process -Id $srv2.Id -Force -ErrorAction SilentlyContinue
    }
}
Remove-Item $errPy -ErrorAction SilentlyContinue
Check 'closed TCP port detected' (-not (Test-TcpPort '127.0.0.1' $closed 1000))
$ha2 = Test-HaHttp '127.0.0.1' $closed
Check 'no HTTP answer = not up' (-not $ha2.Up -and -not $ha2.Answered)

if (Test-PiPing '127.0.0.1') { Check 'ping localhost' $true } else { 'SKIP  ping localhost (no ICMP in this environment)' }
Check 'unresolvable name is not up' (-not (Test-PiPing 'no-such-host.invalid'))

# --- the script sent to the Pi -----------------------------------------------------------------
Check 'remote script has no CR' (-not $RemoteScript.Contains("`r"))
$cmd = Get-RemoteCommand
Check 'remote command is one safe line' ($cmd -cmatch '^echo [A-Za-z0-9+/=]+ \| base64 -d \| bash$') ($cmd.Length.ToString() + ' chars')
$b64 = $cmd.Split(' ')[1]
$decoded = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
Check 'base64 round trip' ($decoded -ceq $RemoteScript)
$tmp = [System.IO.Path]::GetTempFileName()
[System.IO.File]::WriteAllText($tmp, $decoded, [System.Text.UTF8Encoding]::new($false))
& bash -n $tmp
Check 'remote script passes bash -n' ($LASTEXITCODE -eq 0)
Remove-Item $tmp

''
if ($script:fail) { "FAILED: $script:fail check(s)"; exit 1 }
'ALL PASSED'
