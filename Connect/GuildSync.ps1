# Guild Recruiter Connect: keeps the guild's shared lists in step between recruiters who are never online together.
#
# Addons can't use the internet, so this small script does it for them. It
#   - reads two saved files the game writes when you log out or /reload (GuildRecruiter.lua and GuildChronicle.lua),
#     and only the lines in them that start with "GS1;"
#   - swaps news with the guild's private server, using your personal code
#   - writes AddOns\GuildSync_Data\Data.lua, which the game reads at login or /reload
# It never touches the game itself, and it needs no administrator rights.
#
# Double-click Connect.cmd to set it up, and again to see how it's doing or to turn it off.
# It lives in %LOCALAPPDATA%\GuildSync and starts with Windows (Task Manager > Startup apps shows it).
param([string]$Command = 'connect', [string]$Code = '', [switch]$Quiet)

$Version = 2
$ErrorActionPreference = 'Stop'
$Url = 'https://guild-sync.guild-tools-eu.workers.dev'
$Dir = Join-Path $env:LOCALAPPDATA 'GuildSync'
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunName = 'Guild Recruiter Connect'
if ($env:GUILDSYNC_TEST_DIR) { $Dir = $env:GUILDSYNC_TEST_DIR; $Url = $env:GUILDSYNC_TEST_URL; $RunName = 'Guild Recruiter Connect ' + ($Dir -replace '\\', '_') }
$ConfigFile = Join-Path $Dir 'config.json'
$StateFile = Join-Path $Dir 'state.json'
$LogFile = Join-Path $Dir 'log.txt'
$Installed = Join-Path $Dir 'GuildSync.ps1'
$Files = 'GuildRecruiter.lua', 'GuildChronicle.lua'

Add-Type -AssemblyName System.Web.Extensions, System.Security
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$Utf8 = New-Object Text.UTF8Encoding $false
$Json = New-Object Web.Script.Serialization.JavaScriptSerializer
$Json.MaxJsonLength = 64MB

# PowerShell wraps lists in a way the serializer can't handle, so rows are written out one value at a time.
function ConvertTo-RowJson($Rows) {
    $out = foreach ($r in $Rows) { '[' + (@(foreach ($v in $r) { if ($v -is [long] -or $v -is [int]) { "$v" } else { $Json.Serialize([string]$v) } }) -join ',') + ']' }
    '[' + (@($out) -join ',') + ']'
}

function Get-Now { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }

function Write-Log([string]$Text) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 200KB) { Move-Item -Force $LogFile "$LogFile.old" }
        [IO.File]::AppendAllText($LogFile, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text`r`n", $Utf8)
    } catch { }
}

# Written to one side and then swapped in, so the game can never read half a file.
function Save-Text([string]$Path, [string]$Text) {
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, $Text, $Utf8)
    for ($i = 0; ; $i++) {
        try {
            if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) } else { [IO.File]::Move($tmp, $Path) }
            return
        } catch { if ($i -ge 5) { throw }; Start-Sleep -Milliseconds 300 }
    }
}

# A Windows notification, so a broken connection doesn't go unnoticed. It stays in the notification list if a game hides it.
function Send-Alert([string]$Title, [string]$Text) {
    Write-Log "Told you: $Title"
    if ($env:GUILDSYNC_TEST_DIR) { return }
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $x = New-Object Windows.Data.Xml.Dom.XmlDocument
        $x.LoadXml('<toast scenario="reminder"><visual><binding template="ToastGeneric"><text>' + [Security.SecurityElement]::Escape($Title) + '</text><text>' +
            [Security.SecurityElement]::Escape($Text) + '</text></binding></visual><actions><action content="OK" arguments="ok" activationType="system"/></actions></toast>')
        $app = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app).Show((New-Object Windows.UI.Notifications.ToastNotification $x))
    } catch { Write-Log "Couldn't show a notification: $($_.Exception.Message)" }
}

