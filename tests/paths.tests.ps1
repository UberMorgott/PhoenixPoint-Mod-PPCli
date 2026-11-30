<#
  Offline check for the first-run path: install discovery, profile discovery, and the two refusals a
  stranger hits before anything else. No game, no pipe, no framework.

      pwsh -NoProfile -File .\tests\paths.tests.ps1            # must exit 0
      pwsh -NoProfile -File .\tests\paths.tests.ps1 -Falsify   # must ALSO exit 0

  -Falsify corrupts every expectation on purpose and demands that EVERY assertion fails, for the
  same reason as resolve-names.tests.ps1: a helper that quietly passes on empty input has already
  cost this repo a day.
#>
param([switch] $Falsify)

$ErrorActionPreference = 'Stop'
$root  = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path $PSScriptRoot 'fixture-paths'
function Remove-Scratch { Remove-Item $scratch -Recurse -Force -ErrorAction SilentlyContinue }
Remove-Scratch

# Two fake Steam libraries and one that holds nothing, plus a fake install complete enough for the
# client's preflight to get as far as the arm marker (an exe, a deployed DLL, no marker).
$libA    = Join-Path $scratch 'libA'
$libB    = Join-Path $scratch 'libB'
$libNone = Join-Path $scratch 'libNone'
foreach ($lib in $libA, $libB) {
    $game = Join-Path $lib 'steamapps\common\Phoenix Point'
    New-Item -ItemType Directory -Force -Path (Join-Path $game 'Mods\PPBridge') | Out-Null
    Set-Content -Path (Join-Path $game 'PhoenixPointWin64.exe') -Value 'not really an exe' -Encoding utf8NoBOM
    Set-Content -Path (Join-Path $game 'Mods\PPBridge\PPBridge.dll') -Value 'not really a dll' -Encoding utf8NoBOM
}
New-Item -ItemType Directory -Force -Path $libNone | Out-Null
$installA = Join-Path $libA 'steamapps\common\Phoenix Point'

$profilesOne  = Join-Path $scratch 'profiles-one'
$profilesTwo  = Join-Path $scratch 'profiles-two'
$profilesNone = Join-Path $scratch 'profiles-none'
New-Item -ItemType Directory -Force -Path (Join-Path $profilesOne '11111111111111111') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $profilesTwo '11111111111111111') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $profilesTwo '22222222222222222') | Out-Null
New-Item -ItemType Directory -Force -Path $profilesNone | Out-Null

. (Join-Path $root 'paths.ps1')

