<#
  Where Phoenix Point and its profile actually are on THIS machine.

  Dot-sourced by ppcli.ps1 and deploy.ps1 - it defines functions and runs nothing.
  Nothing here is ever a default baked into a parameter: an install path or a Steam id that is right
  on one machine is a first-run failure on every other one.
#>

function Test-PPInstall([string] $Path) {
    return $Path -and (Test-Path (Join-Path $Path 'PhoenixPointWin64.exe'))
}

<#
  The Steam client's own record of where its libraries are, never a guessed list of drive letters:
  HKCU\Software\Valve\Steam\SteamPath is the client, and steamapps\libraryfolders.vdf lists every
  other library it manages. Exactly one hit is an answer; zero or several is a question only the
  caller can settle, so both refuse by name instead of picking.

  -Roots exists so the offline test can hand this function a library list; nothing else passes it.
#>
<#
  The install THIS MACHINE automates, remembered once instead of rediscovered.

  Steam discovery is right for a stranger with exactly one install and wrong for anyone who keeps a
  separate copy for automation: it finds the REAL Steam install - the game the user actually plays -
  and a bare `deploy` then writes into it. One optional line in `ppcli-install.txt` beside this
  script settles it, and a machine without that file behaves exactly as before.

  -PinFile exists so the offline test can point at a fixture; nothing else passes it.
  ponytail: one path, one line. A machine that needs two automation installs names them with -PPRoot.

  LINE 2 is OPTIONAL and is that install's SteamID64 profile. An install and the profile it writes
  are one fact, not two: with only the path pinned, every helper script had to thread
  `-ProfileId <SteamID64>` through every call. Absent, nothing changes - discovery still refuses
  when a machine has more than one profile, which is the right answer to a question only the owner
  can settle.
