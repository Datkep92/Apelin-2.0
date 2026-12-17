# Khởi động oc-run.ps1 ở nền bằng WMI để nó không chết theo kết nối SSH.
$s = Join-Path $env:USERPROFILE 'Documents\Apelin\oc-run.ps1'
$line = 'powershell -NoProfile -ExecutionPolicy Bypass -File "' + $s + '"'
$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $line }
Write-Output ('return=' + $r.ReturnValue + ' pid=' + $r.ProcessId)