try {

$script:passed = 0
$script:failed = 0

function Assert-Value([string] $what, $actual, [string] $expected) {
    if ($Falsify) { $expected = $expected + '~falsified' }
    if ([string]$actual -ceq $expected) { $script:passed++; Write-Host "  ok   $what" }
    else { $script:failed++; Write-Host "  FAIL $what : got '$actual', wanted '$expected'" }
}

# The refusal TEXT is asserted, not just "it threw": every one of these paths can throw for an
# unrelated reason, and a refusal that does not name the fix is the bug being guarded against.
function Assert-Refusal([string] $what, [string] $mustSay, [scriptblock] $body) {
    if ($Falsify) { $mustSay = $mustSay + '~falsified' }
    try { & $body | Out-Null }
    catch {
        $msg = $_.Exception.Message
        if ($msg -like "*$mustSay*") { $script:passed++; Write-Host "  ok   $what"; return }
        $script:failed++; Write-Host "  FAIL $what : refused, but never said '$mustSay' - $msg"; return
    }
    $script:failed++
    Write-Host "  FAIL $what : nothing was thrown"
}

Write-Host "paths ($(if ($Falsify) { 'FALSIFY' } else { 'normal' }))"

Assert-Value 'an install is a folder with PhoenixPointWin64.exe in it' `
    (Test-PPInstall $installA) 'True'
Assert-Value 'a folder without the exe is not an install' `
    ([bool](Test-PPInstall $libNone)) 'False'

Assert-Value 'exactly one library with a game is the answer' `
    (Find-PPInstall @($libNone, $libA)) ((Get-Item $installA).FullName)
Assert-Refusal 'no install anywhere refuses and names -PPRoot' '-PPRoot' `
    { Find-PPInstall @($libNone) }
Assert-Refusal 'two installs refuse rather than pick one' '2 Phoenix Point installs found' `
    { Find-PPInstall @($libA, $libB) }

# The pin is what stops a bare `deploy` writing into the install Steam happens to know about, which
# on a machine with a separate automation copy is the game its owner plays.
$pinGood = Join-Path $scratch 'pin-good.txt'
$pinBad  = Join-Path $scratch 'pin-bad.txt'
Set-Content -Path $pinGood -Value $installA -Encoding utf8NoBOM
Set-Content -Path $pinBad  -Value $libNone  -Encoding utf8NoBOM
Assert-Value 'no pin file at all leaves discovery exactly as it was' `
    ([string](Get-PPPinnedInstall (Join-Path $scratch 'pin-absent.txt'))) ''
Assert-Value 'a pin file names the install to automate' `
    (Get-PPPinnedInstall $pinGood) ((Get-Item $installA).FullName)
Assert-Refusal 'a pin pointing at something that is not an install refuses, and names how to undo it' 'Remove-Item' `
    { Get-PPPinnedInstall $pinBad }

# The false promise this replaced: the docs said discovery refuses when it cannot pick one install.
# It only ever sees Steam's own libraries, so an automation copy outside them is invisible and the
# single install it does find - the one its owner plays - is written to without a word.
Assert-Value 'an unpinned install is announced as the one you play' `
    ($(if ((Format-InstallOrigin '') -clike '*you PLAY*') { 'says so' } else { "wrong:$(Format-InstallOrigin '')" })) 'says so'
Assert-Value 'a pinned install is announced as pinned instead' `
    (Format-InstallOrigin $installA) 'pinned in ppcli-install.txt'

# The incident this guards: a deploy with no -PPRoot went to the play install because discovery found it.
$installB = Join-Path $libB 'steamapps\common\Phoenix Point'
$gateOut = & pwsh -NoProfile -File (Join-Path $root 'deploy.ps1') -PPRoot $installB -PinFile $pinGood 2>&1
Assert-Value 'deploy refuses an install other than the pinned one, and names -Force' `
    ($(if ("$gateOut" -like '*-Force*') { 'refused' } else { "wrong:$gateOut" })) 'refused'
Assert-Value 'the refused deploy wrote nothing into it' `
    ([bool](Test-Path (Join-Path $installB 'Mods\PPBridge\meta.json'))) 'False'

# THE FALSE POSITIVE THIS REPLACED: the preflight used to ask whether 'com.morgott.PPBridge' appeared
# ANYWHERE in Options.jopt. A mod that is present but switched OFF still leaves its id in the file, so
# the check passed and the run went on to launch a game where the mod loads and says nothing - the one
# failure the preflight exists to catch. $joptOff is exactly that file: the id is in it, and it is not
# in MOD_ACTIVATED.
$joptShape = @'
{"Version":1,"Contents":{"Objects":[
 {"ObjectID":1,"TopLevel":true,"ObjectValue":{"CollectionValues":[
   {"Key":"IsModsOpenedFirstTime","Value":{"ObjectID":9}},
   {"Key":"MOD_ACTIVATED","Value":{"ObjectID":17}}]}},
 {"ObjectID":9,"TopLevel":false,"ObjectValue":{"BoxedValue":true}},
 {"ObjectID":17,"TopLevel":false,"ObjectValue":{
   "ArrayDimensions":{"CollectionValues":[__N__]},"CollectionValues":[__LIST__]}},
 {"ObjectID":18,"TopLevel":false,"ObjectValue":{"BoxedValue":"last mod seen: com.morgott.PPBridge"}}]}}
'@
$joptOn  = Join-Path $scratch 'Options-on.jopt'
$joptOff = Join-Path $scratch 'Options-off.jopt'
Set-Content -Path $joptOn -Encoding utf8NoBOM -Value ($joptShape -replace '__N__', '2' -replace '__LIST__', '"phoenixrising.tftv","com.morgott.PPBridge"')
Set-Content -Path $joptOff -Encoding utf8NoBOM -Value ($joptShape -replace '__N__', '1' -replace '__LIST__', '"phoenixrising.tftv"')

Assert-Value 'an id inside MOD_ACTIVATED reads as activated' `
    (Test-ModActivated $joptOn 'com.morgott.PPBridge') 'True'
Assert-Value 'an id that is only MENTIONED in the file is not activated' `
    ([bool](Test-ModActivated $joptOff 'com.morgott.PPBridge')) 'False'
Assert-Value 'another mod in the array is not this one' `
    ([bool](Test-ModActivated $joptOn 'com.morgott.NotInstalled')) 'False'
Assert-Value 'no profile file at all is not activated' `
    ([bool](Test-ModActivated (Join-Path $scratch 'no-such.jopt') 'com.morgott.PPBridge')) 'False'

Assert-Value 'exactly one profile directory is the answer' `
    (Find-PPProfileId $profilesOne) '11111111111111111'
Assert-Refusal 'no profile refuses and names -ProfileId' '-ProfileId' `
    { Find-PPProfileId $profilesNone }
Assert-Refusal 'two profiles refuse rather than pick one' '2 Steam profiles' `
    { Find-PPProfileId $profilesTwo }

# Line 2 of the pin is the install's own profile, so a script no longer threads -ProfileId everywhere.
$pinProf = Join-Path $scratch 'pin-profile.txt'
$pinProfBad = Join-Path $scratch 'pin-profile-bad.txt'
$pinProfMissing = Join-Path $scratch 'pin-profile-missing.txt'
Set-Content -Path $pinProf        -Encoding utf8NoBOM -Value @($installA, '22222222222222222')
Set-Content -Path $pinProfBad     -Encoding utf8NoBOM -Value @($installA, 'not-a-steam-id')
Set-Content -Path $pinProfMissing -Encoding utf8NoBOM -Value @($installA, '99999999999999999')
Assert-Value 'a second pin line is the profile that install writes' `
    (Find-PPProfileId $profilesTwo $pinProf) '22222222222222222'
Assert-Value 'a pin with only a path still resolves the install' `
    (Get-PPPinnedInstall $pinProf) ((Get-Item $installA).FullName)
Assert-Value 'no second line leaves profile discovery exactly as it was' `
    ([string](Get-PPPinnedProfileId $pinGood $profilesOne)) ''
Assert-Refusal 'a pinned profile that is not a SteamID64 refuses' 'not a SteamID64' `
    { Find-PPProfileId $profilesTwo $pinProfBad }
Assert-Refusal 'a pinned profile with no directory refuses instead of falling back' 'no directory under' `
    { Find-PPProfileId $profilesTwo $pinProfMissing }

# THE CROSS-INSTALL DEFECT: line 2 is line 1's profile. An explicit -PPRoot naming ANOTHER install
# used to get the pinned profile anyway, which points the run at the wrong profile and reads exactly
# like the mod not being activated.
Assert-Value 'the pinned profile still applies to the install line 1 names' `
    (Find-PPProfileId $profilesTwo $pinProf $installA) '22222222222222222'
Assert-Refusal 'a pinned profile is NOT the default for a different install' '2 Steam profiles' `
    { Find-PPProfileId $profilesTwo $pinProf $installB }

$pinExtra = Join-Path $scratch 'pin-three-lines.txt'
Set-Content -Path $pinExtra -Encoding utf8NoBOM -Value @($installA, '22222222222222222', 'D:\somewhere-else')
Assert-Refusal 'a third pin line refuses instead of being ignored' 'at most two' `
    { Get-PPPinLines $pinExtra }

# deploy into a path that is not an install used to SUCCEED, creating Mods\PPBridge under it and
# reading exactly like a working deploy.
$deployOut = & pwsh -NoProfile -File (Join-Path $root 'deploy.ps1') -PPRoot $libNone 2>&1
Assert-Value 'deploy refuses a target that is not an install' `
    ($(if ("$deployOut" -like '*No Phoenix Point at*') { 'refused' } else { "wrong:$deployOut" })) 'refused'
Assert-Value 'the refused deploy created no Mods folder' `
    ([bool](Test-Path (Join-Path $libNone 'Mods'))) 'False'

# The endpoint is opt-in: deployed and activated is not armed.
$armOut = & pwsh -NoProfile -File (Join-Path $root 'ppcli.ps1') run ping -PPRoot $installA 2>$null
$armErr = $null
try { $armErr = [string]::Join('', @($armOut)) | ConvertFrom-Json } catch { }
Assert-Value 'an unarmed install is refused by name, before anything is launched' `
    ($(if ($armErr.error -like '*ppcli-enabled*') { 'named' } else { "wrong:$armOut" })) 'named'

# MUTATE GUARD. `act` use/endTurn against a Steam library install (the game the user PLAYS) is
# refused before any endpoint lookup; reads are not; the walk reaches nested plan bodies.
Assert-Value 'a steamapps\common install is the main install' ([string](Test-PPMainInstall $installA)) 'True'
Assert-Value 'an automation copy is not the main install' ([string](Test-PPMainInstall 'D:\PP-Instance2')) 'False'
Assert-Value 'act use mutates' ([string](Test-ActMutates ('{"use":{"ability":"move"}}' | ConvertFrom-Json) 'act')) 'True'
Assert-Value 'act squad is a read' ([string](Test-ActMutates ('{"squad":true}' | ConvertFrom-Json) 'act')) 'False'
Assert-Value 'a use nested in repeat/finally of a plan is found' `
    ([string](Test-ActMutates ('{"steps":[{"verb":"repeat","args":{"steps":[{"verb":"ping"}]}}],"finally":[{"verb":"act","args":{"endTurn":true}}]}' | ConvertFrom-Json -NoEnumerate))) 'True'
Assert-Value 'a plan of reads is not a mutation' `
    ([string](Test-ActMutates ('{"steps":[{"verb":"act","args":{"list":{}}},{"verb":"call","args":{"use":1}}]}' | ConvertFrom-Json -NoEnumerate))) 'False'
Assert-Value 'a multi array with an endTurn is found' `
    ([string](Test-ActMutates ('[{"verb":"state"},{"verb":"act","args":{"endTurn":true}}]' | ConvertFrom-Json -NoEnumerate))) 'True'
Assert-Value 'ui click mutates' ([string](Test-ActMutates ('{"click":{"label":"Back"}}' | ConvertFrom-Json) 'ui')) 'True'
Assert-Value 'ui tree is a read' ([string](Test-ActMutates ('{"tree":{"match":"click"}}' | ConvertFrom-Json) 'ui')) 'False'
Assert-Value 'a ui click nested in a plan is found' `
    ([string](Test-ActMutates ('{"steps":[{"verb":"ui","args":{"tree":{}}}],"finally":[{"verb":"ui","args":{"click":{"path":"~/A/B"}}}]}' | ConvertFrom-Json -NoEnumerate))) 'True'
Assert-Value 'a click key under another verb is not a ui click' `
    ([string](Test-ActMutates ('{"steps":[{"verb":"call","args":{"click":1}}]}' | ConvertFrom-Json -NoEnumerate))) 'False'

$mutOut = & pwsh -NoProfile -File (Join-Path $root 'ppcli.ps1') connect act '{"endTurn":true}' -PPRoot $installA 2>$null
$mutErr = $null
try { $mutErr = [string]::Join('', @($mutOut)) | ConvertFrom-Json } catch { }
Assert-Value 'act endTurn on the played install is refused, naming -AllowMutate' `
    ($(if ($mutErr.error -like '*-AllowMutate*') { 'refused' } else { "wrong:$mutOut" })) 'refused'
$uiOut = & pwsh -NoProfile -File (Join-Path $root 'ppcli.ps1') connect ui '{"click":{"label":"Back"}}' -PPRoot $installA 2>$null
$uiErr = $null
try { $uiErr = [string]::Join('', @($uiOut)) | ConvertFrom-Json } catch { }
Assert-Value 'ui click on the played install is refused, naming -AllowMutate' `
    ($(if ($uiErr.error -like '*-AllowMutate*') { 'refused' } else { "wrong:$uiOut" })) 'refused'
$readOut = & pwsh -NoProfile -File (Join-Path $root 'ppcli.ps1') connect act '{"squad":true}' -PPRoot $installA 2>$null
$readErr = $null
try { $readErr = [string]::Join('', @($readOut)) | ConvertFrom-Json } catch { }
Assert-Value 'an act read on the played install passes the guard (then finds no endpoint)' `
    ($(if ($readErr.error -notlike '*-AllowMutate*') { 'passed' } else { "wrong:$readOut" })) 'passed'
$allowOut = & pwsh -NoProfile -File (Join-Path $root 'ppcli.ps1') connect act '{"endTurn":true}' -PPRoot $installA -AllowMutate 2>$null
$allowErr = $null
try { $allowErr = [string]::Join('', @($allowOut)) | ConvertFrom-Json } catch { }
Assert-Value '-AllowMutate lets it through the guard' `
    ($(if ($allowErr.error -notlike '*-AllowMutate*') { 'passed' } else { "wrong:$allowOut" })) 'passed'
$planFile = Join-Path $scratch 'turn.json'
Set-Content -Path $planFile -Encoding utf8NoBOM -Value '{"steps":[{"id":"a","verb":"repeat","args":{"times":2,"steps":[{"id":"u","verb":"act","args":{"use":{"ability":"move"}}}]}}],"finally":[]}'
$planOut = & pwsh -NoProfile -File (Join-Path $root 'ppcli.ps1') plan $planFile -PPRoot $installA 2>$null
$planErr = $null
try { $planErr = [string]::Join('', @($planOut)) | ConvertFrom-Json } catch { }
Assert-Value 'a plan with a nested act use on the played install is refused' `
    ($(if ($planErr.error -like '*-AllowMutate*') { 'refused' } else { "wrong:$planOut" })) 'refused'

# ENDPOINT DISCOVERY & SWEEP (Find-PPEndpoint). Sweep ONLY dead or non-game PIDs; never delete a
# live PhoenixPointWin64 endpoint file on mismatch, corrupt JSON, or unreadable Path; never leak token.
$epCases = Join-Path $scratch 'endpoints'
$epExeA = Join-Path $installA 'PhoenixPointWin64.exe'
$mockProcs = @{
    4101 = [pscustomobject]@{ Id = 4101; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date).AddMinutes(-1) }
    4102 = [pscustomobject]@{ Id = 4102; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date).AddMinutes(-1) }
    4103 = [pscustomobject]@{ Id = 4103; Name = 'PhoenixPointWin64'; Path = $null;   StartTime = (Get-Date).AddMinutes(-1) }
    4105 = [pscustomobject]@{ Id = 4105; Name = 'notepad';           Path = 'C:\Windows\notepad.exe'; StartTime = (Get-Date).AddMinutes(-1) }
    4106 = [pscustomobject]@{ Id = 4106; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date).AddMinutes(-1) }
    4107 = [pscustomobject]@{ Id = 4107; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date).AddMinutes(-1) }
    4108 = [pscustomobject]@{ Id = 4108; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date).AddMinutes(-1) }
    4109 = [pscustomobject]@{ Id = 4109; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date) }
    4110 = [pscustomobject]@{ Id = 4110; Name = 'PhoenixPointWin64'; Path = $epExeA; StartTime = (Get-Date).AddMinutes(-5) }
}
$getProc = { param([int]$Id) $mockProcs[$Id] }