#>
function Get-PPPinLines([string] $PinFile) {
    $pin = $PinFile ? $PinFile : (Join-Path $PSScriptRoot 'ppcli-install.txt')
    if (-not (Test-Path $pin)) { return @() }
    $lines = @(Get-Content $pin | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
    # A third line is not a comment and not a fact this file knows - silently ignoring it is how a
    # pin that means something else than its owner thinks goes unnoticed.
    if ($lines.Count -gt 2) {
        throw ("REFUSED: $pin has $($lines.Count) content lines; it holds at most two - line 1 = install path, " +
               'line 2 = that install profile id (SteamID64). Blank lines and # comments are ignored.')
    }
    return $lines
}

# Two paths naming the same folder, without requiring either to exist: an explicit -PPRoot is compared
# against pin line 1 before line 2 may be believed.
function Test-PPSamePath([string] $a, [string] $b) {
    if (-not $a -or -not $b) { return $false }
    try {
        return ([IO.Path]::GetFullPath($a).TrimEnd('\', '/') -ieq [IO.Path]::GetFullPath($b).TrimEnd('\', '/'))
    } catch {
        return $false
    }
}

function Get-PPPinnedInstall([string] $PinFile) {
    $pin = $PinFile ? $PinFile : (Join-Path $PSScriptRoot 'ppcli-install.txt')
    $lines = @(Get-PPPinLines $PinFile)
    if ($lines.Count -eq 0) { return $null }
    $path = $lines[0]
    # A stale pin must not silently fall back to discovery - that is the incident this file prevents.
    if (-not (Test-PPInstall $path)) {
        throw ("REFUSED: $pin pins '$path', which has no PhoenixPointWin64.exe in it. Point it at the " +
               "install you automate, or delete it to go back to Steam discovery: Remove-Item '$pin'.")
    }
    return (Get-Item $path).FullName
}

<#
  How the install about to be written to was CHOSEN, said out loud.

  The refusal the docs used to promise - "discovery could not decide, name one" - only ever fires on
  a machine with two installs that Steam BOTH knows about. An automation copy outside a Steam library
  is invisible to discovery, so it sees exactly one install and proceeds, and that one is the game its
  owner plays. No prompt: a stranger with one install is right, and a confirmation there would be
  ceremony on the documented first run. Naming the target loudly is the honest half.
#>
function Format-InstallOrigin([string] $Pinned) {
    if ($Pinned) { return 'pinned in ppcli-install.txt' }
    return ('discovered through Steam - this is the install you PLAY. Keep a separate copy for ' +
            'automation? Put its path in ppcli-install.txt beside ppcli.ps1 and it becomes the default')
}

<#
  The install a human PLAYS: any Steam library copy (`...\steamapps\common\...`). Automation runs on a
  side-by-side copy (ppcli-install.txt, e.g. D:\PP-Instance2); a mutating `act` or `ui click` against this
  one would play the user's real turn / press their real screens, so the client refuses it unless -AllowMutate.
#>
function Test-PPMainInstall([string] $Path) {
    if (-not $Path) { return $false }
    return ([IO.Path]::GetFullPath($Path) -replace '/', '\') -match '(?i)\\steamapps\\common\\'
}

<#
  Does this request (a verb + args, a `multi` array, a plan object, a batch array) contain an `act`
  that CHANGES the game - `use` or `endTurn` - or a `ui` `click`? `act list/squad` and `ui tree` are
  reads. Walks every nested object, so a plan's steps, `repeat` bodies and `finally` are all covered.
#>
$script:MutatingKeys = @{ act = @('use', 'endTurn'); ui = @('click') }
function Test-ActMutates($Node, [string] $Verb = '') {
    if ($Verb -and $script:MutatingKeys.ContainsKey($Verb) -and $null -ne $Node) {
        foreach ($k in $script:MutatingKeys[$Verb]) { if ($Node.PSObject.Properties[$k] -or ($Node -is [hashtable] -and $Node.ContainsKey($k))) { return $true } }
        return $false
    }
    if ($null -eq $Node -or $Node -is [string] -or $Node -is [ValueType]) { return $false }
    if ($Node -is [Collections.IEnumerable] -and $Node -isnot [Collections.IDictionary]) {
        foreach ($e in $Node) { if (Test-ActMutates $e) { return $true } }
        return $false
    }
    $props = if ($Node -is [Collections.IDictionary]) { @($Node.Keys | ForEach-Object { [pscustomobject]@{ Name = $_; Value = $Node[$_] } }) }
             else { @($Node.PSObject.Properties) }
    $v = @($props | Where-Object Name -eq 'verb')
    if ($v.Count -eq 1 -and $v[0].Value -is [string] -and $script:MutatingKeys.ContainsKey($v[0].Value)) {
        $a = @($props | Where-Object Name -eq 'args')
        if ($a.Count -eq 1 -and (Test-ActMutates $a[0].Value $v[0].Value)) { return $true }
    }
    foreach ($p in $props) { if (Test-ActMutates $p.Value) { return $true } }
    return $false
}

function Find-PPInstall([string[]] $Roots) {
    if (-not $Roots) {
        $pinned = Get-PPPinnedInstall
        if ($pinned) { return $pinned }
    }
    # NOT named $roots: PowerShell variable names are case-insensitive, so a local $roots IS the
    # $Roots parameter and clearing it silently threw the caller's list away.
    $libraries = @()
    $steam = $null
    if ($Roots) { $libraries = @($Roots); $steam = '(supplied)' }
    else {
        $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction Ignore).SteamPath
        if ($steam) {
            $libraries += $steam
            $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
            # The VDF is read with one regex, not parsed: "path" is the only key here that matters
            # and its value is a JSON-style escaped Windows path.
            if (Test-Path $vdf) {
                foreach ($m in [regex]::Matches((Get-Content -Raw $vdf), '"path"\s*"([^"]+)"')) {
                    $libraries += ($m.Groups[1].Value -replace '\\\\', '\')
                }
            }
        }
    }

    $hits = New-Object Collections.Generic.List[string]
    foreach ($r in $libraries) {
        $p = Join-Path $r 'steamapps\common\Phoenix Point'
        if (-not (Test-PPInstall $p)) { continue }
        $full = (Get-Item $p).FullName
        if (-not $hits.Contains($full)) { $hits.Add($full) }
    }

    if ($hits.Count -eq 1) { return $hits[0] }
    if ($hits.Count -eq 0) {
        throw ("REFUSED: no Phoenix Point install found through Steam" +
               ($steam ? " (library list: $steam\steamapps\libraryfolders.vdf)" : ' (Steam is not registered under HKCU\Software\Valve\Steam)') +
               ". Pass -PPRoot '<folder containing PhoenixPointWin64.exe>'.")
    }
    throw ("REFUSED: $($hits.Count) Phoenix Point installs found (" + ($hits -join ', ') +
           "). Pass -PPRoot '<the one you mean>'.")
}

<#
  Which per-SteamID profile an install writes. One directory under the profile root is the answer;
  anything else is a question, because a machine with two Steam accounts has two of them and picking
  the wrong one makes the mod-activation preflight refuse a perfectly good install.

  -Dir exists so the offline test can point at a fixture; nothing else passes it.
#>
<#
  Is a mod id actually in the profile's MOD_ACTIVATED array?

  The preflight used to ask whether the id appeared ANYWHERE in Options.jopt, which a deactivated mod
  satisfies just as well as an activated one: the id is still written into the file (the mod list, a
  leftover key, another array), so the check passed on installs where the mod was switched OFF and the
  run then died with the mod loaded and silent - the exact failure the preflight exists to prevent.

  The file's shape: Contents.Objects is a flat pool of {ObjectID, ObjectValue} records. The options
  DICTIONARY holds {Key,Value:{ObjectID}} pairs, and MOD_ACTIVATED's points at the record whose
  CollectionValues IS the activated list. Read-only, always - re-serialising this file once shrank it
  32991 -> 18996 bytes.
#>
function Test-ModActivated([string] $JoptPath, [string] $ModId) {
    if (-not (Test-Path $JoptPath)) { return $false }
    $objects = @((Get-Content -Raw $JoptPath | ConvertFrom-Json -Depth 64).Contents.Objects)
    # Member enumeration over the pool: records with no CollectionValues, and the string arrays that
    # ARE CollectionValues, both simply have no .Key and drop out.
    $ref = $objects.ObjectValue.CollectionValues | Where-Object { $_.Key -eq 'MOD_ACTIVATED' } | Select-Object -First 1
    if (-not $ref -or -not $ref.Value) { return $false }
    $arr = $objects | Where-Object { $_.ObjectID -eq $ref.Value.ObjectID } | Select-Object -First 1
    return (@($arr.ObjectValue.CollectionValues) -contains $ModId)
}

<#
  The profile the pinned install writes, if its owner said so on line 2 of ppcli-install.txt.
  A pin that names a profile the machine does not have is a REFUSAL, never a silent fall back to
  discovery - the same rule the install pin follows, for the same reason.
#>
function Get-PPPinnedProfileId([string] $PinFile, [string] $Dir) {
    $lines = @(Get-PPPinLines $PinFile)
    if ($lines.Count -lt 2) { return $null }
    $id = $lines[1]
    $pin = $PinFile ? $PinFile : (Join-Path $PSScriptRoot 'ppcli-install.txt')
    if ($id -notmatch '^\d{7,20}$') {
        throw "REFUSED: line 2 of $pin is '$id', which is not a SteamID64. Line 1 = install path, line 2 = profile id."
    }
    $profileRoot = $Dir ? $Dir : (Join-Path $env:USERPROFILE 'AppData\LocalLow\Snapshot Games Inc\Phoenix Point\Steam')
    if (-not (Test-Path (Join-Path $profileRoot $id))) {
        throw "REFUSED: $pin pins profile '$id', which has no directory under $profileRoot. Fix line 2 or delete it."
    }
    return $id
}

function Find-PPProfileId([string] $Dir, [string] $PinFile, [string] $Install) {
    # $dir would BE $Dir - see the note in Find-PPInstall.
    $profileRoot = $Dir ? $Dir : (Join-Path $env:USERPROFILE 'AppData\LocalLow\Snapshot Games Inc\Phoenix Point\Steam')
    # Only when this is a real run (no fixture directory) or the caller named a pin file: a test
    # pointed at a fixture must not read the machine's own pin - see the note in Find-PPInstall.
    if ($PinFile -or -not $Dir) {
        # LINE 2 IS LINE 1's PROFILE, never a machine-wide default. An explicit -PPRoot selecting a
        # DIFFERENT install must fall back to ordinary discovery (and to its refusal), or this pin
        # silently points the run at the other install's profile - which reads exactly like the mod
        # not being activated. Compared as paths, not validated: a stale line 1 is Get-PPPinnedInstall's
        # refusal to make, and only when the pin is actually being used to choose the install.
        $line1 = @(Get-PPPinLines $PinFile)[0]
        if (-not $Install -or (Test-PPSamePath $Install $line1)) {
            $pinned = Get-PPPinnedProfileId $PinFile $Dir
            if ($pinned) { return $pinned }
        }
    }
    $ids = @()
    if (Test-Path $profileRoot) { $ids = @(Get-ChildItem -Directory $profileRoot -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name) }
    if ($ids.Count -eq 1) { return $ids[0] }
    if ($ids.Count -eq 0) {
        throw ("REFUSED: no Steam profile under $profileRoot - launch Phoenix Point once so it writes one, " +
               'or pass -ProfileId <SteamID64>.')
    }
    throw ("REFUSED: $($ids.Count) Steam profiles under $profileRoot (" + ($ids -join ', ') +
           ') - pass -ProfileId <SteamID64> to say which one this install writes.')
}

<#
  Endpoint discovery and stale-file sweep are separate decisions:
  - Sweep (delete) ONLY when the filename's PID is dead or belongs to a non-game process.
  - Once the PID is a live PhoenixPointWin64 (or PPCLI_TEST_ALIVE_PID), NEVER delete the file:
    corrupt JSON, unreadable process Path, or a mismatched install (e.g. older Workshop PPBridge
    writing steamapps\workshop\content) is skipped and reported without leaking the session token.
#>
function Find-PPEndpoint(
    [string] $PPRoot,
    [string] $EndpointDir = (Join-Path $env:LOCALAPPDATA 'ppcli\endpoints'),
    [scriptblock] $OnInfo = $null,
    [scriptblock] $GetProcess = { param([int]$Id) Get-Process -Id $Id -ErrorAction SilentlyContinue }
) {
    $armHint = if ($PPRoot) { [IO.Path]::Combine($PPRoot, 'Mods\PPBridge\ppcli-enabled') } else { '<PPRoot>\Mods\PPBridge\ppcli-enabled' }
    if (-not (Test-Path -LiteralPath $EndpointDir)) {
        throw ("REFUSED: no endpoints at $EndpointDir - no game with PPBridge is running. Use 'run' to cold-launch one, " +
               "or launch through Steam ('Play Phoenix Point with mods' or '-mods' in Launch Options) with " +
               "'$armHint' (or '<SteamLibrary>\steamapps\workshop\content\839770\3814071565\ppcli-enabled' for Steam Workshop).")
    }

    $live = @()
    $skipped = New-Object Collections.Generic.List[string]
    foreach ($f in Get-ChildItem -LiteralPath $EndpointDir -Filter '*.json' -File -ErrorAction SilentlyContinue) {
        $stem = [IO.Path]::GetFileNameWithoutExtension($f.Name)
        $filePid = 0
        $isNumeric = ($stem -match '^\d+$') -and [int]::TryParse($stem, [ref]$filePid) -and ($filePid -gt 0)

        if ($isNumeric) {
            $p = & $GetProcess $filePid
            # Offline pipe test only (selfcheck\client-pipetest.ps1): its stand-in server is a pwsh,
            # not the game, so it names its own pid here. Never set outside that test.
            $testOverride = ($p -and $env:PPCLI_TEST_ALIVE_PID -and [string]$filePid -eq $env:PPCLI_TEST_ALIVE_PID)
            if (-not $p -or (-not $testOverride -and $p.Name -ne 'PhoenixPointWin64')) {
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
                if ($OnInfo) { & $OnInfo "swept stale endpoint $($f.Name)" }
                continue
            }

            $started = [datetime]::MinValue
            $hasStarted = $false
            try {
                if ($null -ne $p.StartTime) {
                    $started = [datetime]$p.StartTime
                    $hasStarted = $true
                }
            } catch { }
            if (-not $testOverride -and $hasStarted -and $f.LastWriteTimeUtc -lt $started.ToUniversalTime()) {
                $skipped.Add("pid $filePid (endpoint predates process start)")
                continue
            }

            $ep = $null
            try { $ep = Get-Content -Raw -LiteralPath $f.FullName -Encoding utf8 | ConvertFrom-Json } catch { }
            if (-not $ep) {
                $skipped.Add("$($f.Name) (pid ${filePid}: unreadable or corrupt JSON)")
                continue
            }
            if ([string]$ep.pid -ne [string]$filePid) {
                $skipped.Add("$($f.Name) (pid ${filePid}: JSON pid '$($ep.pid)' does not match filename)")
                continue
            }
            if ($ep.pipe -isnot [string] -or [string]::IsNullOrWhiteSpace($ep.pipe) -or
                $ep.token -isnot [string] -or [string]::IsNullOrWhiteSpace($ep.token)) {
                $skipped.Add("$($f.Name) (pid ${filePid}: missing or invalid pipe/token)")
                continue
            }
            if (-not $testOverride) {
                $exe = $null
                $exeDir = $null
                try {
                    $exe = $p.Path
                    if ($exe) { $exeDir = [IO.Path]::GetDirectoryName($exe) }
                } catch { }
                if (-not $exeDir) {
                    $skipped.Add("$($f.Name) (pid ${filePid}: could not read process Path)")
                    continue
                }
                $sameInstall = $false
                try { $sameInstall = ($ep.install -is [string]) -and (Test-PPSamePath $ep.install $exeDir) } catch { $sameInstall = $false }
                if (-not $sameInstall) {
                    $rec = if ($ep.install) { ([string]$ep.install) -replace "`0", '\0' } else { '(missing)' }
                    $skipped.Add("$($f.Name) (pid ${filePid}: recorded install '$rec' does not match running game '$exeDir' - update PPBridge and restart the game)")
                    continue
                }
            }

            $ep | Add-Member -NotePropertyName started -NotePropertyValue $started -Force
            $live += $ep
            continue
        }

        $ep = $null
        try { $ep = Get-Content -Raw -LiteralPath $f.FullName -Encoding utf8 | ConvertFrom-Json } catch { }
        $jsonPid = 0
        $keep = $false
        if ($ep -and $null -ne $ep.pid -and ([string]$ep.pid -match '^\d+$') -and [int]::TryParse([string]$ep.pid, [ref]$jsonPid) -and ($jsonPid -gt 0)) {
            $p = & $GetProcess $jsonPid
            if ($p -and $p.Name -eq 'PhoenixPointWin64') {
                $keep = $true
                $skipped.Add("$($f.Name) (non-numeric filename for live game pid $jsonPid)")
            }
        }
        if (-not $keep) {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
            if ($OnInfo) { & $OnInfo "swept stale endpoint $($f.Name)" }
        }
    }

    if ($live.Count -eq 0) {
        if ($skipped.Count -gt 0) {
            throw "REFUSED: no usable PPBridge endpoint for $PPRoot. Kept live game endpoint file(s): $($skipped -join '; ')."
        }
        throw ("REFUSED: no live PPBridge endpoint. Launch $PPRoot with -mods (or use 'run'). " +
               "For Steam Workshop installs, launch through Steam ('Play Phoenix Point with mods' or '-mods' in Launch Options; launching PhoenixPointWin64.exe directly skips Workshop mods). " +
               "Also check that '$armHint' exists - or '<SteamLibrary>\steamapps\workshop\content\839770\3814071565\ppcli-enabled' for Steam Workshop - the pipe is opt-in.")
    }

    # Installs can run side by side; -PPRoot decides which one this call means.
    $mine = @($live | Where-Object { Test-PPSamePath $_.install $PPRoot })
    if ($mine.Count -eq 0) {
        $msg = "REFUSED: no endpoint for $PPRoot. Live: " + (($live | ForEach-Object { "$($_.install) (pid $($_.pid))" }) -join ', ')
        if ($skipped.Count -gt 0) { $msg += "; skipped: $($skipped -join '; ')" }
        throw $msg
    }
    if ($mine.Count -gt 1) {
        $mine = @($mine | Sort-Object started -Descending)
        if ($OnInfo) { & $OnInfo "$($mine.Count) endpoints for $PPRoot, using the newest game (pid $($mine[0].pid))" }
    }
    return $mine[0]
}
