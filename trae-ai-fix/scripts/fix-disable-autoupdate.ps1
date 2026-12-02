$s = 'C:\Users\mac\AppData\Roaming\Code\User\settings.json'
$raw = Get-Content $s -Raw
$obj = $raw | ConvertFrom-Json
$obj | Add-Member -NotePropertyName 'extensions.autoUpdate' -NotePropertyValue $false -Force
$json = $obj | ConvertTo-Json -Depth 20
[System.IO.File]::WriteAllText($s, $json)
Write-Host '--- SETTINGS NOW ---'
Get-Content $s -Raw

Write-Host '--- MARScode DIST ---'
$dist = 'C:\Users\mac\.vscode\extensions\marscode.marscode-extension-1.7.16\dist'
if (Test-Path $dist) {
  Get-ChildItem $dist | Select-Object Name, Length | Format-Table -AutoSize
  $web = Get-ChildItem $dist -Recurse -Include '*.html' -ErrorAction SilentlyContinue | Select-Object -First 5 FullName, Length
  Write-Host '--- HTML ASSETS ---'
  $web | Format-Table -AutoSize
} else { Write-Host 'NO DIST' }