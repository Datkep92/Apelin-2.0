# ApelinCompanion.ps1
# Trợ thủ "Máy tính" cho app Apelin trên Windows 10/11.
# Chạy: bấm chuột phải tệp này → Run with PowerShell. Không cần cài thêm, không cần quyền admin.
# Mọi thứ trong một tệp. Giao thức: Documents/Computers/PROTOCOL.md (bản 1).

$ErrorActionPreference = 'Stop'
$OutputEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false } catch { }

$PortTcp = 47778
$PortUdp = 47779
$MaxFrame = 16777216

# ---------- thư mục dữ liệu ----------
$DataDir = Join-Path $env:LOCALAPPDATA 'Apelin'
if (-not (Test-Path -LiteralPath $DataDir)) { [void][IO.Directory]::CreateDirectory($DataDir) }
$IdFile = Join-Path $DataDir 'id.txt'
$DevFile = Join-Path $DataDir 'devices.json'
$Root = Join-Path (Join-Path $env:USERPROFILE 'Documents') 'Apelin'
if (-not (Test-Path -LiteralPath $Root)) { [void][IO.Directory]::CreateDirectory($Root) }

# ---------- guid ổn định của máy ----------
$MachineId = ''
if (Test-Path -LiteralPath $IdFile) {
    try { $MachineId = ([IO.File]::ReadAllText($IdFile)).Trim() } catch { $MachineId = '' }
}
if ($MachineId -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') {
    $MachineId = [guid]::NewGuid().ToString()
    try { [IO.File]::WriteAllText($IdFile, $MachineId, (New-Object System.Text.UTF8Encoding -ArgumentList $false)) } catch { }
}

# ---------- token đã ghép đôi ----------
$Paired = @{}
if (Test-Path -LiteralPath $DevFile) {
    try {
        $raw = [IO.File]::ReadAllText($DevFile)
        if ($raw.Trim().Length -gt 0) {
            $obj = $raw | ConvertFrom-Json
            foreach ($d in @($obj.devices)) {
                if ($d -ne $null -and $d.token) { $Paired[[string]$d.token] = [string]$d.name }
            }
        }
    } catch { }
}

# ---------- địa chỉ MAC của card đang dùng, để điện thoại đánh thức máy ----------
function Get-MyMacs {
    $list = New-Object System.Collections.ArrayList
    try {
        foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
            if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
            $mac = ($ni.GetPhysicalAddress().ToString())
            if ($mac.Length -ne 12) { continue }
            $parts = New-Object System.Collections.ArrayList
            for ($i = 0; $i -lt 6; $i++) { [void]$parts.Add($mac.Substring($i * 2, 2)) }
            [void]$list.Add(($parts -join '-'))
        }
    } catch { }
    return $list
}

# ---------- hàm dùng chung (phiên chính) ----------
function New-Code {
    return (Get-Random -Minimum 0 -Maximum 1000000).ToString('000000')
}

$S = @{
    Lock        = New-Object object
    Log         = New-Object System.Collections.ArrayList
    Paired      = $Paired
    Fails       = New-Object System.Collections.ArrayList
    Code        = New-Code
    Id          = $MachineId
    Name        = $env:COMPUTERNAME
    Root        = $Root
    DevFile     = $DevFile
    Port        = $PortTcp
    Macs        = Get-MyMacs
    Clients     = New-Object System.Collections.ArrayList
    PushPending = @{}
    Tasks       = @{}
    Stop        = $false
}

function Write-Log([string]$m) {
    [Threading.Monitor]::Enter($S.Lock)
    try { [void]$S.Log.Add($m) } finally { [Threading.Monitor]::Exit($S.Lock) }
}

function Get-LiveConn {
    $found = $null
    [Threading.Monitor]::Enter($S.Lock)
    try {
        foreach ($c in $S.Clients) {
            if ($c.Auth) { $found = $c; break }
        }
    } finally { [Threading.Monitor]::Exit($S.Lock) }
    return $found
}

function Send-Push([string]$op, [string]$cmd) {
    $c = Get-LiveConn
    if ($null -eq $c) {
        Write-Host 'Chưa có điện thoại nào kết nối. Mở app Apelin → Máy tính trước.' -ForegroundColor DarkYellow
        return
    }
    $rid = [guid]::NewGuid().ToString()
    $msg = [ordered]@{ t = 'push'; id = $rid; op = $op }
    $label = $cmd
    if ($op -eq 'run') { $msg.cmd = $cmd; $msg.timeout = 300 }
    if ($op -eq 'info') { $label = 'info' }
    [Threading.Monitor]::Enter($S.Lock)
    try {
        $S.PushPending[$rid] = $label
        [void]$c.Out.Add($msg)
    } finally { [Threading.Monitor]::Exit($S.Lock) }
    Write-Host ('Đã nhờ điện thoại chạy: {0} — chờ trả lời…' -f $label)
}

