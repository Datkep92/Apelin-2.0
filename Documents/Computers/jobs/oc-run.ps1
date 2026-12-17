# Chạy một việc cho opencode trên máy tính, nền, ghi dần ra tệp.
# App gửi ba tệp vào thư mục chia sẻ trước khi chạy tệp này:
#   oc/task.txt    nội dung việc
#   oc/dir.txt     thư mục làm việc (một dòng)
#   oc/model.txt   tên model (một dòng; trống thì dùng mặc định)
# Kết quả: oc/log.txt (chữ opencode in ra), oc/done.txt (mã thoát).
$root = Join-Path $env:USERPROFILE 'Documents\Apelin'
$oc = Join-Path $root 'oc'
New-Item -ItemType Directory -Force -Path $oc | Out-Null
$log = Join-Path $oc 'log.txt'
$err = Join-Path $oc 'err.txt'
$done = Join-Path $oc 'done.txt'
Remove-Item $log, $err, $done -ErrorAction SilentlyContinue

function Read-Or($name, $fallback) {
    $p = Join-Path $oc $name
    if (Test-Path $p) {
        $v = Get-Content -LiteralPath $p -Raw -Encoding UTF8
        if ($null -ne $v -and $v.Trim().Length -gt 0) { return $v.Trim() }
    }
    return $fallback
}

# Việc là một tham số dòng lệnh, nên xuống dòng đổi thành khoảng trắng.
$task = Read-Or 'task.txt' ''
if ($task.Length -eq 0) { Set-Content -LiteralPath $done -Value 'thieu-viec' -Encoding ascii; return }
$task = ($task -replace "`r?`n", ' ').Trim()
$dir = Read-Or 'dir.txt' $env:USERPROFILE
$model = Read-Or 'model.txt' 'opencode/hy4-flash-free'
$exe = Join-Path $env:USERPROFILE 'AppData\Roaming\npm\opencode.cmd'

$p = Start-Process -FilePath $exe `
    -ArgumentList @('run', '--model', $model, '--dir', $dir, '--format', 'default', $task) `
    -RedirectStandardOutput $log -RedirectStandardError $err `
    -WindowStyle Hidden -PassThru
$p.WaitForExit()
Set-Content -LiteralPath $done -Value ([string]$p.ExitCode) -Encoding ascii
