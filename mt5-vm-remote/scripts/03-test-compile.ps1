$ErrorActionPreference = 'Continue'
$me = 'C:\Program Files\MetaTrader 5\MetaEditor64.exe'
$src = '\\Mac\Home\Projects\dev-toolbox\mt5-vm-remote\test.mq5'
$log = 'C:\Temp\test_compile.log'
$ex5 = '\\Mac\Home\Projects\dev-toolbox\mt5-vm-remote\test.ex5'

Write-Output ('ME_EXISTS=' + (Test-Path $me))
Write-Output ('SRC_EXISTS=' + (Test-Path $src))
Remove-Item $log -Force -ErrorAction SilentlyContinue
Remove-Item $ex5 -Force -ErrorAction SilentlyContinue

Write-Output '=== START COMPILE ==='
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process -FilePath $me -ArgumentList ('/compile:' + $src), ('/log:' + $log) -Wait -PassThru -NoNewWindow
$sw.Stop()
Write-Output ('EXITCODE=' + $p.ExitCode + ' elapsed_ms=' + $sw.ElapsedMilliseconds)

Write-Output '=== LOG ==='
if (Test-Path $log) { Get-Content $log | ForEach-Object { Write-Output ('LOG: ' + $_) } } else { Write-Output 'NO_LOG' }
Write-Output ('EX5_AT_SRC=' + (Test-Path $ex5))
Write-Output ('EX5_AT_VM=' + (Test-Path 'C:\Temp\test.ex5'))
Write-Output 'DONE'