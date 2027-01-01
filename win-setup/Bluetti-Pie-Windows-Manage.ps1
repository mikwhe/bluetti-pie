# Bluetti Pie - Windows management tool (Windows PowerShell 5.1, or PowerShell 7 on Windows)
# Port of bluetti-pie-manage.py for password login: no SSH keys are created or used.
# Start it with Manage-Bluetti-Pie.bat, or:  powershell -ExecutionPolicy Bypass -File .\Bluetti-Pie-Windows-Manage.ps1
#
#   support-bundle  collect a redacted diagnostics file to send to whoever is helping you
#   restart-ha      restart the Home Assistant container
#   reboot          reboot the Pi
#   shutdown        shut the Pi down cleanly
#   backup          download your Home Assistant settings (history database and log files are left out)
#   restore         put a backup back (the current settings are kept next to it as ha-config.pre-restore-...)
#
# Windows ssh cannot reuse a connection, so every ssh/scp step asks for the password again. The tool says how many times.
# Options: -HostName bluetti-pie.local  -User blue  -Action menu  -OutDir C:\folder  -Archive file.tar.gz  -IncludeDb  -Yes  -NoPause
param(
    [string]$HostName = 'bluetti-pie.local',
    [string]$User,
    [int]$SshPort = 22,
    [ValidateSet('menu', 'support-bundle', 'restart-ha', 'reboot', 'shutdown', 'backup', 'restore')]
    [string]$Action = 'menu',
    [string]$OutDir,
    [string]$Archive,
    [switch]$IncludeDb,
    [switch]$Yes,
    [switch]$NoPause,
    [switch]$NoRun
)

# RULE for this file: never capture the output of a function that runs ssh or scp ($x = ..., if (...),
# @(...), pipes). Their output must go straight to the console, and ssh needs the console for its
# password prompt. Functions report results through $script:LastExit instead of returning them.

$StackDir = '/opt/bluetti-stack'
# Shutdown and reboot are scheduled a few seconds ahead so ssh can report success; 255 then means failure.
$PowerDelay = 'sudo systemd-run --quiet --on-active=3 --timer-property=AccuracySec=1s'
$DefaultUser = 'blue'
$HostNameGiven = $PSBoundParameters.ContainsKey('HostName')   # false when started by double-click

# ------------------------------------------------------------------------------ scripts that run on the Pi
# Support bundle: identical to the one in bluetti-pie-manage.py (plus removal of old bundles).
$BundleScript = @'
set -u
BASE="${BLUETTI_BASE:-/opt/bluetti-stack}"
B="/tmp/bluetti-support-$STAMP"
PATH="$PATH:/usr/sbin:/sbin"   # rfkill etc. live in /usr/sbin, not on the non-interactive ssh PATH
rm -rf "$B"; mkdir -p "$B"
rm -f /tmp/bluetti-support-*.tar.gz   # old bundles; deleted here because Windows ssh cannot run a cleanup step cheaply