# 1. Live game with mismatched Workshop install path -> kept, clear refusal, token never leaked.
$epDir1 = Join-Path $epCases 'mismatch'
New-Item -ItemType Directory -Force -Path $epDir1 | Out-Null
$epFile1 = Join-Path $epDir1 '4101.json'
Set-Content -LiteralPath $epFile1 -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4101'; pid = 4101; install = 'C:\Steam\steamapps\workshop\content'
    protocol = 'ppcli/1'; build = '01234567'; token = 'SECRET_TOKEN_NEVER_LEAK'
} | ConvertTo-Json -Compress)
$mismatchErr = ''
try { Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir1 -GetProcess $getProc | Out-Null }
catch { $mismatchErr = $_.Exception.Message }
Assert-Value 'mismatched live game endpoint file survives' ([bool](Test-Path -LiteralPath $epFile1)) 'True'
Assert-Value 'mismatched live endpoint refusal names mismatch and update/restart' `
    ($(if ($mismatchErr -like '*does not match*' -and $mismatchErr -like '*update PPBridge and restart*') { 'named' } else { "wrong:$mismatchErr" })) 'named'
Assert-Value 'mismatched live endpoint refusal does not leak token' ([bool]($mismatchErr -like '*SECRET_TOKEN_NEVER_LEAK*')) 'False'

# 2. Live game with corrupt/unreadable JSON -> kept, never swept.
$epDir2 = Join-Path $epCases 'corrupt'
New-Item -ItemType Directory -Force -Path $epDir2 | Out-Null
$epFile2 = Join-Path $epDir2 '4102.json'
Set-Content -LiteralPath $epFile2 -Encoding utf8NoBOM -Value '{not valid json'
Assert-Refusal 'corrupt JSON for live game refuses and reports kept file' 'unreadable or corrupt JSON' `
    { Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir2 -GetProcess $getProc }
