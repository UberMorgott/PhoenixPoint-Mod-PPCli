# PPCLI — Phoenix Point command-line interface

> **START HERE: [`PLAYBOOK.md`](../PLAYBOOK.md)** — plain intent to the exact command line, one page.
> Read it before digging anything here or in the decompile. This file is the depth behind it, and
> [`README.md`](../README.md) is the overview and the install steps.

Developer mod + PowerShell client for driving Phoenix Point programmatically. A modder's tool, not a
player feature: it is published here, and the PPBridge DLL also on the Steam Workshop (off until armed). Read **SECURITY** below before
you arm it — the endpoint is off by default and that is deliberate.

Licensed CC BY-NC 4.0 (`LICENSE`).

**Every `file:line` citation on this page points into Phoenix Point's own DECOMPILED assembly**, not
into this repository, which neither contains nor ships it. The citations are there so a reader with
their own decompile can check a claim; without one they are provenance, not a link you can follow.
Runtime figures quoted below — latencies, timings, hit counts, dispersion — are observations from the
machine this was developed on. Nothing here reproduces them for you, and none of them is a guarantee.

## Components

| Part | What | Where |
|---|---|---|
| `PPBridge.dll` | Harmony mod, mod id `com.morgott.PPBridge` | `<install>\Mods\PPBridge\` |
| `ppcli.ps1` | PowerShell client (deploy, launch, command, parse) | this directory |

## First run

```powershell
.\ppcli.ps1 deploy                                   # build + copy the DLL into the install
New-Item -ItemType File "<install>\Mods\PPBridge\ppcli-enabled"   # ARM the endpoint (opt-in)
#   ... start the game WITH -mods (no -mods, no mods at all), enable PPBridge once in the
#       in-game mod manager, then leave it running ...
Start-Process "<install>\PhoenixPointWin64.exe" -ArgumentList '-mods'
.\ppcli.ps1 connect state                            # the gate: this must answer before anything else
.\ppcli.ps1 index                                    # ONE TIME, AFTER the gate: builds catalog\defs.ndjson
```

**`deploy` refuses an install whose game process is running.** Checked BEFORE build and copy; the
running process's executable PATH is matched against the resolved target `-PPRoot` (never by process
name), so a game running in the other install does not block the deploy. The live process cannot
hot-swap the DLL, so every result measured after such a deploy would be stale. `-AllowRunning`
downgrades the refusal to a warning and proceeds — for staging files for the next launch.

The build needs the reference assemblies the game already ships — `<install>\ModSDK\Assembly-CSharp.dll`,
`<install>\ModSDK\0Harmony.dll` and `<install>\PhoenixPointWin64_Data\Managed\` — plus a .NET SDK and
the .NET Framework 4.7.2 targeting pack. `deploy.ps1` passes `/p:PPRoot=` for you; a stripped copy
with no `ModSDK\` builds against another install via `-RefRoot`.

A game started **by hand** publishes an endpoint exactly like one `run` launched: `PipeServer` writes
`%LOCALAPPDATA%\ppcli\endpoints\<pid>.json` whenever the mod is enabled and armed, whoever started
the process, and `connect` reads it from there (`Find-PPEndpoint` in `paths.ps1`).

**Steam Workshop install:** place `ppcli-enabled` at
`<SteamLibrary>\steamapps\workshop\content\839770\3814071565\ppcli-enabled` beside `PPBridge.dll`,
and launch the game **through Steam** (**Play Phoenix Point with mods** or `-mods` in Steam Launch
Options) — starting `PhoenixPointWin64.exe` directly bypasses Steam Workshop mod loading.

`deploy` prints the exact `New-Item` line with your own path in it. Delete `ppcli-enabled` when you
are done for the day; the mod can stay enabled, it just goes inert.

**The install is discovered through Steam** (registry `SteamPath` + `steamapps\libraryfolders.vdf`)
when `-PPRoot` is not given. With no install found, or more than one, every command refuses by name
and asks for `-PPRoot "<install folder>"` rather than guessing — but note what that can and cannot
see: only installs inside a **Steam library**. A separate copy kept for automation is not one, so
discovery never becomes ambiguous over it; it finds the single Steam install and that is the game
you play. The ambiguity refusal is therefore not a safety net for the two-install case, which is why
every command now prints the install it chose *and* that a discovered one is the one you play.
`-ProfileId` is discovered the same way, from the single directory under
`%USERPROFILE%\AppData\LocalLow\Snapshot Games Inc\Phoenix Point\Steam\`.

**If you keep a separate copy of the game for automation, say so once.** Discovery finds the install
*Steam* knows about, which is the one you play — so a bare `deploy` writes a mod into it. Put the
automation copy's path in `ppcli-install.txt` beside `ppcli.ps1` (one line, gitignored) and it becomes
the default for every command; `deploy` then REFUSES any other install and names the
`-PPRoot '<path>' -Force` line that proceeds anyway. No such file, no change: a machine with one
install behaves exactly as before.

**The pin carries the profile too, on line 2.** An install and the SteamID64 profile it writes are
one fact, and pinning only the path meant every helper script had to thread `-ProfileId` through
every call. `ppcli-install.txt` is therefore up to two lines — path, then optionally the profile id
(`#` comments and blank lines ignored):

```
D:\PP-Instance2
76561198000000000
```