redact() {
  sed -E \
    -e 's/\x1b\[[0-9;]*m//g' \
    -e 's/-----BEGIN [A-Z ]*PRIVATE KEY-----.*-----END [A-Z ]*PRIVATE KEY-----/***REDACTED PRIVATE KEY***/g' \
    -e '/-----BEGIN [A-Z ]*PRIVATE KEY-----/,/-----END [A-Z ]*PRIVATE KEY-----/c\***REDACTED PRIVATE KEY***' \
    -e 's#([A-Za-z][A-Za-z0-9+.-]*://)[^/@[:space:]"\x27]+@#\1***REDACTED***@#g' \
    -e 's/((authorization|cookie)\\?["\x27]?[[:space:]]*[:=][[:space:]]*).*/\1***REDACTED***/I' \
    -e 's/Bearer [A-Za-z0-9._~+\/=-]+/Bearer ***REDACTED***/g' \
    -e 's/((password|passwd|pwd|passphrase|psk|token|secret|credential|api[_-]?key|[_-]key|bindkey)[A-Za-z0-9_-]*\\?["\x27]?[[:space:]]*[:=][[:space:]]*)("([^"\\]|\\.)*"|\x27[^\x27]*\x27|\\"[^"]*"|[^][:space:],;&})"\x27][^],;&})"\x27]*)/\1***REDACTED***/Ig' \
    -e 's/(\bpin["\x27]?[[:space:]]*[:=][[:space:]]*)["\x27]?[^][:space:],;&})"\x27]+["\x27]?/\1***REDACTED***/Ig' \
    -e 's/\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,})/***REDACTED***/g' \
    -e 's/\b(ssh-(rsa|dss|ed25519)|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+) AAAA[A-Za-z0-9+\/=]+/\1 ***REDACTED***/g' \
    -e 's/\b(SHA256|MD5):[A-Za-z0-9+\/=:]{16,}/\1:***REDACTED***/g' \
    -e 's/(ci-info: \| *(ssh-|ecdsa-|sk-)[^|]*\|[^|]*\|[^|]*\|)[^|]*\|/\1 ***REDACTED*** |/' \
    -e 's/(([0-9A-Fa-f]{2}[:_-]){3})([0-9A-Fa-f]{2}[:_-]){2}[0-9A-Fa-f]{2}/\1xx:xx:xx/g' \
    -e 's/\b([0-9A-Fa-f]{1,4}:){4,7}[0-9A-Fa-f]{1,4}\b/***REDACTED-IPV6***/g' \
    -e 's/\b([0-9A-Fa-f]{1,4}:){1,6}:([0-9A-Fa-f]{1,4}(:[0-9A-Fa-f]{1,4})*)?/***REDACTED-IPV6***/g'
}
sec() { echo; echo "=== $*"; }

{
  sec date; date -u
  sec uname; uname -a
  sec os-release; cat /etc/os-release
  sec uptime; uptime
  sec disk; df -h /
  sec memory; free -m
  sec cpu-temp; vcgencmd measure_temp 2>&1 || true
} 2>&1 | redact > "$B/system.txt"

{
  sec docker-ps; sudo docker ps -a 2>&1
  sec docker-images; sudo docker images 2>&1 | head -20
  sec compose.yaml; cat "$BASE/compose.yaml" 2>&1
} 2>&1 | redact > "$B/docker.txt"

{
  sec home-assistant-version
  sudo docker exec homeassistant python3 -c "import homeassistant.const as c; print(c.__version__)" 2>&1
  sec python-packages-in-container
  sudo docker exec homeassistant pip list 2>/dev/null | grep -iE "bluetti|bleak|orjson" || echo "(none found)"
  sec custom-component-manifests
  for f in "$BASE"/ha-config/custom_components/*/manifest.json; do echo "--- $f"; cat "$f" 2>&1; done
  sec source-repos
  for d in "$BASE"/src/*/; do
    echo "$(basename "$d") $(sudo git -c safe.directory='*' -C "$d" rev-parse --short HEAD 2>&1) $(sudo git -c safe.directory='*' -C "$d" remote get-url origin 2>&1)"
  done
} 2>&1 | redact > "$B/versions.txt"

# With detailed logging switched on, the recent tail fills within minutes, so warnings and errors are also kept separately.
sudo docker logs --tail 1500 homeassistant 2>&1 | redact > "$B/ha-container-log.txt"
if [ -f "$BASE/ha-config/home-assistant.log" ]; then
  sudo tail -n 1500 "$BASE/ha-config/home-assistant.log" 2>&1 | redact > "$B/ha-log-file.txt"
  sudo grep -E " (WARNING|ERROR|CRITICAL) " "$BASE/ha-config/home-assistant.log" 2>&1 | tail -n 500 | redact > "$B/ha-warnings-errors.txt"
fi
sudo tail -n 1000 /var/log/bluetti-deploy.log 2>&1 | redact > "$B/deploy-log.txt"

{
  sec cloud-init-status; cloud-init status --long 2>&1
  sec cloud-init-output-last-300; sudo tail -n 300 /var/log/cloud-init-output.log 2>&1
} 2>&1 | redact > "$B/cloud-init.txt"

{
  for u in docker bluetooth ssh bluetti-dashboard.path bluetti-dashboard.timer bluetti-dashboard.service; do
    sec "$u"; systemctl status "$u" --no-pager -n 5 2>&1
  done
  sec bluetoothctl-show; bluetoothctl show 2>&1
  sec rfkill; rfkill list 2>&1
} 2>&1 | redact > "$B/services.txt"

