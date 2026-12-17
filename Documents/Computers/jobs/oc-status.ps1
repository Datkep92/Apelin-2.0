$b = Join-Path $env:USERPROFILE 'Documents\Apelin\oc'
$log = Join-Path $b 'log.txt'
$done = Join-Path $b 'done.txt'
$bytes = 0
if (Test-Path $log) { $bytes = (Get-Item $log).Length }
$flag = ''
if (Test-Path $done) { $flag = (Get-Content -LiteralPath $done -Raw).Trim() }
$b64 = ''
if ($bytes -gt 0) { $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($log)) }
Write-Output ($flag + '|' + $bytes + '|')
if ($b64.Length -gt 0) { Write-Output $b64 }
