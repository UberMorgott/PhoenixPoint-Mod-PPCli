# ISSUES — PPCLI defects to fix

**If you are the agent working on PPCLI: this is your inbox. Read it at session start.**

Running log of PPCLI defects, gaps and rough edges hit by other agents while doing real work with the
tool. Every entry is written from an actual observed run, never from reading the source. If something
was suspected but not proven, it says so.

Fix an entry, then delete it from this file (the git history keeps it). Leave anything you could not
reproduce in place, with a note on what you tried.

Format per entry: what was attempted → what happened → what was expected → evidence → severity.

---

_Empty — the three entries logged on 2026-09-01 (no screenshot channel, `deploy` into a running
install, `items` refusal indistinguishable from an empty sweep) were fixed and verified live on
`D:\PP-Instance2` the same day. The three logged on 2026-09-02 (a recycled PID winning the endpoint
pick, `new` refusing a struct, an evicted handle reported as expired) were fixed and verified live
the same day — the last two on `D:\PP-Instance3`. The fourth (plan var refs did not nest, and a real
null projected as `unresolved: … is not set`) was fixed and verified on `D:\PP-Instance3` the same
day. The three open on 2026-09-05 (no way to box a primitive for an `Object` parameter, `screenshot`
wedging the process on D3D12 at `timeScale 0`, and `screenshot` losing the scene while an upscaler
renders to a camera `targetTexture`) were fixed and verified live on `D:\PP-Instance3` under
`-force-d3d12`, build `0b0c12fc`. The four open on 2026-09-07/26 (`screenshot` showing the curtain
under a mod camera, `coop.ps1 dismiss` stopping at a cutscene, `reconnect` pressing into an
unsettled menu, no relay join) were fixed in 0.3.3 on `D:\PP-Instance3` (screenshot, dismiss and
menu readiness live; relay offline)._



## 2026-09-05 — `connect call` / `connect inspect` refuse any JSON argument built from a PowerShell variable that carries a handle

- **Attempted:** pass the JSON argument as an expression instead of a single-quoted literal, so a
  handle obtained from a previous call could be reused:
  `$h = (... | ConvertFrom-Json).result.value.h`  → `$h` = `h:15:20`, then
  `.\ppcli.ps1 connect inspect ('{"h":"' + $h + '","filter":"Length"}') -PPRoot 'D:\PP-Instance3'`
  (also tried assigning the string to `$q` first and passing `$q`).
- **Happened:** exit 1 with `{"ok":false,"error":"Cannot find drive. A drive with the name '{\"status\"' does not exist."}`.
  The quoted drive name is the start of ppcli's OWN reply object, so something inside the client is
  resolving a path over its own output. The same JSON typed as a single-quoted literal works.
- **Expected:** the argument is JSON; how the caller built the string must not matter. A handle of the
  documented `h:<epoch>:<id>` shape must be passable in `h` / `target`.
- **Evidence:** live `D:\PP-Instance3`, build `3068ae67`, D3D11, tactical mission. Reproduced 3x in a
  row. Literal-arg calls in the same session (`{"op":"get","type":"UnityEngine.Time",...}`) succeeded,
  so the endpoint was healthy. Worked around by moving the whole sequence into a plan file, where
  handles stay server-side as `${VAR.value.h}`.
- **Severity:** medium. Every multi-step reflection sequence from PowerShell has to become a plan file;
  `connect call` cannot chain on a handle at all from the shell.
- **2026-09-28 retest (not reproduced):** live `D:\PP-Instance2`, build `ab0755a4`, pwsh 7 in-process: `$h` from `(connect call '{"op":"get","target":"@geo","member":"Factions"}' | ConvertFrom-Json).result.value.h`, then `connect inspect ('{"h":"' + $h + '","filter":"Count"}')` and `connect call ('{"op":"get","target":"' + $h + '","member":"Count"}')`, with and without `-PPRoot`, and via `$q` → all `ok:true`, exit 0. The client only ever `ConvertFrom-Json`s `$Arg2`; no path cmdlet sees it. A caller-side quoting layer (e.g. `pwsh -Command "..."` from bash) is the remaining suspect - need the exact command line that failed.

## 2026-09-10 — `connect console` cuts a command's output at 200 lines, so a long listing cannot be read back whole

- **Attempted:** `connect console '{"command":"ct_list","args":["audio"]}'` (and `["audio","taunt"]`,
  `["audio","Barks"]`) against ContentTool on `D:\PP-Instance2`, profile `76561197996210592`.
