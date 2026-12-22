# Crane dashboard service. Serves dashboard.html on this computer only and
# runs crane-check.bat / crane-action.bat when the page asks.
# The page can only request the fixed checks and start/stop actions allowed below.
param([int]$Port = 8765)

$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Services = @('plcd', 'daqd')
$Actions = @('start', 'stop')
$CheckTimeoutMs = 90000
$SweepTimeoutMs = 15000
$ActionTimeoutMs = 90000
$TelemetryRestartTimeoutMs = 600000
$VisionRestartTimeoutMs = 300000
$LogFile = Join-Path $Here 'actions.log'
$Token = [guid]::NewGuid().ToString('N')
$Utf8 = New-Object Text.UTF8Encoding($false)

$Cranes = @(Import-Csv -Path (Join-Path $Here 'cranes.csv') -Header name, group, host, vision)
foreach ($c in $Cranes) {
    if ($c.name -notmatch '^[A-Za-z0-9_-]+$' -or $c.host -notmatch '^[A-Za-z0-9.-]+$' -or
        ($c.vision -and $c.vision -notmatch '^[A-Za-z0-9.-]+$')) {
        throw "Invalid line in cranes.csv: $($c.name)"
    }
}

function Write-ActionLog([string]$Message) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} {1}\{2} {3}' -f (Get-Date), $env:USERDOMAIN, $env:USERNAME, $Message
    # Everyone's copy of the dashboard shares this log, so retry briefly if another copy is writing.
    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        try {
            Add-Content -Path $LogFile -Value $line -Encoding UTF8 -ErrorAction Stop
            return
        }
        catch { Start-Sleep -Milliseconds 200 }
    }
    Write-Host "Could not write to actions.log: $Message"
}

# Runs a batch file. It writes its JSON result to a file, so the bytes reach
# the page unchanged. Returns $null if it produced nothing or timed out.
function Invoke-Bat([string]$Name, [string[]]$BatArgs, [int]$TimeoutMs) {
    $resultFile = [IO.Path]::GetTempFileName()
    try {
        $all = @((Join-Path $Here $Name)) + $BatArgs + @($resultFile)
        $quoted = @($all | ForEach-Object { '"' + $_ + '"' })
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $env:ComSpec
        $psi.Arguments = '/c "' + ($quoted -join ' ') + '"'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $process = [Diagnostics.Process]::Start($psi)
        if (-not $process.WaitForExit($TimeoutMs)) {
            & taskkill.exe /T /F /PID $process.Id | Out-Null
            return $null
        }
        $bytes = [IO.File]::ReadAllBytes($resultFile)
        if ($bytes.Length -eq 0) { return $null }
        return ,$bytes
    }
    finally {
        Remove-Item -Path $resultFile -ErrorAction SilentlyContinue
    }
}

function Send-Response($Stream, [string]$Status, [string]$Type, [byte[]]$Body) {
    $head = "HTTP/1.1 $Status`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`n" +
            "Cache-Control: no-store`r`nConnection: close`r`n`r`n"
    $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
    $Stream.Write($headBytes, 0, $headBytes.Length)
    $Stream.Write($Body, 0, $Body.Length)
    $Stream.Flush()
}

function Send-Json($Stream, [string]$Status, [string]$Json) {
    Send-Response $Stream $Status 'application/json; charset=utf-8' $Utf8.GetBytes($Json)
}

# Returns the request head, or $null. Browsers may open a connection and send
# nothing, so the stream has a read timeout and that case is simply dropped.
function Read-RequestHead($Stream) {
    $buffer = New-Object byte[] 16384
    $count = 0
    while ($count -lt $buffer.Length) {
        $read = $Stream.Read($buffer, $count, $buffer.Length - $count)
        if ($read -le 0) { return $null }
        $count += $read
        $text = [Text.Encoding]::ASCII.GetString($buffer, 0, $count)
        if ($text.Contains("`r`n`r`n")) { return $text }
    }
    return $null
}