# Giao việc cho agent trên điện thoại: push/op=task, trả lời hai lần cùng id
function Send-Task([string]$text) {
    $c = Get-LiveConn
    if ($null -eq $c) {
        Write-Host 'Chưa nối với điện thoại'
        return
    }
    $rid = [guid]::NewGuid().ToString()
    $msg = [ordered]@{ t = 'push'; id = $rid; op = 'task'; text = $text }
    [Threading.Monitor]::Enter($S.Lock)
    try {
        # Accepted: agent đã nhận, còn chờ câu trả lời cuối
        $S.Tasks[$rid] = @{ Text = $text; Accepted = $false; Conn = $c }
        [void]$c.Out.Add($msg)
    } finally { [Threading.Monitor]::Exit($S.Lock) }
    Write-Host ('Đã giao việc ' + $rid.Substring(0, 8))
}

function Show-Tasks {
    $rows = New-Object System.Collections.ArrayList
    [Threading.Monitor]::Enter($S.Lock)
    try {
        foreach ($k in @($S.Tasks.Keys)) {
            $v = $S.Tasks[$k]
            $txt = [string]$v.Text
            if ($txt.Length -gt 60) { $txt = $txt.Substring(0, 60) + '…' }
            $mark = ''
            if ([bool]$v.Accepted) { $mark = '  (agent đang làm)' }
            [void]$rows.Add((Get-ShortId ([string]$k)) + '  ' + $txt + $mark)
        }
    } finally { [Threading.Monitor]::Exit($S.Lock) }
    if ($rows.Count -eq 0) { Write-Host 'Không có việc nào đang chờ'; return }
    foreach ($r in $rows) { Write-Host $r }
}

function Handle-Command([string]$text) {
    $t = $text.Trim()
    if ($t -eq '') { return }
    if ($t -match '(?i)^push\s+run\s+(.+)$') { Send-Push 'run' $Matches[1].Trim(); return }
    if ($t -match '(?i)^push\s+info\s*$') { Send-Push 'info' ''; return }
    if ($t -match '(?i)^task\s+(.+)$') { Send-Task $Matches[1].Trim(); return }
    if ($t -match '(?i)^tasks\s*$') { Show-Tasks; return }
    if ($t -match '(?i)^(ma|code)\s*$') {
        Write-Host ('Mã ghép đôi: {0}' -f $S.Code) -ForegroundColor Yellow
        return
    }
    if ($t -match '(?i)^ip\s*$') { Write-Host ('IP máy: {0}' -f $LocalIp); return }
    Write-Host 'Lệnh: task <việc> | tasks | push run <lệnh> | push info | ma | ip | Esc để thoát'
}

# =====================================================================
# Phần chạy trong runspace riêng cho từng kết nối TCP
# (viết dưới dạng chuỗi để đưa sang runspace khác)
# =====================================================================
$WorkerText = @'
param($client, $state, $cs)

$stream = $client.GetStream()
$stream.ReadTimeout = 250
$mutex = New-Object object
$buf = New-Object byte[] 65536
$pending = New-Object 'System.Collections.Generic.List[byte]'
$lastRecv = [DateTime]::UtcNow
$script:jobs = @{}
$script:put = $null

function Push-Log([string]$m) {
    [Threading.Monitor]::Enter($state.Lock)
    try { [void]$state.Log.Add($m) } finally { [Threading.Monitor]::Exit($state.Lock) }
}

function Get-ShortId([string]$id) {
    if ($null -eq $id) { return '' }
    if ($id.Length -gt 8) { return $id.Substring(0, 8) }
    return $id
}

function Send-Frame($obj) {
    $json = $obj | ConvertTo-Json -Compress -Depth 12
    $pay = [Text.Encoding]::UTF8.GetBytes($json)
    $n = $pay.Length
    $hdr = New-Object byte[] 4
    $hdr[0] = [byte](($n -shr 24) -band 255)
    $hdr[1] = [byte](($n -shr 16) -band 255)
    $hdr[2] = [byte](($n -shr 8) -band 255)
    $hdr[3] = [byte]($n -band 255)
    [Threading.Monitor]::Enter($mutex)
    try {
        $stream.Write($hdr, 0, 4)
        if ($n -gt 0) { $stream.Write($pay, 0, $n) }
        $stream.Flush()
    } finally { [Threading.Monitor]::Exit($mutex) }
}

# So sánh không lộ thời gian: OR từng byte, không dùng -eq cho từng ký tự
function Test-Same([string]$a, [string]$b) {
    if ($null -eq $a -or $null -eq $b) { return $false }
    $ba = [Text.Encoding]::ASCII.GetBytes($a)
    $bb = [Text.Encoding]::ASCII.GetBytes($b)
    if ($ba.Length -ne $bb.Length) { return $false }
    $acc = 0
    for ($i = 0; $i -lt $ba.Length; $i++) { $acc = $acc -bor ($ba[$i] -bxor $bb[$i]) }
    return ($acc -eq 0)
}

function New-Token {
    $b = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return (($b | ForEach-Object { $_.ToString('x2') }) -join '')
}

function New-Code {
    return (Get-Random -Minimum 0 -Maximum 1000000).ToString('000000')
}

