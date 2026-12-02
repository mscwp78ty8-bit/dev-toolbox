$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

$base = 'C:\Users\mac\.marscode\ai-chat\binary\1.7.16'
$agentDir = "$base\modules\ai-agent"

function GetMachine($f) {
  try {
    $fs = [System.IO.File]::OpenRead($f)
    $br = New-Object System.IO.BinaryReader($fs)
    $fs.Position = 0x3C; $pe = $br.ReadInt32()
    $fs.Position = $pe + 4
    $m = $br.ReadUInt16()
    $fs.Close()
    return $m
  } catch { return -1 }
}

W '=== machine type of bundled DLLs ==='
foreach ($f in (Get-ChildItem $base -Filter *.dll -Force)) {
  W ('  {0}  machine=0x{1:X4}  {2}' -f $f.Name, (GetMachine $f.FullName), $f.Length)
}

W ''
W '=== copy x64 vcruntime140_1.dll into agent dir ==='
$src = 'C:\Windows\System32\HealthAttestationClient\vcruntime140_1.dll'
$dst = "$agentDir\VCRUNTIME140_1.dll"
if (-not (Test-Path $dst)) {
  Copy-Item $src $dst -Force
  W ('  copied -> ' + $dst)
} else {
  W ('  already exists: ' + $dst)
}
W ('  dst machine=0x{0:X4}' -f (GetMachine $dst))

W ''
W '=== also ensure msvcp140/vcruntime140 in agent dir ==='
foreach ($n in 'msvcp140.dll','vcruntime140.dll') {
  $t = "$agentDir\$n"
  if (-not (Test-Path $t)) { Copy-Item "$base\$n" $t -Force; W ('  copied ' + $n) } else { W ('  exists ' + $n) }
}

W ''
W '=== retest: ai-agent.exe --help ==='
$out = 'C:\Temp\agent_help2.txt'
Remove-Item $out -ErrorAction SilentlyContinue
$env:ICUBE_MODULAR_DATA_DIR = 'C:\Users\mac\.icube'
$env:AI_NATIVE_ENV = 'desktop'
$p = Start-Process -FilePath "$agentDir\ai-agent.exe" -ArgumentList '--help' -WorkingDirectory $agentDir -RedirectStandardOutput $out -RedirectStandardError 'C:\Temp\agent_help2_err.txt' -PassThru -Wait -NoNewWindow
$code = $p.ExitCode
W ('  EXIT = ' + $code)
W '  --- stdout ---'
if (Test-Path $out) { Get-Content $out -ErrorAction SilentlyContinue | Select-Object -First 30 | ForEach-Object { W ('    ' + $_) } }
W '  --- stderr ---'
if (Test-Path 'C:\Temp\agent_help2_err.txt') { Get-Content 'C:\Temp\agent_help2_err.txt' -ErrorAction SilentlyContinue | Select-Object -First 20 | ForEach-Object { W ('    ' + $_) } }

[System.IO.File]::WriteAllText('C:\Temp\diag_fixdll.txt', $sb.ToString())