function Handle-Request($Stream, [string]$Head) {
    $lines = $Head -split "`r`n"
    $first = $lines[0] -split ' '
    $method = $first[0]
    $path = ($first[1] -split '\?')[0]
    $query = if ($first[1].Contains('?')) { ($first[1] -split '\?', 2)[1] } else { '' }
    $hostHeader = ''
    $tokenHeader = ''
    foreach ($line in $lines) {
        if ($line -match '^host:\s*(.+)$') { $hostHeader = $Matches[1].Trim() }
        elseif ($line -match '^x-crane-token:\s*(.+)$') { $tokenHeader = $Matches[1].Trim() }
    }

    # Refuse pages from other sites that try to reach this service.
    if (@("127.0.0.1:$Port", "localhost:$Port") -notcontains $hostHeader) {
        Send-Json $Stream '403 Forbidden' '{"error":"forbidden"}'
        return
    }

    if ($method -eq 'GET' -and $path -eq '/') {
        $html = [IO.File]::ReadAllText((Join-Path $Here 'dashboard.html'), $Utf8).Replace('__CRANE_TOKEN__', $Token)
        Send-Response $Stream '200 OK' 'text/html; charset=utf-8' $Utf8.GetBytes($html)
        return
    }

    if ($tokenHeader -cne $Token) {
        Send-Json $Stream '403 Forbidden' '{"error":"forbidden"}'
        return
    }

    if ($method -eq 'GET' -and $path -eq '/api/cranes') {
        $list = @($Cranes | ForEach-Object { @{ name = $_.name; group = $_.group; host = $_.host; vision = "$($_.vision)" } })
        Send-Json $Stream '200 OK' (ConvertTo-Json -InputObject $list -Compress)
        return
    }

    if ($method -eq 'GET' -and $path -match '^/api/cranes/([^/]+)/vision$') {
        $name = $Matches[1]
        $crane = $Cranes | Where-Object { $_.name -ceq $name } | Select-Object -First 1
        if (-not $crane -or -not $crane.vision) { Send-Json $Stream '404 Not Found' '{"error":"no vision system"}'; return }
        $sweep = $query -match '(^|&)sweep=1(&|$)'
        $limitMs = if ($sweep) { $SweepTimeoutMs } else { $CheckTimeoutMs }
        $bytes = Invoke-Bat 'vision-check.bat' @($crane.name, $crane.vision) $limitMs
        if ($bytes) { Send-Response $Stream '200 OK' 'application/json; charset=utf-8' $bytes }
        elseif ($sweep) { Send-Json $Stream '200 OK' '{"error":"No answer within 15 seconds. Click Refresh to check it again."}' }
        else { Send-Json $Stream '200 OK' '{"error":"The check did not finish."}' }
        return
    }

    if ($method -eq 'GET' -and $path -eq '/api/ping-all') {
        $bytes = Invoke-Bat 'ping-all.bat' @() 30000
        if ($bytes) { Send-Response $Stream '200 OK' 'application/json; charset=utf-8' $bytes }
        else { Send-Json $Stream '200 OK' '{}' }
        return
    }

    if ($method -eq 'GET' -and $path -match '^/api/cranes/([^/]+)/check$') {
        $name = $Matches[1]
        $crane = $Cranes | Where-Object { $_.name -ceq $name } | Select-Object -First 1
        if (-not $crane) { Send-Json $Stream '404 Not Found' '{"error":"unknown crane"}'; return }
        # The opening sweep has already pinged, and gives each crane a short time limit.
        $sweep = $query -match '(^|&)sweep=1(&|$)'
        $mode = if ($sweep) { 'noping' } else { 'full' }
        $limitMs = if ($sweep) { $SweepTimeoutMs } else { $CheckTimeoutMs }
        $bytes = Invoke-Bat 'crane-check.bat' @($crane.name, $crane.host, $mode) $limitMs
        if ($bytes) { Send-Response $Stream '200 OK' 'application/json; charset=utf-8' $bytes }
        elseif ($sweep) { Send-Json $Stream '200 OK' '{"error":"No answer within 15 seconds. Click Refresh to check it again."}' }
        else { Send-Json $Stream '200 OK' '{"error":"The check did not finish."}' }
        return
    }

    if ($method -eq 'POST' -and $path -match '^/api/cranes/([^/]+)/vision/restart$') {
        $name = $Matches[1]
        $crane = $Cranes | Where-Object { $_.name -ceq $name } | Select-Object -First 1
        if (-not $crane -or -not $crane.vision) { Send-Json $Stream '404 Not Found' '{"error":"not allowed"}'; return }
        Write-ActionLog "REQUEST $name vision restart"
        $bytes = Invoke-Bat 'vision-action.bat' @($crane.name, $crane.vision, 'restart') $VisionRestartTimeoutMs
        if ($bytes) {
            $text = $Utf8.GetString($bytes)
            $result = if ($text -match '"exit_code":(\d+)') { "exit=$($Matches[1])" }
                      elseif ($text -match '"error_code":"(\w+)"') { "error=$($Matches[1])" }
                      else { 'unknown' }
            Write-ActionLog "RESULT  $name vision restart $result"
            Send-Response $Stream '200 OK' 'application/json; charset=utf-8' $bytes
        }
        else {
            Write-ActionLog "RESULT  $name vision restart no-result"
            Send-Json $Stream '200 OK' '{"ok":false,"error":"The restart did not finish. Check the Vision PC before trying again."}'
        }
        return
    }

    if ($method -eq 'POST' -and $path -match '^/api/cranes/([^/]+)/([^/]+)/([^/]+)$') {
        $name = $Matches[1]; $service = $Matches[2]; $action = $Matches[3]
        $crane = $Cranes | Where-Object { $_.name -ceq $name } | Select-Object -First 1
        $isTelemetryRestart = ($service -ceq 'telemetry' -and $action -ceq 'restart')
        $allowed = $isTelemetryRestart -or ($Services -ccontains $service -and $Actions -ccontains $action)
        if (-not $crane -or -not $allowed) {
            Send-Json $Stream '404 Not Found' '{"error":"not allowed"}'
            return
        }
        Write-ActionLog "REQUEST $name $service $action"
        $timeoutMs = if ($isTelemetryRestart) { $TelemetryRestartTimeoutMs } else { $ActionTimeoutMs }
        $bytes = Invoke-Bat 'crane-action.bat' @($crane.name, $crane.host, $service, $action) $timeoutMs
        if ($bytes) {
            $text = $Utf8.GetString($bytes)
            $result = if ($text -match '"exit_code":(\d+)') { "exit=$($Matches[1])" }
                      elseif ($text -match '"error_code":"(\w+)"') { "error=$($Matches[1])" }
                      else { 'unknown' }
            Write-ActionLog "RESULT  $name $service $action $result"
            Send-Response $Stream '200 OK' 'application/json; charset=utf-8' $bytes
        }
        else {
            Write-ActionLog "RESULT  $name $service $action no-result"
            Send-Json $Stream '200 OK' '{"ok":false,"error":"The command did not finish. Check the crane before trying again."}'
        }
        return
    }

    Send-Json $Stream '404 Not Found' '{"error":"not found"}'
}

