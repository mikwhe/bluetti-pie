# test_manage.ps1 - headless test of Bluetti-Pie-Windows-Manage.ps1 (no Pi, no ssh needed).
# Really runs the backup / restore / restart scripts that would run on the Pi, against a fake stack in /tmp.
# Run on Linux with PowerShell 7 (needs bash, tar and env, which every Linux image has):
#   pwsh ./test_manage.ps1 ./Bluetti-Pie-Windows-Manage.ps1
param([string]$Manage = './Bluetti-Pie-Windows-Manage.ps1')
$ErrorActionPreference = 'Continue'

$managePath = (Resolve-Path $Manage).Path
. $managePath -NoRun -NoPause

$script:fail = 0
function Check([string]$name, [bool]$ok, [string]$detail = '') {
    if (-not $ok) { $script:fail++ }
    '{0,-5} {1} {2}' -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $name, $detail
}
function Invoke-Bash([string]$Script, [string[]]$EnvPairs = @()) {
    $f = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($f, $Script.Replace("`r`n", "`n"), [System.Text.UTF8Encoding]::new($false))
    $out = & env @EnvPairs bash $f 2>&1 | Out-String
    $code = $LASTEXITCODE
    Remove-Item $f
    return [pscustomobject]@{ Code = $code; Text = $out }
}
function Test-Syntax([string]$name, [string]$Script) {
    $f = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($f, $Script.Replace("`r`n", "`n"), [System.Text.UTF8Encoding]::new($false))
    & bash -n $f
    $ok = ($LASTEXITCODE -eq 0)
    Remove-Item $f
    Check "bash -n: $name" $ok
}

# --- small helpers -----------------------------------------------------------------------------
Check 'bare name gets .local' ((ConvertTo-MdnsHost 'bluetti-pie') -ceq 'bluetti-pie.local')
Check 'key-only server' ((Get-LoginProblem 'Permission denied (publickey).') -ceq 'keyonly')
Check 'password allowed' ((Get-LoginProblem 'Permission denied (publickey,password).') -ceq 'password')
Check 'changed host key' ((Get-LoginProblem 'WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!') -ceq 'hostkey')

# --- every script must at least parse ----------------------------------------------------------
Test-Syntax 'support bundle' (Get-BundleScript '20260101-000000')
Test-Syntax 'backup' (Get-BackupScript 'bluetti-ha-config-x.tar.gz' $false)
Test-Syntax 'backup with database' (Get-BackupScript 'bluetti-ha-config-x.tar.gz' $true)
Test-Syntax 'restore' (Get-RestoreScript '/tmp/bluetti-restore-x.tar.gz' 'x')
Test-Syntax 'restart' (Get-RestartScript)
Check 'bundle script removes old bundles' ((Get-BundleScript 'x').Contains('rm -f /tmp/bluetti-support-*.tar.gz'))
Check 'no placeholders left in backup' ((Get-BackupScript 'n.tar.gz' $false) -cnotmatch '@@')
Check 'no placeholders left in restore' ((Get-RestoreScript '/tmp/a.tar.gz' 'x') -cnotmatch '@@')

# --- the one-line wrapper that carries a script to the Pi --------------------------------------
$cmd = Get-RemoteCommand 'echo hello; exit 7'
Check 'wrapper is one safe line' ($cmd -cmatch '^f=\$\(mktemp\); echo [A-Za-z0-9+/=]+ \| base64 -d > \$f; bash \$f; rc=\$\?; rm -f \$f; exit \$rc$') ($cmd.Length.ToString() + ' chars')
$before = @(Get-ChildItem /tmp -ErrorAction SilentlyContinue).Count
$out = & bash -c $cmd 2>&1 | Out-String
$code = $LASTEXITCODE
Check 'wrapper passes the exit code through' ($code -eq 7)
Check 'wrapper runs the script' ($out.Trim() -ceq 'hello')
Check 'wrapper leaves no temp file' (@(Get-ChildItem /tmp -ErrorAction SilentlyContinue).Count -le $before)

