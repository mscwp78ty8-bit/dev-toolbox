$ErrorActionPreference = 'Continue'

$targets = @(
    'C:\Users\mac\.vscode\extensions',
    'C:\Users\mac\.vscode-server\extensions'
)

Write-Output '=== 0 FIND ARM64 VC++ RUNTIME SOURCE ==='
$edgeRoot = 'C:\Program Files (x86)\Microsoft\Edge\Application'
$edge = Get-ChildItem $edgeRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+\.' } |
        Sort-Object { [version]$_.Name } -Descending |
        Select-Object -First 1
if (-not $edge) {
    Write-Output 'EDGE_NOT_FOUND: install ARM64 VC++ redist instead (https://aka.ms/vs/17/release/vc_redist.arm64.exe)'
    Write-Output 'DONE'
    exit 1
}
Write-Output ('EDGE=' + $edge.FullName)
foreach ($n in @('msvcp140.dll', 'vcruntime140.dll')) {
    Write-Output ('SRC_' + $n + '=' + (Test-Path (Join-Path $edge.FullName $n)))
}

foreach ($extDir in $targets) {
    Write-Output ('=== TARGET ' + $extDir + ' ===')
    $bins = Get-ChildItem $extDir -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like 'ms-vscode.cpptools-*-win32-arm64' } |
            ForEach-Object { Join-Path $_.FullName 'bin' }
    if (-not $bins) {
        Write-Output 'NO_CPPTOOLS_ARM64'
        continue
    }

    foreach ($bin in $bins) {
        Write-Output ('BIN=' + $bin)
        foreach ($n in @('msvcp140.dll', 'vcruntime140.dll')) {
            $dst = Join-Path $bin $n
            if (-not (Test-Path "$dst.x64.bak")) {
                Copy-Item $dst "$dst.x64.bak" -Force -ErrorAction SilentlyContinue
            }
            try {
                Copy-Item (Join-Path $edge.FullName $n) $dst -Force -ErrorAction Stop
            }
            catch {
                Write-Output ('LOCKED=' + $n + '  (close VS Code and re-run if arch below is not 0xAA64)')
            }
        }
        Remove-Item (Join-Path $bin 'vcruntime140_1.dll') -Force -ErrorAction SilentlyContinue

        Get-ChildItem $bin -Filter '*.dll' | ForEach-Object {
            $fs = [IO.File]::ReadAllBytes($_.FullName)
            $o  = [BitConverter]::ToInt32($fs, 0x3C)
            $m  = [BitConverter]::ToUInt16($fs, ($o + 4))
            '{0,-18} 0x{1:X4}' -f $_.Name, $m
        }

        $srv = Join-Path $bin 'cpptools-srv.exe'
        if (Test-Path $srv) {
            $p = Start-Process -FilePath $srv -ArgumentList '--help' -PassThru
            $p.WaitForExit()
            Write-Output ('SRV_EXITCODE=' + $p.ExitCode + '  (1 = loaded ok, negative = crash)')
        }
    }
}

Write-Output 'DONE'