# ------------------------------------------------------------- settings: the code is encrypted for this Windows user
function Read-Config {
    if (-not (Test-Path $ConfigFile)) { return $null }
    $c = $Json.DeserializeObject([IO.File]::ReadAllText($ConfigFile, $Utf8))
    $raw = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($c['code']), $null, 'CurrentUser')
    return @{ Code = $Utf8.GetString($raw); AddOns = $c['addons']; Guild = $c['guild']; Name = $c['name'] }
}

function Save-Config($Config) {
    $raw = [Security.Cryptography.ProtectedData]::Protect($Utf8.GetBytes($Config.Code), $null, 'CurrentUser')
    Save-Text $ConfigFile ($Json.Serialize(@{ code = [Convert]::ToBase64String($raw); addons = [string]$Config.AddOns; guild = [string]$Config.Guild; name = [string]$Config.Name }))
}

# ------------------------------------------------------------- the server
function Invoke-Sync([string]$Code, [long]$Since, $Rows) {
    $body = $Utf8.GetBytes('{"since":' + $Since + ',"rows":' + (ConvertTo-RowJson $Rows) + '}')
    $req = [Net.WebRequest]::Create("$Url/sync")
    $req.Method = 'POST'; $req.ContentType = 'application/json'; $req.Timeout = 30000; $req.UserAgent = 'GuildSync'
    $req.Headers.Add('Authorization', "Bearer $Code")
    try {
        $s = $req.GetRequestStream(); $s.Write($body, 0, $body.Length); $s.Close()
        $res = $req.GetResponse()
    } catch {
        $e = $_.Exception
        while ($e -and -not ($e -is [Net.WebException])) { $e = $e.InnerException }
        if ($e -and $e.Response) {
            $status = [int]$e.Response.StatusCode
            $e.Response.Close()
            throw "server:$status"
        }
        throw
    }
    $reader = New-Object IO.StreamReader($res.GetResponseStream(), $Utf8)
    try { return , $Json.DeserializeObject($reader.ReadToEnd()) } finally { $reader.Close(); $res.Close() }
}

# ------------------------------------------------------------- what we know: one row per fact, as "app;kind;key" -> time, data
function Read-State([string]$Guild) {
    $state = @{ Rev = [long]0; Rows = New-Object 'Collections.Generic.Dictionary[string,object]' }
    if (Test-Path $StateFile) {
        try {
            $s = $Json.DeserializeObject([IO.File]::ReadAllText($StateFile, $Utf8))
            if ($s['guild'] -ceq $Guild) {
                foreach ($r in $s['rows']) { $state.Rows[[string]$r[0]] = @([long]$r[1], [string]$r[2]) }
                $state.Rev = [long]$s['rev']
            }
        } catch { Write-Log "Starting afresh: $_" }
    }
    return $state
}

function Save-State($State, [string]$Guild) {
    $rows = foreach ($k in $State.Rows.Keys) { , @($k, $State.Rows[$k][0], $State.Rows[$k][1]) }
    Save-Text $StateFile ('{"guild":' + $Json.Serialize($Guild) + ',"rev":' + $State.Rev + ',"rows":' + (ConvertTo-RowJson @($rows)) + '}')
}

function Get-SavedFiles([string]$AddOns) {
    $wtf = Join-Path (Split-Path (Split-Path $AddOns)) 'WTF\Account'
    foreach ($f in $Files) { Get-ChildItem -Path (Join-Path $wtf "*\SavedVariables\$f") -ErrorAction SilentlyContinue }
}