# --- real backup / restore against a fake stack ------------------------------------------------
Get-ChildItem /tmp -Filter 'bluetti-ha-config-*' -ErrorAction SilentlyContinue | Remove-Item -Force
Get-ChildItem /tmp -Filter 'bluetti-restore-*' -ErrorAction SilentlyContinue | Remove-Item -Force
$root = Join-Path ([System.IO.Path]::GetTempPath()) ('bp-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$StackDir = "$root/stack"
$cfg = "$StackDir/ha-config"
New-Item -ItemType Directory -Force -Path "$cfg/.storage", "$cfg/custom_components/x", "$cfg/backups", "$root/bin" | Out-Null
Set-Content -NoNewline -Path "$cfg/backups/ha-own.tar" -Value 'ha-backup'
Set-Content -NoNewline -Path "$cfg/configuration.yaml" -Value 'orig-config'
Set-Content -NoNewline -Path "$cfg/.storage/core.x" -Value 'storage'
Set-Content -NoNewline -Path "$cfg/custom_components/x/manifest.json" -Value '{}'
foreach ($f in 'home-assistant_v2.db', 'home-assistant_v2.db-wal', 'home-assistant.log', 'home-assistant.log.1') { Set-Content -NoNewline -Path "$cfg/$f" -Value 'x' }
Set-Content -NoNewline -Path "$StackDir/compose.yaml" -Value 'x'
Set-Content -NoNewline -Path "$root/bin/docker" -Value "#!/bin/bash`necho `"docker `$*`" >> $root/docker.log`n"
& chmod +x "$root/bin/docker"
# backups are staged in the login's home folder on the Pi: here that is $stage
$stage = "$root/home"
New-Item -ItemType Directory -Force -Path $stage | Out-Null
$sudoOff = @('SUDO=', "HOME=$stage", "PATH=$root/bin:$($env:PATH)")

Set-Content -NoNewline -Path "$stage/.bluetti-restore-LEFT.tar.gz" -Value 'left by a restore that was cut short'
$r = Invoke-Bash (Get-BackupScript 'bluetti-ha-config-T1.tar.gz' $false) $sudoOff
Check 'backup runs' ($r.Code -eq 0 -and $r.Text -match 'BACKUP_OK') $r.Text.Trim()
Check 'a backup clears an upload left by a restore that was cut short' (-not (Test-Path "$stage/.bluetti-restore-LEFT.tar.gz"))
# $have: the "left out" checks below must not pass just because there is no archive to look in
$have = Test-Path $stage/.bluetti-ha-config-T1.tar.gz
$names = ''
if ($have) { $names = (& tar -tzf $stage/.bluetti-ha-config-T1.tar.gz) -join "`n" }
$have = $have -and $names.Contains('ha-config/configuration.yaml')
Check 'backup holds the settings' ($names.Contains('ha-config/configuration.yaml') -and $names.Contains('ha-config/.storage/core.x') -and $names.Contains('ha-config/custom_components/x/manifest.json'))
Check 'backup leaves out the history database' ($have -and -not $names.Contains('v2.db'))
Check 'backup leaves out log files' ($have -and -not $names.Contains('.log'))
Check "backup leaves out Home Assistant's own backups" ($have -and -not $names.Contains('ha-config/backups'))

$r = Invoke-Bash (Get-BackupScript 'bluetti-ha-config-T2.tar.gz' $true) $sudoOff
Check 'backup with database runs' ($r.Code -eq 0 -and $r.Text -match 'BACKUP_OK') $r.Text.Trim()
$have2 = Test-Path $stage/.bluetti-ha-config-T2.tar.gz
$names2 = ''
if ($have2) { $names2 = (& tar -tzf $stage/.bluetti-ha-config-T2.tar.gz) -join "`n" }
Check 'IncludeDb variant keeps the database but not the logs' ($names2.Contains('home-assistant_v2.db') -and -not $names2.Contains('.log'))
Check 'a new backup replaces older ones' ($have2 -and -not (Test-Path $stage/.bluetti-ha-config-T1.tar.gz))

# a failed tar must not leave a half-written archive behind
Set-Content -NoNewline -Path "$root/bin/tar" -Value "#!/bin/bash`ntouch $stage/.bluetti-ha-config-T9.tar.gz`nexit 2`n"
& chmod +x "$root/bin/tar"
$r = Invoke-Bash (Get-BackupScript 'bluetti-ha-config-T9.tar.gz' $false) $sudoOff
Remove-Item "$root/bin/tar"
Check 'a failed backup reports the tar error and removes its archive' ($r.Code -eq 2 -and $r.Text -match 'tar failed' -and -not (Test-Path $stage/.bluetti-ha-config-T9.tar.gz)) $r.Text.Trim()
$r = Invoke-Bash (Get-BackupScript 'bluetti-ha-config-T2.tar.gz' $true) $sudoOff

$r = Invoke-Bash ((Get-BackupScript 'x.tar.gz' $false).Replace($StackDir, "$root/nothing")) $sudoOff
Check 'backup fails clearly when there is no config' ($r.Code -eq 2 -and $r.Text -match 'No Home Assistant config')

# restore: damage the config, then put the backup back.
# The path is given the way the tools give it: $HOME/<name>, which is only expanded on the Pi.
Copy-Item $stage/.bluetti-ha-config-T2.tar.gz $stage/.bluetti-restore-S1.tar.gz
Set-Content -NoNewline -Path "$stage/.bluetti-restore-OLD.tar.gz" -Value 'left by a restore that was cut short'
Set-Content -NoNewline -Path "$cfg/configuration.yaml" -Value 'DAMAGED'
Set-Content -NoNewline -Path "$cfg/junk.txt" -Value 'junk'
$r = Invoke-Bash (Get-RestoreScript '$HOME/.bluetti-restore-S1.tar.gz' 'S1') $sudoOff
Check 'restore runs' ($r.Code -eq 0 -and $r.Text -match 'RESTORE_OK') $r.Text.Trim()
Check 'settings are back' ((Get-Content -Raw "$cfg/configuration.yaml") -ceq 'orig-config' -and -not (Test-Path "$cfg/junk.txt"))
Check 'old settings kept beside them' ((Get-Content -Raw "$cfg.pre-restore-S1/configuration.yaml") -ceq 'DAMAGED')
Check 'uploaded archive removed' (-not (Test-Path "$stage/.bluetti-restore-S1.tar.gz"))
Check 'an upload left by an earlier restore is removed too' (-not (Test-Path "$stage/.bluetti-restore-OLD.tar.gz"))
Check 'Home Assistant restarted' ((Get-Content -Raw "$root/docker.log") -match '(?s)stop homeassistant.*start homeassistant')
Check 'restore says Home Assistant is starting again' ($r.Text -match 'starting again')
Check "Home Assistant's own backups are carried over to the restored settings" ($r.Code -eq 0 -and (Test-Path "$cfg/backups/ha-own.tar") -and (Test-Path "$cfg.pre-restore-S1") -and -not (Test-Path "$cfg.pre-restore-S1/backups"))
Check 'a backup with the database gives no empty-history note' ($r.Code -eq 0 -and $r.Text -notmatch 'no history database')

# restore: a wrong file must change nothing
New-Item -ItemType Directory -Force -Path "$root/bad/other" | Out-Null
Set-Content -NoNewline -Path "$root/bad/other/f" -Value 'x'
& tar -czf /tmp/bluetti-restore-S2.tar.gz -C "$root/bad" other
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S2.tar.gz' 'S2') $sudoOff
Check 'tar without ha-config is refused' ($r.Code -eq 3 -and $r.Text -match 'not a Bluetti Pie backup')
Check 'refused restore changed nothing' ((Get-Content -Raw "$cfg/configuration.yaml") -ceq 'orig-config' -and -not (Test-Path "$cfg.pre-restore-S2"))
Set-Content -NoNewline -Path /tmp/bluetti-restore-S3.tar.gz -Value 'not a tar'
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S3.tar.gz' 'S3') $sudoOff
Check 'a file that is not a tar is refused' ($r.Code -eq 3)
Check 'refused restore left the config alone' ((Get-Content -Raw "$cfg/configuration.yaml") -ceq 'orig-config')

# restore: the live settings must survive every kind of failure
function Test-LiveUntouched([string]$id) {
    (Get-Content -Raw "$cfg/configuration.yaml") -ceq 'orig-config' -and -not (Test-Path "$cfg.pre-restore-$id") -and
    -not (Test-Path "$StackDir/.restore-$id") -and -not (Test-Path "/tmp/bluetti-restore-$id.tar.gz")
}
New-Item -ItemType Directory -Force -Path "$root/sb/bluetti-support-x", "$root/evil/ha-config" | Out-Null
Set-Content -NoNewline -Path "$root/sb/bluetti-support-x/configuration.yaml" -Value 'bundle'
& tar -czf /tmp/bluetti-restore-S4.tar.gz -C "$root/sb" bluetti-support-x
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S4.tar.gz' 'S4') $sudoOff
Check 'a support bundle is refused' ($r.Code -eq 3 -and (Test-LiveUntouched 'S4'))

Set-Content -NoNewline -Path "$root/evil/ha-config/configuration.yaml" -Value 'from-archive'
Set-Content -NoNewline -Path "$root/evil/compose.yaml" -Value 'EVIL'
& tar -czf /tmp/bluetti-restore-S5.tar.gz -C "$root/evil" ha-config compose.yaml
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S5.tar.gz' 'S5') $sudoOff
Check 'only ha-config is extracted' ($r.Code -eq 0 -and (Get-Content -Raw "$StackDir/compose.yaml") -ceq 'x' -and (Get-Content -Raw "$cfg/configuration.yaml") -ceq 'from-archive')
Set-Content -NoNewline -Path "$cfg/configuration.yaml" -Value 'orig-config'

# make 'mv' fail on the second rename (the new settings moving into place)
Set-Content -NoNewline -Path "$root/bin/mv" -Value "#!/bin/bash`ncase `"`$1`" in */.restore-*) echo 'mv: simulated failure' >&2; exit 1;; esac`nexec /bin/mv `"`$@`"`n"
& chmod +x "$root/bin/mv"
Remove-Item "$root/docker.log"
& tar -czf /tmp/bluetti-restore-S6.tar.gz -C "$root/evil" ha-config
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S6.tar.gz' 'S6') $sudoOff
Check 'a failed swap puts the old settings back' ($r.Code -ne 0 -and $r.Text -match 'simulated failure' -and (Test-LiveUntouched 'S6')) $r.Text.Trim()
$log = Get-Content -Raw "$root/docker.log"
Check 'Home Assistant stopped, then started again' ($log -match 'stop homeassistant' -and $log -match '(?s)stop homeassistant.*start homeassistant')
Remove-Item "$root/bin/mv"

# restore: a backup without the history database says so
Remove-Item -Force "$cfg/home-assistant_v2.db*" -ErrorAction SilentlyContinue
Set-Content -NoNewline -Path "$cfg/home-assistant_v2.db" -Value 'live-history'
& tar -czf /tmp/bluetti-restore-S7.tar.gz -C "$root/evil" ha-config
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S7.tar.gz' 'S7') $sudoOff
Check 'a backup without the database says the history is empty and where the old one is' ($r.Code -eq 0 -and $r.Text -match 'no history database' -and $r.Text -match 'pre-restore-S7')
Set-Content -NoNewline -Path "$cfg/configuration.yaml" -Value 'orig-config'

# restore: links that point outside the settings folder are refused
New-Item -ItemType Directory -Force -Path "$root/lnk/ha-config" | Out-Null
Set-Content -NoNewline -Path "$root/lnk/ha-config/configuration.yaml" -Value 'from-link-archive'
& ln -s /etc/passwd "$root/lnk/ha-config/outside"
& tar -czf /tmp/bluetti-restore-S8.tar.gz -C "$root/lnk" ha-config
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S8.tar.gz' 'S8') $sudoOff
Check 'a backup with a link to a file outside is refused' ($r.Code -eq 3 -and $r.Text -match 'links to files outside' -and (Test-LiveUntouched 'S8')) $r.Text.Trim()
Remove-Item "$root/lnk/ha-config/outside"
& ln -s configuration.yaml "$root/lnk/ha-config/inside"
& tar -czf /tmp/bluetti-restore-S9.tar.gz -C "$root/lnk" ha-config
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S9.tar.gz' 'S9') $sudoOff
Check 'only the two newest safety copies are kept' ($r.Text -match 'Removed an older safety copy' -and (Test-Path "$cfg.pre-restore-S9") -and (Test-Path "$cfg.pre-restore-S7") -and -not (Test-Path "$cfg.pre-restore-S5") -and -not (Test-Path "$cfg.pre-restore-S1"))
Check 'a link that stays inside the settings folder is restored' ($r.Code -eq 0 -and (Get-Content -Raw "$cfg/inside") -ceq 'from-link-archive') $r.Text.Trim()

# restore: set-user-ID files are refused as well
New-Item -ItemType Directory -Force -Path "$root/suid/ha-config" | Out-Null
Set-Content -NoNewline -Path "$root/suid/ha-config/configuration.yaml" -Value 'from-suid-archive'
Set-Content -NoNewline -Path "$root/suid/ha-config/tool" -Value 'x'
& chmod 4755 "$root/suid/ha-config/tool"
& tar -czf /tmp/bluetti-restore-S10.tar.gz -C "$root/suid" ha-config
Set-Content -NoNewline -Path "$cfg/configuration.yaml" -Value 'orig-config'
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-S10.tar.gz' 'S10') $sudoOff
Check 'a backup with a set-user-ID file is refused' ($r.Code -eq 3 -and $r.Text -match 'set-user-ID' -and (Test-LiveUntouched 'S10')) $r.Text.Trim()

# restore: the safety copy just made is never the one removed, even when older copies carry later names
# (the name holds the time on the PC that ran the restore, and two PCs need not agree)
New-Item -ItemType Directory -Force -Path "$cfg.pre-restore-Z1", "$cfg.pre-restore-Z2" | Out-Null
& tar -czf /tmp/bluetti-restore-A1.tar.gz -C "$root/evil" ha-config
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-A1.tar.gz' 'A1') $sudoOff
Check 'the safety copy just made is kept whatever the other names are' ($r.Code -eq 0 -and (Test-Path "$cfg.pre-restore-A1/configuration.yaml") -and (Test-Path "$cfg.pre-restore-Z2") -and -not (Test-Path "$cfg.pre-restore-Z1") -and -not (Test-Path "$cfg.pre-restore-S9")) $r.Text.Trim()

# restore: Home Assistant does not start afterwards. The settings stay restored, and the exit code is 9
# (not 5, which sshpass uses for a wrong password), so the tools can say exactly that.
Copy-Item "$root/bin/docker" "$root/bin/docker.good"
Set-Content -NoNewline -Path "$root/bin/docker" -Value "#!/bin/bash`necho `"docker `$*`" >> $root/docker.log`ncase `"`$*`" in *'start homeassistant') exit 1;; esac`n"
& tar -czf /tmp/bluetti-restore-N1.tar.gz -C "$root/evil" ha-config
$r = Invoke-Bash (Get-RestoreScript '/tmp/bluetti-restore-N1.tar.gz' 'N1') $sudoOff
Check 'Home Assistant not starting after a restore gives exit code 9 and keeps both sets of settings' ($r.Code -eq 9 -and $r.Text -match 'did not start' -and (Get-Content -Raw "$cfg/configuration.yaml") -ceq 'from-archive' -and (Test-Path "$cfg.pre-restore-N1")) $r.Text.Trim()
Move-Item -Force "$root/bin/docker.good" "$root/bin/docker"

$py = Join-Path (Split-Path $managePath) 'bluetti-pie-manage.py'
if (-not (Test-Path $py)) { $py = Join-Path (Split-Path $managePath) '../python-setup/bluetti-pie-manage.py' }
$pyText = (Get-Content -Raw $py).Replace("`r`n", "`n")
Check 'Python and Windows restore scripts are identical' ($pyText.Contains("REMOTE_RESTORE = r`"`"`"`n" + $RestoreScript + "`n`"`"`""))

# --- masking in the support bundle -------------------------------------------------------------
$redact = [regex]::Match((Get-BundleScript 'x'), '(?ms)^redact\(\) \{\n.*?^\}\n')
Check 'the masking function is in the bundle script' $redact.Success
if ($redact.Success) {
    $samples = @'
password: hunter2secret
"access_token": "abcDEF123456tokenvalue"
Authorization: Bearer eyJhbGciOi.eyJzdWIiOi.SflKxwRJSM
url https://user:pw12345@example.com/path
mac AA:BB:CC:DD:EE:FF seen
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIabcdefghijklmnop user@pc
addr fe80::1234:5678:9abc:def0 here
ci-info: | ssh-ed25519 | 6b:3c:12:a0:b1:c2:d3:e4 |    -    | someone@my-laptop |
2026-12-30 01:09:48.688 INFO (MainThread) [homeassistant.core] Starting at 192.168.1.50
'@
    $r = Invoke-Bash ($redact.Value + "redact <<'BP_EOF'`n" + $samples.Replace("`r`n", "`n") + "`nBP_EOF`n")
    Check 'masking: no sample secret survives' ($r.Code -eq 0 -and $r.Text.Contains('REDACTED') -and $r.Text -cnotmatch 'hunter2secret|abcDEF123456tokenvalue|SflKxwRJSM|pw12345|DD:EE:FF|AAAAC3Nza|9abc:def0|my-laptop') $r.Text.Trim()
    Check 'masking: a MAC address keeps only its first three bytes' ($r.Text.Contains('AA:BB:CC:xx:xx:xx'))
    Check 'masking: an ordinary log line is unchanged' ($r.Text.Contains('2026-12-30 01:09:48.688 INFO (MainThread) [homeassistant.core] Starting at 192.168.1.50'))
}

# --- the launchers -----------------------------------------------------------------------------
$winDir = Split-Path $managePath
$launchers = @{
    'Launch-Bluetti-Pie-GUI.bat'   = 'Bluetti-Pie-Windows-GUI.ps1'
    'Check-Bluetti-Pie-Status.bat' = 'Bluetti-Pie-Windows-Status.ps1'
    'Manage-Bluetti-Pie.bat'       = 'Bluetti-Pie-Windows-Manage.ps1'
}
foreach ($bat in ($launchers.Keys | Sort-Object)) {
    $batPath = Join-Path $winDir $bat
    if (-not (Test-Path $batPath)) { "SKIP  launcher $bat is not beside the manage tool"; continue }
    $raw = [System.IO.File]::ReadAllText($batPath)
    Check "launcher ${bat}: Windows line endings on every line" ($raw.Contains("`r`n") -and ($raw.Replace("`r`n", '') -cnotmatch "[`r`n]"))
    Check "launcher ${bat}: starts a script that exists" ($raw.Contains('-File "%~dp0' + $launchers[$bat] + '"') -and (Test-Path (Join-Path $winDir $launchers[$bat])))
    if ($bat -cne 'Launch-Bluetti-Pie-GUI.bat') { Check "launcher ${bat}: passes its arguments on" ($raw -cmatch '-NoPause %\*') }
    else { Check "launcher ${bat}: says so when the script is missing" ($raw -cmatch '(?s)if not exist "%~dp0Bluetti-Pie-Windows-GUI\.ps1".*pause') }
}

# --- reboot / shutdown: success is reported only when the Pi accepted the command ---------------
# These functions are defined after the -NoRun exit, so they are read from the file. ssh is replaced by a stub.
$ast = [System.Management.Automation.Language.Parser]::ParseFile($managePath, [ref]$null, [ref]$null)
foreach ($fn in 'Invoke-Reboot', 'Invoke-Shutdown', 'Invoke-Restore') {
    $def = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn }.GetNewClosure(), $true)
    if ($def) { . ([scriptblock]::Create($def.Extent.Text)) }
}
function Confirm-Action([string]$Question) { return $true }
function Invoke-Remote([string]$Script) { $script:Sent = $Script; $script:LastExit = $script:FakeExit }
function Invoke-Scp([string]$LocalDir, [string]$Source, [string]$Dest) { $script:LastExit = 0 }
$wanted = @{ 'Invoke-Reboot' = '/sbin/reboot'; 'Invoke-Shutdown' = '/sbin/shutdown' }
foreach ($fn in 'Invoke-Reboot', 'Invoke-Shutdown') {
    if (-not (Get-Command $fn -ErrorAction SilentlyContinue)) { Check "$fn found in the manage tool" $false; continue }
    $script:FakeExit = 0; $script:Finished = $false; $script:ExitCode = 9; $script:Sent = ''
    & $fn *> $null
    Check "${fn}: success when the Pi accepted the command" ($script:ExitCode -eq 0 -and $script:Finished -and $script:Sent.Contains($wanted[$fn]))
    $script:FakeExit = 255; $script:Finished = $false; $script:ExitCode = 9
    & $fn *> $null
    Check "${fn}: failure when the login or the command failed" ($script:ExitCode -eq 1 -and -not $script:Finished)
}

