$ErrorActionPreference = 'Continue'
$url = 'https://github.com/PowerShell/Win32-OpenSSH/releases/download/v9.5.0.0p1-Beta/OpenSSH-Win64.zip'
$zip = 'C:\Temp\oss3.zip'
$tmp = 'C:\Temp\oss3'
$dst = 'C:\Program Files\OpenSSH'
$pubkey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOzOsCn8aqbuZTlxTCpb7XgHrCsHMrMFL3rCO5wx5S6o mac-mt5-vm'

Write-Output '=== 1 DOWNLOAD ==='
Remove-Item $zip -Force -ErrorAction SilentlyContinue
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
$ok = $false
for ($i = 1; $i -le 3; $i++) {
    Write-Output ("TRY " + $i)
    try {
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 600
        $ok = $true
        break
    } catch {
        Write-Output ('DL_ERR ' + $_.Exception.Message)
        Start-Sleep -Seconds 3
    }
}
if (-not $ok) { Write-Output 'DOWNLOAD_FAILED'; Write-Output 'DONE'; exit 1 }
Write-Output ('DL_OK size=' + (Get-Item $zip).Length)

Write-Output '=== 2 VERIFY ZIP ==='
$valid = $false
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [System.IO.Compression.ZipFile]::OpenRead($zip)
    $n = $z.Entries.Count
    $hasSshd = ($z.Entries | Where-Object { $_.FullName -match 'sshd\.exe$' } | Measure-Object).Count -gt 0
    Write-Output ('ZIP_ENTRIES=' + $n + ' hasSshd=' + $hasSshd)
    $z.Dispose()
    if ($n -gt 10 -and $hasSshd) { $valid = $true }
} catch {
    Write-Output ('ZIP_ERR ' + $_.Exception.Message)
}
if (-not $valid) { Write-Output 'ZIP_INVALID'; Write-Output 'DONE'; exit 1 }

Write-Output '=== 3 EXTRACT ==='
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $tmp -Force
Write-Output ('EXTRACTED=' + (Test-Path (Join-Path $tmp 'OpenSSH-Win64\sshd.exe')))

Write-Output '=== 4 INSTALL ==='
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Copy-Item -Path (Join-Path $tmp 'OpenSSH-Win64\*') -Destination $dst -Recurse -Force
Write-Output ('SSHD_BIN=' + (Test-Path (Join-Path $dst 'sshd.exe')))
Write-Output ('VER=' + (Get-Item (Join-Path $dst 'sshd.exe')).VersionInfo.FileVersion)

& (Join-Path $dst 'install-sshd.ps1') 2>&1 | ForEach-Object { Write-Output ('INSTALL_OUT: ' + $_) }
$svc = Get-Service sshd -ErrorAction SilentlyContinue
Write-Output ('SVC_EXISTS=' + [bool]$svc)

Write-Output '=== 5 SERVICE ==='
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd
Write-Output ('SSHD_STATUS=' + (Get-Service sshd).Status)

Write-Output '=== 6 AUTHORIZED_KEYS ==='
New-Item -ItemType Directory -Force -Path 'C:\ProgramData\ssh' | Out-Null
$akPath = 'C:\ProgramData\ssh\administrators_authorized_keys'
Set-Content -Path $akPath -Value $pubkey -Encoding ASCII -Force
$userAk = 'C:\Users\mac\.ssh\authorized_keys'
New-Item -ItemType Directory -Force -Path 'C:\Users\mac\.ssh' | Out-Null
Set-Content -Path $userAk -Value $pubkey -Encoding ASCII -Force
Write-Output ('AK_ADMIN=' + (Get-Content $akPath -Raw).Trim().Substring(0, 30))
Write-Output ('AK_USER=' + (Get-Content $userAk -Raw).Trim().Substring(0, 30))

Write-Output '=== 7 FIX AK PERMISSIONS ==='
icacls $akPath /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' 2>&1 | ForEach-Object { Write-Output ('ICACLS: ' + $_) }

Write-Output '=== 8 SSHD_CONFIG ==='
$cfg = 'C:\ProgramData\ssh\sshd_config'
if (Test-Path $cfg) {
    Copy-Item $cfg ($cfg + '.bak') -Force
    $lines = Get-Content $cfg
    $out = @()
    foreach ($l in $lines) {
        if ($l -match '^#?\s*PasswordAuthentication') { $out += 'PasswordAuthentication yes' }
        elseif ($l -match '^#?\s*PubkeyAuthentication') { $out += 'PubkeyAuthentication yes' }
        elseif ($l -match '^#?\s*PermitRootLogin') { $out += 'PermitRootLogin no' }
        else { $out += $l }
    }
    Set-Content -Path $cfg -Value $out -Encoding ASCII
    Write-Output 'CONFIG_UPDATED'
}

Write-Output '=== 9 FIREWALL ==='
$rule = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue
if (-not $rule) {
    New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
    Write-Output 'FW_CREATED'
} else {
    Enable-NetFirewallRule -Name 'OpenSSH-Server-In-TCP'
    Write-Output 'FW_ENABLED'
}

Write-Output '=== 10 RESTART+VERIFY ==='
Restart-Service sshd
Start-Sleep -Seconds 2
Write-Output ('SSHD_STATUS=' + (Get-Service sshd).Status)
Write-Output ('PORT22=' + (Test-NetConnection -ComputerName 127.0.0.1 -Port 22 -WarningAction SilentlyContinue).TcpTestSucceeded)
Write-Output ('HOSTKEYS=' + ((Get-ChildItem 'C:\ProgramData\ssh\*.pub' -ErrorAction SilentlyContinue | Measure-Object).Count)
)
Write-Output 'DONE'