$root = 'C:\Users\mac\AppData\Roaming\Code\logs'
$latest = Get-ChildItem $root -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1
Write-Host ('LATEST LOG DIR: ' + $latest.Name)
$exthost = Join-Path $latest.FullName 'window1\exthost\exthost.log'
if (Test-Path $exthost) {
    Write-Host '--- MARScode / ERROR lines ---'
    Select-String -Path $exthost -Pattern 'marscode|MarsCode|ERROR|EACCES|ENOENT|ckg' -CaseSensitive:$false |
        Select-Object -Last 40 | ForEach-Object { Write-Host $_.Line }
} else {
    Write-Host 'NO EXTHOST LOG'
    Get-ChildItem (Join-Path $latest.FullName 'window1') -Recurse -Filter '*.log' | Select-Object -ExpandProperty FullName
}
Write-Host '--- TRAE PROCS ---'
Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'ckg|marscode|trae' } | Select-Object ProcessName, Id, WS | Format-Table -AutoSize