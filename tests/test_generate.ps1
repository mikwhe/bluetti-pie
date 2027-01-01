# test_generate.ps1 - headless test of the generator functions in Bluetti-Pie-Windows-GUI.ps1
# Run on Linux with PowerShell 7:   pwsh ./test_generate.ps1 ./Bluetti-Pie-Windows-GUI.ps1
# Needs openssl and python3 with PyYAML (python3 -c "import yaml") for the YAML checks.
param([string]$Gui = './Bluetti-Pie-Windows-GUI.ps1')
$ErrorActionPreference = 'Stop'
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$guiPath = (Resolve-Path $Gui).Path
. $guiPath -NoGui

$script:fail = 0
function Check([string]$name, [bool]$ok, [string]$detail = '') {
    if (-not $ok) { $script:fail++ }
    '{0,-5} {1} {2}' -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $name, $detail
}
function Throws([scriptblock]$sb) { try { & $sb | Out-Null; return $false } catch { return $true } }

$yamlOk = $false
if (Get-Command python3 -ErrorAction SilentlyContinue) {
    & python3 -c 'import yaml' 2>$null
    if ($LASTEXITCODE -eq 0) { $yamlOk = $true }
}
if (-not $yamlOk) { 'SKIP  python3 with PyYAML not found: YAML parse checks skipped' }
# Reads the YAML back with a real parser and returns the value at $Path ($null if it does not parse or
# the path is missing). Text stays text and numbers stay numbers, so "123" and 123 can be told apart.
$YamlReader = @'
import sys, json, yaml
d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))
for k in sys.argv[2:]:
    d = d[int(k)] if isinstance(d, list) else d[k]
print(json.dumps({'v': d}))
'@
function Get-YamlValue([string]$text, [string[]]$Path = @()) {
    $tmp = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($tmp, $text, [System.Text.UTF8Encoding]::new($false))
    $out = & python3 -c $YamlReader $tmp @Path 2>$null
    $rc = $LASTEXITCODE
    Remove-Item $tmp
    if ($rc -ne 0) { return $null }
    return (($out -join "`n") | ConvertFrom-Json).v
}
function Parse-Yaml([string]$text) { return ($null -ne (Get-YamlValue $text)) }

# --- user-data ---------------------------------------------------------------------------------
$ud = New-UserData 'bluetti-pie' 'blue' 'etti'
Check 'user-data has no leftover placeholders' ($ud -cnotmatch 'ZZ[A-Z0-9]+ZZ')
Check 'user-data is LF only' (-not $ud.Contains("`r"))
Check 'hostname written' ($ud -cmatch '(?m)^hostname: "bluetti-pie"$')
Check 'user written' ($ud -cmatch '(?m)^  - name: "blue"$')
Check 'password login enabled' ($ud -cmatch '(?m)^ssh_pwauth: true$')
Check 'no ssh_authorized_keys' (-not $ud.Contains('ssh_authorized_keys'))
Check 'HA image is stable' ($ud.Contains('home-assistant:stable'))
Check 'Modbus pinned 3.8.2' ($ud.Contains('hassio-bluetti-modbus.git|3.8.2'))
Check 'Bluetti BT on main' ($ud.Contains('hassio-bluetti-bt.git|main'))
Check 'repos.conf has no active lines' (-not ($ud -cmatch '(?m)^      hassio-bluetti-[a-z]+\|'))
if ($yamlOk) {
    Check 'user-data parses as YAML' (Parse-Yaml $ud)
    Check 'YAML: hostname and user read back as written' (((Get-YamlValue $ud @('hostname')) -ceq 'bluetti-pie') -and ((Get-YamlValue $ud @('users', '0', 'name')) -ceq 'blue'))
    Check 'YAML: password login reads back as true' ((Get-YamlValue $ud @('ssh_pwauth')) -is [bool] -and (Get-YamlValue $ud @('ssh_pwauth')))
}

