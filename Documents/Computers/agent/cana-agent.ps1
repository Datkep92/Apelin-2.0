# cana-agent: one door for an agent on the phone to drive the AI CLIs on this PC.
# Usage: see Documents/Computers/agent/SKILL.md. Windows PowerShell 5.1. ASCII only.
# FORK-PERSONALISATION: computer CLI orchestration, free models first (owner, 2026-12-17)
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Command = 'help',
    [Parameter(Position = 1)][string]$Id = '',
    [string]$Cli = 'opencode',
    [string]$Model = '',
    [ValidateSet('read', 'write')][string]$Mode = 'read',
    [ValidateSet('code', 'fast', 'review')][string]$Role = 'code',
    [string]$Dir = '',
    [string]$Task = '',
    [int]$TimeoutSec = 900,
    [int]$Tail = 4000,
    [string]$Thread = '',
    [string]$TaskFile = '',
    [string]$DirFile = '',
    [string]$BundleFile = '',
    [string]$Have = '',
    [switch]$Refreshed,
    [switch]$AllowPaid
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }

$Root = Join-Path $env:USERPROFILE 'Documents\Apelin\agent'
if ($env:CANA_AGENT_ROOT) { $Root = $env:CANA_AGENT_ROOT }
$Jobs = Join-Path $Root 'jobs'
$Work = Join-Path $Root 'work'
$HealthFile = Join-Path $Root 'health.json'
$PreferFile = Join-Path $Root 'prefer.json'
$MaxRunning = 2
$Utf8 = New-Object Text.UTF8Encoding $false
New-Item -ItemType Directory -Force -Path $Jobs, $Work | Out-Null

function Write-Text($path, $text) { [IO.File]::WriteAllText($path, [string]$text, $Utf8) }
function Read-Text($path) { if (Test-Path -LiteralPath $path) { [IO.File]::ReadAllText($path, $Utf8) } else { '' } }
function Read-Json($path) { $t = Read-Text $path; if ($t) { $t | ConvertFrom-Json } else { $null } }
function Write-Json($path, $value) { Write-Text $path ($value | ConvertTo-Json -Depth 6) }

function Read-Stdin {
    if (-not [Console]::IsInputRedirected) { return '' }
    $ms = New-Object IO.MemoryStream
    [Console]::OpenStandardInput().CopyTo($ms)
    return $Utf8.GetString($ms.ToArray()).TrimStart([char]0xFEFF).Trim()
}

function Find-Cli($name) {
    $p = Join-Path $env:APPDATA "npm\$name.cmd"
    if (Test-Path -LiteralPath $p) { return $p }
    $c = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    throw "CLI not found: $name"
}

# Every CLI is an entry in clis.json, so adding one needs no change here.
function Get-Registry {
    $file = Join-Path $Root 'clis.json'
    if (-not (Test-Path -LiteralPath $file)) { $file = Join-Path $PSScriptRoot 'clis.json' }
    $r = Read-Json $file
    if (-not $r) { throw 'clis.json is missing next to the script.' }
    return $r
}

function Get-Spec($name) {
    $spec = (Get-Registry).$name
    if (-not $spec) { throw "Unknown cli: $name. Run: clis" }
    return $spec
}

# A CLI that does not say "paid": false needs the owner's word.
function Test-Paid($spec) { $spec.paid -ne $false }
function Test-FreeModel($spec, $m) { [bool]($spec.free -and $m -match $spec.free) }

function Get-Models($name) {
    $spec = Get-Spec $name
    if (-not $spec.models) { return @($spec.choices | Where-Object { $_ }) }
    $exe = Find-Cli $spec.exe
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $lines = @('' | & $exe ($spec.modelsArgs -split ' ') 2>$null) }
    finally { $ErrorActionPreference = $old }
    @(foreach ($l in $lines) {
        $m = "$l".Trim()
        if ($spec.models -eq 'table') { $c = $m -split '\s+'; if ($c.Count -lt 2) { continue }; $m = $c[0] + '/' + $c[1] }
        if ($m -match '^[\w.-]+/[\w./:-]+$') { $m }
    })
}

function Get-FreeModels($name) {
    $spec = Get-Spec $name
    if (-not $spec.free) { return @() }
    @(Get-Models $name | Where-Object { Test-FreeModel $spec $_ })
}

function Get-HealthKey($name, $model) { if ($name -eq 'opencode') { $model } else { "$name|$model" } }