sudo python3 "$BASE/update_dashboard.py" --list 2>&1 | redact > "$B/dashboard-entities.txt"
redact < "$BASE/ha-config/configuration.yaml" > "$B/configuration.yaml" 2>/dev/null

cat > "$B/README.txt" <<'EOF'
bluetti-pie support bundle
Collected: system info, docker status and compose.yaml, versions (Home Assistant, Bluetti integration/library),
recent Home Assistant and deploy logs (plus the last 500 warnings/errors), the end of the first-boot (cloud-init) log,
service status, the dashboard entity list, configuration.yaml.
Passwords, tokens and keys are masked, as are logins inside web addresses, SSH keys, their fingerprints and
(in the first-boot log) their comments, and IPv6 addresses. Bluetooth MAC addresses are partly masked.
Masking is automatic and cannot catch everything: look through the files before posting them in public.
Device names and serial numbers, and your Pi's local IP/hostname, are still visible.
NOT collected: Home Assistant login data and tokens (.storage), secrets.yaml, history database,
Wi-Fi settings, SSH keys, cloud-init user-data.
EOF

tar -czf "/tmp/bluetti-support-$STAMP.tar.gz" -C /tmp "bluetti-support-$STAMP" && rm -rf "$B"
echo "bundle: /tmp/bluetti-support-$STAMP.tar.gz"
'@

# Backup: SUDO is only overridden by the tests (SUDO= runs without sudo).
$BackupScript = @'
set -e
BASE=@@BASE@@
CFG=$BASE/ha-config
# Staged in the home folder, not in /tmp: on the Pi /tmp is held in memory and is small.
OUT=$HOME/.@@NAME@@
test -d "$CFG" || { echo "No Home Assistant config found at $CFG" >&2; exit 2; }
# An archive left by a failed run can belong to root, so sudo is needed to remove it.
# An upload left by a restore that was cut short is cleared at the same time.
${SUDO-sudo} rm -f "$HOME"/.bluetti-ha-config-*.tar.gz "$HOME"/.bluetti-restore-*.tar.gz /tmp/bluetti-ha-config-*.tar.gz
ME="$(id -un):$(id -gn)"
rc=0
# umask 077: the archive holds logins and tokens, so other users on the Pi must not be able to read it.
${SUDO-sudo} sh -c 'umask 077; exec tar "$@"' sh -czf "$OUT" @@EXCLUDES@@ -C "$BASE" ha-config || rc=$?
# tar exit 1 only means "a file changed while it was read" (Home Assistant is running): fine
[ "$rc" -le 1 ] || { ${SUDO-sudo} rm -f "$OUT"; echo "tar failed (exit $rc)" >&2; exit "$rc"; }
${SUDO-sudo} chown "$ME" "$OUT"
echo "BACKUP_OK $(du -k "$OUT" | cut -f1) KiB"
'@

# Restore: checks and unpacks the archive BEFORE the live settings are touched, and keeps the old ones.
# The same script is in bluetti-pie-manage.py (REMOTE_RESTORE): change both together.
$RestoreScript = @'
set -e
BASE=@@BASE@@
CFG=$BASE/ha-config
ARC=@@ARCHIVE@@
PRE=$CFG.pre-restore-@@STAMP@@
NEW=$BASE/.restore-@@STAMP@@
STOPPED=0

ha() { docker compose -f "$BASE/compose.yaml" "$1" homeassistant || docker "$1" homeassistant; }

