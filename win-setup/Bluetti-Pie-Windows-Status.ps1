# Bluetti Pie - Windows status checker (Windows PowerShell 5.1 or PowerShell 7)
# Port of bluetti-pie-status.py. Run it after setup to watch the Pi build itself:
#   1. waits for the Pi to answer a ping
#   2. checks whether Home Assistant is up
#   3. if not, logs in over SSH and shows how far the build has got
#
# Start it with:  right-click this file > Run with PowerShell
#            or:  powershell -ExecutionPolicy Bypass -File .\Bluetti-Pie-Windows-Status.ps1
# Options:         -HostName bluetti-pie.local   -User blue   -Timeout 300   -NoPause
#
# SSH uses the ssh.exe that comes with Windows 10/11 (Settings > Apps > Optional features > OpenSSH Client).
# If you set a password in the setup tool, ssh asks for it itself; typing is hidden.
param(
    [string]$HostName = 'pie-test.local',
    [int]$Port = 8123,
    [int]$SshPort = 22,
    [string]$User,
    [int]$Interval = 10,
    [int]$Timeout = 120,
    [int]$SshTimeout = 60,
    [switch]$NoPause,
    [switch]$NoRun
)

$DefaultUser = 'blue'
$HostNameGiven = $PSBoundParameters.ContainsKey('HostName')   # false when started by double-click
$DefaultPass = 'etti'

# Runs on the Pi (bash). Sent as one base64 line so quoting and line endings cannot go wrong.
$RemoteScript = @'
echo "=== cloud-init status ==="
cloud-init status 2>/dev/null || true

echo ""
echo "=== /var/log/bluetti-deploy.log ==="
if [ -f /var/log/bluetti-deploy.log ]; then
  if grep -qE '^DEPLOY OK$' /var/log/bluetti-deploy.log; then
    echo "STATUS: DEPLOY OK found in /var/log/bluetti-deploy.log"
    echo "--- Versions installed ---"
    grep -E '^using ' /var/log/bluetti-deploy.log || true
    tail -n 25 /var/log/bluetti-deploy.log
    echo ""
    echo "=== docker ps ==="
    docker ps -a 2>&1 || true
    echo ""
    echo "=== homeassistant docker logs (last 40 lines) ==="
    docker logs --tail=40 homeassistant 2>&1 || true
  else
    echo "STATUS: DEPLOY OK not yet reached (build in progress or failed)"
    echo "--- Versions installed so far ---"
    grep -E '^using ' /var/log/bluetti-deploy.log || echo "(none yet)"
    echo "--- Last 35 lines of /var/log/bluetti-deploy.log ---"
    tail -n 35 /var/log/bluetti-deploy.log
    echo ""
    echo "--- Matching error/fail lines ---"
    m=$(grep -iE 'fail|error|fatal|err:|permission denied|could not resolve|unable to locate' /var/log/bluetti-deploy.log | tail -n 25)
    if [ -n "$m" ]; then printf '%s\n' "$m"; else echo "No obvious error lines matched."; fi
  fi
else
  echo "STATUS: /var/log/bluetti-deploy.log does not exist yet."
  if [ -f /var/log/cloud-init-output.log ]; then
    echo "--- Last 30 lines of /var/log/cloud-init-output.log ---"
    # The log is not readable by every account; sudo -n never stops to ask for a password.
    sudo -n tail -n 30 /var/log/cloud-init-output.log 2>/dev/null || tail -n 30 /var/log/cloud-init-output.log
  fi
fi
'@
$RemoteScript = $RemoteScript.Replace("`r`n", "`n")

# ------------------------------------------------------------------------------ helpers
function ConvertTo-MdnsHost([string]$Raw) {
    $h = $Raw.Trim()
    if ($h.StartsWith('http://')) { $h = $h.Substring(7) }
    elseif ($h.StartsWith('https://')) { $h = $h.Substring(8) }
    $h = $h.Split('/')[0].Split(':')[0].Trim()
    if (-not $h.Contains('.')) { $h = "$h.local" }
    return $h
}

function Test-PiPing([string]$Target) {
    $p = New-Object System.Net.NetworkInformation.Ping
    try { return ($p.Send($Target, 2000).Status -eq [System.Net.NetworkInformation.IPStatus]::Success) }
    catch { return $false }
    finally { $p.Dispose() }
}

function Test-TcpPort([string]$Target, [int]$PortNumber, [int]$TimeoutMs = 2500) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $c.BeginConnect($Target, $PortNumber, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return $false }
        $c.EndConnect($ar)
        return $true
    } catch { return $false } finally { $c.Close() }
}