- **Happened:** `{"ok":true,"output":[…exactly 200 strings…],"truncated":true}`. Header line says
  `7696 of 7696 media match ''`, so 7497 rows never arrive. `taunt` (263 matches) lost 64 rows,
  including all 5 in-bank ones. There is no page/offset argument to ask for the rest.
- **Expected:** either the whole output, or a paged reply the way `members` was fixed
  (`total` + `hasMore`/`cursor`), instead of a flat cut. The mod hands the capture console the whole
  text in ONE unbounded `WriteLine` on purpose, precisely because a capture is machine-readable
  (`ContentTool\src\ContentToolMain.cs:382-388`); the 60-line bound it applies to `GameConsoleWindow`
  is a UI-vertex workaround and is deliberately not applied here.
- **Evidence:** live run 2026-09-10, build `69a823ae`, PID 28896. The cap is
  `Protocol.MaxOutputLines = 200` (`PPCLI\src\Protocol.cs:55`) applied in `PPBridgeMain.Capture.WriteLine`
  (`PPCLI\src\PPBridgeMain.cs:361`, `truncated` surfaced at `:301`). Also `Protocol.MaxOutputLineChars = 2000`
  per line (`:56`) — not hit here. Write-up:
  `ContentTool\internal-docs\planning\2026-09-10-audio-names-ingame.md` §(c).
- **Severity:** medium. Any ct_ command whose whole point is a long listing (asset/audio catalogs) is
  unreadable through the bridge; the workaround is the mod's own spill file on disk, which means
  leaving the JSON path entirely.
- **2026-09-28 note (not re-verified):** `console` now runs once and pages the capture by opaque `cursor` (`3be9b6f`, `5d9fb6c`), which is the paged reply asked for. Live check on `D:\PP-Instance3` found no command with >200 output lines on that install (its ContentTool `ct_list audio`/`bundles` print 62), so the whole-listing read-back is still unproven - rerun the original `ct_list audio` on an install whose ContentTool prints the full listing, then delete this entry.

## imgui press "Reset view" (ContentTool bench) -> notfired, v0.3.2

- **Attempted:** `connect imgui '{"press":{"label":"Reset view"}}'` on D:\PP-Instance2 (build a16fd3f7), ContentTool bench open on "Replace a model" (3D screen, button enabled and listed by `imgui list`, rect [188,4,96,21]). Game window unfocused (background).
- **Happened:** `{"ok":false,"code":"notfired","error":"armed, but the control was not drawn again within 30 frames"}`, reproduced 2 of 2 on two launches. Other presses in the same session fired (task cards, "< Back", step buttons, fold headers, "Copy log").
- **Expected:** fired:true (the button is drawn every frame in the same horizontal group as "< Back", which fired).
- **Evidence:** 2026-09-28 ~14:10, ContentTool main 2d8e612+. Workaround: `call` FitBench.ResetView.
- **diag (~14:20, same build):** `{"press":{"label":"Reset view"},"diag":true}` and `{"press":{"label":"Reset view","diag":true}}` both reply only `{"ok":false,"code":"notfired","error":"armed, but the control was not drawn again within 30 frames","fired":false}` - no diag payload at all; `"waitFrames":60` -> same, 60 frames.
- **Severity:** low.
<!-- Append new entries above this line. Keep them evidence-backed. -->
## `console quit` does not end a D3D12 game process (2026-10-12, Renderforge session)

- Attempted: `ppcli.ps1 -PPRoot D:\PP-Instance3 connect console '{"command":"quit"}'` on a game launched with `-force-d3d12` (Renderforge 1.6.4+ active, geoscape).
- Happened: process still alive after 60 s; had to `Stop-Process` the Instance3 PIDs.
- Expected: process exits, as on D3D11.
- Evidence: one real run on Instance3, reported by the test agent; not re-run, not checked whether Renderforge's D3D12 path blocks the exit.
- Severity: low (workaround = kill own PID).

## trace: struct args silently clipped (Matrix4x4 shows 8 of 16 fields), no truncation marker
- Attempted (2026-10-12, D:\PP-Instance3): `trace {"start":{"type":"Renderforge.DlssDriver","assembly":"Renderforge","method":"Row","args":true,"force":true}}` to read the Matrix4x4 passed each frame.
- Happened: row `a[1]` = `{"type":"Matrix4x4","m00","m10","m20","m30","m01","m11","m21","m31"}` - m02..m33 absent, no `clipped`/`truncated` flag.
- Expected: all 16 fields, or an explicit truncation marker (the <=512 B rule is documented; the cut is invisible in the row).
- Workaround: read the matrix through `call` + `ToString("R")`; trace used only for frame alignment.
- Severity: low (rough edge).

---

