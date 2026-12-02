$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

W '=== agentDir debug.log ==='
$dbg = 'C:\Users\mac\.marscode\ai-chat\binary\1.7.16\modules\ai-agent\debug.log'
if (Test-Path $dbg) { W (Get-Content $dbg -Raw) } else { W 'none' }

W ''
W '=== current server-main log: first 60 lines ==='
$sd = Get-ChildItem 'C:\Users\mac\.marscode\logs\2026-12-02\servers' -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$lf = Get-ChildItem $sd.FullName -Filter 'server-main*.log' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
W ('  ' + $lf.FullName + ' (' + $lf.Length + ')')
Get-Content $lf.FullName | Select-Object -First 60 | ForEach-Object { W ('  ' + $_.Substring(0,[Math]::Min(260,$_.Length))) }

W ''
W '=== module / agent / binary lines in server-main log ==='
Select-String -Path $lf.FullName -Pattern 'module|ai-agent|binary|spawn|start|not found|extract|win32' -ErrorAction SilentlyContinue |
  Select-Object -First 40 | ForEach-Object { W ('  ' + $_.Line.Trim().Substring(0,[Math]::Min(300,$_.Line.Trim().Length))) }

W ''
W '=== all lines mentioning ai-agent anywhere in this server dir ==='
Get-ChildItem $sd.FullName -Recurse -File | ForEach-Object {
  $h = Select-String -Path $_.FullName -Pattern 'ai-agent' -ErrorAction SilentlyContinue
  if ($h) { W ('  --- ' + $_.Name); $h | Select-Object -First 5 | ForEach-Object { W ('      ' + $_.Line.Trim().Substring(0,[Math]::Min(260,$_.Line.Trim().Length))) } }
}

[System.IO.File]::WriteAllText('C:\Temp\diag_mod.txt', $sb.ToString())