# Đường dẫn chỉ trong thư mục chia sẻ: giải đường dẫn thật rồi so tiền tố
function Get-SafePath([string]$p) {
    $rootFull = [IO.Path]::GetFullPath($state.Root)
    $sepStr = [string][IO.Path]::DirectorySeparatorChar
    if ([string]::IsNullOrWhiteSpace($p)) { return $rootFull }
    if ($p.Contains('..')) { throw 'đường dẫn có ".." không được phép' }
    if ([IO.Path]::IsPathRooted($p)) { $full = [IO.Path]::GetFullPath($p) }
    else { $full = [IO.Path]::GetFullPath([IO.Path]::Combine($rootFull, $p)) }
    $rootWithSep = $rootFull
    if (-not $rootWithSep.EndsWith($sepStr)) { $rootWithSep = $rootWithSep + $sepStr }
    $fullWithSep = $full
    if (-not $fullWithSep.EndsWith($sepStr)) { $fullWithSep = $fullWithSep + $sepStr }
    if (-not $fullWithSep.StartsWith($rootWithSep, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'đường dẫn nằm ngoài thư mục chia sẻ'
    }
    return $full
}

function Stop-Tree($proc) {
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'taskkill.exe'
        $psi.Arguments = '/PID ' + $proc.Id + ' /T /F'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        [void]$p.WaitForExit(3000)
        try { $p.Dispose() } catch { }
    } catch { }
    try { if (-not $proc.HasExited) { $proc.Kill() } } catch { }
}

function Save-Devices {
    $list = New-Object System.Collections.ArrayList
    [Threading.Monitor]::Enter($state.Lock)
    try {
        foreach ($k in @($state.Paired.Keys)) { [void]$list.Add([ordered]@{ token = [string]$k; name = [string]$state.Paired[$k] }) }
    } finally { [Threading.Monitor]::Exit($state.Lock) }
    $text = ([ordered]@{ devices = $list.ToArray() }) | ConvertTo-Json -Depth 6
    try { [IO.File]::WriteAllText($state.DevFile, $text, (New-Object System.Text.UTF8Encoding -ArgumentList $false)) }
    catch { Push-Log ('Không lưu được devices.json: ' + $_.Exception.Message) }
}

# Chạy lệnh qua cmd.exe /c, gộp stdout + stderr, đọc không chặn
function Start-Cmd($rid, $op, $req) {
    $cap = 3600
    if ($op -eq 'job') { $cap = 86400 }
    $timeout = 120
    if ($req.PSObject.Properties['timeout']) {
        try { $timeout = [int]$req.timeout } catch { $timeout = 120 }
    }
    if ($timeout -le 0) { $timeout = 120 }
    if ($timeout -gt $cap) { $timeout = $cap }
    $cmd = ''
    if ($req.PSObject.Properties['cmd']) { $cmd = [string]$req.cmd }
    if ([string]::IsNullOrWhiteSpace($cmd)) {
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = 'thiếu cmd' })
        return $null
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = '/c chcp 65001>nul & ' + $cmd
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    $psi.StandardErrorEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    if ($req.PSObject.Properties['cwd']) {
        $wd = [string]$req.cwd
        if (-not [string]::IsNullOrWhiteSpace($wd)) {
            if (-not (Test-Path -LiteralPath $wd)) {
                Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = 'cwd không tồn tại: ' + $wd })
                return $null
            }
            $psi.WorkingDirectory = $wd
        }
    }
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try { [void]$proc.Start() }
    catch {
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = 'không chạy được: ' + $_.Exception.Message })
        return $null
    }
    $j = @{
        Proc      = $proc
        Id        = $rid
        Op        = $op
        Buf       = New-Object System.Text.StringBuilder
        Deadline  = [DateTime]::UtcNow.AddSeconds($timeout)
        TimedOut  = $false
        Cancelled = $false
        OutDone   = $false
        ErrDone   = $false
        COut      = New-Object char[] 8192
        CErr      = New-Object char[] 8192
    }
    $j.TOut = $proc.StandardOutput.ReadAsync($j.COut, 0, 8192)
    $j.TErr = $proc.StandardError.ReadAsync($j.CErr, 0, 8192)
    Push-Log ('Điện thoại nhờ chạy (' + $op + '): ' + $cmd)
    return $j
}

function Do-List($rid, $path) {
    try {
        $safe = Get-SafePath $path
        if (-not (Test-Path -LiteralPath $safe)) { throw 'không tìm thấy: ' + $path }
        $entries = New-Object System.Collections.ArrayList
        foreach ($it in @(Get-ChildItem -LiteralPath $safe -Force -ErrorAction Stop)) {
            $isdir = [bool]$it.PSIsContainer
            $size = [int64]0
            if (-not $isdir) { $size = [int64]$it.Length }
            [void]$entries.Add([ordered]@{ name = $it.Name; dir = $isdir; size = $size; modified = $it.LastWriteTimeUtc.ToString('o') })
        }
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $true; entries = $entries.ToArray() })
    } catch {
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = $_.Exception.Message })
    }
}

