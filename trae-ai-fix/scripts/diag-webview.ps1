$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

$dir = Get-ChildItem 'C:\Users\mac\AppData\Roaming\Code\logs' -Directory | Sort-Object Name -Descending | Select-Object -First 1
W ('logdir=' + $dir.Name)
$ex = Join-Path $dir.FullName 'window1\exthost\exthost.log'
$lines = Get-Content $ex

W ''
W '=== exthost: webview / error lines ==='
$h = $lines | Where-Object { $_.Length -lt 900 -and $_ -match 'webview|Webview|WebviewView|reject|Rejected|Error|error|throw' }
W ('  hits=' + ($h | Measure-Object).Count)
$h | Select-Object -Last 60 | ForEach-Object { W ('  | ' + $_) }

W ''
W '=== marscode logs tree ==='
$root = 'C:\Users\mac\.marscode\logs\2026-12-02'
if (Test-Path $root) {
  Get-ChildItem $root -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 12 |
    ForEach-Object { W ('  ' + $_.LastWriteTime.ToString('HH:mm:ss') + ' ' + $_.Length + 'B ' + $_.FullName.Replace($root, '')) }
} else { W '  no logs root' }

W ''
W '=== newest client log tail ==='
$cl = Get-ChildItem $root -Recurse -File -Filter '*.log' -ErrorAction SilentlyContinue |
  Where-Object { $_.FullName -match 'client' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($cl) {
  W ('  FILE ' + $cl.FullName + ' ' + $cl.Length + 'B')
  Get-Content $cl.FullName | Select-Object -Last 60 | ForEach-Object { W ('  | ' + $_) }
} else { W '  no client log' }

[System.IO.File]::WriteAllText('C:\Temp\diag_wv5.txt', $sb.ToString())