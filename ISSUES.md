# ISSUES — PPCLI defects to fix

**If you are the agent working on PPCLI: this is your inbox. Read it at session start.**

Running log of PPCLI defects, gaps and rough edges hit by other agents while doing real work with the
tool. Every entry is written from an actual observed run, never from reading the source. If something
was suspected but not proven, it says so.

Fix an entry, then delete it from this file (the git history keeps it). Leave anything you could not
reproduce in place, with a note on what you tried.

Format per entry: what was attempted → what happened → what was expected → evidence → severity.

---

_The three entries logged on 2026-09-01 (no screenshot channel, `deploy` into a running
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
menu readiness live; relay offline). The ten entries fixed and live-verified on `D:\PP-Instance2` in
0.4.2 (2026-11-30): `console` >200-line cursor paging (`ct_list audio` 7697 lines), `imgui press`
`notfired` (`Reset view` / `Pick...` + `diag` on `notfired`, GH #1), `trace`/`Brief` `$moreFields`,
`launch-scavenge.json` Festering Skies/empty-site/mission guards, `$enum` `{type,value}` form +
`Pick` same-arity error ordering, `names.ps1` GUID & stale-catalog `*Def` pass-through (GH #2),
`PX_Assault1_CharacterTemplateDef` + `find {exact,required}` (GH #3), `TacticalGameParams.Statistics`
under TFTV, `act list` default 50 + reply docs, and mid-turn spawn `StartTurn()` when `DuringOwnTurn`._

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

## `console quit` does not end a D3D12 game process (2026-10-12, Renderforge session)

- Attempted: `ppcli.ps1 -PPRoot D:\PP-Instance3 connect console '{"command":"quit"}'` on a game launched with `-force-d3d12` (Renderforge 1.6.4+ active, geoscape).
- Happened: process still alive after 60 s; had to `Stop-Process` the Instance3 PIDs.
- Expected: process exits, as on D3D11.
- Evidence: one real run on Instance3, reported by the test agent; not re-run, not checked whether Renderforge's D3D12 path blocks the exit.
- Severity: low (workaround = kill own PID).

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

<!-- Append new entries above this line. Keep them evidence-backed. -->