Assert-Value 'corrupt JSON endpoint file for live game survives' ([bool](Test-Path -LiteralPath $epFile2)) 'True'

# 3. Live game with unreadable process Path -> kept, not selected.
$epDir3 = Join-Path $epCases 'nopath'
New-Item -ItemType Directory -Force -Path $epDir3 | Out-Null
$epFile3 = Join-Path $epDir3 '4103.json'
Set-Content -LiteralPath $epFile3 -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4103'; pid = 4103; install = $installA; protocol = 'ppcli/1'; build = '01234567'; token = 'tok3'
} | ConvertTo-Json -Compress)
Assert-Refusal 'live game with unreadable Path is not selected' 'could not read process Path' `
    { Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir3 -GetProcess $getProc }
Assert-Value 'endpoint file with unreadable process Path survives' ([bool](Test-Path -LiteralPath $epFile3)) 'True'

# 4. Dead PID and non-game PID (notepad) -> both swept; refusal names Steam Workshop arm path.
$epDir4 = Join-Path $epCases 'stale'
New-Item -ItemType Directory -Force -Path $epDir4 | Out-Null
$epFileDead = Join-Path $epDir4 '4104.json'
$epFileNotepad = Join-Path $epDir4 '4105.json'
Set-Content -LiteralPath $epFileDead -Encoding utf8NoBOM -Value '{"pipe":"dead","pid":4104,"install":"C:\\Gone","token":"t"}'
Set-Content -LiteralPath $epFileNotepad -Encoding utf8NoBOM -Value '{"pipe":"pad","pid":4105,"install":"C:\\Gone","token":"t"}'
Assert-Refusal 'no live endpoint refuses and names Workshop arm path' '3814071565\ppcli-enabled' `
    { Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir4 -GetProcess $getProc }
