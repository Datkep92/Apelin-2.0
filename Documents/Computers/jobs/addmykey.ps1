$ErrorActionPreference = 'Stop'
$dir = "$env:ProgramData\ssh"
$file = Join-Path $dir 'administrators_authorized_keys'
$key = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMB+a3oAm386yFNt/P1t9rTLYp9QElRvGv6uhQ2wGFvq mobile@iPhone-4'
$existing = @()
if (Test-Path $file) { $existing = Get-Content -LiteralPath $file | Where-Object { $_ -ne '' } }
if (-not ($existing | Where-Object { $_.StartsWith($key.Substring(0, 60)) })) {
    ($existing + $key) | Set-Content -LiteralPath $file -Encoding ascii
}
icacls $file /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
Restart-Service sshd
Start-Sleep -Seconds 2
Get-Service sshd | Select-Object Status,StartType | Format-Table -AutoSize | Out-String | Write-Output
Get-Content -LiteralPath $file | Write-Output