function Do-Get($rid, $path) {
    $fs = $null
    try {
        $safe = Get-SafePath $path
        if (-not (Test-Path -LiteralPath $safe -PathType Leaf)) { throw 'không phải tệp: ' + $path }
        $fi = Get-Item -LiteralPath $safe
        $len = [int64]$fi.Length
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $true; size = $len; name = $fi.Name })
        $fs = [IO.File]::OpenRead($safe)
        $b = New-Object byte[] 196608
        while ($true) {
            $n = $fs.Read($b, 0, $b.Length)
            if ($n -le 0) { break }
            Send-Frame ([ordered]@{ t = 'chunk'; id = $rid; data = [Convert]::ToBase64String($b, 0, $n) })
        }
        Send-Frame ([ordered]@{ t = 'eof'; id = $rid })
        Push-Log ('Đã gửi tệp: ' + $fi.Name + ' (' + $len + ' byte)')
    } catch {
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = $_.Exception.Message })
    } finally {
        if ($fs -ne $null) { try { $fs.Dispose() } catch { } }
    }
}

function Do-Put($rid, $path, $req) {
    try {
        if ([string]::IsNullOrWhiteSpace($path)) { throw 'thiếu đường dẫn' }
        $safe = Get-SafePath $path
        $dir = [IO.Path]::GetDirectoryName($safe)
        if (-not [string]::IsNullOrEmpty($dir) -and -not (Test-Path -LiteralPath $dir)) {
            [void][IO.Directory]::CreateDirectory($dir)
        }
        $fs = [IO.File]::Open($safe, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::Read)
        $script:put = @{ Fs = $fs; Bytes = [int64]0; Id = $rid; Path = $safe }
        Push-Log ('Đang nhận tệp từ điện thoại: ' + [IO.Path]::GetFileName($safe))
    } catch {
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = $_.Exception.Message })
    }
}