Assert-Value 'dead PID endpoint file is swept' ([bool](Test-Path -LiteralPath $epFileDead)) 'False'
Assert-Value 'non-game PID endpoint file is swept' ([bool](Test-Path -LiteralPath $epFileNotepad)) 'False'

# 5. Matching live PhoenixPointWin64 with trailing-slash and case-diff path -> selected cleanly.
$epDir5 = Join-Path $epCases 'match'
New-Item -ItemType Directory -Force -Path $epDir5 | Out-Null
$epFile5 = Join-Path $epDir5 '4106.json'
Set-Content -LiteralPath $epFile5 -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4106'; pid = 4106; install = ($installA.ToUpper() + '\'); protocol = 'ppcli/1'; build = '01234567'; token = 'tok6'
} | ConvertTo-Json -Compress)
$foundEp = Find-PPEndpoint -PPRoot ($installA.ToLower() + '/') -EndpointDir $epDir5 -GetProcess $getProc
Assert-Value 'matching live endpoint with trailing-slash and case-diff path is selected' $foundEp.pipe 'ppcli-4106'

# 6. Corrupt install containing \u0000 and missing pipe/token do not block a healthy endpoint in the same dir.
$epDir6 = Join-Path $epCases 'corrupt-alongside-healthy'
New-Item -ItemType Directory -Force -Path $epDir6 | Out-Null
$epFile6Nul = Join-Path $epDir6 '4107.json'
$epFile6Missing = Join-Path $epDir6 '4108.json'
$epFile6Good = Join-Path $epDir6 '4106.json'
Set-Content -LiteralPath $epFile6Nul -Encoding utf8NoBOM -Value '{"pipe":"ppcli-4107","pid":4107,"install":"C:\\Bad\u0000Path","protocol":"ppcli/1","build":"01234567","token":"tok7"}'
Set-Content -LiteralPath $epFile6Missing -Encoding utf8NoBOM -Value (@{
    pid = 4108; install = $installA; protocol = 'ppcli/1'; build = '01234567'
} | ConvertTo-Json -Compress)
Set-Content -LiteralPath $epFile6Good -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4106'; pid = 4106; install = $installA; protocol = 'ppcli/1'; build = '01234567'; token = 'tok6'
} | ConvertTo-Json -Compress)
$foundEp6 = Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir6 -GetProcess $getProc
Assert-Value 'corrupt NUL install and missing pipe/token do not block healthy endpoint' $foundEp6.pipe 'ppcli-4106'
Assert-Value 'NUL-install live endpoint file survives' ([bool](Test-Path -LiteralPath $epFile6Nul)) 'True'
Assert-Value 'missing-pipe/token live endpoint file survives' ([bool](Test-Path -LiteralPath $epFile6Missing)) 'True'