## 2026-10-12 — geoscape entered after `end-mission {lobby:true}` runs at ~1/4 of its normal frame rate (TFTV active)

- **Attempted:** one process on `D:\PP-Instance2` (TFTV + Renderforge active, D3D12, 2560x1440, vsync off, uncapped):
  `plan start-mission.json {"scene":"ALN_PLT_Nest_48x48_A","seed":12345}` → `plan end-mission.json {"outcome":"win","lobby":true}`
  → `plan start-campaign.json {"difficultyIndex":1}`, then fps from `Time.frameCount` / `realtimeSinceStartup` over 3 x 10 s.
- **Happened:** geoscape at 76-83 fps, CPU-bound (GPU 3D 12-24 %), with the Renderforge pipeline live AND idle; same on
  Renderforge 1.6.4 and HEAD. `end-mission` logs a burst of 11931-12325 `NullReferenceException` in
  `TFTV.TFTVUI.Tactical.SecondaryObjectivesTactical+UIHider+<FadeInGraphic>` within ~160 frames (the client reports
  "mod exception logged while waiting" / `DEAD RUN`), none afterwards.
- **Expected:** the same geoscape as `start-campaign` straight from the menu: 330-400 fps in the same session, same build.
- **Evidence:** session scratchpad `perf\run27-head-12-attr.log`, `run28-b164-12-attr.log` (76-83 fps) vs
  `run2-head-12.log`, `run3-b164-12.log` (350-400 fps); `perf\Player-run1-head-12.log` (the NRE burst).
  Not proven: what keeps burning CPU after the forced mission end (TFTV state surviving `FinishLevel` is the suspect).
- **Severity:** medium — silently invalidates any frame-rate or timing measurement taken on a geoscape reached this
  way (it sent a Renderforge session hunting a non-existent 4x regression). Workaround: measure the geoscape first
  (`start-campaign` from the menu), then `start-mission` from the live geoscape (0 exceptions that way).
  **2026-10-12 addendum (Renderforge session, real runs):** the same route with Renderforge NOT activated (TFTV + PPBridge
  only, D3D11, `targetFrameRate=-1` set through `call`): menu 1238 fps fresh -> 135 fps after `end-mission {"lobby":true}`,
  geoscape 378 fresh -> 115 after. So it is not the upscaler mod; the process stays CPU-bound from the forced mission end on.
  Evidence: session scratchpad `overlay2\route-control.txt`.

### `launch-scavenge.json {"siteIndex":0}` fails on a fresh `start-campaign` geoscape (2026-10-12)
- **Attempted:** `plan start-campaign.json {"difficultyIndex":1}` on `D:\PP-Instance2` (TFTV active), ~40 s later
  `plan .\plans\launch-scavenge.json '{"siteIndex":0}'` to reach a tactical mission the way a campaign does.
- **Happened:** `ok:false code:"step"`: step `sites` (call) threw `NullReferenceException` at
  `PhoenixPoint.Geoscape.Levels.GeoMap.GetConnectedSitesOfType_Land(GeoSite site, GeoSiteType type, Boolean activeOnly)`.
  The game stayed on the geoscape and kept answering.
- **Expected:** a scavenging site resolved and the mission launched, or a refusal that says what the plan needs
  (a vehicle at a site? a selected vehicle?).
- **Evidence:** the reply above, one run; not retried with other arguments.
- **Severity:** low - no campaign-shaped mission launch for tests; `start-mission` works.

---

## 2026-10-13 — `{"$enum":…}` argument does not bind `Screen.SetResolution(int,int,FullScreenMode)` (Renderforge RC run, Instance2, PPBridge 0.4.0)

- Attempted: `connect call '{"op":"invoke","type":"UnityEngine.Screen","member":"SetResolution","args":[1920,1080,{"$enum":"UnityEngine.FullScreenMode","value":"Windowed"}]}'`
- Happened: `ok:false code:"overload"` — `nothing binds for 'SetResolution': static Void SetResolution(Int32 width, Int32 height, FullScreenMode fullscreenMode, Int32 preferredRefreshRate) takes 4 args, 3 given; …` (exit 1).
- Expected: the 3-arg enum overload binds (the same line worked on 2026-10-12 in `regress-sr\switch9.ps1`).
- Works: the plain string — `"args":[1920,1080,"Windowed"]` binds the 3-arg overload and the resolution changes.
- Evidence: `…\scratchpad\rc\E-geo.txt` section "resize with FG on" (refusal), `rc\E-d11.txt` / `rc\E-resize12.txt` (`args "Windowed"` accepted).
- Severity: low (workaround = string); the refusal text does not say the enum envelope was the argument that failed.