function Handle-Frame($msg) {
    if ($null -eq $msg) { return }
    $t = [string]$msg.t
    if ($t -eq '') { return }

    if ($t -eq 'ping') { Send-Frame ([ordered]@{ t = 'pong' }); return }

    if ($t -eq 'hello') {
        $tok = $null
        if ($msg.PSObject.Properties['token']) { $tok = [string]$msg.token }
        $code = $null
        if ($msg.PSObject.Properties['code']) { $code = [string]$msg.code }

        if (-not [string]::IsNullOrEmpty($tok)) {
            $hit = $null
            [Threading.Monitor]::Enter($state.Lock)
            try {
                foreach ($k in @($state.Paired.Keys)) {
                    if (Test-Same ([string]$k) $tok) { $hit = [string]$k }
                }
            } finally { [Threading.Monitor]::Exit($state.Lock) }
            if ($null -ne $hit) {
                $label = 'Điện thoại ' + $cs.Addr
                [Threading.Monitor]::Enter($state.Lock)
                try { if ($state.Paired.ContainsKey($hit)) { $label = [string]$state.Paired[$hit] } }
                finally { [Threading.Monitor]::Exit($state.Lock) }
                $cs.Auth = $true
                $cs.Peer = $label
                Send-Frame ([ordered]@{ t = 'hello'; ok = $true; token = $hit; name = $state.Name; id = $state.Id })
                Push-Log ('Điện thoại đã kết nối: ' + $cs.Addr)
            } else {
                Send-Frame ([ordered]@{ t = 'hello'; ok = $false; error = 'token không đúng' })
                Push-Log ('Có máy thử token sai từ ' + $cs.Addr)
            }
            return
        }

        if (-not [string]::IsNullOrEmpty($code)) {
            if (Test-Same ([string]$state.Code) $code) {
                $newTok = New-Token
                [Threading.Monitor]::Enter($state.Lock)
                try {
                    $state.Paired[$newTok] = ('Điện thoại ' + $cs.Addr)
                    $state.Fails = New-Object System.Collections.ArrayList
                } finally { [Threading.Monitor]::Exit($state.Lock) }
                Save-Devices
                $cs.Auth = $true
                $cs.Peer = 'Điện thoại ' + $cs.Addr
                Send-Frame ([ordered]@{ t = 'hello'; ok = $true; token = $newTok; name = $state.Name; id = $state.Id })
                Push-Log ('Đã ghép đôi với ' + $cs.Addr + '. Đã lưu token.')
            } else {
                $newc = $null
                [Threading.Monitor]::Enter($state.Lock)
                try {
                    $nowT = [DateTime]::UtcNow
                    $keep = New-Object System.Collections.ArrayList
                    foreach ($d in $state.Fails) {
                        if (($nowT - $d).TotalMinutes -lt 5) { [void]$keep.Add($d) }
                    }
                    [void]$keep.Add($nowT)
                    $state.Fails = $keep
                    if ($keep.Count -ge 5) {
                        $state.Code = New-Code
                        $state.Fails = New-Object System.Collections.ArrayList
                        $newc = $state.Code
                    }
                } finally { [Threading.Monitor]::Exit($state.Lock) }
                Send-Frame ([ordered]@{ t = 'hello'; ok = $false; error = 'mã ghép đôi sai' })
                if ($null -ne $newc) { Push-Log ('Sai mã 5 lần — MÃ GHÉP ĐÔI MỚI: ' + $newc) }
                else { Push-Log ('Nhập mã sai từ ' + $cs.Addr) }
            }
            return
        }

        Send-Frame ([ordered]@{ t = 'hello'; ok = $false; error = 'thiếu token hoặc mã' })
        return
    }

    if ($t -eq 'cancel') {
        $rid = [string]$msg.id
        if ($script:jobs.ContainsKey($rid)) { $script:jobs[$rid].Cancelled = $true }
        return
    }

    if ($t -eq 'chunk') {
        if ($script:put -ne $null -and $script:put.Id -eq [string]$msg.id) {
            try {
                $data = ''
                if ($msg.PSObject.Properties['data']) { $data = [string]$msg.data }
                $bytes = [Convert]::FromBase64String($data)
                if ($bytes.Length -gt 0) {
                    $script:put.Fs.Write($bytes, 0, $bytes.Length)
                    $script:put.Bytes = $script:put.Bytes + $bytes.Length
                }
            } catch {
                $pid2 = [string]$msg.id
                try { $script:put.Fs.Dispose() } catch { }
                $script:put = $null
                Send-Frame ([ordered]@{ t = 'res'; id = $pid2; ok = $false; error = 'ghi tệp hỏng' })
            }
        }
        return
    }

    if ($t -eq 'eof') {
        if ($script:put -ne $null -and $script:put.Id -eq [string]$msg.id) {
            $p = $script:put
            $script:put = $null
            try {
                $p.Fs.Flush()
                $p.Fs.Dispose()
                Send-Frame ([ordered]@{ t = 'res'; id = $p.Id; ok = $true; bytes = [int64]$p.Bytes })
                Push-Log ('Đã nhận tệp: ' + [IO.Path]::GetFileName($p.Path) + ' (' + $p.Bytes + ' byte)')
            } catch {
                Send-Frame ([ordered]@{ t = 'res'; id = $p.Id; ok = $false; error = $_.Exception.Message })
            }
        }
        return
    }

    if ($t -eq 'res') {
        $rid = [string]$msg.id
        $okv = $false
        if ($msg.PSObject.Properties['ok']) { $okv = [bool]$msg.ok }
        $accv = $false
        if ($msg.PSObject.Properties['accepted']) { $accv = [bool]$msg.accepted }
        $text = ''
        if ($msg.PSObject.Properties['text']) { $text = [string]$msg.text }

        # việc "task": hai lần trả lời cùng id (nhận việc, rồi kết quả)
        $isTask = $false
        [Threading.Monitor]::Enter($state.Lock)
        try {
            if ($state.Tasks.ContainsKey($rid)) {
                $isTask = $true
                if ($accv -and $okv) { $state.Tasks[$rid].Accepted = $true }
                else { $state.Tasks.Remove($rid) }
            }
        } finally { [Threading.Monitor]::Exit($state.Lock) }
        if ($isTask) {
            if ($accv -and $okv) {
                $chat = ''
                if ($msg.PSObject.Properties['chat']) { $chat = [string]$msg.chat }
                Push-Log ('Agent đã nhận việc (phiên ' + $chat + ')')
                return
            }
            if ($okv) {
                Push-Log ('Kết quả việc ' + (Get-ShortId $rid) + ':')
                if ([string]::IsNullOrEmpty($text)) { Push-Log '  (agent không trả lời chữ nào)' }
                else {
                    foreach ($ln in ($text -split "`n")) {
                        Push-Log ('  ' + $ln.TrimEnd())
                    }
                }
            } else {
                $err = ''
                if ($msg.PSObject.Properties['error']) { $err = [string]$msg.error }
                Push-Log ('Việc ' + (Get-ShortId $rid) + ' hỏng: ' + $err)
            }
            return
        }

        $label = $null
        [Threading.Monitor]::Enter($state.Lock)
        try {
            if ($state.PushPending.ContainsKey($rid)) {
                $label = [string]$state.PushPending[$rid]
                $state.PushPending.Remove($rid)
            }
        } finally { [Threading.Monitor]::Exit($state.Lock) }
        if ($null -ne $label) {
            Push-Log ('Điện thoại trả lời "' + $label + '": ok=' + $okv)
            if (-not [string]::IsNullOrEmpty($text)) {
                foreach ($ln in ($text -split "`n")) {
                    if ($ln.Trim() -ne '') { Push-Log ('  ' + $ln.TrimEnd()) }
                }
            }
        }
        return
    }

    if ($t -eq 'req') {
        $rid = [string]$msg.id
        $op = ''
        if ($msg.PSObject.Properties['op']) { $op = [string]$msg.op }
        if ($script:put -ne $null) { Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = 'đang nhận tệp khác' }); return }
        if ($op -eq 'exec' -or $op -eq 'job') {
            # exec và job có thể chạy song song: job dài không chặn lệnh khác
            $newJob = Start-Cmd $rid $op $msg
            if ($null -ne $newJob) { $script:jobs[$rid] = $newJob }
            return
        }
        if ($op -eq 'list') {
            $path = ''
            if ($msg.PSObject.Properties['path']) { $path = [string]$msg.path }
            Do-List $rid $path
            return
        }
        if ($op -eq 'get') {
            $path = ''
            if ($msg.PSObject.Properties['path']) { $path = [string]$msg.path }
            Do-Get $rid $path
            return
        }
        if ($op -eq 'put') {
            $path = ''
            if ($msg.PSObject.Properties['path']) { $path = [string]$msg.path }
            Do-Put $rid $path $msg
            return
        }
        Send-Frame ([ordered]@{ t = 'res'; id = $rid; ok = $false; error = 'op không hỗ trợ: ' + $op })
        return
    }
}