# Returns Up (true/false), Answered (true when any HTTP answer came back) and Message.
# A server error (HTTP 500 and above) is an answer, but Home Assistant is not up: the build is then looked at.
function Test-HaHttp([string]$Target, [int]$PortNumber) {
    $url = "http://${Target}:$PortNumber/"
    try {
        $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 4
        return [pscustomobject]@{ Up = $true; Answered = $true; Message = "Home Assistant is UP at $url (HTTP $([int]$r.StatusCode))." }
    } catch {
        $resp = $_.Exception.Response
        if ($resp) {
            $code = [int]$resp.StatusCode
            if ($code -lt 500) { return [pscustomobject]@{ Up = $true; Answered = $true; Message = "Home Assistant answers at $url (HTTP $code)." } }
            return [pscustomobject]@{ Up = $false; Answered = $true; Message = "Something answers at $url, but with an error (HTTP $code). Home Assistant may still be starting." }
        }
        return [pscustomobject]@{ Up = $false; Answered = $false; Message = "Home Assistant is not answering on $url ($($_.Exception.Message))." }
    }
}

# Asks for the Pi's name or address when the default name was not found. Returns '' if the user gives up.
function Read-PiAddress {
    while ($true) {
        Write-Host ''
        Write-Host 'If you chose your own hostname in the setup tool, type it here.'
        Write-Host "Otherwise type the Pi's address from your router's list of devices, for example 192.168.1.50."
        $a = (Read-Host 'Pi name or address (press Enter to stop)').Trim()
        if (-not $a) { return '' }
        $h = ConvertTo-MdnsHost $a
        if ($h -cmatch '\A[A-Za-z0-9][A-Za-z0-9._-]*\z') { return $h }
        Write-Host "'$a' is not a usable host name or address." -ForegroundColor Yellow
    }
}

function Wait-ForServer([string]$Target, [int]$Every, [int]$Max) {
    Write-Host ''
    Write-Host "[1/2] Checking that $Target is reachable (every ${Every}s, gives up after ${Max}s; Ctrl+C to cancel)..."
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $attempt = 0
    while ($true) {
        $attempt++
        if (Test-PiPing $Target) { Write-Host "Server up: $Target answered a ping (attempt $attempt)."; return $true }
        $remaining = $Max - $sw.Elapsed.TotalSeconds
        if ($remaining -le 0) { Write-Host "Gave up after ${Max}s: $Target did not answer a ping."; return $false }
        $sleep = [math]::Min($Every, $remaining)
        Write-Host "  No answer yet (attempt $attempt); trying again in $([int][math]::Round($sleep))s..."
        Start-Sleep -Milliseconds ([int]($sleep * 1000))
    }
}

function Wait-ForSshPort([string]$Target, [int]$PortNumber, [int]$Every, [int]$Max) {
    Write-Host "Waiting for SSH (port $PortNumber) on $Target (up to ${Max}s; Ctrl+C to cancel)..."
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $attempt = 0
    while ($true) {
        $attempt++
        if (Test-TcpPort $Target $PortNumber) { Write-Host "SSH port $PortNumber is open on $Target (attempt $attempt)."; return $true }
        $remaining = $Max - $sw.Elapsed.TotalSeconds
        if ($remaining -le 0) { Write-Host "SSH port $PortNumber still closed or unreachable on $Target after ${Max}s."; return $false }
        $sleep = [math]::Min($Every, $remaining)
        Write-Host "  SSH not ready yet (attempt $attempt); trying again in $([int][math]::Round($sleep))s..."
        Start-Sleep -Milliseconds ([int]($sleep * 1000))
    }
}

# ------------------------------------------------------------------------------ ssh
function Get-SshBaseArgs([int]$PortNumber) {
    return @('-p', "$PortNumber", '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=8', '-o', 'LogLevel=ERROR')
}

# Runs ssh without a terminal prompt (callers pass BatchMode=yes) and captures the result.
function Invoke-SshCapture([string[]]$SshArgs, [int]$TimeoutSec = 30) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:Ssh
    $psi.Arguments = ($SshArgs -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    try { $p = [System.Diagnostics.Process]::Start($psi) } catch { return [pscustomobject]@{ Code = -1; Out = ''; Err = $_.Exception.Message } }
    $o = $p.StandardOutput.ReadToEndAsync()
    $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        try { $p.Kill() } catch { }
        return [pscustomobject]@{ Code = -1; Out = ''; Err = 'timeout' }
    }
    $p.WaitForExit()
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $o.Result; Err = $e.Result }
}

function Test-KeyAuth([string]$Target, [string]$Username, [int]$PortNumber) {
    $r = Invoke-SshCapture ((Get-SshBaseArgs $PortNumber) + @('-o', 'BatchMode=yes', "$Username@$Target", 'true'))
    return ($r.Code -eq 0)
}

# Why key login failed: 'hostkey', 'keyonly', 'password' or 'unreachable'
function Get-LoginProblem([string]$Err) {
    if ($Err -cmatch 'HOST IDENTIFICATION HAS CHANGED' -or $Err -cmatch 'Host key verification failed') { return 'hostkey' }
    $m = [regex]::Match($Err, 'Permission denied \(([^)]*)\)')
    if ($m.Success) {
        $methods = @($m.Groups[1].Value.Split(',') | ForEach-Object { $_.Trim() })
        if ($methods -ccontains 'password' -or $methods -ccontains 'keyboard-interactive') { return 'password' }
        return 'keyonly'
    }
    return 'unreachable'
}