function Get-Health {
    $h = @{}
    $j = Read-Json $HealthFile
    if ($j) { foreach ($p in $j.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    return $h
}

function Set-Health($model, $ok, $seconds, $note) {
    $h = Get-Health
    $h[$model] = [pscustomobject]@{ ok = $ok; seconds = $seconds; at = (Get-Date -Format s); note = $note }
    Write-Json $HealthFile $h
}

# Order: the owner's preference for the role, then models that answered (fastest first),
# then untested ones. A model that failed in the last 6 hours goes last.
function Get-Candidates($cli, $role, $avoid) {
    $free = @(Get-FreeModels $cli)
    $all = Get-Health
    $h = @{}
    foreach ($m in $free) { $k = Get-HealthKey $cli $m; if ($all.ContainsKey($k)) { $h[$m] = $all[$k] } }
    $pref = @()
    $p = Read-Json $PreferFile
    if ($p -and $p.$role) { $pref = @($p.$role) }
    $recentBad = @($h.Keys | Where-Object { -not $h[$_].ok -and ((Get-Date) - [datetime]$h[$_].at).TotalHours -lt 6 })
    $good = @($h.Keys | Where-Object { $h[$_].ok } | Sort-Object { $h[$_].seconds })
    $ordered = @($pref) + @($good) + @($free | Where-Object { -not $h.ContainsKey($_) }) + @($free)
    $seen = @{}
    $out = foreach ($m in $ordered) {
        if ($free -contains $m -and -not $seen[$m] -and $recentBad -notcontains $m -and $avoid -notcontains $m) { $seen[$m] = $true; $m }
    }
    return @($out)
}

function Get-Job2($jobId) {
    if ($jobId -notmatch '^[\w-]+$') { throw "Bad job id: $jobId" }
    $j = Read-Json (Join-Path $Jobs "$jobId\job.json")
    if (-not $j) { throw "No such job: $jobId" }
    return $j
}
function Save-Job($j) { Write-Json (Join-Path $Jobs "$($j.id)\job.json") $j }

# A job whose runner is gone without finishing is dead, not running.
function Update-State($j) {
    if (($j.state -eq 'running' -or $j.state -eq 'queued') -and $j.runner) {
        if (-not (Get-Process -Id $j.runner -ErrorAction SilentlyContinue)) {
            Start-Sleep -Milliseconds 500
            $j = Get-Job2 $j.id
            if ($j.state -eq 'running' -or $j.state -eq 'queued') { $j.state = 'died'; Save-Job $j }
        }
    }
    return $j
}

# What a running job did last, read from the CLI's own event stream while it writes.
function Get-Activity($j) {
    if ($j.state -ne 'running') { return '' }
    $file = Join-Path $Jobs "$($j.id)\out.log"
    if (-not (Test-Path -LiteralPath $file)) { return 'starting' }
    try {
        $stream = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
        try {
            if ($stream.Length -gt 65536) { $null = $stream.Seek(-65536, 'End') }
            $text = (New-Object IO.StreamReader($stream, $Utf8)).ReadToEnd()
        } finally { $stream.Dispose() }
    } catch { return 'working' }
    $lines = @($text -split "`n" | Where-Object { $_ -match '^\s*\{' })
    [array]::Reverse($lines)
    foreach ($l in $lines) {
        try { $e = $l | ConvertFrom-Json } catch { continue }
        $tool = if ($e.part.tool) { $e.part.tool } elseif ($e.toolName) { $e.toolName } elseif ($e.item.type -and $e.item.type -ne 'agent_message') { $e.item.type }
        if (-not $tool) { continue }
        $in = if ($e.part.state.input) { $e.part.state.input } else { $e.args }
        $what = @($in.filePath, $in.path, $in.command, $in.pattern, $e.item.command) | Where-Object { $_ } | Select-Object -First 1
        $line = ("$tool $what" -replace '\s+', ' ').Trim()
        if ($line.Length -gt 80) { $line = $line.Substring(0, 80) }
        return $line
    }
    return 'thinking'
}

function Get-Partial($j) {
    $file = Join-Path $Jobs "$($j.id)\out.log"
    if (-not (Test-Path -LiteralPath $file)) { return '' }
    try {
        $stream = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
        try {
            if ($stream.Length -gt 262144) { $null = $stream.Seek(-262144, 'End') }
            $text = (New-Object IO.StreamReader($stream, $Utf8)).ReadToEnd()
        } finally { $stream.Dispose() }
    } catch { return '' }
    $said = @(foreach ($l in ($text -split "`n")) {
        if ($l -notmatch '^\s*\{') { continue }
        try { $e = $l | ConvertFrom-Json } catch { continue }
        if ($e.type -eq 'text' -and $e.part.text) { $e.part.text }
        elseif ($e.type -eq 'item.completed' -and $e.item.type -eq 'agent_message') { $e.item.text }
        elseif ($e.type -eq 'message_end' -and $e.message.role -eq 'assistant') {
            (@($e.message.content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n")
        }
    })
    $all = (@($said | Where-Object { $_ }) -join "`n").Trim()
    if ($all.Length -gt 8000) { $all = $all.Substring($all.Length - 8000) }
    return $all
}

# Changes whenever the conversation has something new to show.
function Get-Stamp($thread) {
    $turns = @(Get-ThreadJobs $thread)
    if ($turns.Count -eq 0) { return 'none' }
    $last = $turns[-1]
    $log = Join-Path $Jobs "$($last.id)\out.log"
    $size = if (Test-Path -LiteralPath $log) { (Get-Item -LiteralPath $log).Length } else { 0 }
    return "$($last.id)-$($last.state)-$size"
}

function Get-RecentJobs($count) {
    @(Get-ChildItem -LiteralPath $Jobs -Directory | Sort-Object Name -Descending | Select-Object -First $count |
        ForEach-Object { Read-Json (Join-Path $_.FullName 'job.json') } | Where-Object { $_ } | ForEach-Object { Update-State $_ })
}

function Get-Title($j, $max) {
    $t = ((Read-Text (Join-Path $Jobs "$($j.id)\task.md")) -replace '\s+', ' ').Trim()
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max) }
    return $t
}

# A conversation is every job that shares a thread id: the id of its first job.
function Get-ThreadId($j) { if ($j.thread) { $j.thread } else { $j.id } }

function Get-ThreadJobs($thread) {
    @(Get-RecentJobs 300 | Where-Object { (Get-ThreadId $_) -eq $thread } | Sort-Object id)
}

# For the app: one line of base64 JSON, so no code page can garble it.
function Write-Data($value) {
    $json = ConvertTo-Json -InputObject $value -Depth 5 -Compress
    Write-Output ('data:' + [Convert]::ToBase64String($Utf8.GetBytes($json)))
}

function Get-Answer($j, $max) {
    $a = Read-Text (Join-Path $Jobs "$($j.id)\answer.md")
    if ($a.Length -gt $max) { $a = $a.Substring($a.Length - $max) }
    return $a
}

function Get-Failure($j) {
    if ($j.state -ne 'failed') { return '' }
    $why = @($j.attempts | Where-Object { $_ -and -not $_.ok } | Select-Object -Last 1).why
    return "$why $($j.note)".Trim()
}

function Invoke-Git($repo) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $out = & git -C $repo -c core.quotepath=false @args 2>&1 | ForEach-Object { "$_" } }
    finally { $ErrorActionPreference = $old }
    return [pscustomobject]@{ code = $LASTEXITCODE; out = ($out -join "`n") }
}