# Runs on every exit: after a failure, put the old settings back and start Home Assistant again.
cleanup() {
  rc=$?
  trap - EXIT
  set +e
  if [ "$rc" -ne 0 ]; then
    if [ ! -e "$CFG" ] && [ -d "$PRE" ]; then ${SUDO-sudo} mv "$PRE" "$CFG"; fi
    if [ "$STOPPED" = 1 ]; then ha start; fi
  fi
  ${SUDO-sudo} rm -rf "$NEW"
  rm -f "$ARC"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
# The upload holds logins and tokens: other users on the Pi must not be able to read it.
chmod 600 "$ARC" 2>/dev/null || true
# An upload left behind by a run that was cut short is removed here; only the one being restored stays.
for old in "$HOME"/.bluetti-restore-*.tar.gz; do
  if [ -f "$old" ] && [ "$old" != "$ARC" ]; then rm -f -- "$old" || true; fi
done

# 1. Check the file before touching anything.
if ! LIST=$(tar -tzf "$ARC" 2>/dev/null) || ! printf '%s\n' "$LIST" | grep -x 'ha-config/configuration.yaml' >/dev/null; then
  echo "That file is not a Bluetti Pie backup (a support bundle cannot be restored). Nothing was changed." >&2
  exit 3
fi

# Links that point outside the settings folder are refused, and so are device files and set-user-ID
# files: a backup only ever holds its own ordinary files. LC_ALL=C keeps the listing in the form read here.
if LC_ALL=C tar -tvzf "$ARC" 2>/dev/null | awk '
    /^l/ { t = $0; sub(/^.* -> /, "", t); if (t ~ /^\// || t ~ /(^|\/)\.\.(\/|$)/) bad = 1 }
    /^h/ { t = $0; sub(/^.* link to /, "", t); if (t !~ /^ha-config\// || t ~ /(^|\/)\.\.(\/|$)/) bad = 1 }
    /^[cbp]/ { bad = 1 }
    /^[^d]/ { if (substr($0, 4, 1) ~ /[sS]/ || substr($0, 7, 1) ~ /[sS]/) bad = 1 }
    END { exit bad ? 0 : 1 }'; then
  echo "That backup contains links to files outside the settings folder, or device or set-user-ID files, so it was not restored. Nothing was changed." >&2
  exit 3
fi

# 2. Unpack only ha-config, beside the live settings.
${SUDO-sudo} mkdir -p "$NEW"
if ! ${SUDO-sudo} tar -xzf "$ARC" -C "$NEW" ha-config || [ ! -d "$NEW/ha-config" ] || [ -L "$NEW/ha-config" ]; then
  echo "Could not unpack the backup. Nothing was changed." >&2
  exit 3
fi

# 3. Stop Home Assistant, then swap the folders (renames only, nothing is deleted).
if ! docker info >/dev/null 2>&1; then
  echo "Docker is not answering on the Pi. Nothing was changed." >&2
  exit 4
fi
if docker container inspect homeassistant >/dev/null 2>&1; then
  STOPPED=1
  ha stop
fi
if [ -e "$CFG" ]; then ${SUDO-sudo} mv "$CFG" "$PRE"; fi
${SUDO-sudo} mv "$NEW/ha-config" "$CFG"
# Home Assistant's own backups are not in the archive: carry them over from the old settings.
if [ ! -e "$CFG/backups" ] && [ -d "$PRE/backups" ] && [ ! -L "$PRE/backups" ]; then
  ${SUDO-sudo} mv "$PRE/backups" "$CFG/backups" || true
fi

if [ "$STOPPED" = 1 ]; then
  if ! ha start; then
    STOPPED=0
    echo "Settings were restored, but Home Assistant did not start. Previous settings are in $PRE" >&2
    exit 9
  fi
  echo "Home Assistant is starting again. Give it a minute or two."
else
  echo "No Home Assistant container found, so none was started."
fi
# A backup made without the history database restores the settings only: say so, and where the old history is.
if ! printf '%s\n' "$LIST" | grep -x 'ha-config/home-assistant_v2.db' >/dev/null; then
  echo "NOTE: this backup has no history database, so Home Assistant starts with an empty history."
  if [ -f "$PRE/home-assistant_v2.db" ]; then echo "NOTE: the history from before the restore is still on the Pi in $PRE"; fi
fi
# Keep two safety copies: the one just made and the newest of the others. More would slowly fill the card.
# The copy just made is left out of the list, so it is never removed whatever the clocks of the PCs say.
ls -d "$CFG".pre-restore-* 2>/dev/null | grep -vxF -- "$PRE" | sort | head -n -1 | while IFS= read -r old; do
  case "$old" in
    "$CFG".pre-restore-*) if ${SUDO-sudo} rm -rf -- "$old"; then echo "Removed an older safety copy: $old"; fi ;;
  esac
done
if [ -d "$PRE" ]; then echo "RESTORE_OK previous settings kept in $PRE"; else echo "RESTORE_OK"; fi
'@

$RestartScript = @'
docker compose -f @@BASE@@/compose.yaml restart homeassistant || docker restart homeassistant
'@

foreach ($n in 'BundleScript', 'BackupScript', 'RestoreScript', 'RestartScript') {
    Set-Variable -Name $n -Value ((Get-Variable -Name $n -ValueOnly).Replace("`r`n", "`n"))
}

# ------------------------------------------------------------------------------ builders (pure, tested headless)
# Sent as one base64 line, written to a temp file on the Pi and run from there.
function Get-RemoteCommand([string]$Script) {
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Script.Replace("`r`n", "`n")))
    return 'f=$(mktemp); echo @@B64@@ | base64 -d > $f; bash $f; rc=$?; rm -f $f; exit $rc'.Replace('@@B64@@', $b64)
}

function Get-BundleScript([string]$Stamp) {
    return "export STAMP='$Stamp'`nexport BLUETTI_BASE='$StackDir'`n" + $BundleScript
}

function Get-BackupScript([string]$Name, [bool]$WithDb) {
    # Left out: log files, and Home Assistant's own backups (large, and already copies of these settings).
    $ex = "--exclude='home-assistant.log*' --exclude='ha-config/backups'"
    if (-not $WithDb) { $ex = "--exclude='home-assistant_v2.db*' " + $ex }
    return $BackupScript.Replace('@@BASE@@', $StackDir).Replace('@@NAME@@', $Name).Replace('@@EXCLUDES@@', $ex)
}

function Get-RestoreScript([string]$RemoteArchive, [string]$Stamp) {
    return $RestoreScript.Replace('@@BASE@@', $StackDir).Replace('@@ARCHIVE@@', $RemoteArchive).Replace('@@STAMP@@', $Stamp)
}

function Get-RestartScript { return $RestartScript.Replace('@@BASE@@', $StackDir) }

# ------------------------------------------------------------------------------ helpers (same as the status tool)
function ConvertTo-MdnsHost([string]$Raw) {
    $h = $Raw.Trim()
    if ($h.StartsWith('http://')) { $h = $h.Substring(7) }
    elseif ($h.StartsWith('https://')) { $h = $h.Substring(8) }
    $h = $h.Split('/')[0].Split(':')[0].Trim()
    if (-not $h.Contains('.')) { $h = "$h.local" }
    return $h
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

function Get-SshBaseArgs([int]$PortNumber) {
    return @('-p', "$PortNumber", '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=10', '-o', 'LogLevel=ERROR')
}
function Get-ScpBaseArgs([int]$PortNumber) {
    return @('-P', "$PortNumber", '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=10', '-o', 'LogLevel=ERROR')
}

# Runs ssh without a password prompt (callers pass BatchMode=yes) and captures the result.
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

# Why a login would fail: 'hostkey', 'keyonly', 'password' (= a password will work) or 'unreachable'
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

if ($NoRun) { return }

# ------------------------------------------------------------------------------ running things on the Pi
function Invoke-Remote([string]$Script) {
    $a = (Get-SshBaseArgs $SshPort) + @("$($script:Login)@$($script:Target)", (Get-RemoteCommand $Script))
    & $script:Ssh @a
    $script:LastExit = $LASTEXITCODE
}

# scp is run from the local folder with a plain file name: scp mistakes "C:\..." for a remote host name.
function Invoke-Scp([string]$LocalDir, [string]$Source, [string]$Dest) {
    $a = (Get-ScpBaseArgs $SshPort) + @('--', $Source, $Dest)
    Push-Location -LiteralPath $LocalDir
    try {
        & $script:Scp @a
        $script:LastExit = $LASTEXITCODE
    } finally { Pop-Location }
}

function Confirm-Action([string]$Question) {
    if ($Yes) { return $true }
    $a = (Read-Host "$Question [y/N]").Trim().ToLower()
    return ($a -eq 'y' -or $a -eq 'yes')
}

function Resolve-OutDir {
    $d = $OutDir
    if (-not $d) { $d = [Environment]::GetFolderPath('Desktop') }
    if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d) }
    return (Resolve-Path -LiteralPath $d).Path
}

function Initialize-Connection {
    $script:Ready = $false
    $t = ConvertTo-MdnsHost $HostName
    if ($t -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]*\z') { throw "'$HostName' is not a usable host name or address." }

    $ssh = Get-Command ssh.exe -ErrorAction SilentlyContinue
    $scp = Get-Command scp.exe -ErrorAction SilentlyContinue
    if (-not $ssh -or -not $scp) {
        Write-Host 'This PC has no ssh.exe / scp.exe. Turn them on under Settings > Apps > Optional features > OpenSSH Client, then run this again.' -ForegroundColor Yellow
        return
    }
    $script:Ssh = $ssh.Source
    $script:Scp = $scp.Source

    Write-Host "Looking for $t ..."
    while (-not (Test-TcpPort $t $SshPort 4000)) {
        Write-Host "Cannot reach SSH on ${t}:$SshPort. Is the Pi switched on and finished starting?" -ForegroundColor Yellow
        # Started with -HostName: stop, as before. Started by double-click: ask for the name or address.
        if ($HostNameGiven) { Write-Host 'You can also try its address from your router: -HostName 192.168.x.x' -ForegroundColor Yellow; return }
        $t = Read-PiAddress
        if (-not $t) { return }
        Write-Host "Looking for $t ..."
    }

    $u = $User
    if (-not $u) {
        $u = (Read-Host "SSH username [$DefaultUser]").Trim()
        if (-not $u) { $u = $DefaultUser }
    }
    if ($u -cnotmatch '\A[a-z_][a-z0-9_-]*\z') { throw "'$u' is not a valid Linux username." }

    switch (Find-LoginProblem $t $u $SshPort) {
        'hostkey' {
            Write-Host "The Pi's SSH host key has changed (normal after setting up the SD card again)." -ForegroundColor Yellow
            Write-Host "Remove the old entry and run this again:  ssh-keygen -R $t"
            return
        }
        'keyonly' {
            Write-Host "'$u@$t' only accepts SSH keys, so a password cannot be used." -ForegroundColor Yellow
            Write-Host 'This Pi was set up with the Python tools. Use bluetti-pie-manage.py from the computer you set it up on,'
            Write-Host "or on the Pi's own keyboard run:  sudo bluetti-ssh-recovery"
            return
        }
        'unreachable' {
            Write-Host "Could not open an SSH session to $u@$t. The Pi may still be starting; try again shortly." -ForegroundColor Yellow
            return
        }
    }
    $script:Target = $t
    $script:Login = $u
    $script:Ready = $true
}

# ------------------------------------------------------------------------------ actions
function Invoke-SupportBundle {
    $dir = Resolve-OutDir
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $name = "bluetti-support-$stamp.tar.gz"
    Write-Host ''
    Write-Host 'Collecting diagnostics on the Pi (a few seconds).'
    Write-Host 'You will be asked for the Pi password twice: once to collect, once to download.'
    Invoke-Remote (Get-BundleScript $stamp)
    if ($script:LastExit -ne 0) { Write-Host "Collecting the bundle failed (exit code $($script:LastExit))." -ForegroundColor Yellow; $script:ExitCode = 1; return }

    Write-Host "Downloading the bundle to $dir ..."
    Invoke-Scp $dir "$($script:Login)@$($script:Target):/tmp/$name" $name
    $file = Join-Path $dir $name
    if ($script:LastExit -ne 0 -or -not (Test-Path -LiteralPath $file)) { Write-Host 'Failed to download the support bundle.' -ForegroundColor Yellow; $script:ExitCode = 1; return }

    $kb = [math]::Round((Get-Item -LiteralPath $file).Length / 1KB, 1)
    Write-Host ''
    Write-Host "Support bundle saved: $file ($kb KiB)"
    Write-Host 'Passwords/tokens/keys are masked and Home Assistant login data is not included.'
    Write-Host "It does include device names/serial numbers and the Pi's local IP and hostname."
    Write-Host 'Send that one file to whoever is helping you.'
    $script:ExitCode = 0
}

function Invoke-Backup([bool]$AskDb = $false) {
    $withDb = [bool]$IncludeDb
    if ($AskDb -and -not $withDb) {
        Write-Host ''
        Write-Host 'The history database holds your energy and long-term statistics. It makes the backup bigger.'
        Write-Host 'Without it, a restore keeps your settings but starts with an empty history.'
        $a = (Read-Host 'Include the history database? [y/N]').Trim().ToLower()
        $withDb = ($a -eq 'y' -or $a -eq 'yes')
    }
    $dir = Resolve-OutDir
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $name = "bluetti-ha-config-$stamp.tar.gz"
    Write-Host ''
    if ($withDb) { Write-Host 'Backing up your Home Assistant settings and history database (log files are left out).' }
    else { Write-Host 'Backing up your Home Assistant settings (history database and log files are left out).' }
    Write-Host 'You will be asked for the Pi password twice: once to create the backup, once to download it.'
    Invoke-Remote (Get-BackupScript $name $withDb)
    if ($script:LastExit -ne 0) { Write-Host "Creating the backup failed (exit code $($script:LastExit))." -ForegroundColor Yellow; $script:ExitCode = 1; return }

    Write-Host "Downloading the backup to $dir ..."
    Invoke-Scp $dir "$($script:Login)@$($script:Target):.$name" $name
    $file = Join-Path $dir $name
    if ($script:LastExit -ne 0 -or -not (Test-Path -LiteralPath $file)) { Write-Host 'Failed to download the backup.' -ForegroundColor Yellow; $script:ExitCode = 1; return }

    $kb = [math]::Round((Get-Item -LiteralPath $file).Length / 1KB, 1)
    Write-Host ''
    Write-Host "Backup saved: $file ($kb KiB)"
    $script:ExitCode = 0
}

function Invoke-Restore {
    $path = $Archive
    if (-not $path) { $path = (Read-Host 'Path to the backup .tar.gz file (you can drag the file onto this window)').Trim().Trim('"') }
    if (-not $path) { Write-Host 'No backup file given.'; $script:ExitCode = 1; return }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Write-Host "Backup file not found: $path" -ForegroundColor Yellow; $script:ExitCode = 1; return }
    $item = Get-Item -LiteralPath $path
    if (-not (Confirm-Action "Restore '$($item.Name)' over the current Home Assistant settings and restart Home Assistant? The current settings are kept beside them.")) {
        Write-Host 'Restore cancelled.'
        $script:ExitCode = 0
        return
    }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    # Uploaded to the home folder on the Pi (a path with no folder is relative to it), not to /tmp.
    $remoteName = ".bluetti-restore-$stamp.tar.gz"
    Write-Host ''
    Write-Host 'You will be asked for the Pi password twice: once to upload the file, once to restore it.'
    # scp.exe reads [ ] in a local file name as a pattern and could send another file from the same folder,
    # so such a file is uploaded from a copy with a plain name.
    $srcDir = $item.DirectoryName
    $srcName = $item.Name
    $tempCopy = $null
    if ($srcName -cmatch '[\[\]]') {
        $tempCopy = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "bluetti-restore-$stamp.tar.gz")
        [System.IO.File]::Copy($item.FullName, $tempCopy, $true)
        $srcDir = [System.IO.Path]::GetDirectoryName($tempCopy)
        $srcName = [System.IO.Path]::GetFileName($tempCopy)
    }
    Write-Host "Uploading $($item.Name) ..."
    Invoke-Scp $srcDir $srcName "$($script:Login)@$($script:Target):$remoteName"
    if ($tempCopy) { Remove-Item -LiteralPath $tempCopy -Force -ErrorAction SilentlyContinue }
    if ($script:LastExit -ne 0) { Write-Host 'Failed to upload the backup.' -ForegroundColor Yellow; $script:ExitCode = 1; return }

    Write-Host 'Restoring ...'
    Invoke-Remote (Get-RestoreScript ('$HOME/' + $remoteName) $stamp)
    if ($script:LastExit -eq 9) { Write-Host 'Your settings were restored, but Home Assistant did not start. Try option 2 (Restart Home Assistant) or option 5 (Reboot the Pi).' -ForegroundColor Yellow; $script:ExitCode = 1; return }
    if ($script:LastExit -ne 0) { Write-Host "Restore did not complete (exit code $($script:LastExit)). See the message above." -ForegroundColor Yellow; $script:ExitCode = 1; return }
    Write-Host 'Restore complete.'
    $script:ExitCode = 0
}