# Passwords are typed in here and kept only in this window's memory. The batch files
# receive them through environment variables, which only this user's processes can read.
function Read-Password([string]$Prompt) {
    $secure = Read-Host -Prompt $Prompt -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
Write-Host 'Passwords are kept in memory only, and forgotten when this window closes.'
$controllerPassword = Read-Password 'Controller password (craneops)'
if (-not $controllerPassword) { Write-Host 'No Controller password entered.'; exit 1 }
$visionPassword = Read-Password 'Vision password (visionops), or press Enter to skip the Vision checks'
if ($controllerPassword.Contains('"') -or $visionPassword.Contains('"')) {
    Write-Host 'Passwords containing a double quote (") are not supported by this dashboard.'
    exit 1
}
$env:CRANE_PW = $controllerPassword
if ($visionPassword) { $env:VIS_PW = $visionPassword } else { Remove-Item Env:VIS_PW -ErrorAction SilentlyContinue }
$controllerPassword = $null
$visionPassword = $null

# Fail early, with a clear message, if plink is not ready.
& (Join-Path $Here 'crane-env.bat')
if ($LASTEXITCODE -ne 0) { exit 1 }

# Several people can run the dashboard on this server at the same time:
# each copy takes the first free port from $Port upwards.
$listener = $null
for ($candidatePort = $Port; $candidatePort -lt $Port + 20; $candidatePort++) {
    $candidate = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $candidatePort)
    try {
        $candidate.Start()
        $listener = $candidate
        break
    }
    catch { }
}
if (-not $listener) {
    Write-Host "No free port between $Port and $($Port + 19). Close an old dashboard window and try again."
    exit 1
}
$Port = $candidatePort
$url = "http://127.0.0.1:$Port/"
Write-Host "Crane dashboard for $env:USERDOMAIN\$env:USERNAME`: $url"
Write-Host 'Close this window to stop it.'
Start-Process $url

while ($true) {
    $client = $listener.AcceptTcpClient()
    try {
        $stream = $client.GetStream()
        $stream.ReadTimeout = 1500
        $head = Read-RequestHead $stream
        if ($head) {
            $stream.WriteTimeout = 5000
            Handle-Request $stream $head
        }
    }
    catch {
        # An idle connection timing out is normal. Show anything else.
        if ($_.Exception -isnot [IO.IOException] -and
            $_.Exception.InnerException -isnot [IO.IOException]) {
            Write-Host "Error: $($_.Exception.Message)"
        }
    }
    finally {
        $client.Close()
    }
}