# the hash in user-data must be the one openssl computes for the same salt
$m = [regex]::Match($ud, '(?m)^    passwd: "(\$6\$[^$]+\$[^"]+)"$')
Check 'passwd line found' $m.Success
if ($m.Success) {
    $h = $m.Groups[1].Value
    $salt = $h.Split('$')[2]
    $exp = ('etti' | & openssl passwd -6 -salt $salt -stdin)
    Check 'passwd hash matches openssl' ($h -ceq $exp)
    if ($yamlOk) { Check 'YAML: passwd reads back as the same hash' ((Get-YamlValue $ud @('users', '0', 'passwd')) -ceq $h) }
}

# awkward passwords: the hash read back from the YAML must be the one openssl computes for that password
foreach ($pw in @('p@ss "q" $x \ b', 'a:b #c', "p$([char]0xE4)ss$([char]0x20AC)")) {
    $x = New-UserData 'pi' 'blue' $pw
    if (-not $yamlOk) { "SKIP  password with special characters ($($pw.Length) chars): needs PyYAML"; continue }
    $got = [string](Get-YamlValue $x @('users', '0', 'passwd'))
    $exp = ''
    if ($got.StartsWith('$6$')) { $exp = ($pw | & openssl passwd -6 -salt $got.Split('$')[2] -stdin) }
    Check "password with special characters ($($pw.Length) chars) reads back as the openssl hash" ($got -and $got -ceq $exp)
}

# --- validation --------------------------------------------------------------------------------
Check 'bad hostname rejected' (Throws { New-UserData 'bad host' 'blue' 'x' })
Check 'hostname starting with - rejected' (Throws { New-UserData '-pi' 'blue' 'x' })
Check 'bad username rejected' (Throws { New-UserData 'pi' 'Blue' 'x' })
Check 'empty password rejected' (Throws { New-UserData 'pi' 'blue' '' })
Check 'reserved username rejected' ((Throws { New-UserData 'pi' 'root' 'x' }) -and (Throws { New-UserData 'pi' 'docker' 'x' }))
Check 'names of the Pi''s own groups and services rejected' ((Throws { New-UserData 'pi' 'audio' 'x' }) -and (Throws { New-UserData 'pi' 'gpio' 'x' }) -and (Throws { New-UserData 'pi' 'systemd-network' 'x' }) -and (Throws { New-UserData 'pi' '_apt' 'x' }))
Check 'an ordinary username is still accepted' (-not (Throws { New-UserData 'pi' 'mike_2-x' 'x' }))
Check 'a Wi-Fi password without a Wi-Fi name is refused, not dropped' ((Throws { Assert-WifiFields ' ' 'password123' }) -and -not (Throws { Assert-WifiFields 'net' 'password123' }) -and -not (Throws { Assert-WifiFields '' '' }))
Check 'Wi-Fi country with a trailing newline rejected' (Throws { New-NetworkConfig "GB`n" 'net' 'password123' })
Check 'hostname with a trailing newline rejected' (Throws { New-UserData "pi`n" 'blue' 'x' })
$numeric = New-UserData '123' 'no' 'x'
Check 'numeric hostname and yes/no username stay text' ($numeric -cmatch '(?ms)^hostname: "123"$.*^  - name: "no"$')
if ($yamlOk) {
    $hn = Get-YamlValue $numeric @('hostname')
    $un = Get-YamlValue $numeric @('users', '0', 'name')
    Check 'YAML: 123 and no read back as text, not as a number or false' ($hn -is [string] -and $hn -ceq '123' -and $un -is [string] -and $un -ceq 'no')
}
# a value that looks like a placeholder must be written literally, never re-expanded
$tricky = New-UserData 'ZZUSERZZ' 'blue' 'etti'
Check 'placeholder-like hostname kept literally' ($tricky -cmatch '(?m)^hostname: "ZZUSERZZ"$')