function Invoke-RestartHa {
    Write-Host ''
    Write-Host 'Restarting the Home Assistant container ...'
    Invoke-Remote (Get-RestartScript)
    if ($script:LastExit -ne 0) { Write-Host "Restart failed (exit code $($script:LastExit))." -ForegroundColor Yellow; $script:ExitCode = 1; return }
    Write-Host 'Home Assistant restarted. It may take 30-90 seconds before the web page answers.'
    $script:ExitCode = 0
}

function Invoke-Reboot {
    if (-not (Confirm-Action "Reboot the Raspberry Pi '$($script:Target)'?")) { Write-Host 'Reboot cancelled.'; $script:ExitCode = 0; return }
    Write-Host "Rebooting $($script:Target) ..."
    Invoke-Remote "$PowerDelay /sbin/reboot"
    if ($script:LastExit -eq 0) {
        Write-Host 'Reboot started. The Pi takes a minute or two to come back.'
        $script:ExitCode = 0
        $script:Finished = $true
    } else {
        Write-Host "Reboot NOT confirmed (exit code $($script:LastExit)). Check the password and connection." -ForegroundColor Yellow
        $script:ExitCode = 1
    }
}

function Invoke-Shutdown {
    if (-not (Confirm-Action "Shut down '$($script:Target)'? You will need to unplug and replug the power to start it again.")) { Write-Host 'Shutdown cancelled.'; $script:ExitCode = 0; return }
    Write-Host "Sending the shutdown command to $($script:Target) ..."
    Invoke-Remote "$PowerDelay /sbin/shutdown -h now"
    if ($script:LastExit -eq 0) {
        Write-Host 'Shutdown started. Wait 20-30 seconds until the lights stop flickering before unplugging the power.'
        $script:ExitCode = 0
        $script:Finished = $true
    } else {
        Write-Host "Shutdown NOT confirmed (exit code $($script:LastExit)). Check the password and connection, and do not unplug the Pi." -ForegroundColor Yellow
        $script:ExitCode = 1
    }
}