# News from the game: rows newer than what the server gave us.
function Get-News($Config, $State) {
    $news = @{}
    $limit = (Get-Now) + 600
    foreach ($f in Get-SavedFiles $Config.AddOns) {
        $fs = New-Object IO.FileStream($f.FullName, 'Open', 'Read', 'ReadWrite, Delete')
        $sr = New-Object IO.StreamReader($fs, $Utf8)
        try { $text = $sr.ReadToEnd() } finally { $sr.Close() }
        foreach ($m in [regex]::Matches($text, '"(GS1;(?:[^"\\\r\n]|\\.)*)"')) {
            $p = ($m.Groups[1].Value -replace '\\(.)', '$1').Split([char[]]';', 7)
            if ($p.Length -ne 7 -or $p[1] -cne $Config.Guild) { continue }
            if ($p[2] -cnotmatch '^(recruit|title)$' -or $p[3] -cnotmatch '^[A-Za-z]{1,8}$' -or $p[5] -notmatch '^\d{1,12}$') { continue }
            $t = [long]$p[5]
            if ($p[4].Length -lt 1 -or $p[4].Length -gt 80 -or $p[6].Length -gt 400 -or $t -gt $limit) { continue }
            $id = $p[2] + ';' + $p[3] + ';' + $p[4]
            if ($State.Rows.ContainsKey($id) -and $State.Rows[$id][0] -ge $t) { continue }
            if (-not $news.ContainsKey($id) -or $news[$id][3] -lt $t) { $news[$id] = @($p[2], $p[3], $p[4], $t, $p[6]) }
        }
    }
    return , @($news.Values)
}

function ConvertTo-LuaString([string]$s) { '"' + ($s -replace '[\x00-\x1f]', '' -replace '\\', '\\' -replace '"', '\"') + '"' }

function Save-Data($Config, $State) {
    $folder = Join-Path $Config.AddOns 'GuildSync_Data'
    [void](New-Item -ItemType Directory -Force $folder)
    $toc = Join-Path $folder 'GuildSync_Data.toc'
    $interface = '16001'
    $own = Join-Path $Config.AddOns 'GuildRecruiter\GuildRecruiter.toc'
    if ((Test-Path $own) -and [IO.File]::ReadAllText($own) -match '## Interface: (\d+)') { $interface = $Matches[1] }
    $want = "## Interface: $interface`n## Title: Guild Recruiter: shared list`n## Notes: Written by Guild Recruiter's Connect. Nothing to set up here.`n`nData.lua`n"
    if (-not (Test-Path $toc) -or [IO.File]::ReadAllText($toc) -cne $want) { Save-Text $toc $want }
    $b = New-Object Text.StringBuilder
    [void]$b.Append("GuildSyncData = {v=1,t=$(Get-Now),guild=$(ConvertTo-LuaString $Config.Guild),rows={`n")
    foreach ($k in $State.Rows.Keys) {
        $r = $State.Rows[$k]
        [void]$b.Append((ConvertTo-LuaString "$k;$($r[0]);$($r[1])")).Append(",`n")
    }
    [void]$b.Append("}}`n")
    Save-Text (Join-Path $folder 'Data.lua') $b.ToString()
}

# One full exchange. Returns how many rows went out and came in.
function Sync-Guild($Config, $State) {
    $news = Get-News $Config $State
    $sent = 0; $got = 0
    do {
        $batch = @($news | Select-Object -Skip $sent -First 400)
        $r = Invoke-Sync $Config.Code $State.Rev $batch
        $sent += $batch.Count
        foreach ($x in $r['rows']) {
            $id = [string]$x[0] + ';' + $x[1] + ';' + $x[2]
            $State.Rows[$id] = @([long]$x[3], [string]$x[4])
            $got++
        }
        $State.Rev = [long]$r['rev']
    } while ($r['more'] -or $sent -lt $news.Count)
    if ($got) { Save-State $State $Config.Guild }
    $data = Join-Path $Config.AddOns 'GuildSync_Data\Data.lua'
    if ($got -or -not (Test-Path $data) -or ((Get-Date) - (Get-Item $data).LastWriteTime).TotalMinutes -gt 10) { Save-Data $Config $State }
    if ($sent -or $got) { Write-Log "Sent $sent, received $got" }
    return @{ Sent = $sent; Got = $got }
}

# ------------------------------------------------------------- setting up and removing
function Remove-Everything([string]$AddOns) {
    Remove-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue
    foreach ($f in $ConfigFile, $StateFile) { if (Test-Path $f) { Remove-Item -Force $f } }
    $folder = if ($AddOns) { Join-Path $AddOns 'GuildSync_Data' }
    if ($folder -and (Test-Path $folder)) { Save-Text (Join-Path $folder 'Data.lua') "GuildSyncData = nil`n" }
}