# ---------------- vòng chính của kết nối ----------------
try {
    while (-not $state.Stop) {
        $now = [DateTime]::UtcNow

        # gửi các khung mà phiên chính xếp vào hàng (ví dụ push)
        $outList = New-Object System.Collections.ArrayList
        [Threading.Monitor]::Enter($state.Lock)
        try {
            if ($cs.Out.Count -gt 0) {
                foreach ($o in $cs.Out) { [void]$outList.Add($o) }
                $cs.Out.Clear()
            }
        } finally { [Threading.Monitor]::Exit($state.Lock) }
        foreach ($o in $outList) { Send-Frame $o }

        # đọc mạng (chờ tối 250 ms, không chặn vòng lặp)
        try {
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { Push-Log ('Điện thoại ' + $cs.Addr + ' đóng kết nối.'); break }
            $lastRecv = [DateTime]::UtcNow
            for ($i = 0; $i -lt $n; $i++) { [void]$pending.Add($buf[$i]) }
        } catch {
            $e = $_.Exception
            $isTimeout = $false
            if ($e -is [IO.IOException]) {
                $inner = $e.InnerException
                if ($inner -is [System.Net.Sockets.SocketException]) {
                    if ($inner.SocketErrorCode -eq [System.Net.Sockets.SocketError]::TimedOut) { $isTimeout = $true }
                }
            }
            if (-not $isTimeout) { Push-Log ('Mất kết nối với ' + $cs.Addr + ': ' + $e.Message); break }
        }

        # tách từng khung: 4 byte độ dài big-endian + JSON UTF-8
        while ($pending.Count -ge 4) {
            $len = ([int]$pending[0] -shl 24) -bor ([int]$pending[1] -shl 16) -bor ([int]$pending[2] -shl 8) -bor ([int]$pending[3])
            if ($len -lt 0 -or $len -gt 16777216) { throw 'khung quá lớn' }
            if ($pending.Count -lt (4 + $len)) { break }
            $body = New-Object byte[] $len
            if ($len -gt 0) { $pending.CopyTo(0, $body, 0, $len) }
            $pending.RemoveRange(0, 4 + $len)
            $msg = $null
            try { $msg = [Text.Encoding]::UTF8.GetString($body) | ConvertFrom-Json } catch { $msg = $null }
            if ($null -ne $msg) { Handle-Frame $msg }
        }

        # theo dõi các lệnh đang chạy (đọc không chặn; nhiều lệnh cùng lúc)
        if ($script:jobs.Count -gt 0) {
          foreach ($jobKey in @($script:jobs.Keys)) {
            $j = $script:jobs[$jobKey]
            if ($null -eq $j) { $script:jobs.Remove($jobKey); continue }
            if (-not $j.OutDone -and $j.TOut.IsCompleted) {
                $n2 = 0
                try { $n2 = $j.TOut.Result } catch { $n2 = 0 }
                if ($n2 -gt 0) {
                    [void]$j.Buf.Append((-join $j.COut[0..($n2 - 1)]))
                    $j.TOut = $j.Proc.StandardOutput.ReadAsync($j.COut, 0, 8192)
                } else { $j.OutDone = $true }
            }
            if (-not $j.ErrDone -and $j.TErr.IsCompleted) {
                $n3 = 0
                try { $n3 = $j.TErr.Result } catch { $n3 = 0 }
                if ($n3 -gt 0) {
                    [void]$j.Buf.Append((-join $j.CErr[0..($n3 - 1)]))
                    $j.TErr = $j.Proc.StandardError.ReadAsync($j.CErr, 0, 8192)
                } else { $j.ErrDone = $true }
            }
            # gửi các dòng đã trọn vẹn qua "out"
            $all = $j.Buf.ToString()
            $cut = $all.LastIndexOf("`n")
            if ($cut -ge 0) {
                $sendText = $all.Substring(0, $cut + 1)
                [void]$j.Buf.Remove(0, $cut + 1)
                Send-Frame ([ordered]@{ t = 'out'; id = $j.Id; text = $sendText })
            }
            if ([DateTime]::UtcNow -gt $j.Deadline) {
                if (-not ($j.OutDone -and $j.ErrDone)) { $j.TimedOut = $true }
            }
            $finished = $false
            if ($j.TimedOut -or $j.Cancelled) { Stop-Tree $j.Proc; $finished = $true }
            elseif ($j.OutDone -and $j.ErrDone) { $finished = $true }
            if ($finished) {
                $rest = $j.Buf.ToString()
                if ($rest.Length -gt 0) {
                    [void]$j.Buf.Remove(0, $j.Buf.Length)
                    Send-Frame ([ordered]@{ t = 'out'; id = $j.Id; text = $rest })
                }
                if ($j.TimedOut) {
                    Send-Frame ([ordered]@{ t = 'res'; id = $j.Id; ok = $false; error = 'hết thời gian chờ' })
                    Push-Log 'Lệnh quá thời gian, đã dừng.'
                } elseif ($j.Cancelled) {
                    Send-Frame ([ordered]@{ t = 'res'; id = $j.Id; ok = $false; error = 'đã huỷ' })
                    Push-Log 'Đã huỷ lệnh theo yêu cầu.'
                } else {
                    $code = -1
                    for ($w = 0; $w -lt 50; $w++) { if ($j.Proc.HasExited) { break }; Start-Sleep -Milliseconds 20 }
                    try { $code = $j.Proc.ExitCode } catch { $code = -1 }
                    Send-Frame ([ordered]@{ t = 'res'; id = $j.Id; ok = $true; code = $code })
                    Push-Log ('Lệnh xong, mã ' + $code + '.')
                }
                try { $j.Proc.Dispose() } catch { }
                $script:jobs.Remove($jobKey)
            }
          }
        }

        # im lặng quá 45 giây thì đóng
        if (([DateTime]::UtcNow - $lastRecv).TotalSeconds -gt 45) {
            Push-Log ('Im lặng quá 45 giây, đóng kết nối với ' + $cs.Addr)
            break
        }
    }
} catch {
    Push-Log ('Lỗi kết nối với ' + $cs.Addr + ': ' + $_.Exception.Message)
} finally {
    foreach ($jobKey2 in @($script:jobs.Keys)) {
        $jj = $script:jobs[$jobKey2]
        if ($null -ne $jj) {
            try { Stop-Tree $jj.Proc } catch { }
            try { $jj.Proc.Dispose() } catch { }
        }
    }
    $script:jobs.Clear()
    if ($script:put -ne $null) { try { $script:put.Fs.Dispose() } catch { }; $script:put = $null }
    try { $client.Close() } catch { }
    $dropped = 0
    [Threading.Monitor]::Enter($state.Lock)
    try {
        [void]$state.Clients.Remove($cs)
        # việc đang chờ chỉ nằm trong bộ nhớ: mất kết nối thì bỏ, không có kết quả muộn
        foreach ($tk in @($state.Tasks.Keys)) {
            if ([object]::ReferenceEquals($state.Tasks[$tk].Conn, $cs)) { $state.Tasks.Remove($tk); $dropped = $dropped + 1 }
        }
    } finally { [Threading.Monitor]::Exit($state.Lock) }
    if ($dropped -gt 0) { Push-Log ('Mất kết nối — bỏ ' + $dropped + ' việc đang chờ.') }
}
'@

