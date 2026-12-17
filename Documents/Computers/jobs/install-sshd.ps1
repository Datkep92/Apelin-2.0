$ErrorActionPreference = 'Continue'
Write-Output "bat dau: $(Get-Date -Format o)"
$r = Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
Write-Output "Add-WindowsCapability: $($r.RestartNeeded) / $($r.Online)"
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd
Get-Service sshd | Select-Object Name,Status,StartType | Format-Table -AutoSize | Out-String | Write-Output
New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 -ErrorAction SilentlyContinue | Out-Null
Write-Output "firewall ok"
Write-Output "xong: $(Get-Date -Format o)"
