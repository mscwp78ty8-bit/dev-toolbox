$src = 'C:\Temp\zz-webprobe'
$b = 'C:\Temp\wpb-build'
$out = 'C:\Temp\zz-webprobe.vsix'
if (Test-Path "$b\extension") { cmd /c rmdir "$b\extension" 2>$null }
if (Test-Path $b) { Remove-Item $b -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Path $b -Force | Out-Null
Copy-Item (Join-Path $src '.vsixmanifest') (Join-Path $b 'extension.vsixmanifest') -Force
$ct = '<?xml version="1.0" encoding="utf-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="json" ContentType="application/json"/><Default Extension="js" ContentType="application/javascript"/><Default Extension="vsixmanifest" ContentType="text/xml"/><Override PartName="/extension.vsixmanifest" ContentType="text/xml"/></Types>'
[System.IO.File]::WriteAllText((Join-Path $b '[Content_Types].xml'), $ct)
cmd /c mklink /J "$b\extension" "$src" | Out-Null
if (-not (Test-Path "$b\extension\package.json")) { Write-Host 'JUNCTION FAILED'; exit 1 }
Remove-Item $out -Force -ErrorAction SilentlyContinue
& tar.exe --format=zip -c -f $out -C $b extension extension.vsixmanifest '[Content_Types].xml'
Write-Host ('TAR EXIT: ' + $LASTEXITCODE)
if (Test-Path $out) { Get-Item $out | Select-Object Name, Length | Format-Table -AutoSize }