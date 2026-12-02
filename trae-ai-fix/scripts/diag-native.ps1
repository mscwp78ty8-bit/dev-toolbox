$sb = New-Object System.Text.StringBuilder
function W($s) { [void]$sb.AppendLine($s) }

W '=== grep native-module errors in marscode logs ==='
Get-ChildItem 'C:\Users\mac\.marscode\logs' -Recurse -Include '*.log' -ErrorAction SilentlyContinue |
  ForEach-Object {
    $hits = Select-String -Path $_.FullName -Pattern 'DLOPEN|Win32 application|win32-arm64|not a valid|Cannot find module|ERR_DLOPEN|NODE_MODULE_VERSION|index.win32' -ErrorAction SilentlyContinue
    if ($hits) {
      W ('--- ' + $_.FullName)
      $hits | Select-Object -First 6 | ForEach-Object { W ('    ' + $_.Line.Trim()) }
    }
  }

W ''
W '=== grep in VS Code exthost logs ==='
$lg = 'C:\Users\mac\AppData\Roaming\Code\logs'
Get-ChildItem $lg -Recurse -Include 'exthost.log','*.log' -ErrorAction SilentlyContinue |
  Where-Object { $_.Length -gt 0 } |
  ForEach-Object {
    $hits = Select-String -Path $_.FullName -Pattern 'DLOPEN|Win32 application|not a valid|ERR_DLOPEN|NODE_MODULE_VERSION|index.win32|marscode' -ErrorAction SilentlyContinue
    if ($hits) {
      W ('--- ' + $_.FullName)
      $hits | Select-Object -First 8 | ForEach-Object { W ('    ' + $_.Line.Trim()) }
    }
  }

W ''
W '=== ckg stdout log ==='
Get-ChildItem 'C:\Users\mac\.marscode\logs' -Recurse -Filter 'ckg*' -ErrorAction SilentlyContinue | ForEach-Object {
  W ('--- ' + $_.FullName + ' (' + $_.Length + ')')
  Get-Content $_.FullName -ErrorAction SilentlyContinue | Select-Object -Last 25 | ForEach-Object { W ('    ' + $_) }
}

[System.IO.File]::WriteAllText('C:\Temp\diag_native.txt', $sb.ToString())