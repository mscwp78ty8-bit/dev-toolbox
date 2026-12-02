$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

$f = 'C:\Users\mac\.vscode\extensions\marscode.marscode-extension-1.7.16\resource\aiserver\aiServerMainV2.js'
$bak = $f + '.bak_orig'
$txt = [System.IO.File]::ReadAllText($f)
$origLen = $txt.Length

if (-not (Test-Path $bak)) {
  [System.IO.File]::WriteAllText($bak, $txt, (New-Object System.Text.UTF8Encoding($false)))
  W 'backup created'
} else {
  W 'backup already exists, skip'
}

$p1o = "'Windows_NT-x64':_0x4e970e(0x60cc)}"
$p1n = "'Windows_NT-x64':_0x4e970e(0x60cc),'Windows_NT-arm64':_0x4e970e(0x60cc)}"
$p2o = "'Windows_NT-x64':_0x4e970e(0x74e2)}"
$p2n = "'Windows_NT-x64':_0x4e970e(0x74e2),'Windows_NT-arm64':_0x4e970e(0x74e2)}"

$t = $txt
if ($t.Contains($p1o)) { $t = $t.Replace($p1o, $p1n); W 'patch1 applied (filename map)' } else { W 'PATCH1 NOT FOUND' }
if ($t.Contains($p2o)) { $t = $t.Replace($p2o, $p2n); W 'patch2 applied (sha256 map)' } else { W 'PATCH2 NOT FOUND' }

$newLen = $t.Length
W ('origLen=' + $origLen + '  newLen=' + $newLen + '  delta=' + ($newLen - $origLen) + '  (expect 74)')

[System.IO.File]::WriteAllText($f, $t, (New-Object System.Text.UTF8Encoding($false)))
W 'file written'

$chk = [System.IO.File]::ReadAllText($f)
W ('verify Windows_NT-arm64 count = ' + ([regex]::Matches($chk, "'Windows_NT-arm64'")).Count)
W ('verify p1 new exists = ' + $chk.Contains($p1n))
W ('verify p2 new exists = ' + $chk.Contains($p2n))

[System.IO.File]::WriteAllText('C:\Temp\diag_patch.txt', $sb.ToString())