$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

W '=== wait 70s for extension activation + server startup ==='
Start-Sleep -Seconds 70

W ''
W '=== processes ==='
Get-Process -Name 'Code','ai-agent','ckg_server*','node' -ErrorAction SilentlyContinue |
  ForEach-Object { W ('  ' + $_.ProcessName + ' pid=' + $_.Id) }

W ''
W '=== .ripgrep dir ==='
$rg = 'C:\Users\mac\.marscode\.ripgrep'
if (Test-Path $rg) {
  $items = Get-ChildItem $rg -Force -ErrorAction SilentlyContinue
  W ('  count=' + $items.Count)
  $items | ForEach-Object { W ('  ' + $_.Name + ' ' + $_.Length) }
} else { W '  NO DIR' }

W ''
W '=== newest server-main log ==='
$lg = Get-ChildItem 'C:\Users\mac\.marscode\logs\2026-12-02\servers' -Recurse -Filter 'server-main-*.log' -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($lg) {
  W ('  LOG: ' + $lg.FullName)
  W ('  mtime=' + $lg.LastWriteTime.ToString('HH:mm:ss') + '  size=' + $lg.Length)
  $lines = Get-Content $lg.FullName -ErrorAction SilentlyContinue
  W ('  lines=' + $lines.Count)
  W '  --- TypeError check ---'
  $te = $lines | Select-String -Pattern 'TypeError|ERR_INVALID_ARG_TYPE|getRipgrepPath'
  W ('  TypeError hits = ' + ($te | Measure-Object).Count)
  $te | Select-Object -Last 5 | ForEach-Object { W ('    ' + $_.Line) }
  W '  --- ai-agent / ripgrep ---'
  $ag = $lines | Select-String -Pattern 'ai-agent|aiAgent|ripgrep|Ripgrep|AhaRpcClient|server-unavailable'
  W ('  hits = ' + ($ag | Measure-Object).Count)
  $ag | Select-Object -Last 20 | ForEach-Object { W ('    ' + $_.Line) }
}

W ''
W '=== newest client log (extension side) ==='
$cl = Get-ChildItem 'C:\Users\mac\.marscode\logs\2026-12-02\clients' -Filter '*.log' -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($cl) {
  W ('  LOG: ' + $cl.Name + ' mtime=' + $cl.LastWriteTime.ToString('HH:mm:ss'))
  $lines2 = Get-Content $cl.FullName -ErrorAction SilentlyContinue
  $h2 = $lines2 | Select-String -Pattern 'error|Error|fail|Fail|agent|ripgrep|trae|chat'
  W ('  hits=' + ($h2 | Measure-Object).Count)
  $h2 | Select-Object -Last 15 | ForEach-Object { W ('    ' + $_.Line) }
}

[System.IO.File]::WriteAllText('C:\Temp\diag_final1.txt', $sb.ToString())