function Find-LoginProblem([string]$Target, [string]$Username, [int]$PortNumber) {
    $r = Invoke-SshCapture ((Get-SshBaseArgs $PortNumber) + @('-o', 'BatchMode=yes', '-o', 'PreferredAuthentications=none', "$Username@$Target", 'true'))
    return (Get-LoginProblem $r.Err)
}

function Get-RemoteCommand {
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($RemoteScript))
    return "echo $b64 | base64 -d | bash"
}

if ($NoRun) { return }

# ------------------------------------------------------------------------------ main
function Invoke-Main {
    $target = ConvertTo-MdnsHost $HostName
    if ($target -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]*\z') { throw "'$HostName' is not a usable host name or address." }

    while (-not (Wait-ForServer $target $Interval $Timeout)) {
        # Started without -HostName (a double-click): ask, in case another hostname was chosen or .local names do not work here.
        if ($HostNameGiven) { $script:ExitCode = 1; return }
        $target = Read-PiAddress
        if (-not $target) { $script:ExitCode = 1; return }
    }

    Write-Host ''
    Write-Host "[2/2] Checking Home Assistant on ${target}:$Port..."
    $ha = Test-HaHttp $target $Port
    if (-not $ha.Up -and -not $ha.Answered -and (Test-TcpPort $target $Port)) {
        $ha = [pscustomobject]@{ Up = $true; Answered = $false; Message = "Home Assistant port $Port is open on $target (still starting up)." }
    }
    Write-Host $ha.Message
    if ($ha.Up) {
        Write-Host "Open  http://${target}:$Port  in your browser."
        $script:ExitCode = 0; return
    }

    Write-Host ''
    Write-Host 'Home Assistant is not up yet. Checking SSH access to look at the build...'
    $sshCmd = Get-Command ssh.exe -ErrorAction SilentlyContinue
    if (-not $sshCmd) {
        Write-Host 'This PC has no ssh.exe. Turn it on under Settings > Apps > Optional features > OpenSSH Client, then run this again.' -ForegroundColor Yellow
        $script:ExitCode = 1; return
    }
    $script:Ssh = $sshCmd.Source
    if (-not (Wait-ForSshPort $target $SshPort 5 $SshTimeout)) { $script:ExitCode = 1; return }

    $u = $User
    if (-not $u) {
        $u = (Read-Host "SSH username [$DefaultUser]").Trim()
        if (-not $u) { $u = $DefaultUser }
    }
    if ($u -cnotmatch '\A[a-z_][a-z0-9_-]*\z') { throw "'$u' is not a valid Linux username." }

    if (Test-KeyAuth $target $u $SshPort) {
        Write-Host "Logged in with your SSH key as '$u@$target'."
    } else {
        switch (Find-LoginProblem $target $u $SshPort) {
            'hostkey' {
                Write-Host ''
                Write-Host "The Pi's SSH host key has changed (normal after setting up the SD card again)." -ForegroundColor Yellow
                Write-Host "Remove the old entry and run this again:  ssh-keygen -R $target"
                $script:ExitCode = 1; return
            }
            'keyonly' {
                Write-Host ''
                Write-Host "'$u@$target' only accepts SSH keys, and none of your keys is installed on it." -ForegroundColor Yellow
                Write-Host 'Run this from the computer you ran setup on, or see "Locked out of SSH from a new computer" in docs/troubleshooting.md.'
                $script:ExitCode = 1; return
            }
            'unreachable' {
                Write-Host ''
                Write-Host "Could not open an SSH session to $u@$target. The Pi may still be starting; try again shortly." -ForegroundColor Yellow
                $script:ExitCode = 1; return
            }
            default {
                Write-Host ''
                Write-Host "ssh will now ask for the password of '$u'. Typing is hidden; press Enter when done."
                Write-Host "(If you left the password empty in setup, it is '$DefaultPass'.)"
            }
        }
    }

    Write-Host ''
    Write-Host "Connecting as '$u' to $target to look at the build and container logs..."
    $sshArgs = (Get-SshBaseArgs $SshPort) + @("$u@$target", (Get-RemoteCommand))
    & $script:Ssh @sshArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ssh exited with code $LASTEXITCODE. Check the username and password, and that the Pi is fully started." -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host 'Home Assistant is not up yet. The build can take a while on the first start: run this again in a few minutes.'
    $script:ExitCode = 1; return
}

# Do NOT capture Invoke-Main's output ($x = Invoke-Main, or wrapping it in @()): that would swallow
# what ssh prints and keep ssh from using the console for its password prompt.
# The exit code travels in $script:ExitCode instead.
$script:ExitCode = 1
try { Invoke-Main }
catch { Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red; $script:ExitCode = 1 }
if (-not $NoPause) { [void](Read-Host 'Press Enter to close') }
exit $script:ExitCode
