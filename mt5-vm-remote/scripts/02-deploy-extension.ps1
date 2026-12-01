$ErrorActionPreference = 'Continue'

$src    = '\\Mac\Home\Projects\dev-toolbox\extensions\mql-tool-modify\plugin'
$extDir = 'C:\Users\mac\.vscode-server\extensions'
$target = Join-Path $extDir 'L-I-V.mql-tools-0.1.0'

Write-Output ('SRC_OK=' + (Test-Path (Join-Path $src 'package.json')))
if (-not (Test-Path (Join-Path $src 'package.json'))) {
    Write-Output 'SOURCE_NOT_FOUND: check the Parallels shared folder mapping (\\Mac\Home)'
    Write-Output 'DONE'
    exit 1
}

Write-Output '=== 1 CLEAN TARGET ==='
Remove-Item $target -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $target | Out-Null

Write-Output '=== 2 COPY PLUGIN ==='
Copy-Item -Path (Join-Path $src '*') -Destination $target -Recurse -Force

Write-Output '=== 3 VERIFY ==='
Write-Output ('PKG=' + (Test-Path (Join-Path $target 'package.json')))
Write-Output ('OUT_JS=' + (Test-Path (Join-Path $target 'out\extension.js')))
Write-Output ('OUT_SIZE=' + (Get-Item (Join-Path $target 'out\extension.js')).Length)
$pkg = Get-Content (Join-Path $target 'package.json') -Raw | ConvertFrom-Json
Write-Output ('HAS_DEPS=' + (@($pkg.PSObject.Properties.Name) -contains 'extensionDependencies'))
$cpp = Get-Content (Join-Path $target 'out\createProperties.js') -Raw
Write-Output ('CPP_GUARD=' + ([regex]::Matches($cpp, 'cppCfg && cppCfg.includePath').Count))

Write-Output '=== 4 RESET REGISTRY ==='
$json = Join-Path $extDir 'extensions.json'
Remove-Item $json -Force -ErrorAction SilentlyContinue
Write-Output ('JSON_REMOVED=' + (-not (Test-Path $json)))

Write-Output '=== 5 RESTART SERVER ==='
$n = @(Get-Process node -ErrorAction SilentlyContinue)
Write-Output ('NODE_BEFORE=' + $n.Count)
foreach ($p in $n) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 3
Write-Output ('NODE_AFTER=' + (@(Get-Process node -ErrorAction SilentlyContinue)).Count)
Write-Output 'DONE'