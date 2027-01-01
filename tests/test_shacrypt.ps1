# test_shacrypt.ps1 - checks the ShaCrypt password hasher inside Bluetti-Pie-Windows-GUI.ps1
# against openssl, headless (no GUI). Works in PowerShell 7 on Linux.
#   pwsh ./test_shacrypt.ps1 ./Bluetti-Pie-Windows-GUI.ps1
param([string]$Gui = './Bluetti-Pie-Windows-GUI.ps1')
$ErrorActionPreference = 'Stop'
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if (-not (Get-Command openssl -ErrorAction SilentlyContinue)) { throw 'openssl not found in PATH' }

$src = [System.IO.File]::ReadAllText((Resolve-Path $Gui).Path)
$m = [regex]::Match($src, '(?s)\$cryptCode = @''\r?\n(.*?)\r?\n''@')
if (-not $m.Success) { throw 'Could not find the ShaCrypt block ($cryptCode) in the GUI script' }
Add-Type -TypeDefinition $m.Groups[1].Value

$cases = [System.Collections.Generic.List[string]]::new()
$cases.AddRange([string[]]@('etti', 'a', 'Password1', 'with space', 'p@ss "quoted" $x \ back', "p$([char]0xE4)ssw$([char]0xF6)rd$([char]0x20AC)"))
# lengths around the 64-byte boundaries that sha512-crypt treats specially
foreach ($n in 7, 8, 15, 16, 31, 32, 63, 64, 65, 127, 128, 129, 200) {
    $cases.Add((('aB3$x' * 60).Substring(0, $n)))
}

$fail = 0
foreach ($pw in $cases) {
    $h = [ShaCrypt]::Make($pw)
    $salt = $h.Split('$')[2]
    $exp = ($pw | & openssl passwd -6 -salt $salt -stdin)
    $ok = ($h -ceq $exp)
    if (-not $ok) { $fail++ }
    '{0,-5} length={1,-4} {2}' -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $pw.Length, $(if ($ok) { '' } else { "got $h expected $exp" })
}
''
if ($fail) { "FAILED: $fail of $($cases.Count)"; exit 1 }
"ALL PASSED: $($cases.Count) of $($cases.Count)"