# --- network-config ----------------------------------------------------------------------------
$nc = New-NetworkConfig 'gb' 'My Wi-Fi' 'password123'
Check 'network-config country upper-cased' ($nc.Contains('regulatory-domain: "GB"'))
Check 'network-config has SSID and password' ($nc.Contains('"My Wi-Fi":') -and $nc.Contains('password: "password123"'))
$nc2 = New-NetworkConfig 'GB' 'my "home"\net' 'pa"ss\word1'
if ($yamlOk) {
    Check 'network-config parses as YAML' (Parse-Yaml $nc)
    Check 'YAML: Wi-Fi country reads back as written' ((Get-YamlValue $nc @('wifis', 'wlan0', 'regulatory-domain')) -ceq 'GB')
    $ap = Get-YamlValue $nc @('wifis', 'wlan0', 'access-points')
    Check 'YAML: Wi-Fi name and password read back as written' ($ap -and (@($ap.PSObject.Properties.Name) -ccontains 'My Wi-Fi') -and ($ap.'My Wi-Fi'.password -ceq 'password123'))
    $ssid2 = 'my "home"\net'
    $ap2 = Get-YamlValue $nc2 @('wifis', 'wlan0', 'access-points')
    Check 'YAML: quotes and backslashes in SSID/password read back as written' ($ap2 -and (@($ap2.PSObject.Properties.Name) -ccontains $ssid2) -and ($ap2.$ssid2.password -ceq 'pa"ss\word1'))
} else {
    'SKIP  network-config YAML checks: need PyYAML'
}
Check 'short Wi-Fi password rejected' (Throws { New-NetworkConfig 'GB' 'x' '1234567' })
Check 'long Wi-Fi password rejected' (Throws { New-NetworkConfig 'GB' 'x' ('a' * 64) })
Check 'Wi-Fi password limit is counted in bytes' ((Throws { New-NetworkConfig 'GB' 'x' ([string][char]0xE9 * 32) }) -and -not (Throws { New-NetworkConfig 'GB' 'x' ([string][char]0xE9 * 31) }))
Check 'empty SSID rejected' (Throws { New-NetworkConfig 'GB' '  ' 'password123' })
Check 'bad country rejected' (Throws { New-NetworkConfig 'GBR' 'x' 'password123' })

# --- writing the files (this is the step that wrote files named 'u' and '#' before) ---------------
$dir = Join-Path ([System.IO.Path]::GetTempPath()) ('bp-gen-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $dir | Out-Null
$line1 = Write-SetupFile $dir 'user-data' $ud
$line2 = Write-SetupFile $dir 'network-config' $nc
$names = @(Get-ChildItem -LiteralPath $dir | ForEach-Object { $_.Name } | Sort-Object)
Check 'exactly the two expected files are written' (($names -join ',') -ceq 'network-config,user-data') ($names -join ',')
Check 'user-data content is intact' ((Get-Content -Raw -LiteralPath "$dir/user-data") -ceq $ud)
Check 'network-config content is intact' ((Get-Content -Raw -LiteralPath "$dir/network-config") -ceq $nc)
Check 'message lines name the full paths' ($line1 -is [string] -and $line1.EndsWith('user-data') -and $line2.EndsWith('network-config'))
Check 'Wi-Fi settings on the card are noticed' (Test-WifiOnCard $dir)
[void](Write-SetupFile $dir 'network-config' "# wifis:`nversion: 2`n")
Check 'a network-config without Wi-Fi is not reported as Wi-Fi' (-not (Test-WifiOnCard $dir))
Remove-Item -LiteralPath "$dir/network-config.bak"
[void](Write-SetupFile $dir 'network-config' $nc)
Remove-Item -LiteralPath "$dir/network-config.bak"
[void](Write-SetupFile $dir 'user-data' 'second version')
Check 'an existing file is kept as .bak' ((Get-Content -Raw -LiteralPath "$dir/user-data.bak") -ceq $ud -and (Get-Content -Raw -LiteralPath "$dir/user-data") -ceq 'second version')
Remove-Item -Recurse -Force $dir

''
if ($script:fail) { "FAILED: $script:fail check(s)"; exit 1 }
'ALL PASSED'