# 7. Recycled PID: endpoint LastWriteTimeUtc predating process StartTime is skipped in favor of a valid endpoint.
$epDir7 = Join-Path $epCases 'recycled-pid'
New-Item -ItemType Directory -Force -Path $epDir7 | Out-Null
$epFile7Old = Join-Path $epDir7 '4109.json'
$epFile7Valid = Join-Path $epDir7 '4110.json'
Set-Content -LiteralPath $epFile7Old -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4109-old'; pid = 4109; install = $installA; protocol = 'ppcli/1'; build = '01234567'; token = 'tok9'
} | ConvertTo-Json -Compress)
[IO.File]::SetLastWriteTimeUtc($epFile7Old, (Get-Date).ToUniversalTime().AddMinutes(-10))
Set-Content -LiteralPath $epFile7Valid -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4110-valid'; pid = 4110; install = $installA; protocol = 'ppcli/1'; build = '01234567'; token = 'tok10'
} | ConvertTo-Json -Compress)
$foundEp7 = Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir7 -GetProcess $getProc
Assert-Value 'endpoint predating process StartTime is skipped in favor of valid endpoint' $foundEp7.pipe 'ppcli-4110-valid'
Assert-Value 'predating endpoint for live game is not swept' ([bool](Test-Path -LiteralPath $epFile7Old)) 'True'