function New-Job($cli, $model, $mode, $role, $dir, $task, $session, $workDir, $parent) {
    $spec = Get-Spec $cli
    if ($spec.headless -eq $false) { throw "$cli cannot take a job: $($spec.note)" }
    if ((Test-Paid $spec) -and -not $AllowPaid) {
        throw "$cli spends the owner's account. Pass -AllowPaid only when the owner asked for it."
    }
    if ($model -and $model -notmatch '^[\w./:-]+$') { throw "Bad model name: $model" }
    if ($spec.free -and $model -and -not (Test-FreeModel $spec $model) -and -not $AllowPaid) {
        throw "Model $model is not free. Pass -AllowPaid only when the owner asked for it."
    }
    if (-not $task) { throw 'No task: pipe the task text to stdin or pass -Task.' }
    if (-not $dir) { $dir = $env:USERPROFILE }
    if ($dir -match '["%&|<>^]') { throw 'The folder path has characters cmd cannot take.' }
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw "No such folder: $dir" }
    $dir = (Resolve-Path -LiteralPath $dir).ProviderPath

    $jobId = (Get-Date -Format 'MMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $folder = Join-Path $Jobs $jobId
    New-Item -ItemType Directory -Force -Path $folder | Out-Null

    $note = ''
    $isWorktree = $false
    $base = ''
    if (-not $workDir) {
        $workDir = $dir
        if ($mode -eq 'write') {
            $top = Invoke-Git $dir rev-parse --show-toplevel
            if ($top.code -eq 0) {
                $repo = $top.out.Trim()
                $tree = Join-Path $Work $jobId
                $add = Invoke-Git $repo worktree add -b "agent/$jobId" $tree HEAD
                if ($add.code -ne 0) { throw "git worktree failed: $($add.out)" }
                $sub = (Invoke-Git $dir rev-parse --show-prefix).out.Trim()
                $workDir = if ($sub) { Join-Path $tree $sub } else { $tree }
                $dir = $repo.Replace('/', '\')
                $isWorktree = $true
                $base = (Invoke-Git $repo rev-parse HEAD).out.Trim()
                if ((Invoke-Git $repo status --porcelain).out) { $note = 'Uncommitted changes of the project are NOT in the job copy.' }
            } else {
                $note = 'Not a git project: the CLI edits the folder directly, no diff and no undo.'
            }
        }
    } elseif ($parent) {
        $isWorktree = [bool]$parent.worktree
        $base = $parent.base
        $dir = $parent.dir
    }

    Write-Text (Join-Path $folder 'task.md') $task
    if ($Refreshed -and $parent) {
        Write-Text (Join-Path $folder 'prompt.md') ("The project files changed since your last reply. Read them again before you rely on them.`n`n" + $task)
    }
    $j = [pscustomobject]@{
        id = $jobId; cli = $cli; model = $model; asked = $model; mode = $mode; role = $role
        dir = $dir; workDir = $workDir; worktree = $isWorktree; base = $base; session = $session
        parent = $(if ($parent) { $parent.id } else { '' })
        thread = $(if ($parent) { Get-ThreadId $parent } elseif ($Thread) { $Thread } else { $jobId })
        state = 'queued'; runner = 0; timeout = $TimeoutSec; created = (Get-Date -Format s); ended = ''
        attempts = @(); note = $note; avoid = @()
        paid = [bool]((Test-Paid $spec) -or ($model -and $spec.free -and -not (Test-FreeModel $spec $model)))
    }
    return $j
}

function Start-Job2($j) {
    Save-Job $j
    $self = $PSCommandPath
    $line = 'powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $self + '" _runner ' + $j.id
    if ($env:CANA_AGENT_ROOT) {
        Start-Process powershell -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $self + '" _runner ' + $j.id) | Out-Null
    } else {
        # Created through WMI so it outlives the SSH session that asked for it.
        $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $line }
        if ($r.ReturnValue -ne 0) { throw "Could not start the runner: $($r.ReturnValue)" }
    }
    Write-Output "job=$($j.id) cli=$($j.cli) mode=$($j.mode) model=$(if ($j.model) { $j.model } else { 'auto' })"
    if ($j.note) { Write-Output "note: $($j.note)" }
}

