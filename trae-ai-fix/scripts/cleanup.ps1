$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

$codeCmd = 'C:\Users\mac\AppData\Local\Programs\Microsoft VS Code\bin\code.cmd'
$extDir = 'C:\Users\mac\.vscode\extensions'

W '=== step1 scan shortcuts for debug port ==='
$ws = New-Object -ComObject WScript.Shell
$roots = @(
  "$env:APPDATA\Microsoft\Windows\Start Menu",
  "$env:ProgramData\Microsoft\Windows\Start Menu",
  "$env:USERPROFILE\Desktop",
  "$env:PUBLIC\Desktop"
)
$found = 0
foreach ($r in $roots) {
  if (-not (Test-Path $r)) { continue }
  Get-ChildItem $r -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue | ForEach-Object {
    try {
      $lnk = $ws.CreateShortcut($_.FullName)
      if ($lnk.TargetPath -like '*Code.exe*') {
        $found++
        W ('  LNK ' + $_.FullName)
        W ('    target=' + $lnk.TargetPath)
        W ('    args=' + $lnk.Arguments)
        if ($lnk.Arguments -match 'remote-debugging-port') {
          $newArgs = ($lnk.Arguments -replace '--remote-debugging-port=\d+\s*', '').Trim()
          $lnk.Arguments = $newArgs
          $lnk.Save()
          W ('    CLEANED -> args=' + $newArgs)
        }
      }
    } catch {}
  }
}
W ('  total Code shortcuts=' + $found)

W ''
W '=== step2 check scheduled tasks referencing Code.exe ==='
Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'DevToolbox*' } | ForEach-Object {
  W ('  TASK ' + $_.TaskName + ' state=' + $_.State)
}
W '  (empty = no leftover tasks)'

W ''
W '=== step3 uninstall probe extensions ==='
foreach ($id in 'zz.zz-webprobe', 'zz-probe') {
  W ('  --- ' + $id)
  $out = & $codeCmd --uninstall-extension $id 2>&1
  $out | ForEach-Object { W ('    ' + $_) }
}

W ''
W '=== step4 extensions dir after uninstall ==='
Get-ChildItem $extDir -Directory -ErrorAction SilentlyContinue | ForEach-Object { W ('  ' + $_.Name) }

W ''
W '=== step5 extensions.json entries ==='
$ej = Join-Path $extDir 'extensions.json'
if (Test-Path $ej) {
  try {
    $j = Get-Content $ej -Raw | ConvertFrom-Json
    W ('  entries=' + @($j).Count)
    foreach ($e in $j) {
      $id = $e.identifier.id
      if ($id) {
        $flag = ''
        if ($id -match 'zz') { $flag = '   <-- PROBE' }
        W ('  ' + $id + $flag)
      }
    }
  } catch { W ('  parse err: ' + $_) }
} else { W '  no extensions.json (will rescan)' }

W ''
W '=== step6 running processes (untouched) ==='
Get-Process Code,ai-agent,ckg_server_windows_x64 -ErrorAction SilentlyContinue |
  ForEach-Object { W ('  ' + $_.ProcessName + ' pid=' + $_.Id) }

[System.IO.File]::WriteAllText('C:\Temp\diag_clean.txt', $sb.ToString())