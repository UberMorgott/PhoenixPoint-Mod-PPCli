<#
  The client half's offline gate. Drives the REAL ppcli.ps1 'connect' against a stand-in server that
  speaks the same frame format as src\Wire.cs, so endpoint discovery, the stale sweep, framing and
  the accepted -> status poll are all exercised with no game running.

      pwsh -NoProfile -File .\selfcheck\client-pipetest.ps1            # must exit 0
      pwsh -NoProfile -File .\selfcheck\client-pipetest.ps1 -Falsify   # must ALSO exit 0

  -Falsify corrupts every expectation on purpose and demands that EVERY assertion fails - a check
  that passes on nothing is the failure mode this repo has already paid for once.

  The C# half is covered by SelfCheck.exe next door; this covers the PowerShell half.
#>
param([switch] $Falsify)

$ErrorActionPreference = 'Stop'
$origLocalAppData = $env:LOCALAPPDATA
$tmpRoot = Join-Path ([IO.Path]::GetTempPath()) "ppcli-pipetest-$PID"
New-Item -ItemType Directory -Force -Path $tmpRoot | Out-Null
$env:LOCALAPPDATA = $tmpRoot

$script:passed = 0
$script:failed = 0
$server = $null

try {
$dir = Join-Path $env:LOCALAPPDATA 'ppcli\endpoints'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$pipe  = "ppcli-test-$PID"
$fake  = 'C:\FakeInstall'
$ep    = Join-Path $dir "$PID.json"
$stale = Join-Path $dir '999999.json'
Set-Content -Path $stale -Value '{"pipe":"dead","pid":999999,"install":"C:\\Gone","token":"t"}' -Encoding utf8NoBOM
Set-Content -Path $ep -Value (@{ pipe = $pipe; pid = $PID; install = $fake; protocol = 'ppcli/1'; build = 'testbuild'; token = 'cafebabecafebabe' } | ConvertTo-Json -Compress) -Encoding utf8NoBOM

# Same shape as tests\*.tests.ps1: -Falsify corrupts the EXPECTATION, never the code under test.
function Assert-Value([string] $what, $actual, [string] $expected) {
    if ($Falsify) { $expected = $expected + '~falsified' }
    if ([string]$actual -ceq $expected) { $script:passed++; Write-Host "  ok   $what" }
    else { $script:failed++; Write-Host "  FAIL $what : got '$actual', wanted '$expected'" }
}

# The PATTERN is what gets corrupted here, so -Falsify probes the assertion itself and not a label
# next to it. An empty or missing frame fails outright rather than sliding past a regex on $null -
# the vacuous pass this file used to be capable of.
function Assert-Match([string] $what, $actual, [string] $pattern) {
    if ($Falsify) { $pattern = $pattern + '~falsified' }
    $text = [string]$actual
    if ([string]::IsNullOrWhiteSpace($text)) { $script:failed++; Write-Host "  FAIL $what : nothing was sent or received"; return }
    if ($text -match $pattern) { $script:passed++; Write-Host "  ok   $what" }
    else { $script:failed++; Write-Host "  FAIL $what : '$text' does not match /$pattern/" }
}

$cp866Wrapper = Join-Path $tmpRoot 'run-cp866.ps1'
Set-Content -LiteralPath $cp866Wrapper -Encoding utf8NoBOM -Value @'
[Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
$cp866 = [Text.Encoding]::GetEncoding(866)
[Console]::InputEncoding = $cp866
[Console]::OutputEncoding = $cp866
$cliPath = $args[0]
$cliArgs = @($args | Select-Object -Skip 1)
& $cliPath @cliArgs
exit $LASTEXITCODE
'@

function Invoke-ChildCli([string] $CliPath, [string[]] $CliArgs, [string] $StdinUtf8 = $null, [byte[]] $StdinBytes = $null) {
    $inBytes = if ($null -ne $StdinBytes) { $StdinBytes } elseif ($null -ne $StdinUtf8) { [Text.UTF8Encoding]::new($false).GetBytes($StdinUtf8) } else { $null }
    $psi = [Diagnostics.ProcessStartInfo]::new('pwsh')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($null -ne $inBytes) { $psi.RedirectStandardInput = $true }
    foreach ($a in @('-NoProfile', '-File', $cp866Wrapper, $CliPath) + $CliArgs) { [void]$psi.ArgumentList.Add($a) }
    $proc = [Diagnostics.Process]::Start($psi)
    $errTask = $proc.StandardError.ReadToEndAsync()
    if ($null -ne $inBytes) {
        $proc.StandardInput.BaseStream.Write($inBytes, 0, $inBytes.Length)
        $proc.StandardInput.BaseStream.Flush()
        $proc.StandardInput.Close()
    }
    $ms = [IO.MemoryStream]::new()
    $proc.StandardOutput.BaseStream.CopyTo($ms)
    $proc.WaitForExit()
    [void]$errTask.GetAwaiter().GetResult()
    return [pscustomobject]@{
        exitCode = $proc.ExitCode
        stdout   = [Text.UTF8Encoding]::new($false).GetString($ms.ToArray()).Trim()
    }
}

$server = Start-Job -ArgumentList $pipe -ScriptBlock {
    param($pipe)
    function ReadExact($s, $n) { $b = New-Object byte[] $n; $g = 0; while ($g -lt $n) { $r = $s.Read($b, $g, $n - $g); if ($r -le 0) { return $null }; $g += $r }; ,$b }
    $enc = New-Object Text.UTF8Encoding $false
    $replies = @('{"status":"done","id":"c1","jobId":"j1","result":{"ok":true,"phase":"menu"}}',
                 '{"status":"accepted","id":"c1","jobId":"j2"}',
                 '{"status":"running","jobId":"j2","id":"c1"}',
                 '{"status":"done","id":"c1","jobId":"j2","result":{"ok":true,"slow":true}}',
                 '{"status":"done","id":"c1","jobId":"j3","result":{"ok":true,"echo":"one"}}',
                 '{"status":"done","id":"c1","jobId":"j4","result":{"ok":true,"row":1}}',
                 '{"status":"done","id":"c1","jobId":"j5","result":{"ok":false,"error":"row 2 refused"}}',
                 '{"status":"done","id":"c1","jobId":"j6","result":{"ok":false,"code":"args","error":"pageSize must be 1..200"}}',
                 '{"status":"done","id":"c1","jobId":"j7","result":{"ok":true,"echo":"Привет мир"}}',
                 '{"status":"done","id":"c1","jobId":"j8","result":{"ok":true,"msg":"Привет мир"}}',
                 '{"status":"done","id":"c1","jobId":"j9","result":{"ok":true,"bom":"Привет БОМ"}}')
    $seen = @()
    foreach ($r in $replies) {
        $s = New-Object IO.Pipes.NamedPipeServerStream $pipe, ([IO.Pipes.PipeDirection]::InOut)
        $s.WaitForConnection()
        $len = [BitConverter]::ToInt32((ReadExact $s 4), 0)
        $seen += $enc.GetString((ReadExact $s $len))
        $body = $enc.GetBytes($r)
        $s.Write([BitConverter]::GetBytes([int]$body.Length), 0, 4); $s.Write($body, 0, $body.Length); $s.Flush(); $s.WaitForPipeDrain()
        $s.Dispose()
    }
    $seen
}
# Until the server's pipe exists (a cold Start-Job can take seconds; a fixed 700 ms sleep once let
# the first connect race it and burn its 30 s pipe timeout), bounded at 30 s.
$ready = (Get-Date).AddSeconds(30)
# Listed, never opened: File.Exists on a pipe CONNECTS to it and eats the server's first frame.
while (-not ([IO.Directory]::GetFiles('\\.\pipe\') -contains "\\.\pipe\$pipe") -and (Get-Date) -lt $ready) { Start-Sleep -Milliseconds 100 }

# The endpoint's pid is THIS pwsh, which Find-PPEndpoint would reject as not-the-game and sweep:
# every connect then refused and the server job waited forever for its frames. The hook admits
# exactly this pid; the 999999 file still goes through the real liveness check.
$env:PPCLI_TEST_ALIVE_PID = [string]$PID
$env:PPCLI_QUIET = '1'
$sent = @()
$cyrFile = Join-Path $tmpRoot 'cyrillic-call.json'
Set-Content -LiteralPath $cyrFile -Encoding utf8NoBOM -Value '{"op":"invoke","type":"T","member":"M","args":["Привет мир"]}'
$out6 = $null
$out7 = $null
$out8 = $null
try {
    $cli = Join-Path (Split-Path -Parent $PSScriptRoot) 'ppcli.ps1'
    $out1 = (& $cli connect state -PPRoot $fake 2>$null) -join "`n"
    $out2 = (& $cli connect console '{"command":"x","args":["y"]}' -PPRoot $fake -TimeoutSeconds 20 2>$null) -join "`n"
    $out3 = (& $cli connect ping '["one"]' -PPRoot $fake 2>$null) -join "`n"
    $out4 = (& $cli connect multi '[{"id":"a","verb":"state"},{"id":"b","verb":"call","args":{"op":"get"}}]' -PPRoot $fake 2>$null) -join "`n"
    $out5  = (& $cli connect items '{"h":"h1","pageSize":400}' -PPRoot $fake 2>$null) -join "`n"
    $code5 = $LASTEXITCODE
    $out6 = Invoke-ChildCli $cli @('connect', 'call', "@$cyrFile", '-PPRoot', $fake)
    $out7 = Invoke-ChildCli $cli @('connect', 'multi', '-', '-PPRoot', $fake) '[{"id":"ru","verb":"call","args":{"op":"invoke","type":"T","member":"M","args":["Привет мир"]}}]'
    $bomValidBytes = [byte[]]@(0xEF, 0xBB, 0xBF) + [Text.UTF8Encoding]::new($false).GetBytes('{"op":"invoke","type":"T","member":"M","args":["Привет БОМ"]}')
    $out8 = Invoke-ChildCli $cli @('connect', 'call', '-', '-PPRoot', $fake) -StdinBytes $bomValidBytes
    # Bounded: a client that sent fewer frames leaves the server blocked in WaitForConnection, and
    # the frame-count assertion below then reports it instead of this test hanging.
    if (Wait-Job -Job $server -Timeout 30) { $sent = @(Receive-Job -Job $server) }
    else { Write-Host '  server still waiting for frames after 30 s - the client sent fewer than expected' }
}
finally {
    Remove-Job $server -Force -ErrorAction SilentlyContinue
    $server = $null
    Remove-Item $ep -Force -ErrorAction SilentlyContinue
    $env:PPCLI_TEST_ALIVE_PID = $null
    $env:PPCLI_QUIET = $null
}

Write-Host "client pipetest ($(if ($Falsify) { 'FALSIFY' } else { 'normal' }))"

# ---------------------------------------------------------------- what came BACK
# A reply delivered inline, and one that only arrives after the accepted -> status poll. Both are
# read off the parsed object, so a client that printed the raw frame would fail here.
Assert-Match 'an inline done is unwrapped to its result' $out1 '"phase"\s*:\s*"menu"'
Assert-Value 'the inline result parses as an object'  (& { if ($out1) { (ConvertFrom-Json $out1).result.phase } }) 'menu'
Assert-Value 'accepted is polled through to done'     (& { if ($out2) { [string](ConvertFrom-Json $out2).result.slow } }) 'True'
# A finished reply carries no transport ids (0.3.0): `id` is always 'c1' and a done job's id is dead.
Assert-Value 'a done reply drops id and jobId' (& { if ($out1) { $o = ConvertFrom-Json $out1; "$($null -eq $o.PSObject.Properties['id'])/$($null -eq $o.PSObject.Properties['jobId'])" } }) 'True/True'
Assert-Value 'a polled done reply drops them too' (& { if ($out2) { [string]($null -eq (ConvertFrom-Json $out2).PSObject.Properties['jobId']) } }) 'True'
Assert-Value 'the ping reply is returned too'         (& { if ($out3) { [string](ConvertFrom-Json $out3).result.echo } }) 'one'

# ---------------------------------------------------------------- what went OUT on the wire
Assert-Match 'the endpoint token is sent'    $sent[0] '"token"\s*:\s*"cafebabecafebabe"'
Assert-Match 'the verb is sent'              $sent[0] '"verb"\s*:\s*"state"'
Assert-Match 'the command name survives'     $sent[1] '"command"\s*:\s*"x"'
Assert-Match 'the args array survives'       $sent[1] '"args"\s*:\s*\["y"\]'
# PowerShell unrolls a one-element array into a scalar; without -NoEnumerate this arrives as "one".
Assert-Match 'a single-element array stays an array' $sent[4] '"args"\s*:\s*\["one"\]'
Assert-Match 'the poll asks for status'      $sent[2] '"verb"\s*:\s*"status"'
Assert-Match 'the poll names the job it is waiting on' $sent[2] '"jobId"\s*:\s*"j2"'

# ---------------------------------------------------------------- connect multi: N verbs, ONE process
# One endpoint discovery, one token, two requests, and STILL exactly one JSON object on stdout.
Assert-Value 'multi answers for every request'   (& { if ($out4) { [string](ConvertFrom-Json $out4).count } }) '2'
Assert-Value 'multi keeps the caller ids'        (& { if ($out4) { ((ConvertFrom-Json $out4).results.id) -join ',' }}) 'a,b'
Assert-Value 'multi unwraps each reply'          (& { if ($out4) { [string](ConvertFrom-Json $out4).results[0].reply.result.row } }) '1'
# A refused row does NOT abort the run - an enumeration whose row 40 fails still wants rows 41-188.
Assert-Value 'a refused request is a result, not an abort' (& { if ($out4) { [string](ConvertFrom-Json $out4).failed } }) '1'
Assert-Value 'multi is not ok when a row refused' (& { if ($out4) { [string](ConvertFrom-Json $out4).ok } }) 'False'
Assert-Match 'multi sends the same token on every frame' $sent[6] '"token"\s*:\s*"cafebabecafebabe"'
Assert-Match 'multi sends the second verb'       $sent[6] '"verb"\s*:\s*"call"'

# ---------------------------------------------------------------- UTF-8 @file and stdin round-trip
Assert-Match 'connect call @file sends Cyrillic intact on the wire' $sent[8] 'Привет мир'
Assert-Match 'connect call @file writes Cyrillic as UTF-8 on redirected stdout' $out6.stdout 'Привет мир'
Assert-Value 'connect call @file parses Cyrillic reply cleanly' (& { if ($out6.stdout) { [string](ConvertFrom-Json $out6.stdout).result.echo } }) 'Привет мир'
Assert-Match 'connect multi - sends Cyrillic intact on the wire' $sent[9] 'Привет мир'
Assert-Match 'connect multi - writes Cyrillic as UTF-8 on redirected stdout' $out7.stdout 'Привет мир'
Assert-Value 'connect multi - parses Cyrillic reply cleanly' (& { if ($out7.stdout) { [string](ConvertFrom-Json $out7.stdout).results[0].reply.result.msg } }) 'Привет мир'
Assert-Match 'connect call - with UTF-8 BOM sends Cyrillic intact on the wire' $sent[10] 'Привет БОМ'
Assert-Value 'connect call - with UTF-8 BOM parses Cyrillic reply cleanly' (& { if ($out8.stdout) { [string](ConvertFrom-Json $out8.stdout).result.bom } }) 'Привет БОМ'

# Exactly eleven frames: a client that re-polled a job already reported done, or skipped the poll and
# printed 'accepted', both change this count - as would a multi that re-discovered the endpoint.
Assert-Value 'the client sent one frame per exchange' $sent.Count '11'

# ---------------------------------------------------------------- a refusal is not an empty page
# `items` refuses an out-of-range pageSize with ok:false and NO `items` key. Read off a process that
# exited 0, that is indistinguishable from a sweep that found nothing - which is how a bad argument
# once got read as "the asset is not loaded".
Assert-Value 'a refused verb carries no items key'  (& { if ($out5) { if ((ConvertFrom-Json $out5).result.PSObject.Properties['items']) { 'present' } else { 'absent' } } }) 'absent'
Assert-Value 'a refused verb keeps its code'        (& { if ($out5) { [string](ConvertFrom-Json $out5).result.code } }) 'args'
Assert-Value 'the refusal names the cap'            (& { if ($out5) { [string](ConvertFrom-Json $out5).result.error } }) 'pageSize must be 1..200'
Assert-Value 'a refused verb exits non-zero'        $code5 '1'

# PREVALIDATION, and the server is already gone - which is the point. The whole array is checked
# BEFORE row 1 is sent, so a bad row 2 must be refused by name even when there is no endpoint at all
# to send row 1 to. If the check ever slides back into the execution loop this reads
# 'no live PPBridge endpoint' instead, and row 1 will have been sent (and executed) first.
$bad = (& $cli connect multi '[{"id":"a","verb":"state"},{"id":"b"}]' -PPRoot $fake 2>$null) -join "`n"
# QUIET BY DEFAULT and the error ONCE (0.3.0): PPCLI_QUIET is unset here, and stdout+stderr together
# must still be exactly the one JSON line - no banner, no second copy of the refusal on stderr.
$both = @(& pwsh -NoProfile -File $cli connect multi '[{"id":"a","verb":"state"},{"id":"b"}]' -PPRoot $fake 2>&1)
Assert-Value 'an unasked-for run prints one line in total' $both.Count '1'
Assert-Match 'a malformed row is caught before anything is sent' $bad "request 2 .*'verb'"

# Invalid UTF-8 bytes in @file and stdin must be refused locally (exit 1, naming UTF-8) before any endpoint lookup.
$badUtf8Bytes = [byte[]]@(0x7B, 0x22, 0x61, 0x22, 0x3A, 0x22, 0xC0, 0x22, 0x7D)
$badUtf8File = Join-Path $tmpRoot 'bad-utf8.json'
[IO.File]::WriteAllBytes($badUtf8File, $badUtf8Bytes)
$badFileRes  = Invoke-ChildCli $cli @('connect', 'call', "@$badUtf8File", '-PPRoot', $fake)
$badStdinRes = Invoke-ChildCli $cli @('connect', 'call', '-', '-PPRoot', $fake) -StdinBytes $badUtf8Bytes
$badBomBytes = [byte[]]@(0xEF, 0xBB, 0xBF) + $badUtf8Bytes
$badBomRes   = Invoke-ChildCli $cli @('connect', 'call', '-', '-PPRoot', $fake) -StdinBytes $badBomBytes
$utf16Bytes  = [Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes('{"a":"ok"}')
$utf16Res    = Invoke-ChildCli $cli @('connect', 'call', '-', '-PPRoot', $fake) -StdinBytes $utf16Bytes
Assert-Value 'invalid UTF-8 @file exits 1' $badFileRes.exitCode '1'
Assert-Match 'invalid UTF-8 @file refuses locally naming UTF-8' $badFileRes.stdout 'UTF-8'
Assert-Value 'invalid UTF-8 stdin exits 1' $badStdinRes.exitCode '1'
Assert-Match 'invalid UTF-8 stdin refuses locally naming UTF-8' $badStdinRes.stdout 'UTF-8'
Assert-Value 'invalid UTF-8 with BOM on stdin exits 1' $badBomRes.exitCode '1'
Assert-Match 'invalid UTF-8 with BOM on stdin refuses locally naming UTF-8' $badBomRes.stdout 'UTF-8'
Assert-Value 'UTF-16LE with BOM on stdin exits 1' $utf16Res.exitCode '1'
Assert-Match 'UTF-16LE with BOM on stdin refuses locally naming UTF-8' $utf16Res.stdout 'UTF-8'

# ---------------------------------------------------------------- the endpoint directory
Assert-Value 'a dead endpoint file is swept' ($(if (Test-Path $stale) { 'survived' } else { 'swept' })) 'swept'
}
finally {
    if ($server) { Remove-Job $server -Force -ErrorAction SilentlyContinue }
    $env:PPCLI_TEST_ALIVE_PID = $null
    $env:PPCLI_QUIET = $null
    $env:LOCALAPPDATA = $origLocalAppData
    Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "passed=$($script:passed) failed=$($script:failed)"
if ($Falsify) {
    if ($script:passed -ne 0) { Write-Host "FALSIFY BROKEN: $($script:passed) assertion(s) passed against corrupted expectations"; exit 1 }
    Write-Host 'falsified: every assertion reported failure, so they are wired to something'
    exit 0
}
if ($script:failed -ne 0) { exit 1 }
exit 0