# One run of one CLI. Returns ok, the answer, the session id and why it failed.
function Invoke-Attempt($j, $model) {
    $folder = Join-Path $Jobs $j.id
    $spec = Get-Spec $j.cli
    $exe = Find-Cli $spec.exe
    $in = Join-Path $folder 'prompt.md'
    if (-not (Test-Path -LiteralPath $in)) { $in = Join-Path $folder 'task.md' }
    $out = Join-Path $folder 'out.log'
    $err = Join-Path $folder 'err.log'
    $last = Join-Path $folder 'last.txt'
    Remove-Item -LiteralPath $out, $err, $last -Force -ErrorAction SilentlyContinue
    $w = $j.workDir
    if ($j.session -and $j.session -notmatch '^[\w-]+$') { throw 'Bad session id.' }
    $a = [string]$spec.args
    $a = $a.Replace('{model}', $(if ($model) { ([string]$spec.modelArg).Replace('{v}', $model) } else { '' }))
    $a = $a.Replace('{access}', [string]$(if ($j.mode -eq 'write') { $spec.write } else { $spec.read }))
    $a = $a.Replace('{resume}', $(if ($j.session) { ([string]$spec.resumeArg).Replace('{v}', $j.session) } else { '' }))
    $a = $a.Replace('{dir}', $w).Replace('{last}', $last)
    $line = "`"`"$exe`" $a < `"$in`" > `"$out`" 2> `"$err`"`""
    $p = Start-Process cmd.exe -ArgumentList "/d /s /c $line" -WorkingDirectory $w -WindowStyle Hidden -PassThru
    $null = $p.Handle
    if (-not $p.WaitForExit($j.timeout * 1000)) {
        & taskkill /T /F /PID $p.Id 2>$null | Out-Null
        return [pscustomobject]@{ ok = $false; answer = ''; session = ''; why = "timeout after $($j.timeout)s" }
    }

    $raw = Read-Text $out
    $answer = ''
    $session = ''
    $why = ''
    if ($spec.output -eq 'events') {
        foreach ($l in ($raw -split "`n")) {
            if ($l -notmatch '^\s*\{') { continue }
            try { $e = $l | ConvertFrom-Json } catch { continue }
            if ($e.sessionID) { $session = $e.sessionID }
            if ($e.thread_id) { $session = $e.thread_id }
            if ($e.type -eq 'session' -and $e.id) { $session = $e.id }
            if ($e.type -eq 'message_end' -and $e.message.role -eq 'assistant') {
                $text = (@($e.message.content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n").Trim()
                if ($text) { $answer = $text }
                $why = if ($e.message.stopReason -eq 'error') { [string]$e.message.errorMessage } else { '' }
            }
            if ($e.type -eq 'text' -and $e.part.text) { $answer = $e.part.text }
            if ($e.type -eq 'item.completed' -and $e.item.type -eq 'agent_message') { $answer = $e.item.text }
            if ($e.type -eq 'error') { $why = if ($e.error.data.message) { $e.error.data.message } elseif ($e.message) { $e.message } else { $l } }
        }
        if (Test-Path -LiteralPath $last) { $answer = Read-Text $last }
    } elseif ($spec.output -eq 'text') {
        $answer = $raw.Trim()
    } else {
        $at = $raw.IndexOf('{')
        if ($at -ge 0) {
            try {
                $e = $raw.Substring($at) | ConvertFrom-Json
                $answer = if ($e.result) { $e.result } else { $e.response }
                $session = $e.session_id
                if ($e.is_error) { $why = "$answer" }
                if ($e.error) { $why = "$($e.error.message)" }
            } catch { }
        }
    }
    if (-not $why -and $p.ExitCode -ne 0) { $why = "exit $($p.ExitCode): " + (Read-Text $err).Trim() }
    if (-not $why -and -not $answer) { $why = 'no answer: ' + (Read-Text $err).Trim() }
    if ($why.Length -gt 300) { $why = $why.Substring($why.Length - 300) }
    return [pscustomobject]@{ ok = (-not $why); answer = "$answer"; session = "$session"; why = $why }
}

function Invoke-Runner($jobId) {
    $j = Get-Job2 $jobId
    $j.runner = $PID
    Save-Job $j
    try {
        while ($true) {
            $busy = @(Get-ChildItem -LiteralPath $Jobs -Directory | ForEach-Object { Read-Json (Join-Path $_.FullName 'job.json') } |
                Where-Object { $_ -and $_.state -eq 'running' -and (Get-Process -Id $_.runner -ErrorAction SilentlyContinue) })
            if ($busy.Count -lt $MaxRunning) { break }
            Start-Sleep -Seconds 5
        }
        $j.state = 'running'
        Save-Job $j

        # A named model or a resumed session is tried once; "auto" may move on.
        $spec = Get-Spec $j.cli
        if ($j.model -or $j.session -or -not $spec.free) { $list = @($j.model) }
        else { $list = @(Get-Candidates $j.cli $j.role @($j.avoid) | Select-Object -First 3) }
        if ($list.Count -eq 0) { throw "No usable free model for $($j.cli). Run: probe -Cli $($j.cli)" }
        if ($j.mode -eq 'write' -and -not $j.worktree) { $list = @($list[0]) }

        $result = $null
        foreach ($m in $list) {
            $j.model = $m
            Save-Job $j
            $clock = [Diagnostics.Stopwatch]::StartNew()
            $result = Invoke-Attempt $j $m
            $secs = [int]$clock.Elapsed.TotalSeconds
            $j.attempts = @($j.attempts) + [pscustomobject]@{ model = $m; ok = $result.ok; seconds = $secs; why = $result.why }
            if ($spec.free -and $m -and -not $result.ok) { Set-Health (Get-HealthKey $j.cli $m) $false $secs $result.why }
            if ($result.ok) { break }
            if ($j.worktree -and $list.Count -gt 1) {
                # Only the job's own throwaway copy is reset before the next model.
                Invoke-Git $j.workDir checkout -- . | Out-Null
                Invoke-Git $j.workDir clean -fd | Out-Null
            }
        }
        Write-Text (Join-Path $Jobs "$($j.id)\answer.md") $result.answer
        if ($result.session) { $j.session = $result.session }
        $j.state = if ($result.ok) { 'done' } else { 'failed' }
    } catch {
        $j.state = 'failed'
        $j.note = "$($_.Exception.Message)"
    }
    $j.ended = Get-Date -Format s
    Save-Job $j
}

function Get-Changes($j) {
    if (-not $j.worktree) { return '' }
    Invoke-Git $j.workDir add -A | Out-Null
    return (Invoke-Git $j.workDir diff --cached --stat $j.base).out
}

# --- A project that lives on the phone -------------------------------------
# The phone sends its files, the CLI works on a git copy of them here, and the
# phone takes the changed files back. Nothing is converted on the way.

function Test-RelativePath($p) {
    if (-not $p -or $p -match '^[\\/]' -or $p.Contains(':')) { return $false }
    foreach ($part in ($p -split '[\\/]')) { if ($part -eq '..' -or $part -eq '.' -or $part -eq '' -or $part -eq '.git') { return $false } }
    return $true
}

function ConvertFrom-B64($text) { $Utf8.GetString([Convert]::FromBase64String($text)) }
function ConvertTo-B64($text) { [Convert]::ToBase64String($Utf8.GetBytes($text)) }

# One line per file: base64 path, tab, base64 bytes.
function Sync-Folder($root, $bundle) {
    $keep = @{}
    $files = @(foreach ($line in [IO.File]::ReadAllLines($bundle)) {
        if (-not $line) { continue }
        $cut = $line.IndexOf("`t")
        $path = ConvertFrom-B64 $line.Substring(0, $cut)
        # '=' stands for a file the copy already holds byte for byte.
        if (-not (Test-RelativePath $path)) { throw "Bad path in the project: $path" }
        $keep[$path] = $true
        [pscustomobject]@{ path = $path; data = $line.Substring($cut + 1) }
    })
    # Only what an earlier sync committed is removed, never anything else.
    foreach ($old in ((Invoke-Git $root ls-files).out -split "`n")) {
        $old = $old.Trim()
        if ($old -and -not $keep[$old]) { Remove-Item -LiteralPath (Join-Path $root $old) -Force -ErrorAction SilentlyContinue }
    }
    foreach ($f in $files) {
        if ($f.data -eq '=') { continue }
        $target = Join-Path $root $f.path
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        [IO.File]::WriteAllBytes($target, [Convert]::FromBase64String($f.data))
    }
    $null = Invoke-Git $root add -A -f
    $script:SyncChanged = (Invoke-Git $root diff --cached --name-only).out.Trim().Length -gt 0
    $c = Invoke-Git $root -c user.name=cana-agent -c user.email=cana-agent@localhost commit -q --no-verify --allow-empty -m phone
    if ($c.code -ne 0) { throw "Could not record the project copy: $($c.out)" }
    return $files.Count
}

function New-Mirror($key) {
    if ($key -notmatch '^[A-Za-z0-9_-]+$') { throw 'Bad project key.' }
    $root = Join-Path (Join-Path $Root 'phone') $key
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    if (-not (Test-Path -LiteralPath (Join-Path $root '.git'))) {
        $null = Invoke-Git $root init -q
        $null = Invoke-Git $root config core.autocrlf false
        $null = Invoke-Git $root config core.longpaths true
        Write-Text (Join-Path $root '.git\info\attributes') "* -text`n"
    }
    return $root
}

function Save-Applied($j) {
    $c = Invoke-Git $j.workDir -c user.name=cana-agent -c user.email=cana-agent@localhost commit -q --no-verify -m applied
    if ($c.code -eq 0) { $j.base = (Invoke-Git $j.workDir rev-parse HEAD).out.Trim(); Save-Job $j }
}

switch ($Command) {
    'manifest' {
        # manifest <key> [-Thread t]: what the copy already holds, so only the rest is sent.
        $old = $null
        if ($Thread) { $old = @(Get-ThreadJobs $Thread | Where-Object { $_.session } | Select-Object -Last 1)[0] }
        $pending = $false
        if ($old -and $old.worktree) {
            $root = $old.workDir
            $null = Invoke-Git $root add -A
            $pending = (Invoke-Git $root diff --cached --stat $old.base).out.Length -gt 0
        } else { $root = New-Mirror $Id }
        $rows = @(if (-not $pending) {
            foreach ($l in ((Invoke-Git $root ls-files -s).out -split "`n")) {
                if ($l -match '^\d+ ([0-9a-f]{40}) \d\t(.+?)\r?$') { [pscustomobject]@{ p = $Matches[2]; h = $Matches[1] } }
            }
        })
        Write-Data ([pscustomobject]@{ dir = $(if ($old -and $old.worktree) { $old.dir } else { $root }); pending = $pending; files = $rows })
    }
    'follow' {
        # follow <thread> -Have <stamp>: returns as soon as there is something new, or after 20 s.
        $until = (Get-Date).AddSeconds(20)
        while ($true) {
            $stamp = Get-Stamp $Id
            if ($stamp -ne $Have -or (Get-Date) -ge $until) { break }
            Start-Sleep -Milliseconds 700
        }
        $rows = @(Get-ThreadJobs $Id | Select-Object -Last 20 | ForEach-Object {
            $task = Read-Text (Join-Path $Jobs "$($_.id)\task.md")
            if ($task.Length -gt 2000) { $task = $task.Substring(0, 2000) }
            $live = $_.state -eq 'running' -or $_.state -eq 'queued'
            [pscustomobject]@{
                id = $_.id; state = $_.state; cli = $_.cli; model = "$($_.model)"; mode = $_.mode; dir = $_.dir
                task = $task; answer = $(if ($live) { Get-Partial $_ } else { Get-Answer $_ 8000 }); activity = (Get-Activity $_)
                error = (Get-Failure $_); note = "$($_.note)"; changes = [bool]$_.worktree
            }
        })
        Write-Data ([pscustomobject]@{ stamp = $stamp; turns = $rows })
    }
    'mirror' {
        # mirror <key> -BundleFile f [-Thread t]: bring the copy up to date before a turn.
        $old = $null
        if ($Thread) {
            $old = @(Get-ThreadJobs $Thread | Where-Object { $_.session } | Select-Object -Last 1)[0]
        }
        if ($old -and $old.worktree) {
            $null = Invoke-Git $old.workDir add -A
            if ((Invoke-Git $old.workDir diff --cached --stat $old.base).out) {
                # Changes not yet taken would be buried: leave the copy as it is.
                Write-Data ([pscustomobject]@{ dir = $old.dir; synced = $false; changed = $false })
                break
            }
            $null = Sync-Folder $old.workDir $BundleFile
            $old.base = (Invoke-Git $old.workDir rev-parse HEAD).out.Trim()
            Save-Job $old
            Write-Data ([pscustomobject]@{ dir = $old.dir; synced = $true; changed = $script:SyncChanged })
        } else {
            $root = New-Mirror $Id
            $null = Sync-Folder $root $BundleFile
            Write-Data ([pscustomobject]@{ dir = $root; synced = $true; changed = $script:SyncChanged })
        }
    }
    'export' {
        # export <job>: the changed files, with the blob each one replaces.
        $j = Update-State (Get-Job2 $Id)
        if (-not $j.worktree) { throw 'No job copy to take changes from.' }
        if ($j.state -ne 'done') { throw "The job is $($j.state), not done." }
        $null = Invoke-Git $j.workDir add -A
        $raw = (Invoke-Git $j.workDir diff --cached --raw --no-renames --abbrev=40 $j.base).out
        $lines = @(foreach ($l in ($raw -split "`n")) {
            if ($l -notmatch '^:(\d+) (\d+) ([0-9a-f]{40}) ([0-9a-f]{40}) ([AMDT])\t(.+)$') { continue }
            $newMode = $Matches[2]; $before = $Matches[3]; $state = $Matches[5]; $path = $Matches[6].TrimEnd("`r")
            if ($newMode -eq '120000' -or $newMode -eq '160000') { throw "Links cannot be sent to the phone: $path" }
            $data = if ($state -eq 'D') { '' } else { [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $j.workDir $path))) }
            "$state`t$before`t$(ConvertTo-B64 $path)`t$data"
        })
        if ($lines.Count -eq 0) { throw 'No changes to apply.' }
        $folder = Join-Path $Root 'export'
        New-Item -ItemType Directory -Force -Path $folder | Out-Null
        [IO.File]::WriteAllLines((Join-Path $folder "$($j.id).txt"), [string[]]$lines, $Utf8)
        Write-Data ([pscustomobject]@{ file = "agent/export/$($j.id).txt"; count = $lines.Count })
    }
    'applied' {
        # The phone has written the exported files: the next turn carries only what is new.
        $j = Get-Job2 $Id
        if (-not $j.worktree) { throw 'No job copy.' }
        Save-Applied $j
        Remove-Item -LiteralPath (Join-Path $Root "export\$($j.id).txt") -Force -ErrorAction SilentlyContinue
        Write-Output "applied $($j.id)"
    }
    'clis' {
        $r = Get-Registry
        foreach ($p in $r.PSObject.Properties) {
            $state = try { $null = Find-Cli $p.Value.exe; 'installed' } catch { 'missing' }
            $use = if ($p.Value.headless -eq $false) { 'hand only' } elseif (Test-Paid $p.Value) { 'ask owner' } else { 'free models' }
            Write-Output "$($p.Name)  [$state, $use]"
        }
    }
    'add' {
        # add <name>, the entry as JSON on stdin. New CLIs ask the owner unless -AllowPaid.
        if ($Id -notmatch '^[a-z0-9-]+$') { throw 'Use: add <name> with the entry JSON on stdin.' }
        if (-not $Task) { $Task = Read-Stdin }
        $spec = $Task | ConvertFrom-Json
        if ($spec.exe -notmatch '^[\w.-]+$') { throw 'exe must be a plain command name.' }
        if ($spec.headless -ne $false -and -not $spec.args) { throw 'args is missing.' }
        foreach ($f in 'args', 'modelArg', 'read', 'write', 'resumeArg', 'modelsArgs') {
            if ([string]$spec.$f -match '[%&|<>^\r\n]') { throw "$f has characters cmd cannot take." }
        }
        if (@('events', 'json', 'text', '') -notcontains [string]$spec.output) { throw 'output is events, json or text.' }
        if (-not $AllowPaid) { $spec | Add-Member -Force -NotePropertyName paid -NotePropertyValue $true }
        $r = Get-Registry
        $r | Add-Member -Force -NotePropertyName $Id -NotePropertyValue $spec
        Write-Json (Join-Path $Root 'clis.json') $r
        Write-Output "added $Id (paid=$(Test-Paid $spec))"
    }
    'models' {
        $h = Get-Health
        foreach ($m in Get-FreeModels $Cli) {
            $k = Get-HealthKey $Cli $m
            $s = if (-not $h.ContainsKey($k)) { 'untested' } elseif ($h[$k].ok) { "ok $($h[$k].seconds)s" } else { "FAIL $($h[$k].note)" }
            Write-Output "$m  [$s]"
        }
        $p = Read-Json $PreferFile
        if ($p) { Write-Output ('preferred: ' + ($p | ConvertTo-Json -Compress)) }
    }
    'probe' {
        $spec = Get-Spec $Cli
        $list = if ($Model) { @($Model -split ',') } else { Get-FreeModels $Cli }
        $TimeoutSec = [Math]::Min($TimeoutSec, 90)
        foreach ($m in $list) {
            if (-not (Test-FreeModel $spec $m) -and -not $AllowPaid) { Write-Output "$m  skipped: not free"; continue }
            $j = New-Job $Cli $m 'read' 'fast' $Root 'Reply with exactly the word: OK' '' '' $null
            $clock = [Diagnostics.Stopwatch]::StartNew()
            $r = Invoke-Attempt $j $m
            $secs = [int]$clock.Elapsed.TotalSeconds
            Set-Health (Get-HealthKey $Cli $m) $r.ok $secs $r.why
            Write-Output "$m  $(if ($r.ok) { "ok ${secs}s" } else { "FAIL ${secs}s $($r.why)" })"
            Remove-Item -LiteralPath (Join-Path $Jobs $j.id) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    'prefer' {
        # prefer <role> -Model a,b,c
        if (@('code', 'fast', 'review') -notcontains $Id -or -not $Model) { throw 'Use: prefer code|fast|review -Model a,b' }
        $p = Read-Json $PreferFile
        if (-not $p) { $p = [pscustomobject]@{} }
        $p | Add-Member -Force -NotePropertyName $Id -NotePropertyValue @($Model -split ',')
        Write-Json $PreferFile $p
        Write-Output ($p | ConvertTo-Json -Compress)
    }
    'run' {
        if (-not $Task) { $Task = Read-Stdin }
        Start-Job2 (New-Job $Cli $Model $Mode $Role $Dir $Task '' '' $null)
    }
    'resume' {
        $old = Update-State (Get-Job2 $Id)
        if ($old.state -eq 'running' -or $old.state -eq 'queued') { throw 'That job is still running.' }
        if (-not $old.session) { throw 'That job kept no session to resume.' }
        if (-not (Get-Spec $old.cli).resumeArg) { throw "$($old.cli) cannot resume here; start a new job." }
        if (-not $Task) { $Task = Read-Stdin }
        $m = if ($Model) { $Model } else { $old.model }
        Start-Job2 (New-Job $old.cli $m $old.mode $old.role $old.dir $Task $old.session $old.workDir $old)
    }
    'review' {
        # A second, different model reads the diff of a finished write job.
        $old = Update-State (Get-Job2 $Id)
        if (-not $old.worktree) { throw 'Only a write job on a git project has a diff to review.' }
        Invoke-Git $old.workDir add -A | Out-Null
        $patch = (Invoke-Git $old.workDir diff --cached $old.base).out
        if (-not $patch) { throw 'No changes to review.' }
        if ($patch.Length -gt 60000) { $patch = $patch.Substring(0, 60000) + "`n[diff cut]" }
        $ask = "Review this diff for bugs and for anything outside the task. Do not edit files. Answer with at most 10 short lines, worst first, then PASS or FAIL.`n`nTASK:`n" +
            (Read-Text (Join-Path $Jobs "$($old.id)\task.md")) + "`n`nDIFF:`n" + $patch
        $j = New-Job $Cli $Model 'read' 'review' $old.workDir $ask '' '' $null
        $j.avoid = @($old.model)
        if ($Model -and $Model -eq $old.model) { throw 'The reviewer must not be the model that wrote it.' }
        Start-Job2 $j
    }
    'status' {
        $all = @(if ($Id) { Update-State (Get-Job2 $Id) } else { Get-RecentJobs 8 })
        foreach ($j in $all) {
            Write-Output "$($j.id) $($j.state) $($j.cli) $($j.model) $($j.mode) | $(Get-Title $j 60)"
            $now = Get-Activity $j
            if ($now) { Write-Output "    now: $now" }
        }
        if ($all.Count -eq 0) { Write-Output 'no jobs' }
    }
    'wait' {
        $until = (Get-Date).AddSeconds([Math]::Min($TimeoutSec, 280))
        do {
            $j = Update-State (Get-Job2 $Id)
            if ($j.state -ne 'running' -and $j.state -ne 'queued') { break }
            Start-Sleep -Seconds 3
        } while ((Get-Date) -lt $until)
        Write-Output "$($j.id) $($j.state) $($j.model)"
        $now = Get-Activity $j
        if ($now) { Write-Output "    now: $now" }
    }
    'snapshot' {
        # For the app: the recent jobs as one line of base64 JSON, so no code page can garble it.
        $rows = @(Get-RecentJobs 12 | ForEach-Object {
            $answer = Get-Answer $_ 2000
            [pscustomobject]@{
                id = $_.id; state = $_.state; cli = $_.cli; model = "$($_.model)"; mode = $_.mode
                title = (Get-Title $_ 120); activity = (Get-Activity $_); answer = $answer
                error = (Get-Failure $_); thread = (Get-ThreadId $_)
            }
        })
        $json = ConvertTo-Json -InputObject $rows -Depth 4 -Compress
        Write-Output ('jobs:' + [Convert]::ToBase64String($Utf8.GetBytes($json)))
    }
    'catalog' {
        $rows = @(foreach ($p in (Get-Registry).PSObject.Properties) {
            $installed = try { $null = Find-Cli $p.Value.exe; $true } catch { $false }
            [pscustomobject]@{
                name = $p.Name; installed = $installed; headless = ($p.Value.headless -ne $false)
                paid = (Test-Paid $p.Value); free = [bool]$p.Value.free; resume = [bool]$p.Value.resumeArg
                note = "$($p.Value.note)"
            }
        })
        Write-Data $rows
    }
    'modellist' {
        $spec = Get-Spec $Cli
        $h = Get-Health
        $rows = @(foreach ($m in Get-Models $Cli) {
            $k = Get-HealthKey $Cli $m
            [pscustomobject]@{
                id = $m
                free = (Test-FreeModel $spec $m)
                health = $(if (-not $h.ContainsKey($k)) { '' } elseif ($h[$k].ok) { 'ok' } else { 'fail' })
            }
        })
        Write-Data $rows
    }
    'threads' {
        $rows = @(Get-RecentJobs 300 | Group-Object { Get-ThreadId $_ } | ForEach-Object {
            $turns = @($_.Group | Sort-Object id)
            $first = $turns[0]
            $last = $turns[-1]
            [pscustomobject]@{
                id = $_.Name; title = (Get-Title $first 120); turns = $turns.Count; last = $last.id
                cli = $last.cli; model = "$($last.model)"; mode = $last.mode; dir = $last.dir; state = $last.state
                paid = [bool]$last.paid
            }
        } | Sort-Object last -Descending | Select-Object -First 60)
        Write-Data $rows
    }
    'send' {
        # One turn from the app. With -Thread it continues that conversation: the CLI,
        # folder and access stay, the model may change.
        if ($TaskFile) { $Task = (Read-Text $TaskFile).Trim() }
        if ($DirFile) { $Dir = (Read-Text $DirFile).Trim() }
        $old = $null
        if ($Thread) {
            $turns = @(Get-ThreadJobs $Thread)
            if ($turns.Count -eq 0) { throw 'No such conversation.' }
            if (@($turns | Where-Object { $_.state -eq 'running' -or $_.state -eq 'queued' }).Count) { throw 'That conversation is still working.' }
            $old = @($turns | Where-Object { $_.session } | Select-Object -Last 1)[0]
            if (-not $old) { throw 'This conversation kept no session to continue. Start a new one.' }
            if (-not (Get-Spec $old.cli).resumeArg) { throw "$($old.cli) cannot continue a conversation here. Start a new one." }
            $m = if ($Model) { $Model } else { $old.model }
            $job = New-Job $old.cli $m $old.mode $old.role $old.dir $Task $old.session $old.workDir $old
        } else {
            $job = New-Job $Cli $Model $Mode $Role $Dir $Task '' '' $null
        }
        $null = Start-Job2 $job
        Write-Data ([pscustomobject]@{ id = $job.id; thread = $job.thread; note = "$($job.note)" })
    }
    'forget' {
        $turns = @(Get-ThreadJobs $Id)
        if (@($turns | Where-Object { $_.state -eq 'running' -or $_.state -eq 'queued' }).Count) { throw 'Stop it first.' }
        foreach ($j in $turns) {
            if ($j.worktree -and $j.workDir.StartsWith($Work + '\')) {
                $owner = $j.workDir.Substring($Work.Length + 1).Split('\/')[0]
                $tree = Join-Path $Work $owner
                if (Test-Path -LiteralPath $tree) {
                    Invoke-Git $j.dir worktree remove --force $tree | Out-Null
                    Invoke-Git $j.dir branch -D "agent/$owner" | Out-Null
                }
            }
            Remove-Item -LiteralPath (Join-Path $Jobs $j.id) -Recurse -Force
        }
        Write-Output "forgot $($turns.Count)"
    }
    'result' {
        $j = Update-State (Get-Job2 $Id)
        Write-Output "state=$($j.state) cli=$($j.cli) model=$($j.model) mode=$($j.mode)"
        foreach ($a in @($j.attempts)) { if ($a -and -not $a.ok) { Write-Output "failed attempt: $($a.model): $($a.why)" } }
        if ($j.note) { Write-Output "note: $($j.note)" }
        $answer = Read-Text (Join-Path $Jobs "$($j.id)\answer.md")
        if ($answer.Length -gt $Tail) { $answer = "[cut, pass -Tail for more] ..." + $answer.Substring($answer.Length - $Tail) }
        if ($answer) { Write-Output '--- answer'; Write-Output $answer }
        if ($j.state -ne 'running' -and $j.state -ne 'queued') {
            $c = Get-Changes $j
            if ($c) { Write-Output '--- changed (in the job copy, not yet in the project)'; Write-Output $c }
        }
    }
    'diff' {
        $j = Get-Job2 $Id
        if (-not $j.worktree) { throw 'No job copy, so no diff.' }
        Invoke-Git $j.workDir add -A | Out-Null
        $patch = (Invoke-Git $j.workDir diff --cached $j.base).out
        if ($patch.Length -gt $Tail) { $patch = $patch.Substring(0, $Tail) + "`n[cut, pass -Tail for more]" }
        Write-Output $patch
    }
    'apply' {
        $j = Update-State (Get-Job2 $Id)
        if (-not $j.worktree) { throw 'No job copy to apply.' }
        if ($j.state -ne 'done') { throw "The job is $($j.state), not done." }
        Invoke-Git $j.workDir add -A | Out-Null
        $file = Join-Path $Jobs "$($j.id)\change.patch"
        $g = Invoke-Git $j.workDir diff --cached --binary "--output=$file" $j.base
        if ($g.code -ne 0 -or -not (Test-Path -LiteralPath $file) -or (Get-Item -LiteralPath $file).Length -eq 0) { throw 'No changes to apply.' }
        $check = Invoke-Git $j.dir apply --check --binary $file
        if ($check.code -ne 0) { throw "Does not apply cleanly, nothing changed: $($check.out)" }
        $r = Invoke-Git $j.dir apply --binary $file
        if ($r.code -ne 0) { throw $r.out }
        # A later turn of the same conversation must only carry what is new.
        Save-Applied $j
        Write-Output "applied to $($j.dir) (not committed)"
    }
    'stop' {
        $j = Get-Job2 $Id
        if ($j.state -ne 'running' -and $j.state -ne 'queued') { Write-Output "already $($j.state)"; break }
        if ($j.runner -and (Get-Process -Id $j.runner -ErrorAction SilentlyContinue)) { & taskkill /T /F /PID $j.runner | Out-Null }
        $j.state = 'stopped'; $j.ended = Get-Date -Format s; Save-Job $j
        Write-Output "stopped $($j.id)"
    }
    'clean' {
        $j = Update-State (Get-Job2 $Id)
        if ($j.state -eq 'running' -or $j.state -eq 'queued') { throw 'Stop it first.' }
        if ($j.worktree) {
            $tree = Join-Path $Work (Split-Path -Leaf ($j.workDir -replace "^($([regex]::Escape($Work))\\[^\\/]+).*", '$1'))
            $owner = Split-Path -Leaf $tree
            if ((Test-Path -LiteralPath $tree) -and $tree.StartsWith($Work + '\')) {
                Invoke-Git $j.dir worktree remove --force $tree | Out-Null
                Invoke-Git $j.dir branch -D "agent/$owner" | Out-Null
            }
        }
        Remove-Item -LiteralPath (Join-Path $Jobs $j.id) -Recurse -Force
        Write-Output "cleaned $($j.id)"
    }
    '_runner' { Invoke-Runner $Id }
    default {
        Write-Output 'clis | add <name> | models [-Cli c] | probe [-Cli c] [-Model a,b] | prefer <role> -Model a,b | run -Dir <folder> [-Mode read|write] [-Role code|fast|review] [-Cli name from clis] [-Model m] [-AllowPaid] (task on stdin)'
        Write-Output 'catalog | modellist -Cli c | threads | send [-Thread id] -TaskFile f [-DirFile f] | forget <thread> | follow <thread> [-Have stamp] | manifest <key> [-Thread id] | mirror <key> -BundleFile f [-Thread id] | export <id> | applied <id>'
        Write-Output 'snapshot | status [id] | wait <id> | result <id> | diff <id> | review <id> | resume <id> | apply <id> | stop <id> | clean <id>'
    }
}