# ---------- IP nội bộ để in ra ----------
$LocalIp = '127.0.0.1'
foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
    if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
    if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
    foreach ($ua in $ni.GetIPProperties().UnicastAddresses) {
        if ($ua.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) { $LocalIp = $ua.Address.ToString(); break }
    }
    if ($LocalIp -ne '127.0.0.1') { break }
}

# ---------- UDP quảng bá ----------
$Udp = $null
try { $Udp = New-Object System.Net.Sockets.UdpClient -ArgumentList $PortUdp }
catch {
    try { $Udp = New-Object System.Net.Sockets.UdpClient } catch { $Udp = $null }
}
if ($null -ne $Udp) { try { $Udp.EnableBroadcast = $true } catch { } }

# ---------- TCP lắng nghe ----------
$Listener = New-Object System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Any), $PortTcp
$Listener.Start()

$Pool = [runspacefactory]::CreateRunspacePool(1, 50)
$Pool.Open()
$Workers = New-Object System.Collections.ArrayList

# ---------- màn hình chào ----------
Write-Host ''
Write-Host '=== Apelin — trợ thủ Máy tính ===' -ForegroundColor Cyan
Write-Host ('Tên máy          : {0}' -f $S.Name)
Write-Host ('Mã ghép đôi      : {0}' -f $S.Code) -ForegroundColor Yellow
Write-Host ('Địa chỉ IP       : {0}' -f $LocalIp)
Write-Host ('Cổng             : TCP {0}, UDP {1}' -f $PortTcp, $PortUdp)
Write-Host ('Thư mục nhận tệp : {0}' -f $Root)
Write-Host 'Mở app Apelin → Máy tính → nhập mã trên. Giữ cửa sổ này mở.'
Write-Host 'Gõ: task <việc> | tasks | push run <lệnh> | push info | ma | ip | Esc để thoát'
Write-Host ''

