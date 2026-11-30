# PPCLI playbook — intent to command

**Front door. Find your intent below, read ONLY that section, copy the line, run it.** Run from the
PPCLI directory against a **running** game. Do not dig the decompile first. Depth: `docs/REFERENCE.md`.

| I want to… | Section |
|---|---|
| set up / first connect / which install | [First run](#first-run--five-rules-in-this-order) |
| name a creature/item casually (`crabman`) | [Names](#names--say-it-plainly-the-client-resolves-it) |
| fire a weapon, get spread/damage numbers | [Weapon](#i-built-a-weapon--show-me-it-firing-and-give-me-numbers) |
| start a mission/campaign from the menu | [Cold start](#cold-start--from-the-main-menu-with-nothing-played) |
| PLAY a turn: list abilities, move, shoot, any ability, end turn | [Play a turn](#play-a-turn--act) |
| spawn / equip / move actors in tactical | [Tactical](#tactical--the-plans) |
| get a handle on an actor | [Handles](#getting-a-handle--how-to-name-an-actor-without-touching-the-ui) |
| read or change the open game screen | [Open screen](#the-open-screen--reading-and-changing-it) |
| age a campaign (resources, research) | [Ageing](#ageing-a-campaign--reaching-a-state-nobody-played-to) |
| run N instances in co-op | [Co-op](#n-instances-one-co-op-session-multiplayer-mod) |
| read a value / call a method / does member exist | [Ask the game](#ask-the-game-something) |
| see Unity log lines / errors as they happen | [Log and events](#watch-the-log-and-game-events--log-events) |
| know when an actor died / turn changed / ability fired | [Log and events](#watch-the-log-and-game-events--log-events) |
| did my patch / method run? with what args, what return? | [Trace](#did-my-method-run--trace) |
| run my mod's regression tests (pass/fail, JUnit) | [Test](#test-my-mod--test) || click a game screen's button (menu, geoscape tabs, Back, popups, TFTV panels) | [UI](#click-a-game-screens-button--ui) |
| click a mod's OnGUI (IMGUI) button, e.g. a bench | [IMGUI](#press-a-mods-ongui-button--imgui) |
| screenshot | [Ask the game](#ask-the-game-something) |
| something failed / hangs | [When it goes wrong](#when-it-goes-wrong) |

## First run — five rules, in this order

1. **Arm it once.** `.\ppcli.ps1 deploy`, then create the marker the deploy line prints:
   `New-Item -ItemType File "<install>\Mods\PPBridge\ppcli-enabled"`. Without it the mod loads and
   does nothing. Then launch the game **with `-mods`** — no `-mods`, no mods at all — and enable
   `PPBridge` once in the in-game mod manager.
2. **Wait for the gate.** `.\ppcli.ps1 connect state` must ANSWER first. Querying a still-initialising
   game hangs for minutes and looks exactly like an engine bug.
3. **Then `index`, once.** `.\ppcli.ps1 index` pages the LIVE repository into `catalog\`, so it needs
   the gate to have answered. It is what makes casual names like `"defName":"crabman"` resolve.
4. **Keep two installs if you automate.** One install for automation — cold-launch it, kill it, spawn
   into it — and the install you actually play. `-PPRoot "<path>"` picks which one a command means;
   with no `-PPRoot` the install is discovered through Steam, which only works when there is exactly
   one — and the one it finds is the one you PLAY. Write the automation copy's path into
   `ppcli-install.txt` beside `ppcli.ps1` (one line, gitignored) and that
   becomes the default instead; `deploy` then refuses
   any other install by name, and prints the `-Force` line if you meant it. Reach the install you play
   with `connect` only: never cold-launch or kill it, and think twice before anything that writes to a
   real save.
5. **`connect` needs a game already running; `run`/`batch` cold-launch one** (~17 s to a menu answer
   on the machine this was measured on). A game YOU launched by hand is fine — the mod publishes its
   endpoint whenever it is enabled and armed, whoever started the process. Redeploy after every mod
   edit (`.\ppcli.ps1 deploy`) or the game silently runs the old DLL.
   **`deploy` refuses an install whose game process is running** — checked before build and copy,
   matched by the running process's executable path against the resolved `-PPRoot` (never by process
   name), so a game running in the OTHER install does not block the deploy. `-AllowRunning` downgrades
   the refusal to a warning and proceeds (for staging files for the next launch); `-Force` is a
   separate switch that overrides the pinned install, not the running-process guard.
   **`run` and `batch` are not free**: they restore `Options.jopt` byte-exact afterwards, discarding
   any setting changed during that session, and they delete the run's log before launching.
   `connect` does neither.

## Names — say it plainly, the client resolves it

`defName`, `itemName` and `researchId` are resolved LOCALLY before the plan is sent:
exact def name (or research id) → exact alias → unique substring → **refuse with candidates**.
Ambiguous never guesses. So `"defName":"crabman"` is enough. For actor/item/weapon vars, bare/braced def GUIDs pass straight through, and a full `*Def` name missing from a stale catalog warns and passes through so the live game resolves or refuses it.

| Intent | Command |
|---|---|
| build the name catalog (ONE TIME, needs a running game) | `.\ppcli.ps1 index` |
| add a casual name | edit `catalog\aliases.ndjson` (curated, committed) |

Without `catalog\defs.ndjson` names are passed through untouched and a warning says so — exact def
names keep working, casual ones do not.

## I built a weapon — show me it firing, and give me numbers

**Needs a tactical mission that is PLAYING, and a shooter that is a SOLDIER.** Either select one of
your soldiers in the game, or pass an explicit handle as `"shooter"` — see *Getting a handle* below.
The plan does **not** spawn the shooter; use `spawn-at-coordinate.json` first if the mission has none.

**`start-mission` leaves a VEHICLE selected**, so the default `"shooter":"@selected"` walks straight
into `assert-enabled` reporting `NoSuitableEquipment` — an armoured car cannot hold an assault rifle.
Pick a soldier's handle by its `GameTags` (below) and pass it explicitly.

| Intent | Command |
|---|---|
| test a weapon at 10 m, 5 shots | `.\ppcli.ps1 plan .\plans\weapon-test.json '{"weaponDef":"PX_AssaultRifle_WeaponDef","enemyDef":"crabman","distance":10.0,"shots":5}'` |
| a longer volley — `shots` is 1..100, but read the two notes below the output first | `.\ppcli.ps1 plan .\plans\weapon-test.json '{"weaponDef":"PX_AssaultRifle_WeaponDef","enemyDef":"crabman","distance":10.0,"shots":20}'` |
| the same, with dispersion switched OFF (the control) | `.\ppcli.ps1 plan .\plans\weapon-test.json '{"weaponDef":"PX_AssaultRifle_WeaponDef","distance":10.0,"shots":5,"setSpread":true,"spread":0}'` |
| the same placement every time | add `"seed":13` |
| fire while it is NOT your turn | add `"shooter":"HANDLE"` — `@selected` is null during another faction's turn |
| just watch the tracers | run any of the above and look at the game; the enemy and the weapon are left in place |

You get back every impact point with what it hit, charges used, `dispersion` — `mean` / `sigma` /
`max` of the group, about its own centroid and about the aim point — and **two families of hit
figures, which are not the same question**:

- **per-TARGET**, the weapon's actual score: `targetHits` / `targetMisses` / `targetHitRate` /
  `damageOnTarget`, keyed on the aimed-at actor's instance id.
- **any-ACTOR**, everything a projectile touched, bystanders and the shooter included:
  `hitsAnyActor` / `misses` / `hitRateAnyActor` / `damageOnActors` / `damageTotal`.

They diverge in practice — one measured 10-shot run read `targetHits` 6 against `hitsAnyActor` 9.
Quote the per-target pair when you mean the weapon.

`shots` counts **activations**, `projectiles` counts impacts: a burst weapon fires several per pull
of the trigger — a product, `GetNumberOfShots(attackType) * ProjectilesPerShot`, which for
`PX_AssaultRifle` is 6 × 1 — and `projectilesPerShot` is reported so the two do not
read as a contradiction.

Impacts live in a ring of **512**; `observe read` returns the summary plus a page of rows, newest
first (`page` 0 = the last `pageSize` impacts, default 10, max 200, `pageSize:0` = summary only);
weapon-test.json asks for 200. The output says which is which: `projectiles` is everything that landed, `stored` is what
the ring still held, `dropped` is what it overwrote, `returned` is how many rows the listing carries.
Every statistic is over `stored` — so **`dropped` must be `0`, and a non-zero value FAILS the run**.
`returned` trims the listing only and changes nothing.

**`recovered` must be `0`, and a non-zero value FAILS the run** rather than printing figures.
Something threw inside the damage chain and left a projectile stuck; PPBridge released it and
re-threw the exception unchanged, so the mission stays playable and the throw still reaches the log
— but the numbers would have been measured across a repair, so they are withheld. The stack is cut
at the Harmony wrapper: `recovered` says that something threw, never **who**. Do not blame a mod.

**A long volley can end in a refusal.** `shots` is a whole number in 1..100 and the whole range is
accepted, but accepted is not answerable: 100 activations of a 6-projectile burst is 600 impacts
against a 512-entry ring, so a max-length volley fails `assert-nothing-dropped` by construction, and
once actors start dying something throws inside `OnTrajectoryEnd` and the run refuses by name.

Dispersion is about the aim point (`GetWorkingPosition()`), not the enemy's feet; `enemyFeet` is
reported too. **`spread:0` must cluster far tighter than a stock run.** Measured here over 5 shots at
~10 m: stock `mean 0.144 m`, zero-spread `mean 0.0015 m` — an example of the shape to expect, not a
figure your run will reproduce.

The plan needs `weaponDef` to be unambiguous. `"PX_AssaultRifle"` is **refused** locally — it matches
the rifle *and* its ammo clip — which is the point: an ambiguous name would measure the clip.

| It said | What happened |
|---|---|
| `assert-target ... predicate was still false` | no line of sight — the enemy landed behind cover. Re-run, or change `distance`. |
| `landed ... still false after 20000 ms` | a shot did not produce a projectile. Common on a long volley once the target starts dying. Re-run, or ask for fewer shots — there is no volley-length ceiling to work around. |
| `assert-no-recovery` failed | `recovered` was non-zero: something threw inside a projectile's flight and the bridge had to release it. The figures are withheld on purpose. The stack is cut at the Harmony wrapper, so the source is not identifiable from the result — read the game log. |
| `assert-shots-at-most-100` / `assert-shots-at-least-1` failed | `shots` is 1..100. It is refused up front, never truncated into a short volley reported as `ok`. |
| `assert-shots-integral` failed | `shots` must be a whole number — there is no half an activation. Refused before anything is touched. |
| `assert-nothing-dropped` failed | the volley overflowed the 512-impact ring, so every figure would have covered only the last 512 projectiles. Ask for fewer shots. |
| `assert-one-weapon` failed | the name matched more than one `WeaponDef`. Name it exactly. |
| `assert-enabled ... predicate was still false` | the shooter cannot take this shot, and the failure's `predicate.args` names the reason as the game's own `AbilityDisabledState.Key` — e.g. `["NotDisabled","NoSuitableEquipment"]` means the shooter is a VEHICLE, not a soldier. Pick a soldier and pass it as `shooter`. |

Read the observer on its own with `.\ppcli.ps1 connect observe '{"action":"status"}'`.

## Cold start — from the main menu, with nothing played

Everything below starts at the HomeScreen of a game that has never had a campaign. No save, no
setup. Verified in-game 2026-08-28. They also run from a game that is mid-campaign — see the
geoscape note under the table.

| Intent | Command |
|---|---|
| launch ANY map as a playable mission | `.\ppcli.ps1 plan .\plans\start-mission.json '{"scene":"ALN_PLT_Nest_48x48_A","seed":12345}'` |
| start a real campaign (geoscape) | `.\ppcli.ps1 plan .\plans\start-campaign.json '{"difficultyIndex":1}'` |
| build a mission: my map, my roster, my enemies | `.\ppcli.ps1 plan .\plans\build-mission.json '{"scene":"ALN_PLT_Nest_48x48_A","playerCount":2,"playerCharacterDefName":"PX_Assault1_CharacterTemplateDef"}'` |
| the same, with NO player squad at all | `.\ppcli.ps1 plan .\plans\build-mission.json '{"scene":"ALN_PLT_Nest_48x48_A","playerCount":0}'` |
| fire a named geoscape event on demand | `.\ppcli.ps1 plan .\plans\fire-event.json '{"eventId":"PROG_PU1"}'` |

- These plans ask for 600-900 s and the client follows them: `plan` derives its own ceiling from the
  plan's `timeoutMs` + 60 s unless you pass `-TimeoutSeconds` yourself.
- `scene` is a MapPlotDef's own scene name. All 209 `MapPlotDef` rows in the catalog built here are
  named `<scene>_PlotDef`, so `ALN_PLT_Nest_48x48_A_PlotDef` means `"scene":"ALN_PLT_Nest_48x48_A"`.
  `find` returns only `{name, type}` (plus `guid` with `"guids":true` — omitted by default since
  0.3.0); to read the name off the def itself it is three calls:

  ```powershell
  .\ppcli.ps1 connect find '{"query":"_PlotDef","pageSize":50,"guids":true}'
  .\ppcli.ps1 connect call '{"op":"invoke","target":"@defs","member":"GetDef","args":["<guid>"]}'
  .\ppcli.ps1 connect call '{"op":"get","target":"<PLOT>","member":"Scene"}'
  .\ppcli.ps1 connect call '{"op":"get","target":"<SCENEREF>","member":"SceneName"}'
  ```
- Measured here: `start-mission` ~12 s, reporting a per-faction actor census; `start-campaign` ~15 s,
  reporting the starting base and squad it generated.
- **A running GEOSCAPE is left for you now.** These plans (and `load-mission`) no longer refuse when
  a campaign is open: they do what the game itself does before tearing a geoscape down
  (`GeoLevelController.cs:1406,:1444`) — set `GeoscapeView.UpdateStateStack=false`, call
  `GeoscapeView.ToLoadingState()`, then `FinishLevelAndGoToLobby`. `start-mission` reports
  `cameFrom:geoscape` when it came that way. Verified in ONE process: geoscape → menu → mission, two
  campaigns back to back, `build-mission` from a geoscape, and a geoscape save loaded from a live
  geoscape in 14.9 s. Leaving a TACTICAL mission was always fine and still is.
  The old wedge was never `GeoscapeView.Update` — `UpdateStateStack=false` alone, a different
  `MenuEnterReason` and deactivating the whole level GameObject each still hung. It is synchronous,
  in `Level.SetCurrentCrt` → `GeoLevelController.OnLevelEnd` → `GeoVehicle.OnExitPlay` →
  `GeoMap.UnRegisterVehicles` → `UIStateVehicleSelected.OnVehichleChanged` → `ResetViewState`, where
  `UIStateInitial` re-selects the vehicle and TFTV's `AircraftReworkMaintenance.GetMaintenanceFactor`
  NREs rebuilding the aircraft panel mid-teardown. `ToLoadingState` fixes it by leaving no vehicle
  selected.
- `build-mission` stops in DEPLOYMENT by design: an explicit player roster has to be placed. It
  reports `turnStarted:false`; pass `waitReady:true` only for a build that needs no placement.

## Tactical — the plans

**Every line below needs a tactical mission that is PLAYING** (`connect state` → `"phase":"tactical"`,
`"levelState":"Playing"`). `spawn-squad` and `situation` additionally need a **selected actor** to
measure distances from, unless you pass `useCenter:true` with an explicit centre; `equip-actor` needs
an actor already in play. The geoscape lines at the end of the table need a live geoscape,
not a mission: `start-campaign.json` gets there from the main menu.

| Intent | Command |
|---|---|
| spawn 3 crabmen near my soldiers | `.\ppcli.ps1 plan .\plans\spawn-squad.json '{"defName":"crabman","count":3,"minDistance":9.0,"maxDistance":11.0}'` |
| spawn a different creature | `.\ppcli.ps1 plan .\plans\spawn-squad.json '{"defName":"chiron","count":1}'` |
| spawn a squad around an exact point | `.\ppcli.ps1 plan .\plans\spawn-squad.json '{"defName":"crabman","count":3,"useCenter":true,"centerX":0.0,"centerY":0.0,"centerZ":0.0}'` |
| put ONE actor on ONE exact coordinate | `.\ppcli.ps1 plan .\plans\spawn-at-coordinate.json '{"defName":"crabman","faction":"alien","x":11.5,"z":-4.5}'` |
| give the selected actor a weapon | `.\ppcli.ps1 plan .\plans\equip-actor.json '{"actor":"@selected","itemName":"assault rifle"}'` |
| load a savegame and wait for the turn | `.\ppcli.ps1 plan .\plans\load-mission.json '{"name":"SAVE_NAME"}'` |
| load a GEOSCAPE save | `.\ppcli.ps1 plan .\plans\load-mission.json '{"name":"SAVE_NAME","phase":"geoscape","waitReady":false}'` |
| restore a snapshot, then place an equipped composition | `.\ppcli.ps1 plan .\plans\situation.json '{"snapshot":"SNAPSHOT_NAME","defName":"crabman","count":3,"itemName":"assault rifle"}'` |
| the same, on the mission already loaded | `.\ppcli.ps1 plan .\plans\situation.json '{"restoreFirst":false,"defName":"crabman","count":3}'` |
| run a cursor-scoped console command at a point | `.\ppcli.ps1 plan .\plans\aim-and-run.json '{"x":-0.5,"y":0.0,"z":14.5,"command":"info","cmdArgs":[]}'` |
| …and REFUSE unless the cursor really landed on an actor | add `"requireActor":true` |
| kill ONE named actor, cleanly, through the real damage pipeline | `.\ppcli.ps1 plan .\plans\kill-actor.json '{"actorName":"Crabman_10"}'` |
| …and attribute the kill to a killer | add `"source":"HANDLE"` |
| end the mission and go back to the geoscape | `.\ppcli.ps1 plan .\plans\end-mission.json '{"outcome":"win"}'` |
| end a `start-mission`/`build-mission` mission (no campaign behind it) → main menu | `.\ppcli.ps1 plan .\plans\end-mission.json '{"outcome":"win","lobby":true}'` — without `lobby` the game RELOADS the same map (live 0.3.1) |
| age a live campaign — run the geoscape clock fast (geoscape) | `.\ppcli.ps1 plan .\plans\geo-fast-forward.json '{"forMs":60000}'` |
| add resources (a DELTA, geoscape) | `.\ppcli.ps1 plan .\plans\set-resources.json '{"resource":"Materials","amount":500}'` |
| complete a research (geoscape) | `.\ppcli.ps1 plan .\plans\unlock-research.json '{"researchId":"fishman research"}'` |

Every plan takes the vars listed in its own file's `vars` block; the ones above are the ones worth
naming. Distance is a search constraint — the plan reports what it ACHIEVED, per actor. `spawn-at-coordinate` (and `spawn-squad` / `situation`) call `StartTurn()` automatically when the spawned actor's faction is on turn (`DuringOwnTurn`), so mid-turn friendly spawns can act immediately.

### Getting a handle — how to name an actor without touching the UI

`@selected` is whatever the human selected in the game, and it is **null during another faction's
turn**. Four calls get a real actor handle instead:

```powershell
.\ppcli.ps1 connect call '{"op":"get","target":"@tac","member":"Factions"}'      # -> <FACTIONS>
.\ppcli.ps1 connect items '{"h":"<FACTIONS>","page":0,"pageSize":10}'           # rows are TacticalFaction
.\ppcli.ps1 connect call '{"op":"get","target":"<FACTION>","member":"TacticalActors"}'  # -> <ROSTER>
.\ppcli.ps1 connect items '{"h":"<ROSTER>","page":0,"pageSize":40}'             # rows carry h, type, name
```

`get <FACTION> TacticalFactionDef` says which side it is (`Phoenix_TacticalFactionDef`,
`Alien_TacticalFactionDef`, …). Or skip the first two lines and read `@faction.TacticalActors` — the
faction currently on turn.

**`TacticalActors`, not `Actors`.** `Actors` yields `TacticalActorBase`, so a real page opened with
`TacticalDeployZone` and `TacticalExitZone` entries before the first fighter. `TacticalActors`
(`TacticalFaction.cs:70`) is the same enumeration already filtered to `TacticalActor`, so the zones
never appear and there is nothing to skip past.

**A `TacticalActor` is not necessarily a SOLDIER, and the first one usually is not.** On a real
`start-mission` roster the first row was `NJ_Armadillo_1` — an armoured car — and the four soldiers
followed it. It is also what the game leaves SELECTED, so `@selected` is that vehicle and a plan that
hands it a rifle fails. Ask the game's own question rather than reading the name: a vehicle carries
`Vehicle_TagDef` in its `GameTags` and a soldier does not (`CharacterTemplateExtension.cs:36` is the
game testing exactly this, `GameTags.Contains(SharedGameTags.VehicleTag)`):

```powershell
.\ppcli.ps1 connect call '{"op":"get","target":"<ACTOR>","member":"GameTags"}'  # -> <TAGS>
.\ppcli.ps1 connect items '{"h":"<TAGS>","page":0,"pageSize":20}'              # Vehicle_TagDef present?
```

Read live on one roster: `NJ_Armadillo_1` → `…, Vehicle_TagDef, Vehicle_ClassTagDef, …`;
`Soldier_2` → `Organic_SubstanceTypeTagDef, Human_TagDef, Technician_ClassTagDef, …` and **no**
`Vehicle_TagDef`. Do NOT test `Vehicle` (`TacticalActorBase.cs:222`) — it answers with a
`VehicleComponent` for a plain soldier too, so it separates nothing.

`TacticalActors` is a lazy iterator, so it projects with **no `count` and no `collection:true`** —
`items` still pages it, and a missing `count` does not mean "not a collection".
Pass a row's `h` wherever a plan takes an actor: `"shooter":"h:3:17"`, `"actor":"h:3:17"`.

### The open screen — reading and changing it

`roots` names the live UI the same way it names the level. Three roots, both phases:

| root | tactical | geoscape |
|---|---|---|
| `@view` | `TacticalView` | `GeoscapeView` |
| `@viewstate` | `TacticalView.CurrentState` | `GeoscapeView.CurrentViewState` |
| `@modules` | `TacticalModulesData` | `GeoscapeModulesData` |

That is enough to answer "does this screen render what the patch claims": `@viewstate` says which
screen is open, `@modules` reaches the named module holders (`ModalModule`,
`DeploymentMissionBriefingModule`, `FactionDataTracker`, …), and ordinary `get`/`inspect` read the
text a module is showing.

To CHANGE screen the simplest way is to press the screen's own button:
[`ui`](#click-a-game-screens-button--ui) (`{"click":{"path":"Tabs/Tab_Research"}}`). Without a button,
invoke the view's **own public `To*State()` method** —
`ToResearchState`, `ToDiplomacyState`, `ToPhoenixpediaState`, `ToBaseLayoutState`,
`ToManufacturingState`, `ToMemorialState`, `ToRosterState`, … and `ResetViewState(null)` to go back:

```powershell
.\ppcli.ps1 connect call '{"op":"invoke","target":"@view","member":"ToResearchState","args":[]}'
.\ppcli.ps1 connect roots       # roots.viewstate.type -> ...ViewStates.UIStateResearch
.\ppcli.ps1 connect call '{"op":"invoke","target":"@view","member":"ResetViewState","args":[null]}'
```

**Never re-Enter a popped UI state, and never push onto `_statesStack` by hand.** `@viewstate` is
re-read from the live view on every `roots` call precisely so nobody holds one: a handle to a state
the stack has already popped still resolves, and entering it is how this project has wedged the
geoscape before. The `To*State()` methods each pick their own `StateStackAction`
(`GeoscapeView.cs:414-759`), which is the part a hand-rolled push gets wrong.

**Never `ResetViewState(null)` (or `@viewstate ExitState` + `ResetViewState`) away from a QUEUED
native modal** — `GeoResearchComplete`, `UIStateReplenish`, any window the geoscape queue opened.
The modal is `GeoscapeViewSwitchQuery._currentStateSwitchRequest`; tearing the screen down leaves
that request set with nothing on screen, so every later queued window (mission brief, next
replenish) never presents and a `PauseGame` modal keeps the clock paused (field runs 2026-09-26,
all peers). Close a modal through its OWN button handler instead, e.g.
`invoke @viewstate OnReplenishOKButtonClicked`. Already wedged: `set` `_currentStateSwitchRequest`
to `null` on the switch query.

### Ageing a campaign — reaching a state nobody played to

A fresh `start-campaign` geoscape has no faction wars, no completed research and no excavations.
`geo-fast-forward` runs the real simulation instead of faking a date:

```powershell
.\ppcli.ps1 plan .\plans\geo-fast-forward.json '{"forMs":60000}'
```

- **Rate, measured:** `Scale` 3600 for 30 real seconds advanced the campaign `1.00:01:37.2` — about
  **one in-game day per 28 real seconds**.
- **3600 is the ceiling this project has proved.** Higher is not automatically better: the hourly
  scheduler dequeues what is overdue in ONE pass, so a frame that jumps several hours collapses them
  into one callback and can skip midnight entirely. Keep it under one in-game hour per frame.
- The plan restores `Scale` **and** `Paused` in its `finally`, whatever happens.
- Ageing is the expensive part, so pay for it once: `connect snapshot '{"name":"aged"}'` afterwards
  and `restore` it in later runs.

## N instances, one co-op session (Multiplayer mod)

`tools\coop.ps1` drives the peers (defaults `D:\PP-Instance2` host / `D:\PP-Instance3` client1) through
the mod's own lobby entry points, by reflection — no clicks. Verified 2026-09-25: both on one fresh
co-op geoscape in ~2.5 min from cold.

| Intent | Command |
|---|---|
| launch both instances, wait for both gates | `.\tools\coop.ps1 launch` |
| host + join + NEW GAME + every peer READY (host too), wait both on geoscape | `.\tools\coop.ps1 campaign` |
| just the lobby (no campaign) | `.\tools\coop.ps1 lobby` |
| join through the VPS relay (Multiplayer2 `tools\vps-relay.ps1 -Action start -Clients N` first; clientN → its own tunnel port, refused if a tunnel is down) | `.\tools\coop.ps1 campaign -Peers 3 -Relay` |
| join explicit addresses (one = every client, else one per client, client1 first) | `.\tools\coop.ps1 lobby -JoinAddress 127.0.0.1:34242,127.0.0.1:34243` |
| send the squad on a scavenging mission and wait until BOTH are in tactical | `.\tools\coop.ps1 battle` |
| the same by hand (HOST only; needs Festering Skies land paths — refuses if `_landConnectedSites` is null; the mod carries the client) | `.\ppcli.ps1 plan .\plans\launch-scavenge.json '{"siteIndex":0}' -PPRoot D:\PP-Instance2` |
| crash ONE side (reconnect / drop-in test) | `.\tools\coop.ps1 kill -Side client` |
| cold launch that side back to the main menu | `.\tools\coop.ps1 relaunch -Side client` |
| let it rejoin the running session (waits for the settled main menu first: phase menu + HomeScreen Playing + MultiplayerUI + mod menu button, 3 polls in a row; `-MenuReadySeconds`, default 120) | `.\tools\coop.ps1 reconnect -Side client` |
| click through outcome/event popups on one side, skip a geoscape cutscene (native `UIStateGeoCutscene.OnCancel`; stops at any other screen) | `.\tools\coop.ps1 dismiss -Side client` |
| grep the mod log of every peer | `.\tools\coop.ps1 grep -Pattern '\[MP\]\[return\]' -Since <line>` |
| grep the instances' `Player.log` instead (engine errors), or both files | `.\tools\coop.ps1 grep -Pattern 'Exception' -Log player` · `-Log both` |
| kill ONLY what `launch` started | `.\tools\coop.ps1 stop` |
| THREE peers (client→host→other-client relaying, which a pair never exercises) | `.\tools\coop.ps1 launch -Peers 3 -PeerRoots 'D:\PP-Instance2','D:\PP-Instance3','<third install>'` |
| then the same session verbs, every peer addressed | `.\tools\coop.ps1 campaign -Peers 3 -PeerRoots …` · `battle` · `state` · `grep` |
| LIGHT peers: each in its own quarter-screen window (2x2 tiles), Very Low graphics | `.\tools\coop.ps1 launch -Lite …` · `relaunch -Side client1 -Lite` · explicit size `-WindowW 960 -WindowH 540` |
| undo what `-Lite` changed (after `kill`, a crash, or a game still exiting at `stop`) | `.\tools\coop.ps1 restore` |
| one peer of three | `.\tools\coop.ps1 kill -Side client2 -Peers 3 -PeerRoots …` · `relaunch -Side client2` · `reconnect -Side client2` · `stop -Side client2` |

- `launch` skips the instance's `launch-instance.bat` on purpose: that bat re-syncs `Mods\` FROM the Steam
  install and would overwrite a mod you just deployed into the instance. Deploy into instances directly.
- Both instances must run the SAME mods at the SAME versions: a mismatched JOIN locks READY and
  `campaign` refuses by name (details under the host's `parity mismatch` line).
- **`grep` reads the MOD log per peer, two routes.** The file is NOT beside the DLL — it lives in the
  shared `%USERPROFILE%\AppData\LocalLow\Snapshot Games Inc\Phoenix Point\Multiplayer\`.
  1. **Live probe (primary):** `MultiplayerLog.LogPath` (`Multiplayer2\src\Bootstrap\MultiplayerLog.cs:37`)
     asked of the running peer through `connect call`.
  2. **Offline mapping (fallback, killed / crashed / not launched yet):** since Multiplayer `4ae4431` the
     log is named by INSTALL — `multiplayer-<tag>.log`, tag = install folder name (sanitized, 24 chars)
     `+ "-" +` FNV-1a 32 of the full path, lower-cased, backslashed, trailing slash trimmed, `x8`
     (`MultiplayerLog.cs:147-161`, reproduced exactly in `coop.ps1` `MpInstallTag`). `D:\PP-Instance2` →
     `multiplayer-PP-Instance2-12ff897b.log`. The same install launched twice adds `-2`, `-3`, … so the
     fallback takes the newest `multiplayer-<tag>-*.log` that is not a `-prev*` ring member.
  **Needs `4ae4431`+ deployed.** Older builds all write one shared `multiplayer.log` / `-2` / `-3` picked
  by lock order, which no install path can identify — there the offline route deliberately finds nothing.
  The reply's `sources` names the file per peer AND the route (`[live probe]` / `[offline install mapping]`
  / `[install -logFile]`); a peer neither route can name is reported as `NO LOG: …` rather than silence.
  `-Log player` reads the instance's own `-logFile` instead, `-Log both` reads both. The mod log is also
  the only surface the Steam-install peer has (Steam starts it without `-logFile`), and reading is never
  gated. `WaitLog` inside the verbs watches the `Player.log` and the resolved mod log together.
- **`campaign` presses the lobby's campaign choice first** (menu redesign, Multiplayer2 `f2e945a`): host
  CREATE → clients JOIN in order → host **NEW GAME** (`MultiplayerUI.OnLobbyChooseNewGame`,
  `MultiplayerUI.cs:1410`) → every client READY → **host READY** (its own ready is a term of the gate and
  it REFUSES with nothing chosen, `MultiplayerUI.cs:643-660`). The MOD then opens the native new-game
  settings by itself (`TickNewGameRoute`, `MultiplayerUI.cs:1457-1467`, log line
  `[MP][lobby] NEW GAME: everyone is READY`) and `campaign` only confirms it — pressing NEW CAMPAIGN by
  hand would race that auto-open. `lobby` still stops at the clients' READY and chooses nothing.
- **Peers are DATA, not verb branches.** `-Peers <n>` (max 4) takes roots in order from `-HostRoot`,
  `-ClientRoot`, `-Client2Root`; `-PeerRoots <ordered list, host first>` replaces the table outright and
  `-Peers 3` without a third root REFUSES by name. Peer names are `host`, `client1`, `client2`, …; `-Side`
  takes any of them plus `all`, and the old spellings still mean the same thing (`client` = `client1`,
  `both` = `all`), so every command above keeps working. `launch`/`state`/`grep`/`stop` default to every
  peer; `kill`/`relaunch`/`reconnect` demand one. Multi-peer replies report a `peers` map keyed by peer
  name instead of the old `host`/`client` fields.
- **The third install is NOT the Steam game you play by default.** Every lifecycle verb
  (`launch`/`relaunch`/`kill`) REFUSES a root containing `steamapps`; `-AllowSteamInstall` is the explicit
  opt-in, and even with it the verb refuses while a PP process from that path runs that `coop.ps1` did not
  start (matched against `tools\coop-pids.txt`). Reads (`state`, `grep`, plain `connect`) are never gated.
- **`stop` kills a pid only while it is STILL the process coop started**: `tools\coop-pids.txt` holds
  `pid TAB start-ticks TAB exe` per peer (recorded right after each start), and all three must match the
  live process. A recycled pid is skipped (`not ours, not killed`); a pid-only line from a pre-0.2.3 file is
  REFUSED (`ok:false`, `refused:[{pid,reason}]`), dropped from the file, never killed — check it by hand.
- **Every log wait is action-scoped**: a byte mark (end of the last COMPLETE line of each log) is taken
  BEFORE the press it waits on, so an older line from the shared mod log or an earlier run never passes;
  files are re-resolved every poll; a `join REFUSED` gets ~1 s for its reason lines before it is quoted.
  That install has no `Player.log` of its own either (Steam starts it without `-logFile`), so `grep` and
  the log waits cannot see it — use `state` there.
- Each instance commits ~13.5 GB. Two at once + a big neighbour exhausted the commit limit on
  2026-09-25 (System event 2004 Resource-Exhaustion) and BOTH games froze at 0 % CPU mid-mission.
  The bar is **per peer**: half of `-MinFreeCommitGB` (default 30 → 15 GB each), times the peers being
  started — 30 GB for a pair, 45 GB for three, 15 GB for one `relaunch`. Read from `Win32_OperatingSystem`
  (`TotalVirtualMemorySize` = the commit limit, `FreeVirtualMemory` = limit minus commit charge, both KB).
  `-MinFreeCommitGB 0` overrides; `-MinFreeCommitGB <n>` moves the bar. **Under `-Lite`** the default bar
  is 8 GB per peer (16 pair / 24 three / 8 relaunch): field run 10 measured 5.33–5.37 GB private per lite
  peer in battle. An explicit `-MinFreeCommitGB` still wins.
- **`-Lite` (opt-in; without it nothing below happens).** Unity's `-screen-width/-height/-fullscreen`
  alone do NOT stick: after boot the game re-applies its profile's `Options_ScreenWidth/Height/Mode`
  (`OptionsManager.InitVideoOptions` → `Screen.SetResolution`, decompiled `OptionsManager.cs:494-504`) —
  default runs with `-screen-width 1280` still log `res is 2560x1440`. So `-Lite` writes into each peer's
  profile `Options.jopt` (`LocalLow\…\Steam\<id>\`, id = Goldberg `force_steamid.txt`: Instance2 `…592`,
  Instance3 `…593`; Steam install = Steam `ActiveUser` → `…591`, the owner's): windowed at the tile's
  client size, the game's VeryLow preset (index 0, binding `Very Low`, read live) through the override
  path (`Options_HasGraphicsOverride=true`, also skips the first-run benchmark), shadows off, VSync off.
  Tile = quarter of the primary work area in PHYSICAL pixels (2560x1368 here → client 1258x628 after the
  frame); host top-left, client1 top-right, client2 bottom-left; window moved (never resized) once the
  gate answers. Reply gains `windows` / `window` (`x,y WxH` outer rect).
  **Undo:** before the first edit the ORIGINAL values of exactly those keys are saved in
  `tools\coop-lite\<install>.json` (gitignored; a second `-Lite` launch never overwrites it), and Unity's
  screen/quality PlayerPrefs in `registry.json` — `HKCU\Software\Snapshot Games Inc\Phoenix Point` is ONE
  key for every install of the product, written on exit. `stop` waits (≤90 s) until the killed processes
  are gone from the process LIST — not `Wait-Process`, which calls a killed game "not found" while its
  multi-GB teardown still lists it, so the old `stop` restored nothing (fixed 2026-09-26) — then
  splices the originals back into the CURRENT file (anything else the game saved stays), and restores the
  registry once no install is backed up and no coop-started game runs. `restore` does the same on demand
  (after `kill`, or a game that outlived `stop`) and lists what is still pending; a running install is
  never touched. A plain (non-`-Lite`) `launch`/`relaunch` of a still-backed install restores it first.
  Offline test: `pwsh -NoProfile -File .\tests\coop-lite.tests.ps1` (+ `-Falsify`).
  Measured (field run 10): ~5.35 GB private per peer in battle vs ~13.5 GB full; launch time unmeasured.
- Reconnect loop: `kill -Side client` → `relaunch -Side client` → `reconnect -Side client`. `kill` matches
  the process by install path, so it only ever kills that one instance; `relaunch` refuses a side that is
  still running, so the kill must come first, and it keeps `stop` able to kill both afterwards.
- `reconnect` presses the mod's own RECONNECT — the first button on the network-game screen — through
  static `Multiplayer.UI.ReconnectFlow.Start()` (`Multiplayer2\src\Lobby\ReconnectFlow.cs:40`), which
  replays the `LastSession.Current` record. Success = the client log's `[MP][reconnect] RECONNECT pressed`
  then `[MP][reconnect] rejoined the session`; the reply's `via` field says which path ran.
  The type is PROBED first (`get CanReconnect`): a build without `ReconnectFlow`, or one with no
  last-session record, falls back to a second `OnGateJoin` at that client's address (`127.0.0.1:<port>`, `-JoinAddress` or `-Relay`), which the host still takes as
  a reconnect (it matches the persistent playerGUID: `SessionLifecycle.StaleRejoinPeers` →
  `SessionManager.ResumePeer`) and which logs `host ACCEPTED the join` instead.
- T1 quit-to-menu changed: the client now sends leave(keep seat), so the host logs
  `Peer N PAUSED: left the game.` — the seat stays and RECONNECT is what fills it again.
- **Instance lock (both sessions that drive `D:\PP-Instance2/3`).** Before any run that touches them, write
  `PPCLI\instances.lock` with `<session> <purpose> <start time>` and delete it when done. If the file is
  already there, do NOT run — report who holds it. It is gitignored.
- Client Continue on the battle summary = `connect call '{"op":"invoke","target":"@view","member":"GoToGeoscape","args":[]}' -PPRoot <client>`.

## Ask the game something

| Intent | Command |
|---|---|
| what is loaded right now | `.\ppcli.ps1 connect state` (`phase`: `menu` `loading` `geoscape` `tactical` `summary` `other`) |
| leave the GAME-OVER screen (`phase:"summary"`) — do this BEFORE starting anything, a new game handed to that level stops the process | `.\ppcli.ps1 connect call '{"op":"invoke","target":"@phoenix","member":"FinishLevelAndGoToLobby","args":[0]}'` (the stock plans already branch on it) |
| pass a STRUCT as an argument (it projects inline, so it has no handle) | `… "args":[{"$new":{"type":"PhoenixPoint.Common.Core.EarthUnits","args":[1500.0]}}]` — `fields":{…}` instead of `args` when no constructor takes it |
| the live entrances (`@tac`, `@map`, `@view`, `@viewstate`, `@modules`, `@selected`, …) | `.\ppcli.ps1 connect roots` |
| what screen is open RIGHT NOW (either phase) | `.\ppcli.ps1 connect roots` → `roots.viewstate.type` |
| open a geoscape screen | `.\ppcli.ps1 connect call '{"op":"invoke","target":"@view","member":"ToResearchState","args":[]}'` |
| go back to the default geoscape screen | `.\ppcli.ps1 connect call '{"op":"invoke","target":"@view","member":"ResetViewState","args":[null]}'` |
| read a named UI module of the open screen | `.\ppcli.ps1 connect inspect '{"h":"@modules","filter":"*Module*"}'` |
| yield for a span of real time inside a plan | a step `{"verb":"wait","args":{"forMs":30000}}` |
| what did the game LOG (errors, exceptions) — instead of reading Player.log | `.\ppcli.ps1 connect log '{"level":"error"}'` → newest 25 + `next`; later `connect log '{"since":<next>}'` = only new lines (idle = `{"ok":true,"next":N}`). `stack:true` for stacks, `match:"regex"` to filter |
| block until a log line appears | `.\ppcli.ps1 connect wait '{"log":"NullReferenceException","level":"error","timeoutMs":60000}'` (only lines logged AFTER the wait starts) |
| who died / whose turn — record game events instead of polling | `.\ppcli.ps1 connect events '{"subscribe":{"target":"@tac","event":"ActorDeathEvent"}}'` → `sub`,`next`; then `connect events '{"since":<next>,"sub":<sub>}'`. Also `NewTurnEvent`, `AbilityExecutedEvent`, `ActorDamageDealtEvent`. Ends by itself when the mission unloads |
| block until an event fires (plan step or one-shot) | `{"verb":"wait","args":{"event":{"target":"@tac","event":"ActorDeathEvent","match":"Crabman"},"timeoutMs":60000}}` — subscribes for the wait only |
| find a def by name | `.\ppcli.ps1 connect find '{"query":"Crabman"}'` |
| enumerate the def repository, one page | `.\ppcli.ps1 connect find '{"all":true,"page":0,"pageSize":200}'` |
| any of the 344 native console commands | `.\ppcli.ps1 connect console '{"command":"info","args":[]}'` |
| a console VARIABLE (`console` cannot reach these) | `.\ppcli.ps1 connect var '{"name":"ai_enabled","value":"false"}'` |
| start watching where shots land | `.\ppcli.ps1 connect observe '{"action":"start"}'` |
| read the impacts so far | `.\ppcli.ps1 connect observe '{"action":"read","aim":[0,0,0]}'` |
| stop watching (and unpatch) | `.\ppcli.ps1 connect observe '{"action":"stop"}'` |
| read a live field / call a method | `.\ppcli.ps1 connect call '{"op":"get","target":"@selected","member":"Pos"}'` |
| read one field OFF A DEF, by name, in one call | `.\ppcli.ps1 connect call '{"op":"get","target":"@def:Crabman_Gunner_TacCharacterDef","member":"Armor"}'` |
| dump a def's values — EVERY field, nulls and non-scalars marked (diff two runs to see what a mod changed) | `.\ppcli.ps1 connect inspect '{"h":"@def:Crabman_Gunner_TacCharacterDef","values":true}'` |
| the number the game's C# sees for a `ModifiableValue` (opt-in: it runs an operator) | `.\ppcli.ps1 connect call '{"op":"get","target":"HANDLE","member":"Value","convertTo":"System.Single"}'` |
| what members does this handle have | `.\ppcli.ps1 connect inspect '{"h":"HANDLE"}'` |
| …only the ones matching a name | `.\ppcli.ps1 connect inspect '{"h":"HANDLE","filter":"*Coefficient*"}'` |
| …the next page of them (400 per page) | `.\ppcli.ps1 connect inspect '{"h":"HANDLE","page":1}'` |
| page a collection handle (`page` is 0-based) | `.\ppcli.ps1 connect items '{"h":"HANDLE","pageSize":20}'` |
| is `X.Y` a **field**, a **property**, or absent? | `.\ppcli.ps1 connect call '{"op":"invoke","type":"HarmonyLib.AccessTools","member":"Field","args":[{"$type":"PhoenixPoint.Modding.SomeClass"},"_someField"]}'` |
| save a named state | `.\ppcli.ps1 connect snapshot '{"name":"before"}'` |
| reload it (issue-only — follow with a `wait`) | `.\ppcli.ps1 connect restore '{"name":"before"}'` |
| wait for a mission to be playable | `.\ppcli.ps1 connect wait '{"ready":true,"timeoutMs":120000}'` |
| capture a screenshot of the game | `.\ppcli.ps1 connect screenshot` |
| …to a chosen path (must be absolute) | `.\ppcli.ps1 connect screenshot '{"path":"C:\\Temp\\shot.png"}'` |
| a long plan is still running | `.\ppcli.ps1 connect status '{"jobId":"JOB_ID"}'` |
| MANY calls at once (ONE PowerShell process, N short connections) | `.\ppcli.ps1 connect multi '[{"id":"a","verb":"state"},{"id":"b","verb":"roots"}]'` |
| …the same, from a generated file | `.\ppcli.ps1 connect multi '@requests.json'` |

`connect multi` is **one PowerShell process and one endpoint, with one short connection per
request** — not one held-open pipe. It is **sequential, not transactional**: the whole array is
validated before row 1 is sent, but once sending starts a transport failure leaves every earlier
row's side effects committed.

`SAVE_NAME`, `SNAPSHOT_NAME`, `HANDLE` and `JOB_ID` are **placeholders, not values**: every other line
above is paste-ready as written. `HANDLE` looks like `h:3:17` and comes out of a `find`/`call` reply
in THIS session (a handle from a previous one is dead); `JOB_ID` is the `jobId` a `"status":"timeout"`
reply carried (a `done` reply drops it); the save and snapshot names are whatever exists in the install you are driving.

### "Does this member even exist?" — ask the live assembly, not the source

Reflection-shaped questions are answerable through `call` alone, with no screen open and no mission
loaded. `{"$type":"..."}` is the envelope that passes a **type** as an argument, so Harmony's own
lookups become one-line probes:

```powershell
# a FIELD:    non-null handle = it exists, null = it does not
.\ppcli.ps1 connect call '{"op":"invoke","type":"HarmonyLib.AccessTools","member":"Field","args":[{"$type":"PhoenixPoint.Geoscape.View.ViewModules.UIModuleDeploymentMissionBriefing"},"DeployButton"]}'
# the same type with a member it does NOT have answers "value":null - that is the absence result
.\ppcli.ps1 connect call '{"op":"invoke","type":"HarmonyLib.AccessTools","member":"Field","args":[{"$type":"PhoenixPoint.Geoscape.View.ViewModules.UIModuleDeploymentMissionBriefing"},"_mission"]}'
# a PROPERTY: same shape, .Property instead
.\ppcli.ps1 connect call '{"op":"invoke","type":"HarmonyLib.AccessTools","member":"Property","args":[{"$type":"..."},"Name"]}'
# the declared TYPE of the field that came back
.\ppcli.ps1 connect call '{"op":"get","target":"<FIELDINFO>","member":"FieldType"}'
```

`null` is the whole answer: a `Traverse.Create(x).Field("name")` in some mod that names a member the
live assembly does not have returns null at runtime and does nothing, silently. Three of an audited
mod's dead features were proved dead in one line each this way. `inspect`/`members` answer the same
question in bulk (`{"filter":"*Coefficient*"}`); `AccessTools` answers it about a **named** member,
including a private one, and says which kind it is.

**Handles as ARGUMENTS need the `{"$h":"h:N:M"}` envelope.** A bare `"h:4:17"` in `args` is a
plain string and never resolves back to the object (`a string cannot bind to PrototypeRecord`). As
`target` (and in `inspect`/`items` `h`) the bare string is fine:

```powershell
.\ppcli.ps1 connect call '{"op":"invoke","type":"Some.Type","member":"Show","args":[{"$h":"h:4:17"},{"$h":"h:4:28"}]}'
.\ppcli.ps1 connect call '{"op":"invoke","target":"h:4:49","member":"PickTarget","args":[{"$h":"h:4:34"}]}'
```

## Watch the log and game events — `log`, `events`

Stop polling state to learn what happened: read the delta. Every reply carries `next`; pass it as
`since` next time. Idle poll = `{"ok":true,"next":N}`. Detail: REFERENCE § Observability.

| Intent | Command |
|---|---|
| newest Unity log lines | `.\ppcli.ps1 connect log '{}'` |
| only NEW errors since last read | `.\ppcli.ps1 connect log '{"since":N,"level":"error"}'` |
| block until a log line appears | `.\ppcli.ps1 connect wait '{"log":"NullReferenceException","level":"error","timeoutMs":60000}'` |
| record actor deaths | `.\ppcli.ps1 connect events '{"subscribe":{"target":"@tac","event":"ActorDeathEvent"}}'` → `sub`, `next` |
| read them | `.\ppcli.ps1 connect events '{"since":N,"sub":1}'` |
| wait for the next turn | `.\ppcli.ps1 connect wait '{"event":{"target":"@tac","event":"NewTurnEvent"},"timeoutMs":120000}'` |
| drop subscriptions | `.\ppcli.ps1 connect events '{"unsubscribe":"all"}'` |

`code:"cursor"` = game restarted, re-read with `since:0`. `code:"dropped"` on a wait = ring overwrote rows.

## Did my method run? — `trace`

Harmony-hooks ANY method (game or mod assembly) at runtime - no mod edit, no rebuild. One patch per
method, removed on `stop`, TTL (default 300 s), `maxHits` (default 100, next frame), scene unload
(unless `keepScene:true`) and bridge shutdown. Max 8 live. Detail: REFERENCE § `trace`.

| Intent | Command |
|---|---|
| start (count only - cheapest) | `.\ppcli.ps1 connect trace '{"start":{"type":"PhoenixPoint.Tactical.Entities.TacticalActor","method":"ApplyDamage"}}'` → `id`, `next` |
| + args / this / return / 2 caller frames | `... "args":true,"self":true,"ret":true,"stack":2` |
| an overload | `... "method":"Foo","sig":["Int32","String"]` (refused `ambiguous` lists every sig) |
| a mod's method | `... "type":"MyMod.Patches.Foo","assembly":"MyMod","method":"Bar"` |
| hits so far + rows | `.\ppcli.ps1 connect trace '{"id":1}'` → `{hits, rows?, ended?}`; delta: `'{"since":N,"id":1}'` |
| block until it runs (plan step) | `{"verb":"wait","args":{"trace":"${T.id}","since":"${T.next}","timeoutMs":10000}}` |
| everything traced | `.\ppcli.ps1 connect trace '{"list":true}'` · stop: `'{"stop":1}'` / `'{"stop":"all"}'` |

Rows: `{s,id,a?,t?,r?,f?,off?}` - `a` args, `t` this, `r` return (Reflect brief, ≤512 B each),
`f` callers, `off:true` = called off the main thread (primitives only). `ret:true`: a call that THREW
counts in `hits` but has no row. Refusals: `inline` (tiny non-virtual - Mono may have inlined it into
callers, so a count would be LOW; `force:true` traces anyway, or trace the caller), `generic`,
`abstract`, `extern`, `unsafe` (mscorlib/System*/Harmony/Newtonsoft/PPBridge), `signature`
(pointer / ref return), `ambiguous`, `member`, `cap`.

## Test my mod — `test`

A case = a plan + `expect`, in `*.test.json`. The harness runs every case over the pipe and prints
ONE summary `{ok,passed,failed,ms,mode,cases:[{name,ok,ms,fail?}]}`; exit 1 if any failed.

```powershell
.\ppcli.ps1 test .\tests\examples -PPRoot D:\PP-Instance3                      # game already running
.\ppcli.ps1 test E:\DEV\PhoenixPoint\TheTurned\tests\ppcli -Cold -PPRoot D:\PP-Instance3 -ProfileId 76561197996210593 -JUnit out\ppcli.xml
.\ppcli.ps1 test <dir> '{"actorName":"Crabman_3"}' -Only 'death'              # vars for every body; name filter
```

```json
{ "name": "my patch runs when a crab dies",
  "setup":    [ "@plans/start-mission.json", { "plan": "@plans/spawn-squad.json", "vars": { "count": 1 }, "save": "SPAWN" } ],
  "plan":     { "plan": "@plans/kill-actor.json", "vars": { "actorName": "${SPAWN.lastActorName}" } },
  "teardown": [],
  "expect": {
    "ok": true,
    "results": [ { "output": "wasDead", "eq": false } ],
    "events":  [ { "target": "@tac", "event": "ActorDeathEvent", "min": 1 } ],
    "traces":  [ { "type": "MyMod.DeathPatch", "assembly": "MyMod", "method": "Postfix", "min": 1 } ],
    "log":     { "level": "error", "hasNot": [ "MyMod" ] } } }
```

- Body = inline `steps`/`finally` (a plan) or `plan` (a reference). `@plans/x.json` = PPCLI's shipped
  plans; any other path is relative to the test file. `setup` runs BEFORE observers attach (a `@tac`
  subscription needs the mission it loads), `teardown` after, always. `save` on a setup = its plan
  output as `${NAME.field}` for later vars.
- `expect.results`: `{var|output, path?, eq|ne|gt|gte|lt|lte|match|exists|truthy}` - `var` = a step's
  `save` (full DTO), `output` = the plan's own output field. `ok:false` (+`code`/`step`) = the body
  must FAIL (a failed plan has no output, so no `results` then).
- `events` / `traces`: `{target|type, event}` / `{type, method, sig?, assembly?, force?}` are attached
  by the harness around the body (traces default `keepScene:true`); `{var}` = one a step made.
  `min` default 1, `max` optional, `match` = regex over the row.
- `log.hasNot` over rows logged during the case; refuses to "prove" absence when the ring dropped rows.
- A mod repo keeps its cases in its own `tests\ppcli\*.test.json`, referencing `@plans/...` - no copy
  of PPCLI needed. Examples: `tests\examples\` (trace hit, plan-owned trace + wait, spawn+kill →
  `ActorDeathEvent`), all live-verified on D:\PP-Instance3 in connect AND `-Cold`.
## Click a game screen's button — `ui`

The game's own uGUI: every visible button/toggle/slider/clickable row, as a human sees it. The click is
a real pointer sequence (enter, down, up, click, exit) on the element — the game's own handler runs,
no reflection into view states. Simpler than `invoke @viewstate OnCancel`-style hacks or coop dismiss
loops when a button exists. Labels are LOCALIZED (Russian client → `"НАЗАД"`), so prefer `path`
(GameObject names, language-free). `click` is MUTATING: refused on the played install without `-AllowMutate`.

| Intent | Command |
|---|---|
| what can be clicked now | `.\ppcli.ps1 connect ui '{"tree":{"interactable":true}}'` → rows `{l,p,t,dis?,r:[x,y,w,h]}` |
| narrow down | `.\ppcli.ps1 connect ui '{"tree":{"match":"back"}}'` (label or path substring); `"root":"GeoSectionBarModule"` |
| click by path (row's `p`, or any tail) | `.\ppcli.ps1 connect ui '{"click":{"path":"Tabs/Tab_Research"},"waitFrames":30}'` → `{clicked,handler}` |
| click by visible text | `.\ppcli.ps1 connect ui '{"click":{"label":"НАЗАД"}}'` |
| several match | `code:"ambiguous"` lists candidates (each with full `path`) → longer path or `"index":N` |
| long label clipped `…~` in the tree | paste it as is (prefix match), or `"tree":{"full":true}` for whole labels/paths |
| more rows | reply `next` → `'{"tree":{},"from":<next>}'` (pages also stop at `pageBytes`, default 8 KiB) |
| screens that are switched off right now | `'{"tree":{"all":true,"match":"Back"}}'` → `off:true` rows (slow: ~0.4 s on geoscape; not clickable) |

A raycast at the element's centre runs FIRST: `code:"blocked"` (+`top` = what a real mouse would hit, e.g. a
modal's `InputConsumer`) or `code:"noraycast"` → NOTHING was sent; close the popup first, or `"force":true`
to click anyway. `target` in the reply = the child that actually took the press (container clicked).
`ok:true` = events DISPATCHED; `code:"threw"` = a handler crashed (click still happened) — confirm by effect
(`roots` viewstate, next `ui tree`, `screenshot`). Slider/Scrollbar → `code:"unsupported"` (set `.value` via
`call`). `notfound` carries `near` rows; `disabled` = not interactable. Live 0.3.2: menu Options → close,
geoscape `Tab_Research` → `UIStateResearch`, crew slot → `UIStateEditSoldier`, `UI_Button_Back` →
`UIStateVehicleSelected`, delete-save confirm modal → slot `blocked`.

## Press a mod's OnGUI button — `imgui`

For IMGUI panels (`OnGUI` + `GUILayout.Button`/`Toggle`, e.g. ContentTool's bench). Not the game's
own uGUI screens. Default press = `force` (the button's result forced on a Repaint). Since 0.3.2 a button
that rebuilds the layout is safe too (bench unit row, live: `fired:true,repaired:98,alive:true`, bench stays
open); the reply waits 2 frames and adds `repaired` (layout mismatches absorbed), `alive` (panel drew
again - `false` = it closed) and `errors` (error logs meanwhile). `"mode":"post"` = a real click posted into the
game's own window — opt-in, EXPERIMENTAL, NOT working live yet: 0.3.1 run got `code:"noevent"` with the game
focused (Unity turned no posted `WM_LBUTTONDOWN` into a MouseDown) and `code:"offscreen"` (client 0x0) when
minimized. Confirm every press by its effect (log/state). Detail: REFERENCE § `imgui`.

| Intent | Command |
|---|---|
| what buttons are drawn now | `.\ppcli.ps1 connect imgui '{"list":true}'` → rows `{l,i?,o,r}` |
| only one mod's / matching label | `.\ppcli.ps1 connect imgui '{"list":true,"owner":"BenchUI","match":"bench"}'` |
| press by exact label | `.\ppcli.ps1 connect imgui '{"press":{"label":"Run bench"}}'` → `fired:true` |
| two buttons share the label | `code:"ambiguous"` lists candidates → add `"index":<row i>` and/or `"owner"` |

Toggle press = flip. `code:"notfound"` lists seen labels; `code:"disabled"` = drawn greyed out.

## Play a turn — `act`

The game's own levers (the UI's `ability.Activate`), one action at a time; `use` answers only once
the game has SETTLED (animation, projectiles, reaction fire), so the next call never races it. Actor =
exact GameObject name (`Sophia_7`), `h:` handle, `@selected` (default) or `@soldier`. 0.3.1,
live-verified (move/shoot/overwatch/endTurn). The AI turns can end a synthetic mission on their own (live: `IsGameOver` during the NJ turn) → `code:"scene"`. Detail: REFERENCE § `act`.

| Intent | Command |
|---|---|
| my squad + whose turn | `.\ppcli.ps1 connect act '{"squad":true}'` → `{turn:{n,f,mine},actors:[{n,ap,apMax,wp,hp,pos,veh?,sel?}]}` |
| everything I can see (enemies too) | `.\ppcli.ps1 connect act '{"squad":"all"}'` (only actors revealed to you) |
| an actor's abilities | `.\ppcli.ps1 connect act '{"list":{"actor":"Sophia_7"}}'` → rows `{i,def,t,src?,dis?,tk,ap?}` (`dis` absent = usable) |
| reachable tiles | `.\ppcli.ps1 connect act '{"list":{"ability":"move","targets":true}}'` → `targets:[{p,len}]` |
| who can I shoot | `.\ppcli.ps1 connect act '{"list":{"ability":"shoot","targets":true}}'` → `targets:[{a}]` |
| move | `.\ppcli.ps1 connect act '{"use":{"ability":"move","target":{"pos":[11.5,0,-4.5]}}}'` → `{ok,exec,ap:[b,a],pos}` |
| shoot an actor | `.\ppcli.ps1 connect act '{"use":{"ability":"shoot","target":{"actor":"Crabman_10"}}}'` → `{ok,hp:[b,a],dead?}` |
| shoot the ground (grenade, AoE) | `... "target":{"pos":[x,y,z]} ...` |
| overwatch a direction | `.\ppcli.ps1 connect act '{"use":{"ability":"overwatch","target":{"pos":[x,y,z]}}}'` |
| self / no-target ability | `.\ppcli.ps1 connect act '{"use":{"ability":"<def or i>"}}'` |
| end the turn | `.\ppcli.ps1 connect act '{"endTurn":true}'`, then `wait {event:NewTurnEvent}` and re-check `squad` `turn.mine` (the event also fires for the AI's turn) |
| a whole turn as one request | `.\ppcli.ps1 plan .\plans\play-turn.json '{"movePos":[11.5,0,-4.5],"target":"Crabman_10","endTurn":true}'` |

- `ability` = def name, type alias (`move`, `shoot`, `overwatch`, `reload`...) or the row's `i`. Two
  weapons → `code:"ambiguous"` + `candidates` → pass `i` or `"src":"PX_Pistol_WeaponDef"`.
- Refusals change NOTHING (no weapon is selected before the checks). Codes: `turn` (not your turn),
  `busy` (still settling), `disabled`+`dis` (game's reason), `notarget`, `targetKind` (wrong target shape),
  `noability`, `noactor`, `scene`, `cap`. `timeout` / `cancelled` carry `issued:true`: the action was
  issued and is NOT undone.
- `targets:true` needs one `ability` (each candidate is a line-of-fire test) and is capped (`capped:true`).
- Against the Steam install you PLAY, `use`/`endTurn` are refused unless `-AllowMutate`.

## When it goes wrong

- **`REFUSED: '<path>' has Phoenix Point running (PID <n>)`** — `deploy` detected a game process
  whose executable lives inside the target install. The live process cannot hot-swap the DLL, so
  every result measured after such a deploy would be stale. Pass `-AllowRunning` to downgrade to a
  warning and stage the files for the next launch. Nothing is built and nothing is written otherwise.
- **`REFUSED: no live PPBridge endpoint`** — no game is running with the endpoint armed. `run`
  cold-launches one; the mod also has to be ticked on once in that install's profile, and
  `Mods\PPBridge\ppcli-enabled` has to exist (see rule 1).
- **`REFUSED: no Phoenix Point install found` / `N installs found`** — Steam discovery could not
  decide. Pass `-PPRoot "<install folder>"`.
- **`REFUSED: '<x>' matches N defs`** — the candidates are on stderr. Name one exactly, or add an alias.
- **A plan reported FAILED but the work happened** — read `step`/`result` and the `trace` (failed steps only; `"trace":"full"` in the plan args lists every step): `reset-selection` is cosmetic
  and carries `onError: continue`. Never re-run a spawn on a bare `FAILED`.
- **A failed plan has NO `output`** — that is deliberate, not a bug. `outputWithheld` says why,
  `step` names the step, and `result` carries its DTO (a `wait` puts the offending value in
  `result.last`, and `result.predicate` is the assertion itself with its variables already
  substituted — for an `Equals("NotDisabled", "${KEY.value}")` shape the reason is right there in
  `predicate.args`). Figures from a run the plan itself refused are not a measurement.
- **The endpoint went quiet mid-session** — check `Mods\PPBridge\ppcli-enabled` still exists. It is
  re-read every few seconds; deleting it disarms a running game. Re-create it and relaunch.
- **`"status":"timeout"`** — the CLIENT gave up and cancelled the job, so its `finally` ran. For a
  `plan` the ceiling is already the plan's own `timeoutMs` + 60 s unless you passed `-TimeoutSeconds`
  yourself; raise it, or poll `connect status` with the `jobId`.
- **`stale:true`** — the session is running an older DLL. Every result in that run is a ghost:
  `.\ppcli.ps1 deploy` and start over.

Output contract: **exactly one compact JSON object on stdout**, everything else on stderr, so
`.\ppcli.ps1 connect state | ConvertFrom-Json` always works. Diagnostics go straight to process
stderr (never PowerShell ErrorRecords: `$Error` stays clean, `-ErrorAction Stop` never trips on a
banner). Since 0.3.0 the routine notes (install/pipe banner, polling, launch progress) are OFF by
default — `-Verbose` or env `PPCLI_VERBOSE=1` brings them back (`-Quiet`/`PPCLI_QUIET=1` still force
them off); warnings, refusals and errors always print, a local error once (stdout JSON only). **Exit code 1 for any `ok:false` or
non-`done` reply** — a refusal is now distinguishable from an empty-but-valid result by both the
payload shape and `$LASTEXITCODE`. Example: `connect items '{"pageSize":400}'` exits 1 with
`{"ok":false,"code":"args","error":"pageSize must be 1..200"}` and no `items` key at all;
`pageSize` is deliberately not clamped (a silent clamp makes a caller that pages by its requested
size skip records). An empty-but-valid sweep returns `"items":[]` with exit 0.

Every `file:line` on this page points into Phoenix Point's own **decompiled** assembly, which this
repository does not ship. Timings and figures quoted here were measured on the development machine;
they are shapes to expect, not guarantees.
