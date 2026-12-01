$ErrorActionPreference = 'Continue'
$term = 'C:\Users\mac\AppData\Roaming\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075\MQL5'
$exp = Join-Path $term 'Experts'
$src = Join-Path $exp 'mql_sshtest.mq5'
$me = 'C:\Program Files\MetaTrader 5\MetaEditor64.exe'
$log = Join-Path $exp 'mql_sshtest.log'
$ex5 = Join-Path $exp 'mql_sshtest.ex5'

$code = @'
#property copyright "mt5vm-e2e"
#property version   "1.00"
int OnInit() { Print("e2e init ok"); return(INIT_SUCCEEDED); }
void OnDeinit(const int reason) { }
void OnTick() { }
'@
Set-Content -Path $src -Value $code -Encoding UTF8
Write-Output ('SRC=' + (Test-Path $src))
Remove-Item $ex5,$log -Force -ErrorAction SilentlyContinue

$p = Start-Process -FilePath $me -ArgumentList ('/compile:' + $src), ('/log:' + $log) -Wait -PassThru -NoNewWindow
Write-Output ('EXIT=' + $p.ExitCode)
if (Test-Path $log) {
    Get-Content $log | Where-Object { $_ -match 'Result|error|warning' } | ForEach-Object { Write-Output ('LOG: ' + $_) }
}
Write-Output ('EX5=' + (Test-Path $ex5))
if (Test-Path $ex5) { Write-Output ('EX5_SIZE=' + (Get-Item $ex5).Length) }
Write-Output ('EXPERTS_DIR=' + $exp)
Write-Output 'DONE'