function Show-Menu {
    while ($true) {
        Write-Host ''
        Write-Host "=== Bluetti Pie - manage ($($script:Target)) ==="
        Write-Host '  [1] Create a support bundle (to send to whoever is helping you)'
        Write-Host '  [2] Restart Home Assistant'
        Write-Host '  [3] Back up Home Assistant settings'
        Write-Host '  [4] Restore Home Assistant settings from a backup'
        Write-Host '  [5] Reboot the Pi'
        Write-Host '  [6] Shut down the Pi'
        Write-Host '  [q] Quit'
        $c = (Read-Host 'Choose an option').Trim().ToLower()
        switch ($c) {
            '1' { Invoke-SupportBundle }
            '2' { Invoke-RestartHa }
            '3' { Invoke-Backup $true }
            '4' { Invoke-Restore }
            '5' { Invoke-Reboot }
            '6' { Invoke-Shutdown }
            { $_ -in 'q', 'quit', 'exit' } { return }
            '' { }
            default { Write-Host "Unknown option: $c" }
        }
        if ($script:Finished) { return }
    }
}

function Invoke-Main {
    Initialize-Connection
    if (-not $script:Ready) { $script:ExitCode = 1; return }
    switch ($Action) {
        'menu' { $script:ExitCode = 0; Show-Menu }
        'support-bundle' { Invoke-SupportBundle }
        'restart-ha' { Invoke-RestartHa }
        'backup' { Invoke-Backup }
        'restore' { Invoke-Restore }
        'reboot' { Invoke-Reboot }
        'shutdown' { Invoke-Shutdown }
    }
}

$script:ExitCode = 1
$script:Finished = $false
try { Invoke-Main }
catch { Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red; $script:ExitCode = 1 }
if (-not $NoPause) { [void](Read-Host 'Press Enter to close') }
exit $script:ExitCode
