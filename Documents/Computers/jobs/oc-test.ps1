$log = "$env:USERPROFILE\Documents\Apelin\oc-test.log"
Remove-Item $log -ErrorAction SilentlyContinue
$oc = "$env:USERPROFILE\AppData\Roaming\npm\opencode.cmd"
$line = 'cmd.exe /c ""' + $oc + '" run --model opencode/hy4-flash-free "viet mot doan 8 cau ve Ha Noi" > "' + $log + '" 2>&1"'
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $line } | Out-Null
for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Seconds 3
    $size = 0
    if (Test-Path $log) { $size = (Get-Item $log).Length }
    Write-Output ("t=" + (($i + 1) * 3) + "s  bytes=" + $size)
}