function Start-Background {
    $exe = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $line = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $Installed + '" run'
    if (-not $env:GUILDSYNC_TEST_DIR) { Set-ItemProperty -Path $RunKey -Name $RunName -Value ('"' + $exe + '" ' + $line) }
    Start-Process -FilePath $exe -ArgumentList $line -WindowStyle Hidden
}

function Show-Message([string]$Text, [string]$Buttons = 'OK', [string]$Icon = 'Information') {
    if ($Quiet) { Write-Host $Text; return 'OK' }
    Add-Type -AssemblyName System.Windows.Forms
    $owner = New-Object Windows.Forms.Form -Property @{ TopMost = $true }
    try { return [string][Windows.Forms.MessageBox]::Show($owner, $Text, 'Guild Recruiter Connect', $Buttons, $Icon) } finally { $owner.Dispose() }
}

function Connect-Guild {
    [void](New-Item -ItemType Directory -Force $Dir)
    $addons = if ($env:GUILDSYNC_TEST_ADDONS) { $env:GUILDSYNC_TEST_ADDONS } else { Split-Path (Split-Path $PSScriptRoot) }
    if ((Split-Path $addons -Leaf) -ne 'AddOns') {
        [void](Show-Message "Please open this from the game's own folder:`n`nWorld of Warcraft\_forever_\Interface\AddOns\GuildRecruiter\Connect" 'OK' 'Warning')
        return
    }
    $old = $null
    try { $old = Read-Config } catch { }
    if ($old -and -not $Code) {
        $last = if (Test-Path $LogFile) { (Get-Content $LogFile -Tail 1) } else { 'nothing yet' }
        $a = Show-Message "Connected to $($old.Guild) as $($old.Name).`n`nLast activity: $last`n`nKeep it connected?`n`nYes = keep, and restart it now`nNo = disconnect this PC" 'YesNo' 'Question'
        if ($a -eq 'No') {
            Remove-Everything $old.AddOns
            [void](Show-Message 'Disconnected. The addon still works, and shares with recruiters who are online at the same time as you.')
            return
        }
        $Code = $old.Code
    }
    $entered = $Code
    while ($true) {
        if (-not $entered) {
            Add-Type -AssemblyName Microsoft.VisualBasic
            $entered = [Microsoft.VisualBasic.Interaction]::InputBox("Paste your personal code. It starts with GS- and comes from whoever runs the guild's recruiting.", 'Guild Recruiter Connect', '')
            if (-not $entered) { return }
        }
        $entered = $entered.Trim()
        $problem = $null
        if ($entered -cnotmatch '^GS-[A-Za-z0-9]{32}$') { $problem = "That doesn't look like a code. It should be GS- followed by 32 letters and numbers. Copy the whole thing and try again." }
        else {
            try { $hello = Invoke-Sync $entered ([long]::MaxValue / 2048) @(); break }
            catch {
                if ("$_" -match 'server:401') { $problem = "The server doesn't know that code. Check you copied all of it, or ask for a new one." }
                else { $problem = "Couldn't reach the server. Check your internet connection and try again.`n`n($($_.Exception.Message))" }
            }
        }
        [void](Show-Message $problem 'OK' 'Warning')
        if ($Quiet) { exit 1 }
        $entered = ''
    }
    $config = @{ Code = $entered; AddOns = $addons; Guild = $hello['guild']; Name = $hello['name'] }
    if ($PSCommandPath -ne $Installed) { Copy-Item -Force -LiteralPath $PSCommandPath $Installed; Unblock-File $Installed }
    $first = -not (Test-Path (Join-Path $addons 'GuildSync_Data\Data.lua'))
    Save-Config $config
    $state = Read-State $config.Guild
    [void](Sync-Guild $config $state)
    Start-Background
    $n = $state.Rows.Count
    $next = if ($first) { "One last step: close World of Warcraft completely and start it again. You only need to do that once." } else { 'New entries show up when you log in or type /reload.' }
    [void](Show-Message "Connected to $($config.Guild) as $($config.Name).`n`n$n shared entries are ready.`n`n$next")
}