# --- restore: what the tool says for each result of the script on the Pi ------------------------
if (Get-Command Invoke-Restore -ErrorAction SilentlyContinue) {
    $Archive = $managePath   # any file that exists: scp and ssh are stubs here
    $script:FakeExit = 9; $script:ExitCode = 7
    $said = & Invoke-Restore *>&1 | Out-String
    Check 'restore: exit code 9 is reported as "restored, but Home Assistant did not start"' ($script:ExitCode -eq 1 -and $said -match 'did not start' -and $said -notmatch 'Restore complete')
    $script:FakeExit = 5; $script:ExitCode = 7
    $said = & Invoke-Restore *>&1 | Out-String
    Check 'restore: any other failure is not reported as restored' ($script:ExitCode -eq 1 -and $said -match 'did not complete' -and $said -notmatch 'were restored')
    $script:FakeExit = 0; $script:ExitCode = 7
    $said = & Invoke-Restore *>&1 | Out-String
    Check 'restore: success is reported' ($script:ExitCode -eq 0 -and $said -match 'Restore complete')
} else { Check 'Invoke-Restore found in the manage tool' $false }

# --- the question for the Pi's name or address (asked after a double-click when the Pi is not found) ---
$script:Answers = @('-oProxyCommand=x', 'bad name', 'my-pi')
$script:AnswerIx = 0
function Read-Host { $a = $script:Answers[$script:AnswerIx]; $script:AnswerIx++; return $a }
$got = Read-PiAddress 6>$null
Check 'address question: unusable answers are asked again, a bare name gets .local' ($got -ceq 'my-pi.local' -and $script:AnswerIx -eq 3)
$script:Answers = @('192.168.1.50'); $script:AnswerIx = 0
$got = Read-PiAddress 6>$null
Check 'address question: an address is used as typed' ($got -ceq '192.168.1.50')
$script:Answers = @(''); $script:AnswerIx = 0
$got = Read-PiAddress 6>$null
Check 'address question: Enter gives up' ($got -ceq '')
Remove-Item Function:Read-Host

Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
Get-ChildItem /tmp -Filter 'bluetti-ha-config-*' -ErrorAction SilentlyContinue | Remove-Item -Force
Get-ChildItem /tmp -Filter 'bluetti-restore-*' -ErrorAction SilentlyContinue | Remove-Item -Force

''
if ($script:fail) { "FAILED: $script:fail check(s)"; exit 1 }
'ALL PASSED'