$LastBc = [DateTime]::MinValue
$Line = ''
try {
    while (-not $S.Stop) {
        $now = [DateTime]::UtcNow

        # in nhật ký
        $lines = New-Object System.Collections.ArrayList
        [Threading.Monitor]::Enter($S.Lock)
        try {
            if ($S.Log.Count -gt 0) {
                foreach ($l in $S.Log) { [void]$lines.Add($l) }
                $S.Log.Clear()
            }
        } finally { [Threading.Monitor]::Exit($S.Lock) }
        foreach ($l in $lines) { Write-Host ('[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss'), $l) }

        # nhận kết nối mới
        $hasPending = $false
        try { $hasPending = $Listener.Pending() } catch { $hasPending = $false }
        if ($hasPending) {
            try {
                $c = $Listener.AcceptTcpClient()
                try { $c.NoDelay = $true } catch { }
                $cs = @{
                    Addr = [string]$c.Client.RemoteEndPoint
                    Out  = New-Object System.Collections.ArrayList
                    Auth = $false
                    Peer = ''
                }
                [Threading.Monitor]::Enter($S.Lock)
                try { [void]$S.Clients.Add($cs) } finally { [Threading.Monitor]::Exit($S.Lock) }
                $ps = [powershell]::Create()
                $ps.RunspacePool = $Pool
                [void]$ps.AddScript($WorkerText).AddArgument($c).AddArgument($S).AddArgument($cs)
                $h = $ps.BeginInvoke()
                [void]$Workers.Add(@{ PS = $ps; Handle = $h; CS = $cs })
                Write-Log ('Điện thoại kết nối từ ' + $cs.Addr)
            } catch { Write-Log ('Lỗi nhận kết nối: ' + $_.Exception.Message) }
        }

        # quảng bá mỗi 2 giây
        if (($now - $LastBc).TotalSeconds -ge 2 -and $null -ne $Udp) {
            $packet = $null
            try {
                $obj = [ordered]@{ apelin = 'computer'; v = 1; id = $S.Id; name = $S.Name; port = $PortTcp; macs = @($S.Macs) }
                $packet = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Compress))
            } catch { $packet = $null }
            if ($null -ne $packet) {
                $targets = New-Object System.Collections.ArrayList
                [void]$targets.Add([System.Net.IPAddress]::Broadcast)
                foreach ($ni2 in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                    if ($ni2.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
                    if ($ni2.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
                    foreach ($ua2 in $ni2.GetIPProperties().UnicastAddresses) {
                        if ($ua2.Address.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { continue }
                        $mk = $ua2.IPv4Mask
                        if ($null -eq $mk) { continue }
                        $ib = $ua2.Address.GetAddressBytes()
                        $mb = $mk.GetAddressBytes()
                        if ($ib.Length -ne 4 -or $mb.Length -ne 4) { continue }
                        $bc = New-Object byte[] 4
                        for ($q = 0; $q -lt 4; $q++) { $bc[$q] = [byte]($ib[$q] -bor (255 - $mb[$q])) }
                        [void]$targets.Add((New-Object System.Net.IPAddress -ArgumentList (,$bc)))
                    }
                }
                foreach ($tg in $targets) {
                    try { [void]$Udp.Send($packet, $packet.Length, (New-Object System.Net.IPEndPoint -ArgumentList $tg, $PortUdp)) } catch { }
                }
            }
            $LastBc = $now
        }

        # dọn runspace đã xong
        foreach ($w in @($Workers)) {
            if ($w.Handle.IsCompleted) {
                try { [void]$w.PS.EndInvoke($w.Handle) } catch { }
                try { $w.PS.Dispose() } catch { }
                [void]$Workers.Remove($w)
            }
        }

        # bàn phím: gõ "push run <lệnh>"
        $hasKey = $false
        try { $hasKey = [Console]::KeyAvailable } catch { $hasKey = $false }
        while ($hasKey) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq [ConsoleKey]::Enter) {
                [Console]::WriteLine('')
                Handle-Command $Line
                $Line = ''
            } elseif ($k.Key -eq [ConsoleKey]::Backspace) {
                if ($Line.Length -gt 0) {
                    $Line = $Line.Substring(0, $Line.Length - 1)
                    [Console]::Write([char]8)
                    [Console]::Write(' ')
                    [Console]::Write([char]8)
                }
            } elseif ($k.Key -eq [ConsoleKey]::Escape) {
                $S.Stop = $true
                break
            } else {
                $ch = $k.KeyChar
                if (-not [char]::IsControl($ch)) { $Line += $ch; [Console]::Write($ch) }
            }
            try { $hasKey = [Console]::KeyAvailable } catch { $hasKey = $false }
        }

        Start-Sleep -Milliseconds 40
    }
} finally {
    Write-Host ''
    Write-Host 'Đang dừng...'
    $S.Stop = $true
    try { $Listener.Stop() } catch { }
    if ($null -ne $Udp) { try { $Udp.Close() } catch { } }
    foreach ($w2 in @($Workers)) {
        try { $w2.PS.Stop() } catch { }
        try { $w2.PS.Dispose() } catch { }
    }
    try { $Pool.Close() } catch { }
    Write-Host 'Đã dừng trợ thủ Apelin.'
}