$epDir7Solo = Join-Path $epCases 'recycled-pid-solo'
New-Item -ItemType Directory -Force -Path $epDir7Solo | Out-Null
$epFile7Solo = Join-Path $epDir7Solo '4109.json'
Set-Content -LiteralPath $epFile7Solo -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4109-old'; pid = 4109; install = $installA; protocol = 'ppcli/1'; build = '01234567'; token = 'tok9'
} | ConvertTo-Json -Compress)
[IO.File]::SetLastWriteTimeUtc($epFile7Solo, (Get-Date).ToUniversalTime().AddMinutes(-10))
Assert-Refusal 'solo predating endpoint refuses with timestamp reason' 'endpoint predates process start' `
    { Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir7Solo -GetProcess $getProc }

# 8. EndpointDir containing [1] brackets resolves normally (literal path, no wildcard expansion).
$epDir8 = Join-Path $epCases 'dir[1]'
[void][IO.Directory]::CreateDirectory($epDir8)
$epFile8 = Join-Path $epDir8 '4106.json'
Set-Content -LiteralPath $epFile8 -Encoding utf8NoBOM -Value (@{
    pipe = 'ppcli-4106'; pid = 4106; install = $installA; protocol = 'ppcli/1'; build = '01234567'; token = 'tok6'
} | ConvertTo-Json -Compress)
$foundEp8 = Find-PPEndpoint -PPRoot $installA -EndpointDir $epDir8 -GetProcess $getProc
Assert-Value 'endpoint dir with [1] brackets resolves normally' $foundEp8.pipe 'ppcli-4106'

}
finally { Remove-Scratch }

Write-Host "passed=$($script:passed) failed=$($script:failed)"
if ($Falsify) {
    if ($script:passed -ne 0) { Write-Host "FALSIFY BROKEN: $($script:passed) assertion(s) passed against corrupted expectations"; exit 1 }
    Write-Host 'falsified: every assertion reported failure, so they are wired to something'
    exit 0
}
if ($script:failed -ne 0) { exit 1 }
exit 0