# ------------------------------------------------------------- the background loop
function Get-Stamp([string]$AddOns) { (Get-SavedFiles $AddOns | ForEach-Object { "$($_.FullName)$($_.LastWriteTimeUtc.Ticks)" }) -join '|' }

function Start-Loop {
    $mutex = New-Object Threading.Mutex($false, ('Local\' + $RunName))
    # A freshly started copy takes over: the old one sees that its turn is up and leaves.
    $turn = [guid]::NewGuid().ToString()
    $turnFile = Join-Path $Dir 'turn.txt'
    Save-Text $turnFile $turn
    try { if (-not $mutex.WaitOne(60000)) { return } } catch [Threading.AbandonedMutexException] { }
    $stamp = ''; $next = 0; $fails = 0; $told = $false; $state = $null; $config = $null
    Write-Log "Started, version $Version"
    while ($true) {
        try {
            if ([IO.File]::ReadAllText($turnFile) -ne $turn -or -not (Test-Path $ConfigFile)) { break }
            if (-not $config) { $config = Read-Config; $state = Read-State $config.Guild }
            $newer = Join-Path $config.AddOns 'GuildRecruiter\Connect\GuildSync.ps1'
            if ((Test-Path $newer) -and [IO.File]::ReadAllText($newer) -match '(?m)^\$Version = (\d+)' -and [int]$Matches[1] -gt $Version) {
                Copy-Item -Force $newer $Installed; Unblock-File $Installed
                Write-Log "Updating to version $($Matches[1])"
                Start-Background
                break
            }
            $now = Get-Stamp $config.AddOns
            if ($now -ne $stamp -and $fails -eq 0 -or (Get-Now) -ge $next) {
                [void](Sync-Guild $config $state)
                $stamp = $now; $fails = 0; $next = (Get-Now) + 120
                if ($told) { $told = $false; Send-Alert 'Guild Recruiter is syncing again' 'The shared list is up to date. Type /reload in the game to get it.' }
            }
        } catch {
            $fails++
            if ("$_" -match 'server:401') {
                Write-Log 'This code was cancelled, so Connect has been turned off.'
                Send-Alert 'Guild Recruiter Connect is off' 'Your code was cancelled, so you no longer see who other recruiters have contacted.'
                Remove-Everything $config.AddOns
                break
            }
            if ($fails -le 3) { Write-Log "Problem, will try again: $($_.Exception.Message)" }
            # The fifth failure in a row is about 8 minutes in: long enough not to be a hiccup. Then again every 4 hours.
            if ($fails % 24 -eq 5) {
                $told = $true
                $what = if ("$_" -match 'server:') { 'The server is having a problem.' } else { "Your PC can't reach the server." }
                Send-Alert 'Guild Recruiter has stopped syncing' "$what Go easy on recruiting whispers: you can't see who the others have contacted. I'll say when it works again."
            }
            $next = (Get-Now) + $(if ($env:GUILDSYNC_TEST_DIR) { 1 } else { [Math]::Min(600, 30 * [Math]::Pow(2, $fails - 1)) })
            $config = $null      # read everything from disk again
        }
        Start-Sleep -Seconds $(if ($env:GUILDSYNC_TEST_DIR) { 1 } else { 10 })
    }
    $mutex.ReleaseMutex()
}

switch ($Command) {
    'connect' { Connect-Guild }
    'run' { Start-Loop }
    'alert' { Send-Alert 'Guild Recruiter: test' 'This is what you will see if the shared list stops syncing.' }
    'once' { $c = Read-Config; $r = Sync-Guild $c (Read-State $c.Guild); "Sent $($r.Sent), received $($r.Got)" }
    'remove' { $c = Read-Config; Remove-Everything $c.AddOns }
    default { "Use: connect, run, once, alert or remove" }
}