An explicit `-ProfileId` still wins. A second line that is not a SteamID64, or that names a profile
with no directory under `...\Phoenix Point\Steam\`, is REFUSED rather than quietly falling back to
discovery — the same rule the path line follows. With no second line the multi-profile refusal is
unchanged, because which of two Steam accounts an install writes is a question only its owner can
settle. A **third** content line is refused too: the file holds exactly these two facts.

Line 2 is **line 1's** profile, not a machine-wide default: an explicit `-PPRoot` naming a *different*
install falls back to ordinary discovery and to its refusal. Otherwise the pin would quietly hand the
other install's profile to the preflight, which fails looking exactly like a mod that was never
activated.

## SECURITY — what this actually opens

Plainly, so you can decide for yourself:

- **Nothing is on the network — but the code does not enforce that.** `PPBridge` never opens a TCP
  socket; the only listener is a Windows **named pipe** (`src\PipeServer.cs:166`), created with
  `PipeOptions.None`, and it does not inspect or reject remote clients. Windows *can* expose named
  pipes to remote clients over SMB, so what keeps this local in practice is the default pipe DACL —
  only this user can write to it — and the session token, which only ever exists in a file under this
  user's `LocalAppData`. **The token, not the transport, is the trust boundary.**
- **The PIPE needs a session token.** 128 random bits, new every launch (`PipeServer.cs:74`), checked
  before a request is looked at (`:393-400`), compared with no early exit on the first differing
  character (`Wire.cs:80-86`) so the match length does not leak. It is **not** constant-time: the loop
  runs as many times as the longer of the two strings.
- **The JOB FILE does not, and cannot.** `run` and `batch` reach a game they cold-launched through
  `Mods\PPBridge\ppcli-jobs.json`, read as `{id, verb, args}` with **no token** — the token does not
  exist until the mod loads and mints one. Its boundary is the filesystem instead: the path is fixed,
  so writing one needs write access to the mod's own folder, which is the same access that lets you
  replace `PPBridge.dll` outright; it is behind the arm marker exactly like the pipe; and it is read
  **once**, at arm time, then deleted, so it fires for the launch that placed it and never again.
- **The token is readable by you.** It is written to
  `%LOCALAPPDATA%\ppcli\endpoints\<pid>.json`, so **any process running as the same Windows user can
  read it** — which is what lets the client find the game with no configuration.
- **A token holder can run arbitrary code inside the game process, as you.** `call` resolves types by
  name with no allowlist (`src\Reflect.cs:199,207-218`); that is the point of the tool, and it is not
  sandboxed.
- **This is the trust boundary any mod DLL already has.** A mod you install runs as you inside the
  game either way. PPCLI does not widen that boundary; it makes it scriptable.

Because of the last two points the endpoint is **opt-in**: it arms only when a file named
`ppcli-enabled` sits beside `PPBridge.dll` (`src\PPBridgeMain.cs`), and both entrances — the pipe and
the job file — are behind that check. `deploy` never creates it.

**Deleting the marker disarms a session that is already running.** `Runner.Update` re-reads it every
300 frames (~5 s at 60 fps); when it is gone the pipe is stopped and no new request can reach the
mod. The frame pump deliberately keeps running: a plan already parked has a `finally` block to run,
and killing the tick would strand whatever it took. Re-arming needs a relaunch. **Enable the mod, and
arm it, only while you are using it.**

The pipe uses Windows' default DACL rather than a hand-built one (see *No DACL on the pipe* below for
why a hand-built one broke). Another local user can open the pipe but cannot write a request into it;
the token is the boundary against them. It is **not** isolation from another process running as you,
nor from an administrator or SYSTEM.

## Usage

```powershell
.\ppcli.ps1 deploy                                         # build + copy DLL to install
.\ppcli.ps1 run ping                                       # handshake + build check
.\ppcli.ps1 run state                                      # scene/phase/level snapshot
.\ppcli.ps1 run console '{"command":"ct_version","args":[]}' # any native console command
.\ppcli.ps1 batch jobs.json                                 # JSON array of {id, verb, args}
.\ppcli.ps1 connect wait '{"ready":true,"timeoutMs":120000}' # frame-polled, never blocks Update()
.\ppcli.ps1 connect snapshot '{"name":"before"}'            # save, and wait for it to finish
.\ppcli.ps1 connect var '{"name":"ai_enabled","value":"false"}'
.\ppcli.ps1 connect multi '[{"id":"a","verb":"state"},{"id":"b","verb":"call","args":{"op":"get","target":"@tac","member":"TurnNumber"}}]'
.\ppcli.ps1 connect multi '@requests.json'                  # or `-` to read UTF-8 JSON from stdin
.\ppcli.ps1 connect call '@call.json'                       # `@file.json` (quoted in pwsh) and `-` work on any `connect <verb>` too
.\ppcli.ps1 plan .\plans\spawn-at-coordinate.json '{"x":11.5,"z":-4.5,"faction":"alien"}'
.\ppcli.ps1 plan .\plans\aim-and-run.json '{"x":-0.5,"y":0.0,"z":14.5,"command":"info","cmdArgs":[]}'
.\ppcli.ps1 index                                           # ONE TIME: write catalog\defs.ndjson
```

**Non-ASCII payloads on non-English Windows consoles:** pass `'@file.json'` (UTF-8 file; quote it in
PowerShell because unquoted `@` is splatting) or `'-'` (UTF-8 stdin) to `connect <verb>` / `connect
multi` to avoid shell or codepage mangling. Redirected stdout always emits UTF-8.

**`run` and `batch` are not read-only, and neither side effect is obvious.** They snapshot
`Options.jopt` before launching and **restore it byte-exact afterwards** — anything changed in the
game's settings during that session is discarded (the restore exists because a mod that fails to load
makes the game rewrite `MOD_ACTIVATED` empty, silently disabling every other mod). They also
**delete any existing log** at `%TEMP%\ppcli-<install>-<pid>.log` before launching, so an empty log
can never be mistaken for a mod that printed nothing. They refuse if the install is already running,
and they stop only the PID they started. `connect` does none of this.

## The def catalog — say "crabman", not `Crabman_Gunner_TacCharacterDef`

`index` pages `find {all:true}` against **your own running** game and writes two files atomically
(temp + move, so a half-written catalog can never be read). **Run it once before anything else** —
no catalog ships with this repo, because one built on one install carries that install's mods and
pins that install's game build. Everything still works without it: values are passed through
untouched with a warning, so exact def names resolve on a fresh clone and casual names do not.

| File | What |
|---|---|
| `catalog\defs.ndjson` | one def per line, `{"f":family,"n":defName,"t":Type}`; research rows also carry `"id"` — `ResearchDef.Id` (`ResearchDef.cs:33`), which is what `GetResearchById` matches (`Research.cs:763-765`, `ResearchElement.cs:221`) and is **not** the def name. Generated by `index`; not committed. |
| `catalog\meta.json` | game version, PPBridge build stamp, generation time, row count, defs scanned, and research-id coverage (`researchIds` must equal `researchRows` — `index` refuses to write otherwise). `names.ps1` compares `rows` against the real line count and reports a catalog whose two files disagree as STALE. |
| `catalog\aliases.ndjson` | curated, hand-written, **committed**: `{"a":[casual names],"f":family,"n":exact def name}`. |

Families are derived from the def TYPE (`names.ps1`), never from a hand-maintained list of def names:
`actor`, `item`, `status`, `research`, `mission-type`, `map-plot` — and `other`, which is what the
family rules do not claim. `other` rows are DROPPED at index time — no plan var can ever resolve one,
and they are the bulk of the repository. Your own numbers are in `catalog\meta.json` after `index`:
the run that produced the catalog in this working tree scanned `defsScanned` 23,015 defs and kept
`rows` 3,389.

`plan` then normalises the caller's `defName`, `itemName` and `researchId` — and the plan file's own
`vars` defaults for those three — **locally, before the plan is sent** — the plan JSON itself goes over the wire unchanged. Precedence is deterministic and there
is no fuzzy scoring: **exact def name (or exact research id) → exact alias → UNIQUE substring →
refuse with the candidate list on stderr.** Ambiguity always refuses; guessing here spawns the wrong
creature into a real save. With no `defs.ndjson` the value is passed through with a warning, so an
exact def name works before anyone has ever run `index`.

```powershell
.\ppcli.ps1 plan .\plans\spawn-squad.json '{"defName":"crabman","count":3}'   # -> Crabman_Gunner_TacCharacterDef
```

Offline checks, no game needed. Each of the six PowerShell suites also takes `-Falsify`, which
corrupts every expectation and demands that all of them fail — the only proof the assertions are
wired to anything. The C# half has no such switch:

```powershell
pwsh -NoProfile -File .\tests\resolve-names.tests.ps1   # name resolution
pwsh -NoProfile -File .\tests\paths.tests.ps1           # install/profile discovery, deploy + arm refusals
pwsh -NoProfile -File .\tests\index.tests.ps1           # `index` paging and its snapshot-integrity refusals
pwsh -NoProfile -File .\tests\plans.tests.ps1           # every shipped plan: finally, output, timeoutMs
pwsh -NoProfile -File .\tests\waits.tests.ps1           # log-fault detection and the mod-frame allowlist
pwsh -NoProfile -File .\selfcheck\client-pipetest.ps1   # the PowerShell client against a stand-in server
dotnet build .\selfcheck\SelfCheck.csproj -c Release /p:PPRoot="<install>"
dotnet .\selfcheck\bin\Release\SelfCheck.dll            # PPBridge's pure half
```

Six PowerShell suites, and all six ship here — an earlier version of this list named three of them
and left `index`, `plans` and `waits` documented nowhere at all, and `client-pipetest` printed PASS
whether or not its assertions held.

## Parameters

| Param | Default | Notes |
|---|---|---|
| `-PPRoot` | *`ppcli-install.txt`, else discovered through Steam* | install to drive; required when you keep more than one and have not pinned one |
| `-ProfileId` | *line 2 of `ppcli-install.txt`, else the single profile directory* | Steam profile id; required when you have more than one and have not pinned one |
| `-Force` | off | `deploy` only: write into an install other than the pinned one |
| `-AllowRunning` | off | `deploy` only: downgrade the running-process refusal to a warning and proceed (stage files for the next launch). Separate from `-Force`, which overrides the pinned install |
| `-TimeoutSeconds` | `300` | the client's own ceiling per job; at it the job is CANCELLED and the answer is `{"status":"timeout","cancelled":true}` |
| `-InitTimeoutSeconds` | `90` | `run` only: how long to wait for the mod's init line |
| `-PipeTimeoutSeconds` | `30` | ceiling on ONE pipe frame — a wedged game, not a slow one |
| `-FaultPattern` | *empty = any **mod** stack frame* | an exception whose stack matches it, logged **while the client is waiting**, ends the wait as `DEAD RUN` instead of running out the budget. A "mod frame" is decided by a namespace allowlist (`Test-ModFrame` / `$PPCLI_EngineRoots`, `waits.ps1`): a stack line whose root namespace is not the engine's. A bare `NullReferenceException` is written by a perfectly healthy session, which is why the signal is the frame and not the word. Pass a regex to narrow it to one mod |
| `-IgnoreLogFaults` | off | wait out the full budget anyway; for measuring the fault the fast-fail would cut short |
| `-CatalogDir` | `.\catalog` | where `index` writes and where `plan` resolves names from |

Six shipped plans carry a `timeoutMs` longer than the client's 300 s default — `build-mission`,
`load-mission`, `situation`, `start-campaign`, `start-mission`, `weapon-test` — so the first thing a
newcomer does, run a shipped plan, used to be cancelled mid-run and reported as a timeout on a
perfectly healthy game. `plan` therefore **derives** its ceiling: with no explicit `-TimeoutSeconds`
it becomes the plan's own `timeoutMs` + 60 s (so the plan's deadline fires first and names the step),
announced on stderr. Derived rather than raised to a bigger constant, because a constant rots the
moment a plan changes; an explicit `-TimeoutSeconds` still wins, which is how a caller deliberately
becomes the shorter clock. The engine's own hard cap is `Plan.MaxWaitMs`, 900 000 ms.

## Output contract

- **Exactly ONE compact JSON object on stdout.** Everything else on stderr.
- `stdout | ConvertFrom-Json` always works — no decoration, no banner.
- **Exit code 1 for any `ok:false` or non-`done` reply.** Previously the client printed the refusal
  and exited 0, so a caller reading the result payload got `$null` from a process that reported
  success — an error was indistinguishable from an empty result. Absence and refusal are now
  distinguishable by both the payload shape and `$LASTEXITCODE`.
- Worked example: `connect items '{"pageSize":400}'` → `{"ok":false,"code":"args","error":"pageSize
  must be 1..200"}` with NO `items` key at all and exit 1. `pageSize` is deliberately NOT clamped: a
  silent clamp makes a caller that pages by its requested size skip records. An empty-but-valid sweep
  returns `"items":[]` with exit 0.
- **Frugal defaults (0.3.0).** Every reply lands in an agent's context, so the default is the small
  answer and the big one is opt-in: small first pages (`members`/`inspect` 50, `find`/`types` 25,
  `console` 50 lines / 8 KiB, `observe read` 10 rows, `log`/`events` 25 rows / 8 KiB), no request
  echo, `null` fields omitted, stacks ≤ 3 frames. `truncated` is gone from paged verbs — **`hasMore`**
  says there is another page (`console` keeps `truncated` only for a capture that hit its memory cap).
  Invalid `page`/`pageSize`/`pageLines`/`pageBytes`/`since` is refused `code:"args"`, never clamped:
  STRICT JSON integers only — `"2"`, `true`, `1.5` are refused, not coerced. Byte budgets per default
  reply are enforced by the offline SelfCheck (`budget-*`).
- **Delta reads by cursor.** `console` pages ONE run by an opaque `cursor` (TTL 120 s, ≤ 4 snapshots;
  unknown/expired/edited → `code:"cursor"`, command never re-run). The cursor is a server-held token
  (no offset inside); re-reading the same cursor returns the same page. `log` / `events` page by a numeric `since`
  (the `next` of the previous reply); an empty poll is `{"ok":true,"next":N}` (~22 bytes).

## Verbs

| Verb | Input | Returns |
|---|---|---|
| `ping` | — | `{ok, protocol, build}` handshake |
| `state` | — | `{ok, phase, scene, level, levelState}`; `phase` ∈ `menu` (the level that accepts a new game, or the gap between levels), `loading`, `geoscape`, `tactical`, `summary` (the game-over screen), `other` (any other playing level, e.g. the intro) |
| `console` | `{command, args[], pageLines?, pageBytes?}` / `{cursor, pageLines?, pageBytes?}` | runs ONCE; `{ok, error?, output[first page], total, hasMore, cursor?, truncated?, clipped?}` — default 50 lines / 8 KiB (limits 1..2000 lines, 1024..196608 bytes); `pageBytes` bounds the WHOLE reply JSON. The `cursor` pages the same capture: `{ok, error?, output, offset, total, hasMore, cursor?, truncated?, clipped?}` — a failed run's `ok:false`+`error` rides on EVERY page. `clipped:N` = lines on this page not shown whole (a line > 2000 chars is cut at capture; a line alone bigger than `pageBytes` is cut to fit — raise `pageBytes` to see it whole on the next run); absent when 0 |
| `var` | `{name}` / `{name, value}` | the console's **variable** surface — `console` cannot reach it |
| `call` | `{op, assembly, type, target, member, sig, typeArgs, args, value}` | `{ok, value}` / `{ok, void}` / `{ok, code, error}` |
| `roots` | — | `{ok, roots{alias: value}}` — late-bound entrances |
| `types` | `{pattern, assembly, page, pageSize, generated?}` | `{ok, total, page, pageSize, hasMore, hidden?, types}` sorted ordinal, default 25 / max 100; compiler-generated types hidden unless `generated:true` |
| `members` | `{type\|h, assembly, filter, page, pageSize}` | declared + inherited members. `filter` is a substring, or a **glob** when it carries `*`/`?` (`"*Coefficient*"`), matched against the whole formatted line. **Paged**, default 50 / max 400: `total` is the full filtered count and `hasMore` says there is another page. Members declared on a `System.*`/`UnityEngine.*` base are hidden unless `inherited:true`, compiler-generated (`<…>`) unless `generated:true`; `hidden:N` counts them |
| `inspect` | `{h, filter, page, pageSize, values}` | the handle's identity **and** its type's members. `h` takes a handle, a root alias (`"@tac"`) or a def by name (`"@def:NJ_Heavy_LeftArm_BodyPartDef"`). `values:true` returns a `values` dump instead of the member list — see below |
| `items` | `{h, page, pageSize}` | one explicitly requested page of a collection — **`page` is 0-based** (`Reflect.cs:1112,1117`); `page:1` on a 14-item collection with `pageSize:20` returns nothing |
| `release` | `{h}` | `{ok, released, held}` |
| `find` | `{query, type, assembly, page, pageSize, guids?, exact?, required?}` | defs by exact name/GUID (exact hits ordered first, ahead of substring hits; parsed GUIDs match by GUID only; `exact:true` disables substring fallback; `required:true` refuses 0 hits with `code:"notfound"`) → `{ok, count, total, page, pageSize, hasMore, defs[{name, type, guid?}]}`, default 25 / max 100; `guid` only with `guids:true` |
| `find` (enumerate) | `{all:true, page, pageSize, query?, type?, exact?, required?}` | the whole repository, ordinally sorted and paged → `+{total, page, pageSize, hasMore}`. **`all` is required and must be a real boolean** — a missing/empty `query` on its own still refuses, so a typo'd variable can never become a repository dump. `pageSize` defaults to 50 and is capped at 200. This is what `ppcli.ps1 index` pages. |
| `wait` | `{ready\|phase\|call\|forMs\|log\|event, not, timeoutMs, everyFrames}` | `{ok, waitedMs, polls, value}` or `{code:"timeout", last, lastError, predicate}` |
| `observe` | `{action: start\|stop\|mark\|read\|status, aim[3], page?, pageSize?}` | where every projectile LANDED, plus hit/miss counts and dispersion; `read` = summary over the whole ring + newest-first page of impacts (default 10, `pageSize` 0..200, 0 = summary only) |
| `log` | `{since?, level?, match?, pageSize?, pageBytes?, clip?, stack?}` / `{status:true}` | Unity log since the bridge armed: `{ok, rows?[{s,l,m,st?}], next, hasMore?, dropped?}` — see *Observability* |
| `events` | `{subscribe:{target\|type, event, handles?}}` / `{unsubscribe:id\|"all"}` / `{list:true}` / `{since?, sub?, match?, pageSize?, pageBytes?}` | public C# events recorded as they fire: `{ok, rows?[{s,sub,a[]}], next, hasMore?, dropped?, ended?}` — see *Observability* |
| `snapshot` | `{name, timeoutMs}` | `{ok, name}` — waits for the save to actually finish |
| `restore` | `{name}` | `{ok, issued:"load_game", name, console}` — issue only; load has no completion signal, follow it with a `wait` |
| `plan` | `{plan:{steps,finally,vars,output}, vars, trace?}` | one request, one structured result; `trace` = `"errors"` (default: failed steps only) or `"full"` |
| `screenshot` | `{path?,mode?,force?}` | capture at end of frame (Unity `WaitForEndOfFrame`). **`mode`** (0.3.3): `"backbuffer"` (DEFAULT) = `Texture2D.ReadPixels` of the screen with `RenderTexture.active = null` - the presented frame, whatever cameras/blits made it (an upscaler's blit, a mod camera drawing over it; ISSUES 2026-09-07: `capture` returned the loading-curtain art there, this read the globe + markers); `"capture"` = the pre-0.3.3 `ScreenCapture.CaptureScreenshotAsTexture`, plus the upscaler scene: when `Camera.main` has a `targetTexture` it is written beside the shot and the reply adds `scenePath, sceneWidth, sceneHeight, sceneBytes, targetTexture`. Any other `mode` → `code:"args"`, nothing captured. Returns `{ok, mode, path, width, height, bytes}`. Default output: `<ModDir>\ppcli-shot-<utc yyyyMMdd-HHmmss>-<seq>.png`. Optional `path` must be absolute (a relative path is refused: *screenshot's "path" must be an absolute path*); parent directory is created. Returns an `IPending` — the JSON response is never sent before the PNG bytes are on disk. Timeout 10 s → `code:"timeout"`; a cancelled or timed-out capture never writes the file. Live 0.3.3 (`D:\PP-Instance3`, Renderforge 1.6.2 DLSS/DLAA 2560x1440 geoscape, `targetTexture:"DLSS color"`): `backbuffer` and `capture` both showed globe + HUD. **D3D12 + `timeScale == 0`:** refused (it wedges the process at `WaitForEndOfFrame`) — use `timeScale` `0.0001`, or `{"force":true}` to try anyway. **`-Window`** (a CLIENT switch, nothing is sent to the game): grabs the window with `PrintWindow(PW_RENDERFULLCONTENT)`, i.e. AFTER present — the frame the player sees, upscaler blit and every post-upscale pass (LUT, sharpen, colour correction) included, in device pixels (a 853×480 DPI-virtualized client at 150% is written as the real 1262×712). Returns `{ok, mode:"window", path, width, height, bytes}`; refuses a minimized or windowless process. Works even when the in-engine capture is refused |
| `status` / `cancel` | `{jobId}` | job-table questions, answered on the pipe thread |

### `connect multi` — N verbs, ONE process

Not a game-side verb, and **not a persistent connection**: the server holds ONE pipe instance and
serves exactly ONE request before disposing that connection (`src\PipeServer.cs:163-167`, `:257-266`),
so `multi` is a client-side loop that opens a fresh short connection per request — N of them — over
one discovered endpoint and token. Nothing is reused but the *process*, and that is the whole 20x:
the game answers in 17-60 ms, so what cost **four minutes** for a 188-call enumeration was PowerShell
process start-up, 188 times over. Holding the pipe open instead would monopolise the single server
instance and lock out `status`/`cancel` for no gain. `multi` takes the same JSON array
`batch` takes (`[{id, verb, args}, …]`), inline, from `@file.json`, or from stdin with `-`, and
returns one object:

```json
{"ok":false,"count":188,"failed":1,"results":[{"id":"m1","ok":true,"reply":{…}}, …]}
```

A refusal inside is a **result, not an abort** — an enumeration whose row 40 fails still wants rows
41-188, and each row's own `ok` says which to distrust. `batch` is untouched: it cold-launches a game
by design and remains the answer when nothing is running.

**The whole array is validated before row 1 is sent.** The `verb` check used to live inside the
execution loop, so a typo in row 2 was discovered only *after* row 1 had already changed the game —
and the throw then took row 1's result with it. It is still **sequential, not transactional**: once
sending starts, a transport failure leaves every earlier row's side effects committed, and the
partial `results` array is what says how far it got.

`batch` is implemented and shipped: one cold launch for a JSON array of `{id,verb,args}`. The gameplay
verbs an earlier spec wanted in C# (`mission.load`, `spawn.actor`, `res.set`, `equip`) ship instead as
parameterised files in `plans\` — see **Plan library** below.

### A game method that throws names its own frames

`{"ok":false,"code":"threw"}` carries an `at` array of the top **6** stack frames beside the message.
`NullReferenceException: Object reference not set to an instance of an object` is the commonest
failure a reflection driver provokes and the one exception whose message says nothing at all — the
frames are the entire answer to "which member of the game blew up". Clipped and capped like every
other string in a reply, so a deep stack can never become the response.

## P2 — the `call` reflection runtime

`call` is structured JSON, never a parsed `Type.Member(args)` string. Implementation:
`src\Reflect.cs`, which names **no** Unity or game type — the four game facts it needs
(`RootsProbe`, `DefByGuid`, `AllDefs`, `UnityAlive`) arrive as `Protocol` delegates that
`PPBridgeMain.OnModEnabled` installs. That is what lets `selfcheck\` exercise the binder, the
overload scorer, the handle table and the DTO caps with no game running.

### Ops

| `op` | Needs | Notes |
|---|---|---|
| `invoke` | `type` (static) or `target` (instance) + `member` | `sig` / `typeArgs` when asked for |
| `get` | `member` | property or field, static or instance. Optional `convertTo`: run a user-defined conversion to that type ON REQUEST and answer with `converted` alongside the untouched `value` |
| `set` | `member` + `value` | refuses readonly/const/write-only |
| `new` | `type` + `args` | constructors are never inherited |

`target` is a handle (`"h:3:17"`), a **root alias** (`"@tac"`, re-resolved live every request), a
**def by name or guid** (`"@def:Crabman_Gunner_TacCharacterDef"`), or `{"$h":"h:3:17"}` /
`{"$def":"..."}`. An explicit `type` alongside a target is a filter for reaching a base-class member.

### A def in ONE round trip, and a dump two runs can diff

Reading one def field used to cost three calls — `find` for the guid, `GetDef` for a handle, then the
member. `@def:` collapses that: the name is matched EXACTLY (case-insensitive) after the guid lookup
misses, and two defs of one name refuse rather than pick. `{"$def":"..."}` takes a name the same way,
so every plan that hard-codes a guid can hold a name instead.

```powershell
.\ppcli.ps1 connect call    '{"op":"get","target":"@def:NJ_Heavy_LeftArm_BodyPartDef","member":"Armor"}'
.\ppcli.ps1 connect inspect '{"h":"@def:NJ_Heavy_LeftArm_BodyPartDef","values":true}'
.\ppcli.ps1 connect inspect '{"h":"@def:Frenzy_StatusDef","values":true,"filter":"*Coefficient*"}'
```

`values:true` reads **every instance field** and returns them name-sorted, ordinally. It is the A/B
tool: no handles are minted, so the same def read in two sessions produces byte-identical JSON unless
a value actually changed — `diff` settles "did this mod change that def" instead of eyeballing two
transcripts. **Nothing is silently dropped**, because in a mechanical diff "unchanged" and "not
observed" must not look the same. Every field is one of:

| shape | meaning |
|---|---|
| a scalar | the value, projected as anywhere else |
| `null` | the field IS null — said out loud, not omitted |
| `{"$omitted":type[,"count"][,"guid"]}` | a non-scalar: its type, a collection size when the object knows one, and a def's `Guid` — all field reads, no handle, nothing session-scoped |
| `{"$error":exceptionType}` | the read threw; the field exists and its value is unknown |

Its one deliberate ceiling: **fields only.** A property is a getter and the projection contract here
is that it never calls one; def data is fields anyway. An auto-property's backing field is reported
under the property's name, because that value is read without running any code. Use `get` on the
member by name when you want the object behind an `$omitted`.

The **member list is omitted** when `values:true`: the list is the shape and the dump is the data,
and asking for both is how a def hits the 64 KB cap and comes back a refusal instead of a table.

### Argument envelopes

`{"$h":"h:e:i"}` handle · `{"$enum":"Player","type":"..."}` · `{"$type":"System.String"}` ·
`{"$def":"<guid>"}` · `{"$array":[...],"type":"..."}` · `{"$v2":[x,y]}` · `{"$v3":[x,y,z]}` ·
`{"$quat":[x,y,z,w]}` · `{"$box":{"type":"System.Single","value":0.5}}` ·
`{"$new":{"type":"…","args":[…],"fields":{…}}}`. Bare JSON works too:
strings, booleans, numbers, `null`, and a bare array binds using the parameter's own element type.
Invariant culture throughout.

**`$box` — for a parameter declared `Object`.** A JSON number cannot say which primitive it is, so a
bare `0.5` reaches an `Object` slot boxed as `Double` and `FieldInfo.SetValue(null, 0.5)` on a
`float` field throws `Object of type 'System.Double' cannot be converted to type 'System.Single'`.
`$box` names the type to box as; the value is then bound by the ordinary rules for that type.
Verified live: `Object.Equals({"$box":Single 0.5}, {"$box":Single 0.5})` → `true`, the same against a
`Double` → `false`.

**`$new` — for a value a handle cannot name.** A small value type projects INLINE (`Vector3`,
`EarthUnits` → `{"type":"…","Value":1500}`) and an inlined struct has no handle, so `$h` cannot pass
one back and `op:"new"` could only ever RETURN one: `GeoMap.GetSitesInRange(GeoSite, EarthUnits,
Boolean)` was uncallable for exactly that reason. `$new` builds the argument in place through the
same constructor path `op:"new"` uses, so anything constructible as a result is constructible as an
argument. `args` picks the constructor (omit it, or pass `[]`, for the default value of a struct);
`fields` sets public/private FIELDS afterwards, which is the way back for a struct whose constructor
does not take what it holds. Verified live 2026-09-26 on `D:\PP-Instance2` (build `655dc543`, live
geoscape): `GetSitesInRange(<base site>, {"$new":{"type":"PhoenixPoint.Common.Core.EarthUnits",
"args":[1500.0]}}, true)` → an `InRange` iterator whose `items` are real `GeoSite`s; the same call
with `"fields":{"Value":1500.0}` instead of `args` returned the same thing.

**No silent conversions.** A string is never parsed into a number (`"7"` into an `int` is refused —
it is far more often a mistake than an intention). An integer binds to a narrower integer parameter
only when the value survives the round trip. `$v2`/`$v3`/`$quat` bind by constructing the
*parameter's own type* from N floats, falling back to the named Unity type only for a loose
parameter.

### Overload selection

Scores: exact `0`, assignable/nullable `1`, enum-or-guid parse `2`, lossless/range-checked numeric
widening `3`. Lowest **unique** total wins. A tie is refused with the tied signatures and demands an
explicit `sig` — reflection order never decides. A PRESENT `sig` always filters, for `new` and `invoke` alike: `sig:[]` names the zero-arg overload (not "no filter" - omit `sig` for that), and a struct `new` with no args returns the default instance only when `sig` is absent or empty - a non-empty one that matches no ctor refuses `code:"overload"`. Ambiguous type names are refused the same way, with
the candidates listed. v1 rejects by-ref and pointer parameters; open generics need `typeArgs`.

### Handles and result projection

`h:<epoch>:<id>`, a strong lease with a 900 s TTL and a 512-entry LRU cap. `release` frees one;
**scene unload bumps the epoch** and every outstanding handle then comes back as a named refusal
rather than a crash inside a destroyed `UnityEngine.Object`. Three distinct refusals — expired,
previous-epoch, destroyed — because they are three different mistakes.

Projection **never** calls an arbitrary `ToString`, **never** enumerates an `IEnumerable`, **never**
walks properties or getters and **never** serialises fields automatically:

- primitives, strings (clipped at 2000 chars), enums (`{"$enum","type"}`) → inline
- a value type with 1–4 public primitive fields (i.e. `Vector3`) → inline as `{type,x,y,z}`. A
  user-defined conversion is **never** run for you: `op_Implicit` can allocate, mutate, log or throw,
  and projection's whole safety story is that it reads fields. Ask for it — `call {"op":"get", …,
  "convertTo":"System.Single"}` — and the reply carries `value` (the struct, unchanged) plus
  `convertedTo` and `converted`. Live: `Willpower.Value` on a soldier projects
  `{BaseValue:0, ModificationValue:6}` and converts to `6`, which is `ModifiableValue.EndValue`.
  The operator is found generically on the source **or** destination type (where C# looks); zero
  candidates and two candidates are both refusals, never a guess
- a collection → `{h, type, count, collection:true}`; `count` only when the object already knows it
- anything else → `{h, type, name, instanceId, guid}` — the last three read only from
  `UnityEngine.Object`/`BaseDef`, which is a whitelist, not a walk
- a **reflection** response over **64 KB** is refused with advice, not truncated into a lie. That is
  the projection budget, and it is not the transport limit: the pipe frame itself is capped at
  **262 144 bytes (256 KiB)** in each direction, and the client refuses a larger request before
  connecting

### Root aliases (`roots`)

Re-read from the game on **every** request; a cached root would keep answering with the controller
of a mission that ended. Every accessor is the game's own — `GameUtl.cs:38,51,101`,
`TacticalLevelController.cs:155,161,165`, `TacticalView.cs:148,189`, `GeoLevelController.cs:209`.

`game` · `phoenix` · `defs` · `level` · `geo` · `tac` · `map` · `view` · `viewstate` · `modules` ·
`faction` · `selected` · `soldier` (0.3.1: `selected` when it is a soldier, else the player faction's
first alive in-play non-vehicle — `start-mission` leaves a vehicle selected; vehicle = `Vehicle_TagDef`).
A wrong-phase alias answers `null` (not "no such alias") — those are different answers.

**The three UI roots are phase-aware**, so the same alias names the open screen in either phase:

| alias | tactical | geoscape |
|---|---|---|
| `view` | `TacticalLevelController.View` (`:165`) | `GeoLevelController.View` (`GeoLevelController.cs:101`) |
| `viewstate` | `TacticalView.CurrentState` (`TacticalView.cs:171`) | `GeoscapeView.CurrentViewState` (`GeoscapeView.cs:193`) |
| `modules` | `TacticalView.TacticalModules` (`:114`) | `GeoscapeView.GeoscapeModules` (`GeoscapeView.cs:62`) |

`view` was tactical-only until 2026-08-29, which left the entire geoscape UI unnameable — "is this
patch's screen actually rendering what it claims" was an unanswerable question, and a runtime audit
had to mark nine such checks UNTESTABLE. It is a re-read, never a cached handle, for a reason beyond
the usual one: **entering a UI state the stack has already popped wedges the game**, and a saved
`viewstate` handle is exactly how somebody ends up doing that. Change screens with the view's own
public `To*State()` / `ResetViewState()` methods (`GeoscapeView.cs:414-759`), which choose their own
`StateStackAction`; do not push onto the private `_statesStack` by hand.

### Spawn an actor at a CHOSEN COORDINATE — VERIFIED IN-GAME 2026-08-25

The thing the 344 console commands provably cannot do: `spawn` takes its position from the cursor,
has no coordinate argument, and never checks standability (`TacticalDeployZone.cs:366,395-404`).
This is the P2 acceptance sequence, and it is **no longer hypothetical**.

> **Verified in-game 2026-08-25**, map `SCV_PLT_Ambush_56x56_A`, `levelState: Playing`, against a
> live `connect` pipe. Requested `(11.5, 0.0, -4.5)`, achieved
> `(11.5, 0.0, -4.5)` — **delta exactly zero** — `InPlay: true`, and the new `Crabman_1` shows up in
> the alien faction's own `Actors` enumeration. 23 `call` round-trips, zero failed steps.
> The sequence below is the transcript, not a design. Two things in the previously-documented
> version were **wrong**; both are corrected in place and called out under *Corrections*.

Run it with a tactical mission loaded and playing (`state` → `"phase":"tactical"`). `<X>` are handles
read out of the previous reply's `result.value.h`. Handles here are from one real run — yours differ.

```powershell
# 0 — the live entrances
.\ppcli.ps1 connect state          # -> {"phase":"tactical","scene":"SCV_PLT_Ambush_56x56_A",...}
.\ppcli.ps1 connect roots          # -> game/phoenix/defs/level/tac/map/view/faction/selected

# 1 — DERIVE the coordinate from the live map; never invent one. Any actor on the map is an anchor.
.\ppcli.ps1 connect call '{"op":"get","target":"@selected","member":"Pos"}'
#   -> {"type":"UnityEngine.Vector3","x":7.50000143,"y":0.043005,"z":-4.499997}
#   Target chosen: 4 m along +X from that anchor -> (11.5, ?, -4.5). Y is resolved by SnapXYZ below.

# 2 — the actor definition, by name, out of the def repository
.\ppcli.ps1 connect find '{"query":"Crabman","type":"PhoenixPoint.Tactical.Entities.TacActorDef"}'
#   -> 62 defs. Used Crabman_Gunner_TacCharacterDef = 0034048e-173a-7dd4-69b3-3b90d1c605bc
#   NOTE the `type` filter is a base-type filter: every hit reports type TacCharacterDef.

# 3 — def -> (ComponentSetDef, ActorInstanceData), exactly as the `spawn` command does it
#     (TacticalDeployZone.cs:412-413, ActorDeployData.cs:78,93)
.\ppcli.ps1 connect call '{"op":"new","type":"PhoenixPoint.Common.Levels.ActorDeployment.ActorDeployData","args":[{"$def":"0034048e-173a-7dd4-69b3-3b90d1c605bc"}]}'   # -> <DD>
.\ppcli.ps1 connect call '{"op":"invoke","target":"<DD>","member":"InitializeInstanceData","args":[]}'
.\ppcli.ps1 connect call '{"op":"get","target":"<DD>","member":"ComponentSetDef"}'
#   -> <CSD>  Base.Core.ComponentSetDef "Crabman_Template_ComponentSetDef(Clone)"
.\ppcli.ps1 connect call '{"op":"get","target":"<DD>","member":"InstanceData"}'
#   -> <INST> PhoenixPoint.Tactical.Entities.TacActorInstanceData

# 3b — OPTIONAL loadout, before the spawn: everything about the unit is a settable field on
#      TacActorInstanceData (EquipmentItems / Stats / BaseWill / AbilityTraits ...). See
#      `plans\spawn-at-coordinate.json` for the shape.

# 4 — whose side it is on. GetFactionByCommandName takes the console faction name.
#     "" = the current turn's faction; "alien" was used here so the Crabman lands on its own side.
.\ppcli.ps1 connect call '{"op":"invoke","target":"@tac","member":"GetFactionByCommandName","args":["alien"]}'  # -> <FAC>
.\ppcli.ps1 connect call '{"op":"get","target":"<FAC>","member":"TacticalFactionDef"}'
#   -> <FACDEF> "Alien_TacticalFactionDef"
.\ppcli.ps1 connect call '{"op":"get","target":"<FAC>","member":"ParticipantKind"}'
#   -> {"$enum":"Intruder","type":"PhoenixPoint.Common.Levels.Missions.TacMissionParticipant"}

# 5 — THE COORDINATE: snap it to a floor, then validate it the way the engine does.
.\ppcli.ps1 connect call '{"op":"get","type":"PhoenixPoint.Common.Utils.UnityLayers","member":"FloorAllMask"}'
#   -> <MASK>. Comes back as a HANDLE, not inline: UnityEngine.LayerMask's only field is private,
#      so it misses the "1-4 public primitive fields" inline rule. Pass it on as {"$h":"<MASK>"}.
.\ppcli.ps1 connect call '{"op":"invoke","target":"@map","member":"SnapXYZ","args":[{"$v3":[11.5,2.0,-4.5]},{"$h":"<MASK>"},0.5,true]}'
#   -> {"type":"UnityEngine.Vector3","x":11.5,"y":0.0,"z":-4.5}   = the snapped point <P>
#      Start the probe ABOVE the floor (y=2.0); SnapXYZ casts down onto the mask.
.\ppcli.ps1 connect call '{"op":"get","target":"<CSD>","member":"Components"}'
#   -> <COMP> {"type":"Base.Defs.ObjectDef[]","count":15,"collection":true}
.\ppcli.ps1 connect items '{"h":"<COMP>","pageSize":20}'
#   -> take the entry of type PhoenixPoint.Tactical.Entities.TacticalNavigationComponentDef (<NAV>,
#      here "Crabman_NavigationDef") and PhoenixPoint.Tactical.Entities.TacticalPerceptionDef
#      (<PERC>, here "Crabman_PerceptionDef").
.\ppcli.ps1 connect call '{"op":"invoke","target":"@map","member":"CanStandAt","args":[{"$h":"<NAV>"},{"$h":"<PERC>"},{"$v3":[11.5,0.0,-4.5]}]}'
#   -> true. false = pick another point and re-snap. NavMeshMap.cs:215; TacticalMap : NavMeshMap, so
#      the binder finds it by walking the hierarchy. The 3-arg overload wins on arity alone.

# 6 — SPAWN AT THAT COORDINATE (TacticalDeployZone.cs:257)
.\ppcli.ps1 connect call '{"op":"invoke","type":"PhoenixPoint.Tactical.Levels.ActorDeployment.TacticalDeployZone","member":"SpawnActor","args":[{"$h":"<CSD>"},{"$h":"<INST>"},{"$h":"<FACDEF>"},{"$enum":"Intruder","type":"PhoenixPoint.Common.Levels.Missions.TacMissionParticipant"},{"$v3":[11.5,0.0,-4.5]},{"$quat":[0,0,0,1]},null]}'
#   -> {"h":"<ACTOR>","type":"PhoenixPoint.Tactical.Entities.TacticalActor","name":"Crabman_1",...}

# 7 — the housekeeping the console command does after the spawn (TacticalDeployZone.cs:415-422)
.\ppcli.ps1 connect call '{"op":"set","target":"<ACTOR>","member":"Source","value":{"$h":"<ACTOR>"}}'
.\ppcli.ps1 connect call '{"op":"get","target":"@tac","member":"SituationCache"}'    # -> <SC>
.\ppcli.ps1 connect call '{"op":"invoke","target":"<SC>","member":"Invalidate","args":[]}'
.\ppcli.ps1 connect call '{"op":"invoke","target":"@view","member":"ResetCharacterSelectedState","args":[]}'
#   `spawn` also calls tacticalActor.StartTurn() (line 419) but ONLY when the new actor's faction is
#   the level's CurrentFaction. Spawning onto a faction that is not on turn — as here — must skip it.

# 8 — PROVE it. Three independent checks; a non-error return from step 6 proves nothing on its own.
.\ppcli.ps1 connect call '{"op":"get","target":"<ACTOR>","member":"InPlay"}'   # -> true
.\ppcli.ps1 connect call '{"op":"get","target":"<ACTOR>","member":"Pos"}'      # -> 11.5, 0.0, -4.5
.\ppcli.ps1 connect call '{"op":"get","target":"<FAC>","member":"Actors"}'     # -> <ROSTER>
.\ppcli.ps1 connect items '{"h":"<ROSTER>","page":1,"pageSize":40}'            # -> "Crabman_1" present
```

**The trap in step 6:** `ActorSpawner.cs:23` calls `DoEnterPlay()` only when `level.IsPlaying`. A
spawn before the level plays is deferred, not lost — `TacticalLevelController.OnLevelStart:636-639`
enters every actor into play — but `InPlay` will read `false` until then. On a Playing level it read
`true` on the very next round-trip, with no wait and no pumping.

#### Corrections to the previously-documented sequence

- **The component type names were wrong.** The old text said to pick the entries ending in
  `NavMeshNavigationComponentDef` and `PerceptionComponentDef`. No such entries exist in a real
  `ComponentSetDef.Components`. The actual types are `TacticalNavigationComponentDef` and
  `TacticalPerceptionDef` (both in `PhoenixPoint.Tactical.Entities`). Anyone following the old
  wording would have found nothing to pass to `CanStandAt`.
- **~~The asset preload is NOT required~~ — that claim was WRONG, and it is back in the sequence.**
  See *The preload, and the false "not required"* below. The transcript above still shows the run as
  it happened — without a preload — because the actor really did come up live, in play and correctly
  positioned. What it did **not** come up with, and what nobody looked at, is a model.
- `Source = the actor itself` looked like a typo and is not: `TacticalDeployZone.cs:415` really does
  `tacticalActorBase.Source = tacticalActorBase`. Kept, and it applies cleanly through `set`.

#### The preload, and the false "not required"

**The defect.** Every spawn plan shipped without an asset preload. Actors spawned by
`spawn-squad.json` exist, act, hold their position and appear in `Map.GetActors` — and are
**INVISIBLE**. Observed in-game 2026-08-25 on `DA_PLT_SLM_24x48_SAN0`: five defs absent from that
mission — `S_Fishman_Praetorian`, `S_SirenSuper`, `S_Chiron_FireWorm`, `Acheron`,
`Queen_Gatekeeper` — all spawned with no model (one rendered as a plant-like placeholder, the rest
as nothing at all).

**Why the original test proved nothing.** The 2026-08-25 P2 run spawned a `Crabman_Gunner` into a
map that **already contained Crabmen**. That def's addressable assets were therefore already
resident, so the spawn could not have failed for want of them however the preload was handled. The
run measured a loaded def and concluded a general capability. Assets are per-**def**: the only case
the test could speak to was the one case that could never break.

> **The general lesson, and it is not about assets.** A capability verified once against
> already-loaded state is **not verified**. Before writing "X is not required", ask what the test
> would have looked like if X *were* required — if the answer is "exactly the same", the test is
> evidence of nothing. The old text even carried the reason for its own doubt ("this Crabman's
> assets were already resident … that case is untested") in the same paragraph that declared the
> step unnecessary.

**The fix, in the plan files alone — `src\` was not touched.** `spawn-at-coordinate.json`,
`spawn-squad.json` and `situation.json` each preload the def before the spawn, and **wait** for it:

```jsonc
{ "id": "assets-loader",  "verb": "call", "save": "AL",
  "args": { "op": "get", "target": "@tac", "member": "AssetsLoader" } },
{ "id": "preload-crt",    "verb": "call", "save": "CRT",
  "args": { "op": "invoke", "target": "${AL.value.h}", "member": "LoadRoots",
            "args": [ [ { "$def": "${DEF.defs[0].guid}" } ], "ppcli" ] } },
{ "id": "loader-timing",  "verb": "call", "save": "TIM",
  "args": { "op": "get", "target": "${AL.value.h}", "member": "Timing" } },
{ "id": "preload-start",  "verb": "call", "save": "UPD",
  "args": { "op": "invoke", "target": "${TIM.value.h}", "member": "Start",
            "args": [ { "$h": "${CRT.value.h}" }, null ] } },
{ "id": "preload-done",   "verb": "wait",
  "args": { "timeoutMs": "${preloadTimeoutMs}", "everyFrames": 2,
            "call": { "op": "get", "target": "${UPD.value.h}", "member": "Stopped" } } }
```

Three things in that are the whole design:

- **`LoadRoots` (`AssetsReferencesLoader.cs:71`) rather than `StartLoadingRoots` (`:58`).** It is
  the same acquisition — `LoadRoots` *calls* `StartLoadingRoots`, so the loader still owns the roots
  and `TacticalLevelController.cs:416` still releases them on teardown — but it is an
  `IEnumerator<NextUpdate>` that ends only once `_loadCrts` is empty. `StartLoadingRoots` returns
  `void` and hands back nothing to wait on. This is the game's own idiom
  (`TacticalLevelController.cs:557-569`).
- **`Timing.Start(coroutine, catchException)` (`Timing.cs:246`) gives the completion signal.** Its
  `IUpdateable.Stopped` is a **positive**, live, **single-call** predicate — which is exactly what
  `wait` needs. The alternatives are not: the plan engine has no `not`, and both
  `AssetsReferencesLoader.IsLoading` (`:19`) and `AssetsManager.IsLoading()` are the wrong polarity
  *and* loader-**global** (`AssetsReferencesLoader.cs:19,94`), so negating one live inside a `wait`
  is not expressible. The trailing `null` is the optional `catchException`: the binder matches arity
  **exactly** (`Reflect.cs:490`), so an omitted optional parameter is a no-match, not a default.
- **It is ASYNCHRONOUS, and that is the trap the old note already named.** Firing the load and
  calling `SpawnActor` on the next round-trip waits for nothing whatsoever.

**Loading is per-def and the acquisition is refcounted** (`AssetsManager.cs:75-97`), so preloading a
def that is already resident costs a refcount bump and one frame — there is no reason to make the
step conditional.

##### VERIFIED IN-GAME 2026-08-25 — the A/B, on one map, with a control

A tactical save on `SCV_PLT_Ambush_56x56_A`, `levelState: Playing`.
Def used: **`S_Chiron_FireWorm_TacCharacterDef`**, chosen because it is **NOT resident** on that map —
`console assets_loaded_roots list_all` lists exactly eight loaded `*ComponentSetDef` roots
(`Acheron`, `Crabman_Template`, `Crate`, `Fishman`, `IntruderExitZone`, `PlayerExitZone`, `Siren`,
`Soldier_Template`) and **no `Chiron` root at all**. That check is the thing the original test never
did.

**The observable** — the actor's own visual hierarchy, not `ok:true`:
`get gameObject` → `GetComponentsInChildren<UnityEngine.Renderer>(true)` and
`…<UnityEngine.Transform>(true)`, read straight off the live handle.

| Spawn | `Renderer` | `Transform` |
|---|---|---|
| pre-fix plan, Chiron assets **COLD** | **3** | **541** |
| fixed plan, **preloaded** | **7** | **637** |
| *pre-fix plan again, after the assets were warm* | **7** | **637** |
| `Fishman_12`, a resident species already on the map | 9 | — |

The third row is the control that makes this a proof rather than a coincidence: the **same
preload-less plan** produces the **same 7 / 637** once the assets happen to be resident. The only
variable that moves the number is asset residency — not the spawn, not the position, not any other
step. A cold Chiron comes up missing **4 of its 7 renderers and 96 transforms**: present, in play,
correctly positioned, and wearing most of nothing.

##### "Every spawn is called *источник заражения*" — it is the Chiron's own name

Reported as a second symptom and it is **not a defect**. `TacticalActorBase.DisplayName` (`:230` →
`GetDisplayName():361`) reads `ViewElementDef.DisplayName1.Localize()`, and `ViewElementDef` comes
off the actor's view (`:301`). Read back live, every def gets **its own** view element and **its own**
name:

| Actor | `DisplayName` | `ViewElementDef` |
|---|---|---|
| `Chiron_2` — spawned, assets cold | `Источник заражения` | `E_View [Chiron_ActorViewDef]` |
| `Chiron_3` — spawned, preloaded | `Источник заражения` | `E_View [Chiron_ActorViewDef]` |
| `Queen_4` — spawned, preloaded | `СКИЛЛА` | `E_ViewElement [Queen_ActorViewDef]` |
| `Fishman_12` — deployed by the mission | `ТРИТОН-РАЗБОЙНИК` | `E_View [Fishman_ActorViewDef]` |
| `Siren_11` — deployed by the mission | `СИРЕНА-ПОДСТРЕКАТЕЛЬНИЦА` | `E_View [Siren_ActorViewDef]` |
| `Acheron_7` — deployed by the mission | `АХЕРОН` | `E_View [Acheron_ActorViewDef]` |
| `Crabman_6/9/10` — deployed by the mission | `АРТРОН-КАРАТЕЛЬ`, `АРТРОН-ЩИТОНОСЕЦ (ЧЕМПИОН)` | `E_View [Crabman_ActorViewDef]` |

The localization key behind the Chiron's label is **`KEY_ALN_CHIRON_NAME`**, and the Queen's is
`KEY_ALN_QUEEN_NAME`. So *Источник заражения* is simply what the Russian build calls a Chiron — the
name is correct, resolved from the right def, and **identical with and without the preload**. Nothing
about identity is degraded: the requested def reaches the spawn intact. Two consequences worth
keeping: a name that reads oddly is a **localization** question, never evidence about the spawn path;
and the preload fixes the **model**, not the label — do not expect it to change a name.

**Can a preload issued AFTER the fact rescue an already-spawned actor? UNPROVEN — leaning no.** In
the controlled attempt the cold Chiron read `3 / 541` and read **`3 / 541` again** after a later
preload of its own def completed in the same mission: no repair. One earlier, uncontrolled reading
of a different cold Chiron went `3` → `14 / 552` renderers/transforms after two further spawns —
neither the full `7 / 637` nor a stable result, and it did **not** reproduce. `AddonsCharacterBuilder`
does rebuild characters off `_assetsLoader.FinishedLoading` (`:58,137,186`), which is the plausible
mechanism, but one non-reproducing observation is not a finding. The five invisible actors that
prompted the question went with their game session before this could be tested against them.

#### What this run taught about the binder

- **Root aliases carried the whole sequence.** `@tac`, `@map`, `@view`, `@selected` were each used as
  a live `target` with no handle bookkeeping. `@selected` is the cheapest way to get a real,
  guaranteed-valid map coordinate to derive from.
- **Envelopes that worked exactly as specified, first try, no retries:** `{"$def":guid}` into a
  `ComponentSetDef`-producing ctor, `{"$h":...}` for every intermediate, `{"$v3":[x,y,z]}` into both
  `SnapXYZ` and `SpawnActor` (bare 3-element arrays would work too), `{"$quat":[0,0,0,1]}`, and
  `{"$enum":"Intruder","type":"...TacMissionParticipant"}`. A bare `null` binds a reference parameter.
- **Bare JSON floats bind to `float` parameters** — `0.5` and `true` went into `SnapXYZ` untouched.
- **The 7-arg `SpawnActor` overload resolved with no `sig`.** Nothing tied, nothing was ambiguous, and
  the static `type` + `member` form reached it without any instance of the deploy zone.
- **Surprise worth remembering:** a `get` that returns a lazy iterator (`TacticalFaction.Actors` →
  `TacticalMap+<GetTacActors>d__61`) projects as a plain handle with **no `count` and no
  `collection:true`** — the object genuinely does not know its own size. `items` still pages it
  correctly. Do not read the missing `count` as "not a collection". `items` on such a handle
  **omits** `count` entirely rather than emitting an empty one (fixed in P3 — a `"count":null` reads
  as "zero items"); `returned`, `page`, `pageSize` and `hasMore` are always there.
- Handles stayed valid across ~30 separate connections over several minutes. One request per
  connection is not one request per session: the 900 s TTL is what matters, not the pipe.

### Deliberate v1 cuts (`ponytail:` in the source)

- By-ref / `out` parameters are refused. A one-shot JSON request has no out-value protocol.
- Indexers are not reachable through `get`/`set`; `invoke get_Item` / `set_Item` instead.
- `double` → `float` is allowed at widening score even though it is formally narrowing. JSON has one
  fractional number type and nearly every game API takes `float`; the strict rule would refuse
  `12.5` for a `Vector3` component. Integers, where truncation is a genuine bug, stay range-checked.
- Def handles are not pinned across an epoch bump. `find {"guids":true}` (or `@def:<name>`) returns guids, so a def costs one cheap
  call to get back; a pin list would be state to keep correct for nothing.
- No `select` (dot path) / `limit` post-filter on the DTO yet. Depth is structurally 1 because
  nothing here recurses, so the byte cap and the page cap are the whole story.

### Where the spec was wrong against real code

- **"all handles released on disconnect" cannot apply.** The pipe is one request per connection
  (`PipeServer` serves a single frame and closes), so there is no session to disconnect from — a
  release-on-disconnect would destroy every handle between two calls of the same sequence. What
  actually bounds handle lifetime here: TTL, the LRU cap, explicit `release`, the scene-unload epoch
  bump, and `OnModDisabled`.
- **"registered Unity conversion 4" has nothing to register.** No conversion is registered in v1, so
  the score exists in the scale and is never awarded.
- **`SaveWithName` does not return an `IUpdateable`.** It returns `IEnumerator<NextUpdate>`
  (`PhoenixSaveManager.cs:549`); the `IUpdateable` whose `Stopped`/`Exception` is the completion
  signal comes from **`Timing.Start`** (`Timing.cs:246-254`). The distinction matters because
  `SaveWithName`'s enumerator on its own is inert until something starts it.
- **`save_game` is not idempotent and the spec's "thin wrapper" therefore is not enough.**
  `EnsureUnique` (`PhoenixSaveManager.cs:154-168`) renames the second save of a name to `<name>_1`,
  so a literal wrapper over `save_game`/`load_game` restores a stale snapshot the second time round.
  `snapshot` deletes first.
- **`journal` / `undo` (spec §4, §6.3) are not implemented and were not attempted.** Nothing in P3
  mutates a definition, so a mutation journal has nothing to journal yet; it belongs with the def-
  editing verbs, not with the plan engine. The docs deliberately do not imply rollback safety.

## P3 — `wait`, `snapshot`/`restore` and the plan engine

Implementation: `src\Plan.cs`, which — like `Reflect.cs` — names **no** Unity and **no** game type.
The one thing it cannot express as another verb (starting a save and knowing when it stopped)
arrives as two `Protocol` delegates the game half installs. That is what lets `selfcheck\` run the
step loop, the caps, the cleanup block and cancellation with no game.

### Cross-frame jobs, and why `cancel` is now real

`wait`, `snapshot` and `plan` return an `IPending` instead of a DTO. `PPBridgeMain.Runner` parks it
and calls `Tick(cancelled)` **once per frame**, inside the same 8 ms budget as everything else —
never a spin, never a block. Two consequences worth stating plainly:

- **`cancel` works, for these verbs.** The flag `PipeServer.Cancel` sets is handed to the job on its
  very next tick; a plan stops there, **runs its `finally` block**, and reports `code:"cancelled"`.
- **`cancel` still cannot interrupt a synchronous verb.** A `call` is one main-thread invocation and
  nothing can cut into it. That is the honest boundary, and it is exactly why the long-running verbs
  are the ticked ones. A not-yet-started job is refused outright (`Protocol.Refusal`).

At most 16 jobs may be parked at once; the 17th is refused rather than queued.

**The client polls to a terminal state, and its ceiling is honest.** `connect`/`plan` poll `status`
every 250 ms up to `-TimeoutSeconds` (300 s). If the job is still running at that point the client
**cancels it** — which for a plan means the `finally` block runs — and answers
`{"status":"timeout","jobId":…,"waitedSec":…,"cancelled":true,…}`. It never returns the last
`{"status":"running"}` as if that were a result: a plan's own `timeoutMs` may legitimately be longer
than the client's ceiling (see `load-mission.json`), and a bare `running` reads like an answer while
leaving the job holding whatever it changed. Poll it yourself with `connect status '{"jobId":"j1"}'`
or raise `-TimeoutSeconds` when a long plan is intended.

### `wait` — the right predicates, not the convenient ones

| Form | Predicate |
|---|---|
| `{"ready":true}` | `TacticalLevelController.HasAnyTurnStarted` (`:237,631,715`) |
| `{"phase":"tactical"}` | the `state` verb's own phase (`menu`/`loading`/`geoscape`/`tactical`/`summary`/`other`) |
| `{"call":{...}}` | any `call`, truthy result, re-evaluated each poll |
| `{"forMs":N}` | **no predicate**: yield N ms of REAL time, then succeed |
| `{"log":"regex", "level"?, "since"?}` | the first Unity log row after `since` (default: rows logged AFTER the wait started) whose message matches; `value` = that row. Not negatable |
| `{"event":{"sub":N, "since"?, "match"?}}` | the first firing of live subscription N after `since` (default: after the wait started), optionally matching a regex over its args JSON. A sub that ends (scene unload, destroyed target) fails the wait with `lastError` "subscription N ended: scene" |
| `{"event":{"target"\|"type", "event", "match"?}}` | the same on a subscription the wait takes itself and releases when it ends, however it ends (an already-live identical sub is reused and left alone) |
| `+ "not": true` | the same predicate, inverted (not for `log` / `event`) |

**`forMs` is the one wait with nothing to poll**, and it exists for fast-forwarding. Geoscape time is
driven by real time through `Base.Core.Timing.Scale` (`Timing.cs:79`), so "let the campaign run for
30 s at Scale 3600" IS the operation — and there is no single fixed-argument `call` that turns "the
campaign clock has passed T" into a bool, because a step's arguments are substituted once. Written as
a predicate that never comes true it would report every healthy fast-forward as a step **failure**;
`forMs` reports it as the success it is. It is still bounded by `MaxWaitMs` and still cancellable.

**`not` exists because half the interesting predicates are the wrong way round** — "the ability has
STOPPED executing", "the queue is EMPTY". The `System.Object.Equals(false, x)` idiom the spawn plans
use cannot express those: it needs the live value as an **argument**, and a step's args are
substituted once when the step starts, so the negation would compare the same stale value forever.
An **erroring** predicate satisfies **neither** polarity — `@tac` is null while a mission loads, and a
negated wait that read "the call failed" as "the thing is false" would come back green the instant a
level started loading.

`Level.CurrentState == Playing` flips **earlier** than `HasAnyTurnStarted`, before the level's own
waiters finish (`Level.cs:225`) — waiting on it lands mid-setup, so `ready` deliberately does not use
it. Spawn completion is `{"call":{"op":"get","target":"<actor>","member":"InPlay"}}`
(`ActorComponent.cs:114`, `ActorSpawner.cs:23`).

`timeoutMs` defaults to 30 s and is hard-capped at 600 s; `everyFrames` defaults to 10. A predicate
that **errors** counts as "not true yet" — `@tac` is null while a mission loads and that is the whole
reason to wait — but the last error is carried into the timeout result as `lastError`, so a predicate
that is broken forever still says why instead of just timing out.

**A predicate that is merely FALSE now says why too.** The timeout result carries `predicate`: the
call as it was actually evaluated, with every `${…}` already substituted. `last:false` is not a
diagnosis, and a plan's assertions routinely hold the diagnosis in their own arguments —
`weapon-test.json` computes an `AbilityDisabledState.Key`, asserts
`Equals("NotDisabled", "${KEY.value}")`, and used to report a bare `false` while the string
`NoSuitableEquipment` it had just read went nowhere. Verified in-game 2026-08-28 with a vehicle as
the shooter: `predicate.args` came back `["NotDisabled","NoSuitableEquipment"]`. One field in the
engine, so it applies to every assertion in every plan rather than to the one that hurt.

### `snapshot` / `restore` — a wrapper, not new serialization

A tactical save already carries every actor, destructible, voxel/dark volume and the level/faction/
mission state (`TacLevelSavegame.cs:45`), with per-actor position, faction, stats, statuses and
inventory. PPBridge writes **no** serialization code. What it does add is the two things the console
command gets wrong for this use:

- **`EnsureUnique` renames a colliding save** to `<name>_1` (`PhoenixSaveManager.cs:154-168`), so
  `save_game foo` twice leaves `foo` *and* `foo_1`, and `load_game foo` comes back to the stale
  first one. `snapshot` deletes an existing save of that name first, so the name asked for is the
  name stored.
- **`SaveWithName` silently does nothing** when the level has no `ISavegameProvider` (`:551`) — i.e.
  in the main menu. That is refused, not reported as a save.

Completion is the `IUpdateable` that **`Timing.Start` returns** (`Timing.cs:246-254`,
`IUpdateable.Stopped`/`Exception`) — note the spec said `SaveWithName` returns it; it returns an
`IEnumerator<NextUpdate>`. `Stopped` alone is not taken as proof: the save is asserted to exist
afterwards.

**`restore` is issue-only and says so.** `SerializationCommands.LoadGame` (`:42`) starts a coroutine
ending in `FinishLevelAndLoadGame` and hands nothing back; there is no load equivalent of the save's
`IUpdateable`. So `restore` returns `{ok, issued:"load_game", note}` and the caller follows with a
`wait` — which a plan does in the same request. It does check the save exists first, because the
command's own "Could not find savegame" is written on a later frame and can never reach the captured
console output of the call.

### The plan engine

One declarative, cross-frame, main-thread run. **Sequencing, variables, waiting, bounded branching,
bounded repetition and cleanup — and nothing else.** No expressions, no user functions, no types:
everything computational is already a `call`.

```json
{"vars":{"x":11.5}, "timeoutMs":60000, "maxSteps":200,
 "steps":[{"id":"a","verb":"call","args":{...},"save":"A","if":"${go}","onError":"fail"},
          {"id":"r","verb":"repeat","args":{"times":3,"while":"${A.value}","steps":[...]}}],
 "finally":[{"id":"cleanup","verb":"release","args":{"h":"${A.value.h}"}}],
 "output":{"actor":"${A.value.h}"}}
```

- **Variables.** `save` stores a step's whole result DTO under a name; `${name.json.path}` reads back
  into any later step (`SelectToken`, so `${DEF.defs[0].guid}` works). Alone in a string it yields
  the **token** — a number stays a number, an `{"$enum":...}` projection binds straight back as that
  envelope. Embedded, it interpolates as text. An **unset** name fails the step and names itself; it
  is never quietly null.
- **References nest.** A pass that produces another `${…}` is substituted again (8 passes, then the
  step fails on a var that references itself), so `"${ROWS.items[${i}].h}"` picks row `i`.
- **A real null is not an unset name.** A name that IS set and holds `null` — a step that succeeded
  and read a null member — fails a step *arg* with "IS set and its value is null", and in `output`
  projects as JSON `null`. That holds ANYWHERE on the path, not only at the leaf:
  `${AFTERVIEW.roots.viewstate.type}` read one frame before the geoscape view enters its first UI
  state projects as `null`, because `roots.viewstate` is a real null. Only a missing or mistyped
  name reads `unresolved: … is not set`.
- **A path that walks off an existing value says WHERE.** `${ST.nope}` answers
  `${ST.nope} - ${ST} is set (keys: ok, phase, scene, level, levelState) but has no 'nope'` — the
  longest prefix that resolves, and what it holds. The old whole-path "is not set (known: …)" listed
  the saved STEP names, which is the right answer only when the FIRST segment is the mistake.
- **Array splice.** `"${...NAME}"` as an ELEMENT of an array expands that var's own elements into the
  surrounding array (`Plan.cs:330-334`); plain `${NAME}` is unchanged, and a spread outside an array,
  of an unset name, or of a non-array value fails the step loudly rather than guessing.
- **Caller vars beat the file's own `vars`** — that is what parameterises a stored plan without
  editing it.
- **Branching:** `if` / `unless` on a step, truthy-tested. A skipped step is traced, never a gap.
- **Repetition:** `repeat` with `times` (capped at 100), an optional `while` guard re-checked before
  each extra pass, and nesting capped at 4. Every pass still burns the global step budget.
- **Cleanup is unconditional, and it is a convention rather than a schema rule.** The engine accepts
  a plan with no `finally` (`Plan.cs:381` reads `p["finally"] as JArray`, and null is a valid answer)
  — deliberately, because an ad-hoc inline plan that takes nothing has nothing to release. Every plan
  shipped in `plans\` has one, and a plan that changes global state without one is a defect rather
  than a style choice; `selfcheck\`'s `EveryShippedPlan` asserts a `finally`, an `output` and a
  `timeoutMs` on **all thirteen** files in `plans\`, and drives two of them
  (`spawn-at-coordinate.json`, `aim-and-run.json`) far enough to prove the whole block drains on an
  early failure. When a `finally` is present it runs on success, on a failed step, on the
  step cap, on the plan timeout and on cancellation — five doors, one exit. It gets its **own** step
  budget and 15 s of grace past the plan's deadline, and a failing step inside it never aborts the
  block (most cleanup is release-what-was-never-taken). That grace is a **bound**: a `finally` that
  overruns it ends the plan with `code:"timeout"` and *"the finally block ran past its … grace
  period"*. Until 2026-08-25 both deadline checks were guarded by `!inCleanup`, so nothing ever read
  the grace deadline — a cleanup block holding a wait that could never be satisfied parked the job
  **forever**. `plan-finally-cannot-hang-forever` in `selfcheck\` is that case, and restoring the old
  guard turns it into `<never finished in 2000 ticks>`.
- **A step's own `timeoutMs` never outranks the plan's.** `load-mission.json` ships
  `timeoutMs: 540000` with a `phaseTimeoutMs: 420000` wait precisely because a save load is slow —
  so a plan that "hangs" for minutes is usually honouring the deadline it was given, not ignoring it.
  Shorten the run through the plan's own vars (`'{"phaseTimeoutMs":90000}'`); the top-level
  `timeoutMs` is read before substitution and cannot be parameterised.
- **Caps that are not advice:** `timeoutMs` 60 s default / 600 s hard, `maxSteps` 200 default / 2000
  hard, 16 steps per frame before the plan yields, 500 trace entries (`"errors"` mode keeps its own
  500 failed rows, so green steps never crowd a late `onError:"continue"` failure out). An unbounded plan on the main
  thread would hang the game, so none of these are optional.
- **Result:** `{ok, code?, error?, step?, result?, steps, elapsedMs, cleanupRan, cleanupSteps, output?,
  outputWithheld?, trace?}` — null fields are omitted (0.3.0). `trace` defaults to `"errors"`: only
  failed steps, minus the fatal one already in `step`/`result`, key absent when empty; `trace:"full"`
  (plan args or plan file) = one compact line per step (`id`, `verb`, `ok`, `ms`, `error`). Full step results are **not** returned —
  ask for what you want through `output`, which is what keeps a 21-step plan inside the response
  budget.
- **A FAILED plan publishes NO `output`.** The gate is in the engine, not in any plan file
  (`Plan.cs`, `PlanRun.Done`): `output` used to be resolved whether or not the run had failed, so a
  plan whose own assertion had just refused the run still handed back every figure it had measured —
  the weapon bench asserted nothing was wedged, failed that assertion, and returned hit rate, damage
  and dispersion anyway. Now `output` is `null`, `outputWithheld` says why, and `result` carries the
  failing step's own DTO — so the value that tripped the assertion (a `wait` reports it as `last`)
  still reaches the caller while the invalid figures do not.
- A plan may not run a plan. The engine cannot recurse.

### `plans\spawn-at-coordinate.json` — the 23 round-trips as ONE request

The P2 acceptance sequence above, parameterised by `defName`, `faction` and `x`/`z`:

```powershell
.\ppcli.ps1 plan .\plans\spawn-at-coordinate.json '{"defName":"Crabman_Gunner_TacCharacterDef","faction":"alien","x":11.5,"z":-4.5}'
```

21 steps, a 3-step `finally`, and an `output` carrying the actor handle, the requested position and
the achieved one. Three things in it are worth copying:

- **`ComponentSetDef.GetComponentDef<T>`** (`ComponentSetDef.cs:19`) replaces the manual `items`
  paging through `Components` — the nav and perception defs come back by type, not by name-matching.
- **An assertion written as a one-shot `wait`.** `CanStandAt` returning `false` is `ok:true` with
  `value:false`, so a plain `call` would sail past an unstandable point and spawn into a wall. A
  `wait` with `timeoutMs:1` turns any predicate into a stop.
- **`wait` on `InPlay`** rather than a read: `ActorSpawner.cs:23` defers `DoEnterPlay` when the level
  is not playing.

Offline the shipped file is parsed and *run* by `selfcheck\` — it cannot get past its first step with
no game, which is the point: that proves the file parses, that the engine walks its real shape, and
that an early failure still drains the whole cleanup block.

### `var` — the console's second surface

`ConsoleVariableAttribute` registers static **fields and properties**
(`ConsoleVariableAttribute.cs:7,36-92`) and `ConsoleCommandAttribute.Invoke` never sees any of them,
so `console god_mode` is an unknown command however it is spelled — the assignment form
`{"command":"god_mode = true"}` too. `var` is the way in. Values are **strings in both directions**
(the game's `GetValue` returns `ToString()` and `SetValue` parses through `Helper.TypeToConvertFunc`),
so a JSON `true` is sent as `"True"` rather than refused.

```powershell
.\ppcli.ps1 connect var '{"name":"god_mode"}'                  # -> {"ok":true,"name":"god_mode","value":"False"}
.\ppcli.ps1 connect var '{"name":"god_mode","value":true}'     # sets, then reads back
```

It is `call ConsoleVariableAttribute.GetValue/SetValue` with the game's three sharp edges guarded:
`HasVariable` first (an unknown name **throws** `ApplicationException`, it does not refuse),
readonly reported rather than swallowed, and the `NullReferenceException` that `GetValue` raises on
an unset `string` variable (`jira_login`, `override_menu`) turned into a named refusal — so
**never enumerate blindly**. Listing stays with `console vars`: the bridge answers it itself (the
game's own `vars` NREs on the first unset string variable and loses the rest), same line format,
an unset value printed as `null`, `ok:true`.

### `plans\aim-and-run.json` — the cursor idiom

The cursor is a plain writable field, so no cursor-scoped command is a dead end:
`PlanarScrollCamera._cursorScreenPos` (`:157`, private, exposed at `:250`, reached through
`CameraManager.CursorScreenPos`, `CameraManager.cs:52`). `UpdateCursorPos()` (`:947`) overwrites it
only when the physical mouse moved (`:984`) and returns immediately while
`CameraBehavior.InputDisabled` is true (`:949-952`).

```powershell
.\ppcli.ps1 plan .\plans\aim-and-run.json '{"x":-0.5,"y":0.0,"z":14.5,"aimOffsetY":0.05,"command":"info","cmdArgs":[]}'
```

Freeze → aim → run → **restore in `finally`**, in one request instead of seven round-trips. The
restore is the reason this is a plan and not a snippet: a run that disables input and dies leaves the
game unusable to a human, and `finally` is the only construct here that runs on failure, on the
deadline *and* on cancel. It is the first cleanup step, before any handle is released, and
`selfcheck\` asserts that about the shipped file.

Three measured traps the plan's own comments carry:

- **Freeze first or results are intermittent** — without `InputDisabled` the identical sequence gave
  an actor on one call and "No actor under the cursor" on the next.
- **Aim height is per-actor and patchy.** `SelectAtCursor` takes only the nearest hit
  (`TacticalView.cs:724`); on one Crabman `Pos.y + 0.6` missed while `+0.4` and `+0.8` both hit.
  Probe with a cheap real command — `info` dumps *all* raycast hits and reports success where the
  cursor commands fail. Floor cells need no probing: `@map.SnapXYZ` then `aimOffsetY 0.05` was exact
  three for three.
- **A live AI turn moves the target between round-trips.** `var ai_enabled false` first.

The aim point is computed with `UnityEngine.Vector3.op_Addition` through `call` — the plan engine has
no arithmetic and does not need any.

> ponytail: `repeat` has no loop variable, so a plan cannot iterate a *list* of targets — one
> aim+run per request. Add an index binding only if batching many cursor commands ever matters.

## Plan library

Every gameplay verb the spec once wanted as new C# (`mission.load`, `spawn.actor`, `res.set`,
`research.unlock`) is a **plan file**, not a verb. The plan engine already sequences, waits, branches,
repeats and cleans up; a C# verb on top of it would be the same call chain with a worse interface and
no way to re-parameterise it without a rebuild. **`src\` was not touched.**

| Plan | Parameters | What it does | Status |
|---|---|---|---|
| `spawn-at-coordinate.json` | `defName` `faction` `x` `z` `probeY` `snapRadius` `preloadTimeoutMs` | one actor at one exact point, assets preloaded first | **VERIFIED** — placement 2026-08-25 (P2), preload + visibility same day (7 renderers / 637 transforms vs 3 / 541 without) |
| `spawn-squad.json` | `defName` `faction` `count` `minDistance` `maxDistance` `useCenter` `centerX/Y/Z` `probeY` `snapRadius` `preloadTimeoutMs` | N actors in a distance **band** around the selected actor (or an explicit point), each position validated with `CanStandAt`, achieved distance reported per actor | **VERIFIED** — placement + distance, and visibility after the preload fix; it spawned **invisible** actors until then, see *The preload, and the false "not required"* |
| `equip-actor.json` | `actor` `itemName` `container` `listMember` | give an in-play actor an item, and prove the container grew | **VERIFIED** |
| `load-mission.json` | `name` `phase` `waitReady` `phaseTimeoutMs` `readyTimeoutMs` | load a savegame and wait on `HasAnyTurnStarted` | **VERIFIED**, both halves — tactical (`phase:"tactical"` in ~20 s) and geoscape (a geoscape save loaded **from a live geoscape** → `phase:"geoscape"`, `Playing`, in 14.9 s, 2026-08-28) |
| `situation.json` | all of `spawn-squad` + `snapshot` `restoreFirst` `itemName` `equip` | restore a snapshot, place a composition at a distance with equipment, summarise the result — preloads the actor def **and** the item def (`give` does the same, `TacConsoleGameplay.cs:770`) | **PARTLY** — spawn+equip body verified, restore head not, preload verification pending |
| `set-resources.json` | `resource` `amount` | apply a resource **delta** through the shipped cheat path, wallet read back before/after | **VERIFIED** 2026-08-28 — Materials **1000 → 1500** on a campaign `start-campaign.json` began from the main menu |
| `unlock-research.json` | `researchId` | `CompleteResearch` (rewards + cascade), state read back before/after | **VERIFIED** 2026-08-28 — `PX_Alien_Fishman_ResearchDef` went **Hidden → Completed**, same campaign |
| `aim-and-run.json` | `x` `y` `z` `aimOffsetY` `command` `cmdArgs` `requireActor` | freeze input, aim the cursor, run a cursor-scoped command, restore | verified 2026-08-25 (P3); `requireActor` **VERIFIED** 2026-08-29 both ways — refused on a point 32 m off the camera centre, green on `Facehugger_9` at every offset 0.2–0.8 |
| `kill-actor.json` | `actorName` `healthDamage` `damageType` `impactForce` `source` | kill ONE named actor through `TacticalActorBase.ApplyDamage`, the same terminal call a bullet makes | **VERIFIED** 2026-08-29 — `Crabman_8` and `Crabman_10` went `IsDead false → true`, ragdoll completed, no exception, with and without a `damageType` |
| `end-mission.json` | `outcome` `lobby` `settleMs` | `win`/`lose` → `GameOver()` → battle summary → `GoToGeoscape()` → the campaign; `lobby:true` → `FinishLevelAndGoToLobby(0)` → main menu | **VERIFIED** 2026-08-29 — from a REAL `GeoScavengingMission`: `UIStateBattleSummary` → `phase:"geoscape"` → `UIStateGeoModal` with `ModalType.GeoScavengeOutcome`, 13.6 s. 2026-09-28 (0.3.1): a `start-mission` (loadmap) mission has no geoscape - `GoToGeoscape` RELOADED the same map (turn 1, `left` timeout 180 s); `lobby:true` → `phase:"menu"`, 7.6 s |
| `geo-fast-forward.json` | `forMs` `scale` | run the geoscape clock at `Scale` for a span of real time, then put `Scale` **and** `Paused` back | **VERIFIED** 2026-08-29 — 30 real s at Scale 3600 advanced `ElaspedTime` `00:00:00 → 1.00:01:37.2`, both values restored |
| `weapon-test.json` | `shooter` `weaponDef` `enemyDef` `distance` `tolerance` `shots` `attackType` `setSpread` `spread` `seed` `targetHp` | equip a weapon, put an enemy at a distance, fire N shots, report every impact point + dispersion | **VERIFIED** 2026-08-28 — see *The weapon bench* below |

```powershell
.\ppcli.ps1 plan .\plans\spawn-squad.json     '{"defName":"Crabman_Gunner_TacCharacterDef","faction":"alien","count":3,"minDistance":9.0,"maxDistance":11.0}'
.\ppcli.ps1 plan .\plans\equip-actor.json     '{"actor":"@selected","itemName":"PX_AssaultRifle_WeaponDef"}'
.\ppcli.ps1 plan .\plans\load-mission.json    '{"name":"TACTICAL_SAVE"}'
.\ppcli.ps1 plan .\plans\load-mission.json    '{"name":"GEOSCAPE_SAVE","phase":"geoscape","waitReady":false}'
.\ppcli.ps1 plan .\plans\situation.json       '{"snapshot":"SNAPSHOT_NAME","count":3,"minDistance":9.0,"maxDistance":11.0,"itemName":"PX_AssaultRifle_WeaponDef"}'
.\ppcli.ps1 plan .\plans\situation.json       '{"restoreFirst":false,"count":3,"minDistance":9.0,"maxDistance":11.0}'
.\ppcli.ps1 plan .\plans\set-resources.json   '{"resource":"Materials","amount":500}'
.\ppcli.ps1 plan .\plans\unlock-research.json '{"researchId":"PX_Alien_Fishman_ResearchDef"}'
.\ppcli.ps1 plan .\plans\kill-actor.json      '{"actorName":"Crabman_10"}'
.\ppcli.ps1 plan .\plans\end-mission.json     '{"outcome":"win"}'
.\ppcli.ps1 plan .\plans\geo-fast-forward.json '{"forMs":60000}'
```

### `spawn-squad.json` — measured, not asserted

> **Verified in-game 2026-08-25**, map `SCV_PLT_Ambush_56x56_A`, anchor
> `@selected` at `(2.50, 0.05, 2.50)`, band **9.0–11.0 m**, 126 ring candidates.
> Requested 3, spawned 3, **64 steps in 328 ms**, cleanup ran.
>
> | Actor | Achieved position | Achieved distance |
> |---|---|---|
> | `Crabman_2` | `-7.5, 2.43, 0.5` | **10.472 m** |
> | `Crabman_3` | `11.5, 0.00, 2.5` | **9.000 m** |
> | `Crabman_4` | `8.5, 0.03, -5.5` | **10.000 m** |
>
> Second, independent observation: the alien faction's own `Actors` enumeration went from 8 actors
> to 11 and lists `Crabman_2/3/4`; a fresh `get Pos` on each new handle returned exactly the three
> positions above, and `InPlay` read `true` on all three. `{"ok":true}` was never the evidence.

Distance is a **search constraint, not a promise** — the plan reports what it achieved. The search is
the engine's own composition: `TacticalMap.GetPositionsInRange` (`:446`) for the ring,
`@map.SnapXYZ` onto `UnityLayers.FloorAllMask`, then `@map.CanStandAt(nav, perception, pos)`.

Three idioms in it are new and worth stealing:

- **The engine has no `not`, so the negation is a real call.** `System.Object.Equals(false, x)` is the
  shortest expression of "not x" that always resolves, and it is what lets `repeat`'s `while` mean
  "keep searching until a standable point turns up".
- **The engine has no list building, so the game holds the list.** One `System.Collections.ArrayList`,
  one interpolated line per actor (`"${ACTOR.value.name} at ${ACH.value.x},… dist=${DIST.value}"`),
  read back at the end with `items`. That is how per-actor requested-vs-achieved survives a loop whose
  `save` names are overwritten every pass. Note `new ArrayList()` is **refused as ambiguous** — the
  binder scores the static `.cctor` alongside the `.ctor` — so the capacity ctor `args:[16]` is used.
- **`repeat times` must be a LITERAL.** `Clamp` (`Plan.cs:83-88`) only accepts a JSON integer and
  `Repeat` reads `step["args"]` **before** substitution runs, so `"times":"${count}"` silently means
  **1**. The count parameter is honoured by the `while` guard instead —
  `Utl.LesserThan(spawnedSoFar, count, 0.01)` — with the literal `times` as the hard ceiling (12).

> ponytail: random ring candidates rather than an indexed scan, because `repeat` has no loop variable
> to put in `${LIST.items[${k}]}` (the nested form itself works since 2026-09-02, there is just
> nothing counting `k`). It also spreads the squad instead of clustering it at the
> ring's first cell. A loop variable + `until` would be ~8 lines in `Plan.cs`; add them only if
> deterministic placement ever matters.

#### A cosmetic tail step must not invert the verdict — `reset-selection`

Three spawn-squad runs on 2026-08-25 reported `FAILED` while **the spawn had already succeeded**.
The failing step was `reset-selection`, the last piece of housekeeping copied from the console
command (`TacticalDeployZone.cs:422`), and it threw
`InvalidOperationException: Map is updating, cannot calculate path!` — the navmesh was rebuilding
after in-combat explosions and `ResetCharacterSelectedState` re-runs selection, which asks for a
path.

Both halves of that were wrong. A post-spawn cleanup step has no business computing a path, and a
failure in it must not overturn the verdict of a plan whose real work is done: **a false `FAILED`
is worse than a warning, because it invites spawning the whole squad a second time.** All three
spawn plans now carry `"onError": "continue"` and `"save": "RESET"` on that step, and report
`selectionReset` in their `output`. The step is still traced with its exact error — the plan
succeeds *with a warning* rather than lying in either direction.

### `equip-actor.json` — and the trap that made its first run fail honestly

> **Verified in-game 2026-08-25.** `Crabman_4`, `PX_AssaultRifle_WeaponDef`: equipment count
> **2 → 3**, and the added instance's own `ItemDef.name` read back as `PX_AssaultRifle_WeaponDef`.
> Second, independent observation: a fresh read of the actor's `Equipments` and of every entry's
> `ItemDef` returned `Crabman_LeftHand_Grenade_WeaponDef`, `Crabman_RightHand_Gun_WeaponDef`,
> `PX_AssaultRifle_WeaponDef`.

The first run **failed**, and the failure was the point: `countBefore` and `countAfter` were both 2
while `AddItem` had returned a live `Weapon`. `EquipmentComponent.Equipments` is
`Items.OfType<Equipment>().ToList()` (`EquipmentComponent.cs:28`) — a **fresh list every call**.
Holding one handle across the add measures the same stale snapshot twice. The plan now re-reads the
list on both sides. The assertion is a one-shot `wait` on `Utl.GreaterThan(after, before, 0.01)`, so a
container that did not grow is a named failure rather than a cheerful `ok:true`.

`find` is a substring match and `defs[0]` is a hard reference, so name the def **exactly**:
`"PX_AssaultRifle"` resolves to `PX_AssaultRifle_AmmoClip_ItemDef` first.

### The `finally` contract, tested by killing a plan on purpose

`aim-and-run.json` was run with `command: "no_such_command_xyz"`. The plan failed at `run-command`,
`finally` ran all **5** steps, and an independent read afterwards returned
`CameraBehavior.InputDisabled == false`. A plan that disables input and dies does **not** leave the
game unusable to a human. Every plan here carries a `finally`, a `timeoutMs` and bounded iteration;
`situation.json` restores `ai_enabled` first, before any handle is released, for the same reason.

### What is NOT reachable, honestly

- **Launching an arbitrary map from scratch — REACHABLE, and this entry used to say otherwise.** The
  old note looked only at the GEOSCAPE commands: `create_mission` does always target the site under
  the geoscape cursor and take no coordinate, plot, seed or roster (`GeoSite.cs:1200-1203`), and
  `launch_mission` does need a roster-deployment state or a selected `GeoVehicle` at the cursor site
  (`:1143-1171`). The menu-only `loadmap` (`MapPlot.cs:320-366`) needs none of that: it assembles
  the `TacticalGameParams` itself and `MenuCrt` branches on the params type into `TacticalGameCrt`.
  `plans\start-mission.json` drives it from the main menu in ~12 s, and `build-mission.json` does
  the same with a map, mission type, roster and enemy budget you choose. Loading a save
  (`load-mission.json`) is the other answer, not the only one.
- **An absolute resource setter.** `Wallet.Apply` is a diff (`Wallet.cs:140`) and the plan engine has
  no arithmetic, so `set-resources.json` applies a **delta** and reports the wallet before and after.

### Leaving a live geoscape — VERIFIED IN-GAME 2026-08-28

Every plan that has to get back to the menu — `start-mission`, `start-campaign`, `build-mission`,
`load-mission` — used to refuse outright when a campaign was open, because doing it wedged the
process at `{"phase":"menu","level":null}` forever. They no longer refuse.

**The old diagnosis was wrong.** It named `GeoscapeView.Update`, and it is not that: setting
`UpdateStateStack=false` on its own, a different `MenuEnterReason` and deactivating the whole level
GameObject were each tried live and each still wedged. The crash is **synchronous**, inside
`Level.SetCurrentCrt` → `GeoLevelController.OnLevelEnd` → `GeoVehicle.OnExitPlay` →
`GeoMap.UnRegisterVehicles` → `UIStateVehicleSelected.OnVehichleChanged` → `ResetViewState`, where
`UIStateInitial` **re-selects the vehicle** on the way in and the aircraft info panel is rebuilt in
the middle of the teardown. Under TFTV `AircraftReworkMaintenance.GetMaintenanceFactor` NREs there;
the throw kills `SetCurrentCrt`, the geoscape scene is never unloaded, and a second `MenuCrt` starts
on top of the first.

**The fix is what the game itself does before it tears a geoscape down** to launch a mission
(`GeoLevelController.cs:1406,:1444`): set `GeoscapeView.UpdateStateStack = false`, then call
`GeoscapeView.ToLoadingState()` — so no vehicle is selected when the vehicles exit play — and only
then `FinishLevelAndGoToLobby`. `ToLoadingState` is the load-bearing one: `ResetViewState` is the
trap, because `UIStateInitial.EnterState` switches straight back to `UIStateVehicleSelected`.

Verified in ONE process: geoscape → menu (`IsPlaying` true) → a playing tactical mission, two
campaigns back to back, `build-mission` from a live geoscape, and a geoscape save loaded from a live
geoscape in 14.9 s. `start-mission` reports `cameFrom:geoscape` when it came that way. Leaving a
tactical mission was always fine and still is.

### One unverified step is left — and what the geoscape cost to reach

Every shipped plan has been run in-game except **`situation.json`'s restore head**: its spawn and
equip body is `spawn-squad.json`'s and `equip-actor.json`'s, both proven, but the snapshot-restore
step at the front was never seen to complete (the session's game process died mid-load). Run it with
`restoreFirst:false` to stay on proven ground. The table above says the same thing per plan.

Three other plans carried an UNVERIFIED label until 2026-08-28, all for one reason: nothing could
reach a live geoscape without a human playing one. `start-campaign.json` removed that, and all three
were run against the campaign it generated from the main menu.

- `load-mission.json`'s geoscape half — a geoscape save loaded **from a live geoscape**,
  `phase:"geoscape"`, `Playing`, in 14.9 s.
- `set-resources.json` — Materials **1000 → 1500**.
- `unlock-research.json` — `PX_Alien_Fishman_ResearchDef` **Hidden → Completed**. Its old default
  `PX_Alien_Autopsy_ResearchDef` does not exist in this build's repository at all; `ResearchDef.Id`
  usually equals the def name but not always, which is exactly why `index` stores the id separately.

The failed attempts that came before are still worth keeping, because what they established
generalises:

- **`load_game` on a save the build cannot open fails by STALLING, not by erroring.** There is no
  completion signal to say otherwise (`SerializationCommands.cs:44`) — which is exactly why `restore`
  is documented as issue-only. The game parks at
  `{"phase":"menu","scene":"BaseScene","levelState":"none"}` and sits there.
- **Never issue a second `restore` while one is still in flight.** That is what killed the process.
- **The usual cause is a MOD-SET mismatch, and the game log names it.** A geoscape save written with
  mods that are not activated in the install you are loading it into cannot have its level data
  deserialized:

```
[ERROR] Serialization reader: Error reading type data for type
        <SomeMod>.SomeDef, <SomeMod>, Version=1.0.0.0
[ERROR] Reading save game level objects failed! Metadata: '<save>.zsav'
[ERROR] Failed to deserialize level data from save '<save>'!
NullReferenceException ... PhoenixPoint.Common.Game.PhoenixGame+<GeoscapeGameCrt>d__81
```

- **`IsLoadable()` is not a predictor.** It checks version and DLC, never the mod set — every save in
  a 14-save set answered `true`, including the ones that could not come up. Read the save's own
  `Mods` instead: `PPSavegameMetaData.Mods` is a list of `SaveModEntry {ID, Version}`, readable live
  over the pipe (`@phoenix.SaveManager` → `GetSaves()` → `items` → `Mods`).
- **The honest fixes** are to activate the mods the save names, or to produce a geoscape save with
  the install you are driving. A save the install cannot open still stalls silently, so a geoscape
  `restore` is still a slow, unsignalled operation — but it is no longer a process-killing one: the
  teardown wedge it used to trigger is fixed (see *Leaving a live geoscape*).

## The weapon bench — `observe` and `plans\weapon-test.json`

A modder builds a weapon and wants to see it fire *now*: real numbers, and real tracers.

```powershell
.\ppcli.ps1 plan .\plans\weapon-test.json '{"weaponDef":"PX_AssaultRifle_WeaponDef","enemyDef":"crabman","distance":10.0,"shots":5}'
.\ppcli.ps1 plan .\plans\weapon-test.json '{"weaponDef":"PX_AssaultRifle_WeaponDef","distance":10.0,"shots":5,"setSpread":true,"spread":0}'
```

### `observe` — the one thing that needed new C#

Everything else in this plan is a `call`. Seeing **where a shot landed** is not, and it is worth
being precise about why every cheaper route fails:

- `call` has only `new`/`get`/`set`/`invoke` (`Reflect.cs:306-314`), so nothing can subscribe to
  `TacticalActor.DamageAppliedEvent`.
- The ability report containers are flushed either side of a volley
  (`TacticalLevelController.cs:1803,1855-1866`), so they cannot be read afterwards.
- `Map.ProjectilesInFlight` is gone by the time anyone could read it
  (`ProjectileLogic.cs:305,359`).
- The Unity log line in `TacticalActorBase.ApplyDamageInternal` (`:850-852`) prints an impact point —
  but only for **actor** damage, and it is skipped entirely under god mode (`:846`). A terrain miss
  logs nothing, and a terrain miss is exactly what measures spread.

**The seam: a Harmony PREFIX on `ProjectileLogic.OnTrajectoryEnd(CastHit, Vector3)`**
(`ProjectileLogic.cs:333`, `src\ShotPatch.cs`). Every projectile passes through it exactly once
whatever happened to it — all three flight paths end there (`:125`, `:160`/`:186`, `:272`) — and
`lastHit` carries the terminal point even when nothing alive was hit.

- **Prefix, not postfix, and that is load-bearing.** `OnTrajectoryEnd`'s last act is
  `_damageAccum.ApplyAddedDamage()` (`:355`), which ends in `_targetsData.Clear()`
  (`DamageAccumulation.cs:644,701`). A postfix reads an emptied accumulator and reports every shot
  as a miss.
- **Simulations are skipped.** The damage predictor runs this identical code every time the UI hovers
  a target — a simulation is a `ProjectileLogic` with no `Projectile` (`:41`).
- **OFF by default.** Nothing is patched until `observe {"action":"start"}`, and `stop` unpatches.
  The prefix cannot throw.

**The ring is bounded, and the answer says by how much.** It holds **512** impacts (`Shots.Capacity`)
and overwrites the oldest beyond that; `observe read` lists a newest-first page of rows — default **10**, `pageSize` up to **200**
(`Shots.MaxRows`), `page` 0-based from the newest end, `pageSize:0` = summary only — because when a
run overflows it is the last shots that are being asked about. So `impacts` is not "every impact" — read it against the three counters in the
same answer: `recorded` is everything the prefix saw, `stored` is how many the ring still holds,
`dropped` is how many it overwrote, and `returned` is how many rows the listing carries. Every hit,
damage and dispersion figure is computed over `stored`, not over `recorded`.

`observe read` gives the impact rows and `dispersion` (`mean` / `sigma` / `max`) about both the group
centroid and the aim point, plus **two families of hit and damage figures that must not be confused**:

| Per-TARGET — the weapon's score | Any-ACTOR — everything a projectile touched |
|---|---|
| `targetHits` `targetMisses` `targetHitRate` `damageOnTarget` | `hitsAnyActor` `misses` `hitRateAnyActor` `damageOnActors` `damageTotal` |
| keyed on the aimed-at actor's instance id | a bystander, a dead tree, the shooter's own body all count |

`observe start` is told the target id; without one the per-target figures read `0` rather than quietly
falling back. The bench used to report only the any-actor family, so a stray hit read as the weapon
doing more than it does — a live 10-shot run read `targetHits` **6** against `hitsAnyActor` **9**, and
`damageOnTarget` **153** against `damageOnActors` **201**.

Dispersion is measured about `TacticalAbilityTarget.GetWorkingPosition()` (`:175`) — the point the
shot was actually aimed at — and **not** the enemy's `Pos`, which is its FEET. The feet offset was
being carried as if it were weapon spread: one real run read `mean` **0.9403** about the feet and
**0.3896** about the working position, a 2.4x inflation. `enemyFeet` is still reported, so the old
figure stays derivable.

The pure half (`src\Shots.cs`) names no Unity and no game type, so `selfcheck\` exercises the ring,
the caps and the arithmetic with no game running.

**Two rows that would have lied, both caught live:**

- A projectile that hits **nothing at all** comes through with the static `SDummyHit`
  (`ProjectileLogic.cs:25,107,217`): no collider, point exactly `(0,0,0)`. Reporting that as an impact
  *at the world origin* is a fabricated coordinate — and it wrecks the figures: a run with two such
  rows read a **4.2 m** group where the real one was **0.2 m**. Such a row now comes back with null
  coordinates, still counts as a miss, and stays out of the dispersion.
- **HP before/after is not the damage measurement.** A stat is recomputed from its base plus its
  modifications, so a raised `Health.Max` does not stay raised: a run set `5000`, read `5000` back,
  and finished at `77` — the def's own max minus 63 damage. The accumulated damage figures are the
  authoritative ones, and in a clean run they reconciled exactly: `23+33+23+24 = 103 = 5000 → 4897`.

### VERIFIED IN-GAME 2026-08-28 — and the control run that makes it evidence

A tactical save on `SCV_PLT_Ambush_56x56_A`, `Playing`.
`PX_AssaultRifle_WeaponDef` on `Soldier_4`, a `Crabman_Gunner` spawned at ~10 m, 5 shots, freshly
reloaded mission before each run.

| Run | Hits | Group `mean` | `sigma` | `max` |
|---|---|---|---|---|
| stock spread (`weapon_spread` 1) | 5/5 | **0.1444 m** | 0.1113 | 0.3238 |
| **control, `spread: 0`** | 5/5 | **0.0015 m** | 0.0008 | 0.0029 |

**~100x tighter**: all five zero-spread impacts inside 3 mm of each other at 10.18 m. That is what
zero dispersion has to look like, and it is not a number a broken tap could produce. The earlier
clean run reconciled independently three ways — 5 shots → 5 projectiles → 5 charges, and the damage
sum equalled the HP delta exactly — and its one miss was recorded landing in
`GEN_Wall_1x_Full (15)`, which is precisely the observation no event and no log line can give.

### What the bench measured about the game itself

- **`Activate` is unreachable through `call`.** `Ability` (`:34`), `TacticalAbility` (`:1078`) and
  `ShootAbility` (`:152`) all declare `Activate(object)`, so the binder scores three candidates equal
  and refuses as ambiguous — and `sig` cannot break the tie, because the parameter types are
  identical. Same for `IsEnabled` (`Ability.cs:29` / `TacticalAbility.cs:367`) and for
  `BaseStat.Set` vs `StatusStat.Set`. The reachable siblings are `ExecuteAndWait`,
  `GetDisabledState` and `SetToMax`, each declared once. **`Execute` is an iterator** — calling it
  through `call` builds the state machine and never fires a shot; `ExecuteAndWait` calls `Activate`
  itself and returns a plain `NextUpdate`, so no `Timing` pump is needed anywhere.
- **Firing out of turn is clean.** Three runs with the **alien** faction current all reported
  `NotDisabled`, fired and recorded impacts — nothing in `Activate` gates on the current faction, so
  the plan does **not** end any turns. The one consequence: `@selected` is null during another
  faction's turn, so pass an explicit `shooter` handle then.
- **The weapon must be SELECTED, not merely held.** `AddItem` leaves the previous selection in place
  and the ability then reports `EquipmentNotSelected`. `Activate` would select it itself
  (`:1087-1090`) — but every enabledness check happens first.
- **`AbilityDisabledState` is not an enum.** It is a struct whose only field is a string `Key`
  (`:7,163`), and its `ToString()` localises. Read the `Key`.
- **Ammo: `TacticalItem.ReloadForFree()`** (`:830-848`) is the game's own fill-to-max and covers both
  shapes — magazines for `CompatibleAmmunition[0]`, `SetChargesToMax` otherwise. `equip-actor.json`
  adds an item and never loads one, which is why a weapon from it cannot fire.
- **A shot is not a projectile.** `PX_AssaultRifle` fires **six** projectiles per pull of the trigger
  — and the count is a PRODUCT, `GetNumberOfShots(attackType) * ProjectilesPerShot` (`Weapon.cs:202,640`).
  For `PX_AssaultRifle_WeaponDef` that is `AutoFireShotCount` 6 × `ProjectilesPerShot` 1; reading
  either field alone gets the right answer here only because the other is 1. One activation runs all six through one
  loop (`TacticalLevelController.cs:1817`). So `shots` counts **activations** and `projectiles`
  counts impacts; the bench reports both, plus `projectilesPerShot`, because without that number the
  two read as a contradiction.
- **Pacing a volley needs two predicates, and three plausible single ones are dead ends.**
  `ActionComponent.HasPlayingActions` (`:164-182`) counts `NotStarted` as well as `Playing` and looks
  perfect — but `IdleAbility` sits on that same channel permanently, so it is never false. The
  ability's own `IsExecuting` is false while a shot is merely **enqueued** (`ShootAbility.cs:173`
  takes `EnqueueAction` for a Regular shot), and each enqueue is `soloAfterCurrent`, which **cancels
  everything already queued** (`ActionComponent.cs:80-91`). `Map.HasActiveProjectiles` is false
  before a shot has spawned its projectile *and* false between two shots of one burst.
  What works: `Shots.Landed` for "this shot reached its impact", then
  `TacticalActorBase.HasExecutingAbility(null, false)` (`:695`, which explicitly skips `IdleAbility`
  at `:699`) going false for "the whole activation is over". Verified both ways live — false on an
  idle actor, true through a burst.

### Known limits

- **`shots` is accepted from 1 to 100** (the engine's own `repeat` ceiling, `Plan.cs MaxIterations`),
  as a whole number; a request outside that range, or a fractional one, is refused up front by name
  rather than truncated into a short volley reported as `ok`. **Accepted is not the same as
  answerable**, and two bounds bite before 100 does:
  - **The ring.** 100 activations of a 6-projectile burst is 600 impacts against a 512-entry ring, so
    a max-length volley fails `assert-nothing-dropped` by construction. Ask for a length whose
    projectile count fits.
  - **A target that DIES.** Once actors start dying, something throws inside `OnTrajectoryEnd`. The
    stack is cut at the Harmony wrapper, so the culprit **cannot be named** — do not attribute it to
    any particular mod or `Die` patch. The plan refuses by name rather than reporting the volley.
  - **Pacing needs the right settle predicate**, and that is what bounded volley length before it was
    understood. `Shots.Landed` answers "this shot reached its impact"; `HasExecutingAbility(null,
    false)` (`TacticalActorBase.cs:695`, which skips `IdleAbility` at `:699`) answers "the whole
    activation is over". Both are needed, because a Regular shot is *enqueued*, not played
    (`ShootAbility.cs:173`), and each enqueue is `soloAfterCurrent`, which discards everything already
    queued (`ActionComponent.cs:78-91`) — a settle that releases on the enqueue tears through a burst
    counting activations that were then thrown away, and the next `landed` waits forever on an actor
    that reads idle. Swapping that one predicate moves the *same* run between **4** and **20**
    activations, which is the falsification pair rather than one happy result. Target death was ruled
    out separately: before a failing activation the target read `InPlay` at full health, and
    `Health.SetToMax` before every shot changed nothing.
- **`recovered` must read `0`, and a non-zero value invalidates the run.** `OnTrajectoryEnd` removes
  the projectile from `ProjectilesInFlight` and clears `Projectile.IsActive` in its **last two
  statements** (`ProjectileLogic.cs:359-360`), *after* `_damageAccum.ApplyAddedDamage()` (`:355`)
  runs the whole damage chain — the game's own code and every Harmony patch sitting on it alike. One
  throw in there and the projectile is never released, so `TacticalMap.HasActiveProjectiles`
  (`TacticalMap.cs:133`) is stuck true for the rest of the mission and the game's own firing
  coroutine waits on it forever (`TacticalLevelController.cs:1759,:1797`). `ShotPatch.Unwedge` runs
  those two statements itself and returns `__exception` **unchanged**, so the throw still reaches the
  log. **The finalizer cannot say what threw** — the stack is cut at the Harmony wrapper — so
  `recovered` reports that a repair happened and never who caused it; do not read it as naming a mod,
  and do not advise removing one on the strength of it. Each repair increments the count.
  **A non-zero `recovered` FAILS the plan** — the
  `assert-nothing-wedged` step is fatal by design: the release keeps the mission playable, which is
  worth having, but the hit and damage figures were then measured *across* a repair, and reporting
  them anyway would be exactly the silently-wrong answer this bench exists to refuse. **Failing was
  not enough on its own** — the engine used to resolve `output` regardless, so the assertion fired and
  the figures came back anyway. A failed plan now publishes no `output` at all, and the predicate
  reads `Shots.Recovered` directly so the COUNT survives in the failure's `result.last`.
- **`dropped` must read `0` too, for the same reason.** The impact ring holds `Shots.Capacity` (512)
  and overwrites the OLDEST beyond that, and every statistic — hit rate, damage totals, dispersion —
  is computed over what the ring still holds. A non-zero `dropped` therefore means the answer is a
  measurement of the last 512 projectiles reported under the heading of all of them, so
  `assert-nothing-dropped` refuses the run the same way. At the plan's own ceiling this is reachable,
  not theoretical: 100 activations of a 6-projectile burst is 600. On a run that comes back at all,
  `stored`, `dropped` and `returned` are in the output — `returned` (capped at `Shots.MaxRows`, 200)
  trims the impact LISTING only and changes no statistic.
- **`shots` must be a whole number.** `1.5` sits inside 1..100, so the volley used to fire twice and
  then die minutes later at `assert-volley-not-long` with an enemy already spawned. It is now refused
  up front by `assert-shots-integral`.
- **The enemy placement is a random draw from the distance band**, so it can land behind cover and
  the run FAILS at `assert-target`. That is the takeability check working. Re-run, or set `seed`.
- **The plan does not spawn the shooter.** It equips the one you have selected. Use
  `spawn-at-coordinate.json` first if the mission has none.
- **Spawned enemies are left in place on purpose** (watching the tracers is half the point), so
  repeated runs litter the map. Reload the save between measurements.

## Observability — `log` and `events` (0.3.0)

Stop polling state to find out what happened: the bridge records it as it happens, and a reader asks
for the delta. Both verbs share one shape (`src\Taps.cs`, `SeqRing<T>`): every row gets the next
sequence number, the reply's `next` is the seq to pass as `since` on the next read, and the ring is
bounded (oldest overwritten; a reader that fell behind gets `dropped:N`).

| Read arg | Meaning |
|---|---|
| no `since` | the TAIL: the newest page; `next` = newest seq, so the following read is a pure delta |
| `since:N` | rows with seq > N, oldest first; a full page stops at its last row (`hasMore:true`, `next` = that row) |
| `since` > newest | `code:"cursor"` — the game restarted or the ring was cleared; re-read with `since:0` |
| `pageSize` | 1..200, default 25; `pageBytes` 1024..196608, default 8192 (a page always carries ≥ 1 row) |
| `match` | .NET regex; bad pattern → `code:"args"`. ONE 100 ms budget per request (`TapPage.RegexBudgetMs`); spending it, or one row hitting the 50 ms row timeout, → `code:"regex"` (never a silently partial scan) |

Reply: `{ok, rows?, next, hasMore?, dropped?}` — `rows` absent when empty, so an idle poll is
`{"ok":true,"next":1234}`. A page is always ≥ 1 row; ONE row alone over `pageBytes` is cut to fit
and flagged (`log`: stack dropped, `m` cut, `clipped:true`; `events`: `a` dropped, `clipped:<bytes>`).

`wait {log}` / `wait {event}` fail AT ONCE instead of timing out when polling can no longer be
truthful: `code:"dropped"` (the ring overwrote rows after the wait's `since` before a poll scanned
them), `code:"cursor"` (`since` ahead of the ring — refused at start like a read, or the ring
restarted mid-wait), `code:"regex"` (budget). Bad `level` → `code:"args"`.

### `log`

- Source: `Application.logMessageReceivedThreaded`, hooked when the bridge ARMS (not on a merely
  enabled mod), unhooked on disable. Every thread's messages; the callback locks and never throws.
- Ring: 1000 rows (`LogTap.Capacity`); message stored clipped to 1000 chars, stack to 1500. The
  bridge's own `PPCLI|<id>|…` batch markers are skipped.
- Row: `{"s":seq, "l":"L|W|E|A|X", "m":"…"}` (log / warning / error / assert / exception). `m` is
  clipped to `clip` chars (default 300, 40..1000) with `...(+N)` = chars cut. `st` (stack) only with
  `stack:true`.
- `level`: MINIMUM severity — `log` (all), `warning` (W,E,A,X), `error` (E,A,X); anything else
  (reads AND waits) → `code:"args"`.
- `log {"status":true}` → `{ok, hooked, next, stored, capacity}`; `hooked:false` = the bridge is not
  armed, so an empty ring is not a quiet game.

```powershell
.\ppcli.ps1 connect log '{}'                                   # newest 25 lines, next=N
.\ppcli.ps1 connect log '{"since":N,"level":"error"}'          # only new errors
.\ppcli.ps1 connect wait '{"log":"NullReferenceException","level":"error","timeoutMs":60000}'
```

### `events`

- `{"subscribe":{"target":"@tac"|"h:…"|{"$h":…}, "event":"ActorDeathEvent"}}` (or `"type":"X"` for a
  static event) → `{ok, sub, event, next, existing?}`. Only PUBLIC events. An unknown name is refused
  `code:"member"` listing the type's events (≤ 40). Same target+event again → the live sub,
  `existing:true`.
- The handler is built with `System.Linq.Expressions` for the event's own delegate signature (any
  arity, generic `Action<…>` included; non-void or `ref`/`out` delegates refused `code:"type"`), and
  never throws into the game's invocation. `Expression.Compile` verified on the game's Mono 2026-09-28
  (`Expression.Lambda(Constant(42)).Compile().DynamicInvoke()` → 42 via `call`).
- Row: `{"s":seq, "sub":id, "a":[args]}`. Args are projected SHORT at fire time (`Reflect.Brief`) —
  the objects may be gone by the read, and no handle is minted: a scalar is its value (enum = name,
  string ≤ 160 chars), a Unity object `{type, name, id}`, any other object `{type}` + up to 8 public
  FIELDS (no getter runs) one level down (a nested plain object keeps ≤ 4 scalar fields), null/false
  dropped. `DeathReport` → `{"type":"DeathReport","Actor":{type,name,id},"Killer":{…},"FromFire":true,
  "ImpactForce":{x,y,z}}`. `handles:true` on subscribe = full `Project` with live handles (heavy).
- Per record: ≤ 8 args (`EventTap.MaxArgs`; rest → `{"$moreArgs":N}`); one arg over 1 KiB of JSON
  → `{"$clipped":"<Type>","bytes":N}`.
- Threads: projection runs ONLY on Unity's main thread (id captured at mod enable). A firing on any
  other thread records scalars (string/number/bool/enum) and names objects `{"$offMain":"<Type>"}`
  — no Unity read, no handle minted. `fired` is counted with Interlocked.
- Caps: 16 live subs (`code:"cap"`), 1000-row ring. A wait-owned sub is released on EVERY exit: the
  wait ending, its plan cancelled or past its deadline, or the Runner refusing to park it.
- Unsubscribe detaches FIRST: a remove accessor that throws → `{ok:false, code:"threw", removed,
  failed[{sub,error}]}`; the handler is still attached, so the sub STAYS listed (`removeError`) and
  can be unsubscribed again.
- A sub ENDS on `{"unsubscribe":id|"all"}`, when its target is destroyed (checked on every `events`
  request), or when the scene holding its target unloads (a non-Unity target: any scene unload; a
  static event: never). A read with `sub` then carries `ended:"unsubscribed|destroyed|scene"`.
- `{"list":true}` → `{ok, subs[{sub, event, on, fired, removeError?}], next}`.

Events verified to exist as C# `event`s in the decompile (`TacticalLevelController.cs`):
`ActorDeathEvent` (`ActorDeathHandler(DeathReport)`, :277, fired :795), `NewTurnEvent`
(`(TacticalFaction prev, TacticalFaction next)`, :303, fired :716), `AbilityExecutedEvent`
(`(TacticalAbility, object parameter)`, :311, fired :1182), `ActorDamageDealtEvent`
(`(TacticalActor, IDamageDealer)`, :337); also `ActorWoundedReportEvent`, `ActorMovedEvent`, … (≈30).
`GeoscapeEventSystem.GeoscapeEventRaised` is `event Action<GeoscapeEvent>` (`GeoscapeEventSystem.cs:110`,
fired :657) — subscribe through a handle to the level's `GeoscapeEventSystem`.

```powershell
.\ppcli.ps1 connect events '{"subscribe":{"target":"@tac","event":"ActorDeathEvent"}}'   # sub 1, next N
.\ppcli.ps1 connect events '{"since":N,"sub":1}'
.\ppcli.ps1 connect wait '{"event":{"target":"@tac","event":"NewTurnEvent"},"timeoutMs":120000}'
```

## `imgui` — list and press OnGUI buttons (0.3.0; force live-verified + layout-safe since 0.3.2, post EXPERIMENTAL + live-failed)

For mod UIs drawn with Unity IMGUI (`OnGUI` + `GUI.Button` / `GUILayout.Button` / `GUI.Toggle` /
`GUILayout.Toggle`) — e.g. ContentTool's bench. uGUI (the game's own screens) is NOT covered.
Default press = mode `"force"`. Mode `"post"` (opt-in) posts window messages into the game's own
queue - no SendInput, the user's focus and real cursor are never touched - but is NOT working live yet (below).

- **Seam, verified on the game's own `UnityEngine.IMGUIModule.dll` (Unity 2019.4.31f1, ilspycmd
  11.0):** `GUILayout.Button(..)` → `GUILayout.DoButton` (`GUI.Button(GUILayoutUtility.GetRect(..),
  content, style)`) → `GUI.Button(Rect,GUIContent,GUIStyle)` → `GUI.Button(Rect,int,..)` →
  `GUI.DoButton` → private `GUI.DoControl(Rect,int,bool on,bool hover,GUIContent,GUIStyle)`.
  `GUI.Toggle`/`GUILayout.Toggle` → `GUI.DoToggle` → the same `DoControl`, its only two callers.
  The postfix sits on `DoControl` (`src\ImGuiPatch.cs`), not on `GUI.Button`: the Button wrappers are
  2-call bodies Mono may inline into their callers, `DoControl` is too big to inline. Its return =
  "button clicked" (on=false → true) or "toggle's new value" (`!on`); a press forces `!on` and sets
  `GUI.changed`. RepeatButton / Toolbar / SelectionGrid are other paths and are not seen.
- **Lazy patch:** installed when a request starts, removed when it ends (success, refusal, timeout,
  cancel), like `observe`. Also removed when the Runner drops the job (a Tick that threw, a refused park, Runner destroyed - `Plan.Drop` releases every releasable job there, and a destroyed Runner fails each parked job). One imgui request at a time (`code:"busy"`).
- **Identity:** row `i` = how many controls with the SAME label came before it in that event pass
  (absent = 0). `list` and press-resolution read ONE complete Repaint pass (the frame before the
  current Update; a request waits 1-3 frames, none drawn → `total:0`).
- **Row:** `{l, i?, k?:"t" (toggle: on=true or style name contains "toggle"), on?, dis? (GUI.enabled
  false), o (owner), r:[x,y,w,h]}`. `l` = `GUIContent.text`, else tooltip, else `#img:<texture>`;
  clipped to 80 chars + `~`. `o` = first stack frame outside UnityEngine/HarmonyLib/System/bridge,
  outermost declaring type (the MonoBehaviour whose OnGUI drew it); rows show the SHORT name, the
  bridge keeps the FULL name, `owner` args match either (case-insensitive). Cost: walked only for
  recorded Repaint rows and the fire candidate, once per OnGUI call (cached on
  `GUILayoutUtility.current.topLevel` + frame + event), ≤ 64 walks/frame (past it `o` absent). A
  MonoBehaviour with `useGUILayout=false` may inherit the previous one's owner. `r` = GUI-local
  (GUIClip) rect, rounded.
- **list:** `{list:true, owner?, match?, page?, pageSize?}` → `{ok,total,page?,hasMore?,more?,rows}`.
  `match` = case-insensitive SUBSTRING of label (not regex); `owner` = short or full type name,
  case-insensitive. pageSize default 25, max 200. Recording caps at 1000 controls/frame → `more:true`.
- **press:** `{press:{label, owner?, index?, mode?:"post"|"force"}, waitFrames?, diag?}`. `label` EXACT, case-sensitive. Resolution
  on one Repaint pass: none → `code:"notfound"` (+`controls`, `labels` ≤ 10 distinct; label/owner echoed in `error` clipped to 120 chars); > 1 without
  `index` → `code:"ambiguous"` (+`candidates` ≤ 10 rows, pass `index` = the row's `i` and/or `owner`);
  drawn disabled → `code:"disabled"`; no determinable OnGUI owner → `code:"noowner"` (refuses to arm an unbound press).
- **mode `"post"` (OPT-IN, EXPERIMENTAL, live-FAILED 0.3.1):** live 2026-09-28 on `D:\PP-Instance3`
  (ContentTool bench, unit row) with the game FOREGROUND, borderless 2560x1440: `code:"noevent"`,
  `stage:"down"`, diag `client`=`screen`=[2560,1440], `pt`=[182,180], `evs:{}` - Unity turned no posted
  `WM_LBUTTONDOWN` into an IMGUI MouseDown. Minimized window → `offscreen` (`client:[0,0]`). Design intent: a
  real click, delivered like a human one. The resolve pass also records the control centre via
  `GUIUtility.GUIToScreenPoint(rect.center)` (unclips groups/scroll/windows; Y down from the window
  top, no flip). It is scaled into client pixels by client-size / `Screen` size (`offscreen` if
  outside). The bridge PostMessages `WM_MOUSEMOVE` + `WM_LBUTTONDOWN` (MK_LBUTTON) to THIS process's
  own visible top-level window (class `UnityWndClass` preferred, pid re-checked before every post),
  then waits until a REAL `MouseDown` reached `DoControl` for that (label, i, owner) and grabbed
  `hotControl`. On a LATER frame it posts `WM_LBUTTONUP` and reports `fired` only when the real
  `MouseUp` made `DoControl` return the click. The patch only OBSERVES here (a Harmony prefix captures the
  entry event type, because `DoControl` `Use()`s what it takes). The body runs where a human click runs it:
  in the MouseUp pass, followed by a fresh Layout + Repaint, so a button that restructures the layout is safe.
  No SendInput, no `SetCursorPos`, no focus change. Any posted down gets its up, including on timeout,
  cancel and scene unload. Fired → `{ok:true,fired:true,mode:"post",ev:"MouseUp",frames}`. Refusals
  (all `fired:false`, `mode:"post"`, `evs` = frames per IMGUI event type seen while armed):
  `nohwnd` (no window of ours / PostMessage failed), `offscreen`, `noevent` + `stage:"down"|"up"`
  (posted, Unity delivered nothing within `waitFrames`, e.g. unfocused window filtered), `missed` +
  `stage` (the event arrived but not on the control's rect - coordinates off, or another control took it).
  `diag:true` adds `diag:{hwnd,client:[w,h],screen:[w,h],gui:[x,y],pt:[x,y],evs,down:{hit,mp,hot,f},up:{hit,mp,f}}`
  (`mp` = `Event.mousePosition` in GUI space, `f` = frames after arming).
  Unverified live: whether Unity accepts posted mouse messages while the window is unfocused, and
  whether `GUIToScreenPoint` includes a non-identity `GUI.matrix` - `diag` answers both.
- **mode `"force"` (DEFAULT, the 0.3.0 behaviour; live 0.3.1: `rescan` → `fired:true,mode:"force"` with no `mode` passed).** Once ARMED, the matched (label, i) gets the forced result ONCE, on the first SAFE pass - `Repaint` or `MouseMove`, and only while `GUIUtility.hotControl == 0`. NEVER on MouseDown/MouseUp/MouseDrag/Key*/Used: forcing a real MouseDown true runs the body, then the native MouseUp on the same control runs it AGAIN and leaves hotControl grabbed (Codex review P1). Layout is skipped (GUILayout's dummy pass; forcing there desyncs the layout). While the user holds a control, the press waits (→ `notfired` if it never frees). Fired →
  `{ok:true,fired:true,mode:"force",ev:"Repaint|MouseMove|…",frames}`; not drawn again within `waitFrames`
  (default 30, max 600) → `{ok:false,code:"notfired",fired:false}` (with `diag:true`, adds `diag:{want:{label,owner,i},frames,seen:[{ev,owner,i,enabled,idle}]}` capped at 16 entries while reserving a slot for `i == want.i`). The armed target is BOUND to
  the resolved control's full owner type: if the UI reorders and (label, i) is drawn by another type,
  it does not fire (→ `notfired`). A scene unload drops an armed press → `code:"scene"`. Every refusal carries `fired:false`.
- **Layout-tolerant rest of the forced pass (0.3.2).** A forced press runs the button's body
  mid-Repaint. Up to 0.3.1 a body that ADDED GUILayout controls later in the same OnGUI threw
  `ArgumentException: Getting control N's position in a group with only N controls` - live
  2026-09-28 that CLOSED the ContentTool bench. Now, from the fire until the owner's
  `GUIUtility.EndGUI`/`EndGUIFromException` (or the next frame), bound to frame + raw event type +
  the press's layout cache (`GUILayoutUtility.current` at fire - SelectIDList swaps it per
  MonoBehaviour and per `GUI.Window`, so another OnGUI/window in the same pass is never padded and
  its own defects stay visible), Harmony prefixes (installed/removed with the DoControl patch) absorb
  the mismatch the way a real click's MouseUp pass does:
  - `GUILayoutGroup.GetNext`/`PeekNext` past the group's end → GetNext's own `none` entry is
    appended first (what non-Repaint passes already return; rect 0,0,0,0).
  - `GUILayoutUtility.BeginLayoutGroup` (topLevel) and `BeginLayoutArea` (`current.windows`, the
    `GUILayout.BeginArea` path) whose next entry is missing or NOT of the requested `layoutType`
    (e.g. `BeginScrollView` asks `GUIScrollGroup` and casts - a plain group there would be an
    `InvalidCastException`) → a fresh group of exactly that type (`CreateGUILayoutGroupInstanceOfType`)
    is put there, instead of Unity's `ExitGUIException("Mismatched LayoutGroup")`.
  - Geometry: Unity sizes groups only in Layout. A REPLACED entry hands its `rect` + `style` to the
    fresh group (the rest of the Repaint draws/clips where the old control was); an APPENDED group has
    nothing to copy and stays rect 0,0,0,0 (children clipped away). Input in that one pass may hit
    stale rects; the next Layout rebuilds from the new state.
  - Cap: `MaxRepairs` = 512 padded entries per pass; past it padding STOPS (`capped:true`, Unity's
    own exception then surfaces). Verified on the game's IMGUIModule.dll: GetNext throws on overrun only when
  `Event.current.type == Repaint`. **Not `GUIUtility.ExitGUI`** (the first reviewed design):
  FitBench wraps its OnGUI in `catch (Exception)` → Close() (`ContentTool\src\Dev\FitBench.cs:2634`),
  so an `ExitGUIException` closes the bench exactly like the ArgumentException did.
  Residual risk: a body that itself calls more GUI in odd ways (BeginArea/Window mismatch) is not padded.
- **Settle (0.3.2):** after the fire the request waits `SettleFrames` = 2 more frames (next Layout +
  Repaint) and answers `{ok:true,fired:true,mode:"force",ev,frames,repaired:N,repairs?:{kind:n},unrepaired?,capped?,alive?:bool,errors?:[..],warn?}`:
  `repaired` = mismatches padded in the fired pass; `repairs` = per kind (`next`, `peek`,
  `group:<Type>`, `area:<Type>`; `!kind` = could not pad; ≤ 8 kinds); `unrepaired` = mismatches the
  prefix failed to pad (reflection/no parent); `capped` = the 512 cap hit; `warn` = removing the
  Harmony patches failed (also `Debug.LogWarning`; the handle is kept so the next request retries,
  never silently swallowed); `alive` = the resolved owner drew a control again
  on a later Repaint (false → the panel closed/vanished); `errors` = ≤ 3 Unity log lines of type
  Error/Exception/Assert (or containing "Exception") logged from the fire to the reply, first line
  clipped to 160. Still confirm the effect (state/log) - a press is only as good as the body it ran.
- **Live 0.3.2 (2026-09-28, `D:\PP-Instance3`, ContentTool FitBench, 813 controls):** unit row
  `AN_Assault1_CharacterTemplateDef` (the 0.3.1 crasher) → `fired:true,repaired:98,alive:true`, bench
  stayed open, unit list collapsed to `> unit (789)` + weapon list shown (121 controls); plain
  `RESET VIEW` → `fired:true,repaired:0,alive:true`; weapon row `AC_Mattock_WeaponDef` →
  `fired:true,alive:true`, panel switched to the fit controls. Player.log: 0 `ArgumentException` /
  `Getting control` / `threw and closed`. Re-verified after the review fixes (cache-bound guard,
  typed groups, cap): unit row `repairs:{next:98}`, `RESET VIEW` / weapon row `repaired:0`,
  `> unit (789)` / `> weapon (100)` re-expand `repairs:{next:1}`, all `alive:true`; a second unit row
  reported the game's own `errors:["[ERROR] ... Could not attach addon Item ..."]`. Player.log: 0
  `ArgumentException|Getting control|threw and closed|InvalidCast|Mismatched`. No bench button
  reached the group/area swap live - that path is offline-tested only.
- **Evidence:** SelfCheck `imgui-*` (arg strictness, one Repaint pass, i, owner/match filters,
  ambiguous/notfound/disabled/notfired, fires once on first non-Layout event, patch removed on every
  exit incl. cancel, 25-row budget ≤ 3600 B) and `imgui-post-*` (MAKELPARAM, client conversion +
  scaling, MOVE+DOWN then UP on a later frame, click only in the real MouseUp pass, never forced,
  noevent/missed/nohwnd/offscreen, up posted on timeout/cancel/scene, diag opt-in) against a fake
  player modelled on the decompiled `DoControl`; `imgui-guard-*` (in-pass only for the fired
  frame + event + layout cache, off after EndGUI and on the next frame, repaired/repairs/unrepaired/
  alive/errors in the settle reply, errors before the fire dropped, 512 cap → `capped`, unpatch
  failure → `warn`). Force mode ran live (0.3.0, 0.3.1, layout-safe 0.3.2); post mode failed live (`noevent`, above).
  Post mode is KEPT opt-in (documented dead-end, zero cost unless asked) rather than removed.

```powershell
.\ppcli.ps1 connect imgui '{"list":true}'                                  # rows of the frame
.\ppcli.ps1 connect imgui '{"list":true,"owner":"BenchUI","match":"bench"}'
.\ppcli.ps1 connect imgui '{"press":{"label":"Run bench"}}'               # fired:true | code:ambiguous
.\ppcli.ps1 connect imgui '{"press":{"label":"Run bench","index":1},"waitFrames":60}'
.\ppcli.ps1 connect imgui '{"press":{"label":"Run bench","mode":"post"},"diag":true}'  # experimental post + coordinates/events seen
# default press = force; layout-changing buttons are safe since 0.3.2 (check repaired/alive/errors)
```

## `act` — play a tactical turn (0.3.1, live-verified 2026-09-28 on D:\PP-Instance3: squad/list/move/shoot/overwatch/endTurn → NewTurnEvent → turn 2 `mine:true`)

Pure half `src\Act.cs` (args, single-flight gate, timeout/cancel, reply shaping — all in SelfCheck),
game half `src\ActGame.cs`. Design: Claude base + Codex review (corrections won). Every lever is the
one the UI's own click pulls:

| Step | Lever (decompile) |
|---|---|
| activate | `ability.Activate(target)` + `View.UpdateSquadMembersActionAndWillPoints()` = body of `TacticalViewState.ActivateAbility` (TacticalViewState.cs:259-277). The UI's `UIStateWaiting` push is NOT mirrored — the open view state is left alone (selection ring may look stale). |
| enabled? | `GetDisabledState(IgnoreEquipmentNotSelected)` (TacticalAbility.cs:372, IgnoredAbilityDisabledStatesFilter.cs:10). NO `SetSelectedEquipment` before the checks — a refusal must mutate nothing; `Activate` selects the source weapon itself (:1087-1090). |
| ability pick | ALL `GetAbilities<TacticalAbility>()` enumerated (not `GetAbilityWithDef`, which returns the first of two identical Shoot defs from two weapons, ActorComponent.cs:243); name = def name, def name + `_AbilityDef`, or type alias; >1 → `ambiguous` + candidates. `i` = index into the full list. |
| target {actor} | the element of a FRESH `GetTargets()` whose `Actor` is it (Shoot's set is already `TryGetShootTarget`ed, ShootAbility.cs:177-192). Never `GetAttackActorTarget` alone / bare `TacticalAbilityTarget(actor)` — both skip the allowed-set filter (feet aim, no LoF). |
| target move {pos} | nearest `GetTargetsData()` entry within 0.75 m (MoveAbility.cs:163) `.ToTarget()`, the UI path (UIStateCharacterSelected.cs:936-941). NOT `SnapPointAndDistance` (its list is filled inside Activate, MoveAbility.cs:43-48). |
| target shoot {pos} | `ShootAbility.GetShootTarget(new TacticalAbilityTarget(pos){AttackType}, null, OriginTargetData)` (UIStateShoot.cs:1172-1182). |
| target overwatch | `new TacticalAbilityTarget{Cone = GetAbilityTargetCone(aim, DefaultValue°)}` (UIStateOverwatchAbilitySelected.cs:117,300-307) — `GetTargets()` is empty there. |
| other {pos} | nearest `GetTargets()` `PositionToApply` within 0.75 m. Other target kinds explicit → `targetKind`. |
| no target | `GetTargets()` first (UIStateAbilitySelected.cs:629, reload :631), else `null` for `TargetResult.None` (InventoryAbility, UIStateCharacterSelected.cs:624). Shoot/move/overwatch require one. |
| settle | per frame: `!View.IsWaitingForActiveAndQueuedAbilitiesAndMapUpdate()` (TacticalView.cs:867) `&& !actor.HasExecutingAbility(null,false)` (TacticalActorBase.cs:695) `&& !TacticalNav.IsNavigating/IsExecutingFacing` (AI block TacticalFaction.cs:616-622) `&& !ability.IsEnqueued/IsExecuting`, AND `AbilityExecutedEvent` for THIS ability (subscribed before Activate; raised in ClearPlayingAction, TacticalAbility.cs:1057) + 2 settled frames → `exec:"event"`. A Regular shot is ENQUEUED (ShootAbility.cs:167-174), so the view test alone can pass before it starts. Never busy for 10 frames and no event → `exec:"sync"` (plays no action). Busy then idle 30 frames, no event → `exec:"noevent"`. |
| turn | `CurrentFaction == actor.TacticalFaction && IsControlledByPlayer && IsPlayingTurn` else `turn`. `endTurn` = `RequestEndTurn()` (TacticalFaction.cs:382) under the same guard — it does not check Human itself; the human loop (:471-483) waits for it. |
| scene | no playing tactical level / `IsGameOver` → `scene`. `TacticalGameParams.GlobalTime == null` → `scene` (a kill would NRE in `PhoenixGame.GetCurrentGameTime`, PhoenixGame.cs:718-723; start-mission/build-mission set it since 0.3.1). |

Reply budgets (SelfCheck): `list` defaults to `pageSize` 50 (max 100; `squad` 25/100; top-level `page`/`pageSize`, replies carry `total`, `page?`, `hasMore?`); 25-row list ≤ 4500 B, 100-row ≤ 12000 B, use reply ≤ 300 B. Names clip at
48 chars + `~`. `targets:true` scans ≤ 2000 candidates (`capped:true`). One `use` in flight;
`endTurn` while one settles → `busy`. `waitMs` default 20000, max 120000; timeout carries
`settle:{view,exec,nav,face,enq,event,frames}`. Scene change mid-settle → `stale`.

**Client guard:** `Test-PPMainInstall` (path under `\steamapps\common\`) + `Test-ActMutates` (walks
verb/args, `multi`, batch arrays, plan steps/repeat/finally) → `use`/`endTurn` refused unless
`-AllowMutate`, before any endpoint lookup (paths.ps1, tests\paths.tests.ps1).

**Not verified live yet:** everything above. First live run: `squad` → `list` → move → shoot → `endTurn`
on D:\PP-Instance2 after `start-mission.json`; check `exec` is `event` for move/shoot, `hp` drops,
TFTV-disabled states read sensibly, overwatch cone lands where aimed.

```powershell
.\ppcli.ps1 connect act '{"squad":"all"}'
.\ppcli.ps1 connect act '{"list":{"actor":"@soldier"}}'
.\ppcli.ps1 connect act '{"use":{"actor":"@soldier","ability":"move","target":{"pos":[11.5,0,-4.5]}}}'
.\ppcli.ps1 connect act '{"use":{"ability":"shoot","src":"PX_AssaultRifle_WeaponDef","target":{"actor":"Crabman_10"}}}'
.\ppcli.ps1 connect act '{"endTurn":true}'
```

## `ui` — list and click the game's native uGUI (0.3.2, live-verified 2026-09-28 on D:\PP-Instance3)

Pure half `src\Ui.cs` (args, matching, paths, paging, refusals, budgets — all in SelfCheck), game half
`src\UiGame.cs`. Reads/clicks in ONE frame on the main thread; `waitFrames` only delays the reply.

- `ui {tree:{match?,root?,interactable?,all?,full?},from?,pageSize?,pageBytes?,diag?}` →
  `{ok,total,from?,rows:[{l,p,t,dis?,hid?,off?,r}],next?,diag?}`. A page ends at `pageSize` rows (default 25,
  max 200) OR `pageBytes` UTF-8 bytes (default 8 KiB, 1024..65536), whichever first; `next` = `from` of the
  next page (absent = last page; `page` is refused - byte-cut pages would skip rows). `match` =
  case-insensitive substring of label OR full path; `root` = substring the full path must contain;
  `interactable:true` drops `dis`; `all:true` also lists `hid` rows AND elements of switched-off screens
  (`off`, via `Resources.FindObjectsOfTypeAll<Canvas>` filtered to loaded scenes - live 369 ms / 4662 nodes
  on geoscape, so opt-in only); `full:true` = whole `l` and whole path in `p`.
- `ui {click:{label|path,index?,force?},waitFrames?,diag?}` → `{ok,clicked,handler,target?,warn?,frames,diag?}`.
  `waitFrames` default 1, 0..600. `target` = `p` of the object that took the press when not the element
  itself (container → child button). `ok:true` = events DISPATCHED and no handler threw - NOT that the
  screen changed: confirm by effect (`roots` viewstate, next `ui tree`, `screenshot`).
- `diag:true` → `diag:{scanMs,nodes,cached}`. One scan per frame is shared by every `ui` request in that
  frame; a click drops it.
- Codes: `args`, `ui` (offline half), `notfound` (+`near` ≤8 rows matching the label / last path segment;
  `index` past the matches), `ambiguous` (+`candidates` ≤8, each with full `path`), `disabled` (+`row`),
  `blocked` (+`top`,`row`), `noraycast` (+`row`), `unsupported` (Slider/Scrollbar, +`row`), `noclick`
  (nothing handles a pointer click/down; +`row`), `threw` (scan/click threw, OR a handler exception
  ExecuteEvents swallowed into the log: `clicked`+`handler`, click NOT undone). Cancel during
  `waitFrames` → `cancelled`, click NOT undone.

| Piece | Rule |
|---|---|
| scan | `Selectable.allSelectablesArray` (active+enabled) ∪ enabled `IPointerClickHandler` components under root Canvases (`FindObjectsOfType<Canvas>` + `GetComponentsInChildren<IPointerClickHandler>`) on a `RectTransform` — catches `PhoenixGeneralButton` (PhoenixGeneralButton.cs:11), `UINavigationalElementsHolder`, list rows, TFTV panels. One row per GameObject, sorted top→bottom, left→right. Live 1-2.5 ms (menu 21 nodes, geoscape 19-66). |
| `t` | `PhoenixGeneralButton` if present, else the Selectable's type, else the first click-handler type. |
| `l` | first non-empty `UnityEngine.UI.Text` / `TMPro.TMP_Text` (reflection) in children that is NOT inside another clickable row, rich-text tags stripped, whitespace collapsed, clip 40 + `~` (unless `full`); else the GO name. LOCALIZED (`off` rows may show the prefab's English text). Click `label` = exact after the same cleaning, case-insensitive; no exact hit and it ends `~` → prefix match, so a row's `l` always pastes back. |
| `p` | last 3 segments of the full hierarchy path, `~/` = more above; `Name[k]` = k-th same-named sibling (k>0); segment clip 32 + `~`, `[k]` kept. Click `path` = `/`-aligned tail of the full path; a clipped `Name~` segment matches by prefix, so a row's `p` always pastes back. |
| `r` | screen rect `[x,y,w,h]`, top-left origin, Y down (= screenshot pixels), from `GetWorldCorners` + `RectTransformUtility.WorldToScreenPoint` (null camera for overlay canvases). |
| `hid` | zero-size, off every screen pixel, canvas disabled, effective `CanvasGroup` alpha ≤ 0.01, or `off`. Hidden rows are never clickable (`notfound`). |
| `dis` | `Selectable.IsInteractable()` false (CanvasGroup-aware), or `PhoenixGeneralButton` `!IsEnabled` / selected-and-non-interactable (its `OnPointerClick` returns early there). |
| refuse first | `EventSystem.RaycastAll` at the centre BEFORE any event: nothing → `noraycast`; first hit neither inside the element nor click-routed to it → `blocked` (`top` = its `p`); press handler of the hit (`GetEventHandler<IPointerDownHandler>` ?? click) not the element / inside it / its ancestor → `blocked`. `force:true` dispatches anyway (from the element, `warn:"forced: …"`). Slider/Scrollbar → `unsupported` (value moves by drag; set `.value` via `call`). |
| click | StandaloneInputModule's sequence from the actual raycast hit: enter on hit + every ancestor (→ `hovered`, which `PhoenixGeneralButton.OnPointerClick` requires to contain its `BaseButton`) → deselect-if-changed → `ExecuteHierarchy(pointerDown)` (?? click handler) → `pointerPress`/`rawPointerPress`/`pointerDrag` + `initializePotentialDrag` → up on the press handler → `pointerClick` only when press handler == `GetEventHandler<IPointerClickHandler>(hit)` and `eligibleForClick` (Unity's rule), else `handler:"pointerDown"` → exit. `Application.logMessageReceived` is hooked for the dispatch: a `LogType.Exception` → `threw`. |

Budgets (SelfCheck): default tree ≤ 5000 B, 200-row tree ≤ `pageBytes` (every page of a `from`/`next` walk
too; a single oversize row is clipped to fit), click reply ≤ 300 B, blocked ≤ 600 B, ambiguous ≤ 1200 B,
notfound ≤ 2500 B. **Client guard:** `ui {click}` is mutating like `act use/endTurn` (`Test-ActMutates`
walks plans/multi/batch) → refused on a `\steamapps\common\` install without `-AllowMutate`.

Live 2026-09-28 (D:\PP-Instance3, 2560x1440, RU locale): main menu 19 rows; `MenuPanel/Options` →
options screen, `ModuleTitle/UIButton_Icon_Small` → back to menu; after `start-campaign.json`: 40
interactable geoscape rows, `Tabs/Tab_Research` → `UIStateResearch`, `Tabs/Tab_Geoscape` back, crew slot
`UnitOnBoard_Empty` → `UIStateEditSoldier`, `UI_Button_Back` → `UIStateVehicleSelected`. All `handler:"pointerClick"`.
Re-verified after the review fixes (same day): menu Options → close; label `MenuPanel` (container) →
`target:"~/MainMenuButtonsModule/MenuPanel/LoadGame"`, load screen opened; save-delete confirm modal up →
`autosave` slot and its LOAD both `blocked`, `top:"GameController/SystemMessageCanvas/InputConsumer"`, nothing
dispatched, Cancel → save kept; geoscape `Tabs/Tab_Research` under the replenish popup → `blocked`
(`ReplenishModule/Blocking`), popup OK → `Tab_Research` → `UIStateResearch`, `Tab_Geoscape` →
`UIStateVehicleSelected`; options volume `Slider` → `unsupported`. Not exercised live: `noraycast`, a
handler that throws (offline only), tactical HUD, TFTV panels.

```powershell
.\ppcli.ps1 connect ui '{"tree":{"interactable":true}}'
.\ppcli.ps1 connect ui '{"click":{"path":"Tabs/Tab_Research"},"waitFrames":30}'
.\ppcli.ps1 connect ui '{"click":{"path":"UI_Button_Back"}}'
```

## `trace` — runtime Harmony hook on any method (0.4.0, live-verified 2026-09-28 on D:\PP-Instance3)

The answer to "did my patch run, with what arguments, and what did it return" without editing the mod.
Pure half `src\Trace.cs` (resolution, refusals, caps, ring, ends - proven by selfcheck with a fake
patcher); game half `src\TracePatch.cs` (one shared prefix/postfix, Harmony id
`com.morgott.PPBridge.trace`, `Unpatch(method, All, id)` removes ONLY this bridge's patch).

- **Start** `{start:{type, method, assembly?, sig?, args?, self?, ret?, stack?, maxHits?, ttlMs?, keepScene?, force?}}`
  → `{ok,id,method:"Type.Name(ParamTypes)",next,existing?,warn?}`. Method = the one DECLARED on `type`
  (inherited → `member` naming the declaring type); `.ctor` = instance constructor, `.cctor` refused.
  Same method already live → same id, `existing:true` (+`warn` if the options differ; stop it to change them).
- **Defaults are token-frugal**: rows carry only `{s,id}`; `args`/`self`/`ret`/`stack` opt in.
  Values = `Reflect.Brief` (Unity object → `{type,name,id}`), each ≤ 512 B else `{$clipped,bytes}`,
  ≤ 8 args. Off the main thread only scalars are read (`off:true`, others `{$offMain:Type}`).
- **ret:true** publishes the row at RETURN (postfix) - a row published at entry and finished later
  could be read, and a cursor moved past it, before its value existed (Codex review). A call that
  throws counts in `hits` and has no row. No finalizer on purpose: a Harmony finalizer rethrows and can
  lose the mod frames the dead-run detector reads.
- **Read** `{since?, id?, match?, pageSize?, pageBytes?}` - the `log`/`events` paging (`TapPage`);
  with `id`: `hits` (every call seen while patched, also past `maxHits`) and `ended` (reason).
  Ended traces keep `{hits, reason}` (last 64), so a stopped trace still answers a count.
- **Ends**: `stop`; TTL (default 300000, max 900000 ms); `maxHits` (default 100, max 1000: recording
  stops at once, the unpatch happens on the next main-thread frame in `Runner.Update`); scene unload
  unless `keepScene:true`; bridge shutdown (plus `UnpatchAll(id)` backstop). Max 8 live traces, ring
  2000 rows, [ThreadStatic] re-entrancy guard (a projection that reaches a traced method records nothing).
- **Refusals**: `inline` - non-virtual, no NoInlining, IL < 20 bytes (Mono `INLINE_LENGTH_LIMIT`), no
  EH clauses: callers JITted with the body inlined never reach a patch, so a count would be LOW.
  `force:true` traces anyway (`warn`). The verdict STICKS per method: Harmony/MonoMod marks a patched
  method NoInlining in the runtime (live: `GameUtl.CurrentLevel` refused before its first trace,
  passed after it), which protects later JITs only. `generic` (open generic), `abstract`, `extern`
  (InternalCall/native/PInvoke/no IL), `unsafe` (mscorlib, netstandard, System*, Mono.*, 0Harmony,
  Newtonsoft.Json, PPBridge), `signature` (pointer param, ref/pointer return), `ambiguous` (lists sigs),
  `overload`, `member`, `type`, `cap`, `threw` (Harmony refused; nothing left patched).
- **wait** `{trace:id, match?, since?}` - first row after `since` (default: newest at wait start; pass
  `start.next` so a hit between start and wait is kept). A trace that ends first → `code:"ended"` at once.

Live evidence (0.4.0): `IsDlcEnabled(EntitlementDef)` with args/self/ret/stack → row
`a:[{type:EntitlementDef,name:LivingWeaponsEntitlementDef}]`, `t:{type:PhoenixGame}`, `r:false` (bool
boxed through `object __result`), `f:["PhoenixGame.get_IsLivingWeaponsDlcEnabled"]`; `CurrentLevel`
forced at the menu → 100 rows then `ended:"maxHits"`; default trace → `ended:"scene"` across
`start-mission`, `keepScene:true` survived it.

## `test` — the mod test harness (0.4.0)

Client-only (`harness.ps1`, offline-proven by `tests\harness.tests.ps1` with a fake transport).
Per case, in order: `log {status}` mark (refuses `expect.log` if the tap is not hooked) → `setup`
plans (each must be ok; `save` → `${NAME.field}`) → harness traces (`keepScene:true`, `maxHits` 1000,
TTL = case timeout + 60 s) + event subscriptions → the BODY plan, its `output` extended with
`$v:NAME` for exactly the saved vars `expect` names (unknown name refused before the run) → trace
hits / event rows (paged) / log rows since the mark (paged; `dropped` makes `hasNot` unprovable) →
release harness-owned traces + subscriptions → `teardown` (always; a failing one fails the case).
All files are parsed and every var reference checked before case 1. `-Cold` = one launch for the whole
suite with `run`'s preflight (armed, activated, not running), gated on its own endpoint answering
`state`, refused on a build mismatch, own PID stopped + `Options.jopt` restored after. JUnit times
are culture-invariant. Codex review: no bridge-side `assert` verb (client checks suffice), no retries
for mutating cases.
## Full verb envelopes and client details (moved from AGENTS.md, 0.3.0)

AGENTS.md keeps the short forms; this is the complete table it used to carry.

All shapes JSON objects. `?` = optional. No-arg verbs omit JSON arg.

| Verb | Args |
|---|---|
| `ping` | — |
| `state` | — |
| `roots` | — |
| `console` | run `{command, args?:[], pageLines?, pageBytes?}`; next page `{cursor, pageLines?, pageBytes?}`. Runs ONCE; reply `{ok,output:[page],total,hasMore,cursor?}` (+`error` on failure - on EVERY page, `truncated:true` only if capture cap hit: 20000 lines / 1M chars, `clipped:N` = lines on page cut: >2000 chars at capture, or alone > pageBytes). Page default 50 lines / 8 KiB of the WHOLE reply JSON, max 2000 / 192 KiB, never empty. Cursor = server-held token (edited => `code:"cursor"`; same cursor => same page), snapshot lives 120 s after last read, max 4 kept (oldest evicted); unknown/expired => `ok:false,code:"cursor"`, nothing re-run. Last page frees it. `vars` answered by bridge (no NRE) |
| `var` | read `{name}`; set-then-read `{name,value}`; values convert via strings |
| `screenshot` | `{path?,mode?,force?}`; `mode` `"backbuffer"` (default, 0.3.3) = end-of-frame ReadPixels of the screen, `RenderTexture.active=null` = presented frame incl. mod camera blits; `"capture"` = ScreenCapture.CaptureScreenshotAsTexture + Camera.main `targetTexture` (upscaler) scene to sibling `*.scene.png`, reply adds `scenePath`; other mode => `code:"args"`. Reply `{ok,mode,path,width,height,bytes}`. Explicit path must be absolute; omitted => timestamped PNG beside bridge files. D3D12 + `timeScale==0` refused (wedges process) => use `0.0001` or `force:true`. `-Window` (client switch) grabs game window AFTER present via `PrintWindow(PW_RENDERFULLCONTENT)` => finished frame incl. upscaler + post-upscale passes, device pixels, `{ok,mode:"window",path,width,height,bytes}`; needs non-minimized window |
| `call` | new `{op:"new",type,assembly?,args?:[],sig?:[]}`; get `{op:"get",type\|target,assembly?,member,convertTo?}`; set `{op:"set",type\|target,assembly?,member,value}`; invoke `{op:"invoke",type\|target,assembly?,member,args?:[],sig?:[],typeArgs?:[]}` |
| `types` | `{pattern,assembly?,page?,pageSize?,generated?}`; default 25, max 100; sorted; `{total,page,pageSize,hasMore,hidden?,types}`; compiler-generated (`<`) hidden unless `generated:true` |
| `members` | `{type\|h,assembly?,filter?,page?,pageSize?,inherited?,generated?}`; page 0-based; default 50, max 400. Members declared on a System.*/UnityEngine.* BASE hidden unless `inherited:true`; compiler-generated names hidden unless `generated:true`; `hidden:N` counts them. `hasMore` (no `truncated`) |
| `inspect` | `{h,filter?,page?,pageSize?,values?,inherited?,generated?}`; `h` also accepts root or `@def:<name\|guid>`; same paging/hiding as `members`. `values:true` => `{self,hidden?,values}` only; non-scalar = `{"$omitted":"List<GeoFaction>",count?,guid?}` (short type name) |
| `items` | `{h,page?,pageSize?}`; page 0-based; default 50, max 200 |
| `release` | `{h}` |
| `find` | search `{query,type?,assembly?,page?,pageSize?,guids?,exact?,required?}` default 25 / max 100, exact name/GUID hits first then substring hits in repository order (`defs[0]` lands on exact before `CopyOf_*`; parsed GUIDs match by GUID only; `exact:true` = exact name/GUID only, no substring fallback; `required:true` refuses empty search with `code:"notfound"`); enumerate `{all:true,page?,pageSize?,query?,type?,assembly?,guids?,exact?,required?}` default 50 / max 200, sorted. Rows `{name,type}`; `guid` only with `guids:true` (`$def`/`@def:` take the exact name). `{count,total,page,pageSize,hasMore,defs}` |
| `wait` | one of `{ready:true}`, `{phase:"tactical\|geoscape\|menu\|summary\|other\|loading"}`, `{call:{...}}`, `{forMs:N}`, `{log:"regex",level?,since?}`, `{event:{sub:N,since?,match?}}`, `{event:{target\|type,event,match?}}` (wait-owned sub, released when wait ends - also on plan cancel/deadline or a refused park). Log/event waits fail AT ONCE, not by timeout: `code:"dropped"` (ring overwrote rows after `since` before they were scanned), `code:"cursor"` (`since` ahead of the ring, at start or after a restart), `code:"regex"` (budget); bad `level` => `code:"args"`; plus `not?` (not for log/event), `timeoutMs?`, `everyFrames?`. log/event default `since` = rows AFTER wait start; `value` = matching row |
| `log` | `{since?,level?:"log\|warning\|error"(min),match?:regex,pageSize?(25,max 200),pageBytes?(8192),clip?(300,40..1000),stack?}`; `{status:true}` => `{hooked,next,stored,capacity}`. No `since` = newest page. Reply `{ok,rows?:[{s,l:"L\|W\|E\|A\|X",m,st?}],next,hasMore?,dropped?}`; pass `next` as `since`; empty poll `{"ok":true,"next":N}`. Ring 1000 (thread-safe, hooked on ARM). since > newest => `code:"cursor"`. Bad `level` => `code:"args"`. `match` has ONE 100 ms budget per request (a row timing out = same): exceeded => `code:"regex"`, never a silent partial scan. A row alone over `pageBytes` is cut to fit (`clipped:true`, stack dropped) |
| `events` | `{subscribe:{target\|type,event,handles?}}` => `{sub,event,next,existing?}` (PUBLIC events, any void delegate, cap 16); `{unsubscribe:id\|"all"}`; `{list:true}`; read `{since?,sub?,match?,pageSize?,pageBytes?}` => `{rows?:[{s,sub,a:[args]}],next,hasMore?,dropped?,ended?}`. Args projected SHORT at fire time (scalar; Unity obj `{type,name,id}`; plain obj `{type}`+≤8 public fields, 1 level; no handles unless `handles:true`). ≤8 args per firing (+`{"$moreArgs":N}`); an arg > 1 KiB JSON => `{"$clipped":type,bytes}`; firing OFF the main thread records scalars only, objects as `{"$offMain":type}`. A row alone over `pageBytes` => args dropped, `clipped:<bytes>`. `match` budget as `log` (`code:"regex"`). Unsubscribe whose remove accessor throws => `ok:false,code:"threw",failed[{sub,error}]`, handler STILL attached, sub kept (`list` shows `removeError`), retry unsubscribe. Sub ends on unsubscribe / target destroyed / its scene unloaded => `ended:"unsubscribed\|destroyed\|scene"` |
| `imgui` | list `{list:true,owner?,match?(substring),page?,pageSize?(25,max 200)}` => `{ok,total,page?,hasMore?,more?,rows:[{l,i?,k?,on?,dis?,o,r:[x,y,w,h]}]}`; press `{press:{label(exact),owner?,index?,mode?("force" default|"post" experimental)},waitFrames?(30,max 600),diag?}` => `{ok:true,fired:true,mode,ev,frames}` (+ force: `repaired,alive?,errors?` after a 2-frame settle) or `code:"notfound|ambiguous|disabled|noowner|nohwnd|offscreen|noevent|missed|notfired|busy|patch"` + `fired:false` (force `notfired` + `diag:true` adds `diag:{want,frames,seen}`). Post mode EXPERIMENTAL (live-failed). See the `imgui` section above |
| `observe` | start `{action:"start",target?:<actor instanceId int>}`; read `{action:"read",aim?:[x,y,z],page?,pageSize?}` = summary over whole ring + page of impacts NEWEST first (page 0 = last `pageSize`; default 10, max 200, 0 = summary only; `hasMore`); `{action:"stop\|mark\|status"}` |
| `snapshot` | `{name,timeoutMs?}` |
| `restore` | `{name}`; issue-only (reply `{ok,issued,name,console}`, no completion signal); follow with `wait {ready:true}` / `wait {phase:"geoscape"}` |
| `plan` | `{plan:{steps,finally?,vars?,output?,timeoutMs?,maxSteps?,trace?},vars?,timeoutMs?,maxSteps?,trace?}` or direct `{steps,...}`. `trace:"errors"` (default) = failed steps only, minus the one `step`/`result` report (key absent when none); `"full"` = every step (pre-0.3.0) |
| `status` | `{jobId}` |
| `cancel` | `{jobId}` |

`call` targets: static `type`; instance handle; `@game`, `@phoenix`, `@defs`, `@level`, `@geo`, `@tac`, `@map`, `@view`, `@viewstate`, `@modules`, `@faction`, `@selected`; def `@def:<exact-name|guid>`. Arg envelopes: `{"$h":...}`, `{"$def":...}`, `{"$type":...}`, `{"$enum":"Val","type":"T"}` (also accepts `{"$enum":"T","value":"Val"}`, or bare string/int), `{"$array":[...]}`, `{"$v2":[...]}`, `{"$v3":[...]}`, `{"$quat":[...]}`, `{"$box":{"type":"System.Single","value":0.5}}` (boxes primitive as named type for param declared `Object` — bare JSON number boxes as `Double`), `{"$new":{"type":"…","args":[…],"fields":{…}}}` (builds the argument; the ONLY way to pass an inlined struct like `EarthUnits` back, since it projects without a handle — `args` picks the ctor, `sig` disambiguates it, `fields` sets fields after it). `sig` present = filter for `new` AND `invoke`: `sig:[]` = zero-arg overload only (omit `sig` for no filter); struct `new` with no args = default instance unless a non-empty `sig` names a ctor (no match => `code:"overload"`); static `.cctor` never a `new` candidate. Reflection: `new|get|set|invoke`; event subscription = `events` verb; no by-ref/out/pointer calls; indexers via `get_Item`/`set_Item`; equal overload ties refused.

Client:

- `run`/`batch`: need PPBridge activated in selected profile, restore `Options.jopt` byte-exact after session, delete per-run log before launch, refuse already-running target install, kill only own PID. Use automation copy.
- Parameters: `-PPRoot ''`; `-ProfileId ''`; `-TimeoutSeconds 300`; `-InitTimeoutSeconds 90`; `-PipeTimeoutSeconds 30`; `-FaultPattern ''` (any mod frame); `-IgnoreLogFaults`; `-CatalogDir .\catalog`; `-Quiet`; `-Verbose`; deploy-only `-Force`, `-AllowRunning`. `plan` without explicit `-TimeoutSeconds` raises client ceiling to plan's `timeoutMs` + 60 s when needed. Direct `deploy.ps1` also accepts `-RefRoot` for stripped target lacking `ModSDK`.
- Co-op: Co-op `tools\coop.ps1 launch|relaunch -Lite` = quarter-screen tiled windows + VeryLow preset, shadows off. Unity `-screen-*` args alone useless: game re-applies profile `Options_ScreenWidth/Height/Mode` at boot (`OptionsManager.InitVideoOptions`), so `-Lite` edits each peer's profile `Options.jopt` (id = Goldberg `force_steamid.txt`, else Steam `ActiveUser`) + snapshots shared HKCU PlayerPrefs (one key for ALL installs); originals backed up once in `tools\coop-lite\`, put back by `stop` / `restore` after process exit. After `kill` without `relaunch` => `coop.ps1 restore`. A non-`-Lite` start of a still-backed install restores first. `stop` polls the process LIST until killed pids vanish (≤90 s) — never `Wait-Process` (returns in ms on a killed-but-tearing-down game). `-Lite` commit bar = 8 GB/peer (measured ~5.35), explicit `-MinFreeCommitGB` wins. `launch` checks EVERY peer (incl. `-Lite` profile editability) before starting any, records each pid (pid+start time+exe) right after its start, and rolls back a partial start (stops started peers, restores lite edits). `stop` kills only entries whose pid+start time+exe still match; legacy pid-only lines refused, never killed.

### Long forms (AGENTS.md before the 0.3.0 trim)

Invariants:

- PowerShell 7. One compact JSON object on stdout; diagnostics/progress → process stderr (`[Console]::Error`, not ErrorRecords: in-process `2>$null` can't silence). Routine notes (install/pipe banner, polling) OFF by default since 0.3.0; `-Verbose` / env `PPCLI_VERBOSE=1` = on; `-Quiet` / `PPCLI_QUIET=1` force off (win). Warnings/refusals stay; local error printed once (stdout JSON only). Safe: `.\ppcli.ps1 ... | ConvertFrom-Json`.
- Endpoint opt-in: `<PPRoot>\Mods\PPBridge\ppcli-enabled` must sit beside `PPBridge.dll`. `deploy` never creates it. Delete marker = disarm; relaunch = re-arm.
- Install selection: `-PPRoot`; else `ppcli-install.txt`; else Steam discovery. Pin file beside `ppcli.ps1`, gitignored: line 1 absolute install path, optional line 2 SteamID64 profile; blank/comment lines ignored.
- Session gate: send nothing until `.\ppcli.ps1 connect state -PPRoot $PPRoot` answers. `index` only after gate.
- Handles (`h:<epoch>:<id>`) bound to session/scene; TTL 900 s. Root aliases resolved live.

Reply and exit contract:

- Live transport reply: sync/cross-frame completion => `{status:"done",result:<verb DTO>}` (client drops `id`/`jobId` on done since 0.3.0; `status:"timeout"` keeps `jobId`). Cross-frame work may be accepted first; client polls internally, still prints one final object.
- Verb success DTO starts `{ok:true,...}`. `ok:false` verb DTO carries `error` (plus `code` for reflection/plan/observer refusals), no result-payload key like `value`, `items`, `output`; generic protocol/console/screenshot refusals may omit `code`.
- Refused verb exits 1 in live modes: `connect <verb>`, `connect multi`, client `plan`; success exits 0. Local parse/discovery/deploy errors print top-level `{ok:false,error}`, exit 1. Check `$LASTEXITCODE` immediately.
- Cold `run`/`batch` return `{ok,build,stale,done,log,results:[{id,result}]}`. Check outer `ok`, `stale`, every `results[].result.ok`; cold-mode exit status currently doesn't aggregate inner verb refusals.
- Plan reply omits null fields: success `{ok,steps,elapsedMs,cleanupRan,cleanupSteps,output?,trace?}`; failure adds `code,error,step?,result?,outputWithheld?` and NO `output`. `step` + `result` locate failure.
- Paging everywhere: `hasMore` is the only "more to read" flag (`truncated` gone from types/members/find; console `truncated` = capture lost lines). Bad `page`/`pageSize`/`pageLines`/`pageBytes`/`since` => `code:"args"`, never clamped; strict JSON integers (`"2"`/`true`/`1.5` refused). `call` threw => `at` ≤3 frames. Screenshot `mode:"capture"` `scenePath` reply: `path` = UI over blank scene, `scenePath` = 3D scene at camera's pre-upscale res (`targetTexture` names it; no `note`); default `mode:"backbuffer"` has no `scenePath`. Failed `wait` → read `result.last`, `result.lastError`, `result.predicate` first.

Deploy/build-stamp guards:

- `deploy` path-matches running `PhoenixPointWin64.exe` processes to target install. Default: refuse before build/write; live DLL can't hot-swap. `-AllowRunning`: warning only; files staged for next launch. `-Force` differs: overrides pinned-install mismatch.
- Redeploy after every bridge edit; restart game. Cold `run`/`batch` `stale:true` = loaded build != deployed DLL hash: outer `ok:false`; every reported result ghost. Use no figure.

Operating traps:

1. Launch with `-mods`; enable `com.morgott.PPBridge` once in in-game manager; arm marker separately.
2. Gate every session with `connect state`; init queries can hang. `index` only after gate.
3. Prefer one plan over repeated `connect` calls: lower latency, bounded steps/time, cross-frame waits, `finally` cleanup on success/failure/timeout/cancel.
4. Check phase/`levelState`; wrong-phase root = `null`. Menu `phase` may precede HomeScreen `level.IsPlaying`; wait for both before next load. `phase:"summary"` = game-over screen, `phase:"other"` = some other playing level (intro/cutscene): NEITHER accepts a new game — leave via `@phoenix.FinishLevelAndGoToLobby(0)` first, a `PlayNewGameResult` there ends the game coroutine and the process stops.
5. Redeploy + restart after mod edits. Never ignore `stale:true`.
6. `restore` only issues `load_game`; no completion signal. Follow with phase/readiness waits. Mod-incompatible save may stall, not error.
7. Client timeout cancels cross-frame work; plan runs `finally`. `cancel` can't interrupt sync reflection call already running.
8. Plan caps: timeout 900000 ms; steps default 200/hard 2000; repeat 100; trace 500. Caller vars override file vars.
9. Definition names: run `index` once/build. Resolution: exact def/research id -> exact alias -> unique substring -> refuse with candidates; no catalog => pass-through warning.
10. One install, one driver. Handles die on scene unload/process restart. Release early via `release` if useful.
11. `ok:false`, failed trace assertion, `status:"timeout"`, `stale:true` = failure. Never infer success from visible game state.
12. Disarm when done: delete `Mods\PPBridge\ppcli-enabled`; endpoint stops after periodic check, parked plan still gets cleanup; relaunch needed to re-arm.

Release (local build, no CI):

1. Bump `Version`/`AssemblyVersion`/`FileVersion` in `PPBridge.csproj` + `"Version"` in `meta.json` (`X.Y.Z.0`). No CHANGELOG; notes live on the GitHub release (`git log --oneline vPREV..HEAD`).
2. `dotnet build -c Release /p:PPRoot="D:\PP-Instance2"` (bare build fails: needs `<PPRoot>\ModSDK`). Run every `tests\*.tests.ps1` + `selfcheck\client-pipetest.ps1` (`pwsh -NoProfile -File`, each also with `-Falsify`), all exit 0.
3. Zip FLAT: `PPBridge.dll` + `meta.json` from `bin\Release\PPBridge\` → `PPBridge-X.Y.Z.zip` (no folder, no pdb).
4. `git commit -m "chore(release): vX.Y.Z"`, `git tag -a vX.Y.Z -m vX.Y.Z`, `git push origin main --tags` (no force).
5. `gh release create vX.Y.Z <zip> -R UberMorgott/PhoenixPoint-Mod-PPCli --title vX.Y.Z --notes-file <notes> --latest --verify-tag`.
6. `.\ppcli.ps1 deploy` (`-AllowRunning` if the target game runs → staged for next launch).


## Measured on the development machine

Shapes to expect, not figures a reader reproduces. Build stamps and protocol strings are per-session
and are deliberately not quoted.

- **deploy** prints `Deployed PPBridge to <install>\Mods\PPBridge (build=<sha1 prefix>)`.
- **`run ping`** → `{"ok":true,"build":"…","stale":false,"done":1,"log":"…","results":[{"id":"r1","result":{"ok":true,"protocol":"…","build":"…"}}]}` — **17 s** cold.
- **`run state`** at main menu → `{"ok":true,"phase":"menu","scene":"HomeScreen","level":"HomeScreenLevel(Clone)","levelState":"Playing"}`.
- **`run console`** with `{"command":"commands","args":[]}` → **344** native commands with descriptions on that build, captured through a custom `IConsole`.
- Unknown command → `{"ok":false,"error":"unknown command 'no_such_command_xyz'"}` — structured refusal, not a throw.
- **Spawn at a chosen coordinate: PROVEN.** `SCV_PLT_Ambush_56x56_A`, requested `(11.5, 0.0, -4.5)`,
  achieved `(11.5, 0.0, -4.5)`, `InPlay: true`, 23 `call` round-trips at ~20-60 ms each. This is the
  P2 acceptance criterion and the one thing the console demonstrably cannot do.

## Gotchas

### Mod activation — the profile trap

The mod must be in the activated-mods array or `run`/`batch` **refuse to launch** (by design).

File: `...LocalLow\Snapshot Games Inc\Phoenix Point\Steam\<SteamID>\Options.jopt`

`Contents.Objects` is a flat pool of `{ObjectID, ObjectValue}` records. The options dictionary holds
`{Key, Value:{ObjectID}}` pairs, and `MOD_ACTIVATED`'s points at the record whose `CollectionValues`
**is** the activated list. `Test-ModActivated` (`paths.ps1`) walks exactly that and asks whether the
list `-contains` the id.

That is a change from the preflight's first version, which asked whether the id appeared **anywhere**
in the file. A deactivated mod satisfies that just as well as an activated one — the id is still
written into the file — so the check passed on installs where the mod was switched OFF, and the run
then died with the mod loaded and silent: the exact failure the preflight exists to prevent. The
refusal now names the array it actually read:

```text
REFUSED: 'com.morgott.PPBridge' is not in MOD_ACTIVATED in <...>\Options.jopt.
```

**Tick the mod in the in-game manager; do not rewrite this file.** The check is read-only on purpose —
re-serialising it once shrank it from 32,991 to 18,996 bytes. If you edit it anyway, note that the
element count is duplicated in `ArrayDimensions.CollectionValues` and must be kept in sync.

### Options.jopt restoration

The client restores `Options.jopt` **byte-exact** after every run and kills **only** the PID it launched.

### Build-stamp guard

`stale:false` in the ping response is what catches a deployed-but-old DLL.
A CLI without this check silently reports stale results as passes.

### No DACL on the pipe — do not add one back

The pipe is created with **no `PipeSecurity`**, on Windows' default DACL. A hand-built one-ACE DACL
was tried and it **denied this mod's own client** (`Access to the path is denied`, gate 3): the SID
it was built from is not the one the client authenticates as, and this runtime will not hand over the
real one — `WindowsIdentity.User` and `.Owner` both `throw new NotImplementedException()`, and
`NTAccount.Translate` resolves well-known accounts only.

**Security posture, honestly.** The default DACL grants creator-owner — this same user — full
control, so the client reads *and* writes; Administrators and SYSTEM get full control; Everyone and
Anonymous get read-only, so another local user can open the pipe but cannot write a request into it.
Combined with the 128-bit CSPRNG session token in a file under `%LOCALAPPDATA%` (normal per-user
ACL), checked before anything else happens to a request, that is sound **bearer** authentication
against unrelated local users.

It is explicitly **not** isolation from another process running as this same user, nor from an
administrator or SYSTEM: any of them can read the discovery file, take the token, and get full
reflection-equivalent access to the game. That is acceptable for a dev-only tool on a single-user
box, and the mod never shipping is part of the posture rather than an afterthought.

Upgrade path, only if isolation from same-user processes ever matters: `OpenProcessToken` +
`GetTokenInformation(TokenUser)` for a real SID, then the 8-arg ctor. Note that the ACL *machinery*
is fine here — `PipeSecurity`, `PipeAccessRule`, `DiscretionaryAcl.AddAccess` and the 8-arg ctor are
all implemented, and `Win32NamedPipeServer` really does pass the descriptor to `CreateNamedPipe`.
The SID was always the missing piece, and a wrong SID is worse than none.

Other Mono gaps confirmed in the same pass, all avoided: `WaitForConnectionAsync` (both overloads),
`NamedPipeClientStream.ConnectAsync(int, CancellationToken)`, `RunAsClient`,
`GetImpersonationUserName`, `PipeOptions.Asynchronous` (Mono's `ConnectNamedPipe` is synchronous
anyway) and message transmission mode (`ReadMode` / `IsMessageComplete`). `WaitForPipeDrain()` exists
but is an **empty no-op** — never treat it as a delivery guarantee. What works is the boring shape:
one background thread, `InOut` + `Byte` + `PipeOptions.None`, blocking `WaitForConnection`, blocking
framed read/write, and a **fresh** server instance per connection.

### The constructor arguments Mono rejects

The working call, and every argument in it is load-bearing:

```csharp
new NamedPipeServerStream(bareName, PipeDirection.InOut, 1, PipeTransmissionMode.Byte,
                          PipeOptions.None, 1024, 1024)
```

- **`outBufferSize` must be > 0.** `0` is legal on .NET Framework ("system default") and throws
  `ArgumentOutOfRangeException("bufferSize must be greater than 0")` out of Mono's `PipeStream` base
  ctor, with or without a DACL. Killed gate 2. (`inBufferSize: 0` is accepted; only the out buffer is
  checked. Both are 1024 here — Mono sizes an internal `FileStream` from this, so do not inflate it.)
- **`maxNumberOfServerInstances` must be a literal `1`.** `MaxAllowedServerInstances` (-1) is passed
  through as `0xFFFFFFFF` instead of being clamped, and Windows answers error 87.
- **The name must be bare** (`ppcli-<user>-<install>-<pid>`). Mono prepends `\\.\pipe\` itself; a full
  path becomes malformed.

No offline check can catch this class of bug — the values that kill the game are all valid on .NET 8.
The in-game self-test is the only gate for it.

### `ERROR_PIPE_CONNECTED` (535) is success, and Mono calls it failure

Mono's `Win32NamedPipeServer.WaitForConnection` does `if (!ConnectNamedPipe(...)) throw
Win32PipeError.GetException()` with no check for 535 — which Windows returns when a client connected
in the gap between `CreateNamedPipe` and `ConnectNamedPipe`. That is a normal outcome, not an error,
and it is **likely by construction** here: the startup self-test and any back-to-back client request
land in exactly that gap.

`PipeServer` catches `Win32Exception` with `NativeErrorCode == 535` and marks the stream connected.
`PipeStream.IsConnected` has a `protected` setter and `NamedPipeServerStream` is `sealed`, so there
is no subclass to do it cleanly — it is set by reflection, and `pipe-isconnected-setter-exists` in
the self-check fails if that property lookup ever stops resolving. If it cannot be set, the exception
is rethrown rather than serving a stream the runtime still thinks is idle.

### Shutting the pipe down without hanging the game

Only a connection returns from a blocking `WaitForConnection`, so `Stop()` sets the flag, connects a
throwaway client with a 1 s timeout to wake the thread, checks the flag right after accept, then
bounded-joins (2 s). Disposing the stream cross-thread is kept only to break a connection blocked
mid-read — it is not a reliable way to break the accept wait.

### "Listening" was a lie — verify reachability, not construction

The first P1 build logged `pipe ... listening` and then failed 111 times on a one-line message while
no listener existed. Two fixes, both kept:

- `PipeServer.SelfTest` connects to its own pipe with a deliberately wrong token and logs
  `PPCLI: pipe self-test OK` or `PPCLI FAILURE: ...`. Offline checks cannot see a Mono-only gap; this
  one runs where the gap lives.
- Both the `listening` line and the self-test thread start from **inside the accept loop**, after
  `CreateNamedPipe` has returned and immediately before the wait — never from `Start()`. Started
  there, the line lied through 111 failures, and then the self-test cried wolf against a name that
  did not exist yet (`ERROR_FILE_NOT_FOUND`, gate 3). A self-test that can be wrong in either
  direction is worth less than none.
- Mono's `NamedPipeClientStream.Connect(timeout)` does **not** retry while the name is missing; .NET's
  does, which is why that ordering bug is invisible offline and had to be caught in-game.
- The accept loop logs the **first** exception as `PPCLI FAILURE: ... the endpoint is DEAD` with the
  full stack, throttles repeats, and sleeps 1 s so a broken pipe cannot hot-spin a frame-budgeted game.

### PowerShell JSON array unrolling

`ConvertFrom-Json` unrolls a one-element JSON array into a scalar.
Any result that must stay an array needs `-NoEnumerate`.
This bug shipped once and was fixed.

## Related docs

- `PLAYBOOK.md` — intent to command line, one page.
- `plans\*.json` — each plan file's own header states what it does and what it is proven to do.
- Every `file:line` citation in this README points into the game's own decompiled assembly, not into
  this repo.
