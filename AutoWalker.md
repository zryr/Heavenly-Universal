# Heavenly Universal · Heavenly Macro

[AutoWalker.lua](AutoWalker.lua) is a single client entry point. For a Studio experience you control, use it as a LocalScript under StarterPlayer → StarterPlayerScripts. The test course is optional. No other scripts in the repository are required.

For a host with client-side HTTP and dynamic Lua loading, the branch launcher tracks future updates. Use the commit-pinned launcher in the release message to keep this exact revision. Normal Studio LocalScripts use the source directly.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/zryr/Heavenly-Universal/main/AutoWalker.lua"))()
```

## New controls

- **Menu → Global rules** sets defaults. **Point rules** overrides only the fields you change. Use global clears that exception. Turning camera capture on for a point saves the current view. In Human Mode, Idle can step in the current facing direction and return. It checks the path, footing and braking room first.
- **Routes → Select** lets you tap routes in order for Group, Rules or Delete. Open Edit to drag the handle. Details offers Update here, Pick again and Record over or Re-record. Replacement preserves references. Map & path shows a block avatar and forward arrow at the active point, nearby or in preview.
- **Recovery** sets manual steering, timed switching at arrival, faster waits after repeated deaths, and three ordered actions on a stuck route. Stop clears the run and its death count. ARMED means the macro can act again after arrival. Pause suspends playback.
- **Interactions** uses visible, enabled proximity prompts on the route or on arrival. Arrival can repeat 1–20 times. Instant respects the minimum hold required by the game. A local attempt does not prove the server accepted it.
- **Sessions** can rejoin or seek another server on a fixed or random timer during playback. Staff hop checks new arrivals for configured user IDs or a true Staff attribute. Both features start off. Enable Start playback automatically, save the profile and choose Autoload to start on launch. Without files the macro attempts to carry that one profile through Roblox teleport settings. The receiving server must run Heavenly Macro.
- **Stuck recovery** can retry, switch, reset the avatar, approach an opponent or use a tagged void. Choose Walk, Tween or Teleport. Tween requires Tween fallback. Travel searches within 120 studs. For a void, tag a BasePart HeavenlyVoid at a safe lip up to four studs over the floor, facing a clear drop at least 24 studs deep three studs ahead. A local PlayerGui BindableFunction named HeavenlyMacroRecovery can instead handle Reset, Void and Enemy. It receives the action, route ID and retry number and has 1.5 seconds to return true.

## First run

Tap **Skip tour** to go straight to Routes. Replay it under **Menu → Help & quick tour**. The tour never moves the avatar.

1. Open **Motion** and turn **Tween fallback** off to test walking alone. Parkour and automatic standing are enabled by default. The original fallback default is on.
2. On **Routes**, use **Save here**, **Pick target** or **Record walk**. Tap **Surface** to switch to the top of the selected part. Tap the desired route, then **Start**. **Stop** stays in the same place while waiting, paused or minimized.
3. Tap **Edit** for naming, copying, reordering or deleting. **Details** opens position, facing, color and checkpoint tools. Search filters the visible list without changing the playback order.
4. Open **Profiles**, enter a name and tap **Save as**. Use **Update** to replace a selected saved profile. A blank profile starts empty. Loading, importing and setting an autoload profile are separate actions.

Drag the title to move the panel. Minimize with the minus button. Manual movement pauses by default. **Appearance** controls scale, panel opacity and reduced motion.

## Choosing spots by nearby players

Open **Menu → Nearby players**. Choose Point for a destination sphere or Whole route to count each player once along the recording or direct approach to a single point. The radius overlay displays up to 32 segments near you. Highlights show up to 16 nearby characters. Opponents excludes non-neutral teammates. Prefer Fewer or More and enable Only pick the best count for strict selection. Automatic switching seeks a better route above the threshold, or below it for More. A cooldown limits switching. Fair shuffle reduces the odds of frequent stops across the last 12 arrivals.

In Point mode, the first two lines show the selected count and how many enabled routes qualify. Set a radius of 1–250 studs. Each visible, living player other than yourself contributes one estimated foot position in a 3D sphere around the destination. A recording uses its last point in the current playback direction. Unreplicated avatars cannot be counted. A floor above a point can count if it is inside the radius.

- **Allow** cycles through Any, At most, At least, Exactly and Range. Bounds are inclusive. Use Exactly 0 for empty spots. An excluded route cannot start. Next skips it, detours exclude it, and routines use the step's failure policy if the destination is excluded at entry. A changed limit during a walk stops movement on the next grounded check, outside jumps and tweens. Follow remains independent.
- **Prefer** can favor Fewer or More. Boost ranges from 1× to 10×. For example, with a 4× boost and two eligible choices with different counts, the preferred one gets an 80% chance. Intermediate counts receive proportional weights. Equal counts have equal chances. Groups are weighted by the first eligible member, then play in their chosen order. Random playback avoids repeating the previous choice when alternatives exist.
- **Pick matching spot** selects without moving. The header's Start uses that selection. To draw again and go immediately, set Playback to Random and use **Start random** on Routes. **Show counts on map** adds counts to visible markers. Set Map → Show to All for comparison.

## RNG RollAttacks shutdown recovery

Only [RNG RollAttacks](https://www.roblox.com/games/119338513416973/) has **Menu → RNG RollAttacks • server shutdown**. The gate uses [universe 10768634654](https://games.roblox.com/v1/games?universeIds=10768634654), independent of the game's title. Default is Off. Save the preference with your profile.

**Rejoin** asks Roblox matchmaking to put you back in the place. **Server hop** first checks a page of public servers, skipping the old instance and full servers. If no suitable ID arrives in three seconds it uses ordinary matchmaking. Stop cancels pending work before dispatch. A failed initialization can retry matchmaking after 3 and 6 seconds, for three attempts total. The tool never treats ordinary kicks, idle removal or network loss as shutdown.

This is best effort. Roblox restricts access to the shutdown signal and error code in normal LocalScripts. When the host exposes neither, the menu says so. Recovery requires a shutdown or developer maintenance notification (288 or 274), a still-running client, and permission for [client teleport](https://create.roblox.com/docs/reference/engine/classes/TeleportService#Teleport). Roblox can close the client or reject a request. Once Roblox accepts a teleport, Stop cannot recall it. The standalone client does not inject itself into a new session. The receiving server must run the script or you must rerun the launcher. Sessions controls automatic playback.

## Movement and recovery

The walker tries the navigation mesh, checks floor continuity, then scans standing surfaces. When the mesh fails, a two-ended search can leave the direct corridor, move away from the destination and cross multiple bridges. It tests a 2-stud grid, centers narrow turns and checks the full width and headroom of shortcuts every 0.55 studs. The scan yields after 340 rays with a shared budget of 20,400 and up to three searches of 5,200 popped nodes each. Travel rechecks the upcoming floor. A moving, blocked or missing deck can force a stop. A disconnected course can yield a partial route. After a partial crossing the walker samples again from the new footing. A remembered approach does not override missing support, clearance or an unreachable jump.

A jump record contains measured takeoff and target coordinates, velocity when exposed by the character, movement parameters, closest approach, displacement, contact or failure, and the last successful adjustment. A fall without contact has no invented landing position. Nearby retries can reuse an older observation after the geometry and movement signature are checked again. Each workspace keeps up to 64 transitions. New measurements are batched separately from manual route edits.

- **Menu → Diagnostics** shows phase, recent observations, estimated capability and retry behavior. Enable the overlay for planned takeoffs and landings. **Show trace JSON** gives a copyable snapshot with up to 16 recent events. Review the coordinates before sharing it. **Reset learning** clears calibration, leaving routes intact.
- **Menu → Recovery** selects restart, checkpoint resume, next, random, restart routine or continue routine. Start waits for a living grounded or seated character. The **Respawn** checkbox controls the delay once the character is ready. Use whole seconds or units like `5s`, `20s-2m` and `30m-1h`. The separate idle respawn setting can begin a route after an otherwise idle respawn.
- Retries use 0.4, 0.8 and 1.6 seconds. Keep trying extends the delay to 3, 5 and finally 8 seconds. Stop cancels the active ticket. Movement requires a running client.
- **Smart** tries the recording start first and checks other reachable contacts before tween fallback. **Beginning** always uses the first checkpoint in the chosen direction. **Nearest** prefers nearby checkpoints. Entry probes are limited to eight grounded candidates. A recorded jump is attached to its incoming segment. Use Details to edit an existing point, switch the incoming jump, add a wait, insert your current position, delete, or trim. The editor uses original recording order. Reverse playback builds a separate path.

## Workflows

| Menu | What to do |
| --- | --- |
| Groups | Create a group, select routes in the desired order and add the selection. Groups contain route IDs only. Random playback draws a group together. Enable its own shuffle for a different internal order. If groups overlap, the first group claims a route during a random draw. |
| Routines | Name a routine. Add selected points or recordings, groups, waits and a player selected in Follow. Tap a step to reorder, duplicate, disable, choose direction or set a delay and failure policy. Group delays apply to each expanded member. Skip advances one expanded step. Continuous follow holds the sequence until skipped. |
| Follow | Choose a player, turn off Friends only if needed, select Once or Continuous and press Start on Follow. The default is 7 studs with 3 studs of tolerance. Fixed or Random range applies to either mode. A new Start draws one distance, retained through pauses and retries. Once finishes after settling inside a reachable band. Continuous waits until the error exceeds tolerance plus the larger of 0.65 studs or 28% of tolerance. It does not orbit, tween or accept proximity through a wall. |
| Motion | Human Mode is optional. Mobile / Smooth makes longer, gradual shifts. PC / Snappy gives shorter corrections with straight intervals. Strength controls displacement. Advanced movement holds drift, extra hops, detours, arrival radius, facing and idle controls. The walker checks its outgoing and returning path, reducing variation near narrow footing and exact contacts. Idle applies to standalone points. |
| Profiles | Manage up to 20 named configurations per user, game and place. The active profile and unsaved changes are separate from the row selected for an action. Export / Import is available here. Import stages a copy under a new name. Choose Load to apply it. |

## Map and live path

Enable **Show live path** under **Menu → Map & path** or **Diagnostics**. Selecting a route previews it when possible. **Refresh preview** recalculates from your current footing. The preview computes on separate scratch state. It never samples a future random detour or arrival offset. It cannot predict streaming changes, a failed entry, a future target movement or an unplanned recovery.

- Blue or custom labels mark saved points. Mint segments show the plan. Lilac labels show steering and Human Mode drift. Gold lift and green land labels identify jump contacts. Follow shows the sampled radius and inner and outer tolerances. A partial preview stops at the known end. No line to an unreachable destination is implied.
- The live trace follows actual waypoint progress, side trips and replans. Toggle steering, jump contacts or bands separately. Saved-point connecting lines are optional and independent of navigation. The renderer caps the pool at 96 projected targets and windows the next 32 plan contacts and up to 30 recording numbers.
- **Preview** on Routes is a separate camera action. Return, timeout, changing characters or beginning travel restores the camera. Moving the camera when selecting a route is opt-in.

## What persists

Profiles store up to 60 routes with stable IDs, settings, ordered groups, routines, follow preferences and calibration. Saving a picked part snapshots its current world coordinates. A moving part stays attached during the current session only. Recorded seats are resolved again near their saved position. Saved camera direction is optional and used by preview.

When the host provides `isfile`, `readfile` and `writefile`, the script uses `Heavenly-<game>-<place>-<user>.json` and a verified .bak.json backup. Loading checks scope, version, numeric bounds and references. The reader accepts scoped V1 route data with XYZ triples. The client rereads the backup and primary bytes before confirming a write. When recovering, it protects the only verified backup from another failed write. Catalog size is limited to 4,000,000 bytes. If both copies are unreadable the script uses session storage and leaves the originals alone. A backup can be one revision behind.

Respawning keeps the current workspace, including unsaved edits. Closing or rerunning the client discards those edits. Autoload waits for Start unless automatic playback was explicitly saved. Once armed, the respawn setting applies on subsequent character spawns until Stop.

**Session only** means the current client has no durable file storage. Standard Studio LocalScripts use this mode. Copy the JSON export before closing the session. Manual changes need Save as or Update. Learning is flushed on a short delay and at clean shutdown when storage is available. An abrupt close can lose the latest observations. There is no cloud sync.

## Verification

Run from the repository root with Lua 5.4, Python 3 and a Luau CLI.

```sh
lua5.4 tests/AutoWalker.spec.lua
python3 tests/run_luau.py --luau /path/to/luau
python3 tests/run_profiles.py
python3 tests/run_profiles.py --vm /path/to/luau
```

The first pair runs the same mocked movement, recovery, UI and data suites. The second launches a fresh process per operation, writes JSON bytes to temporary files and parses them with Python before each new VM. It compares the full re-export, tests a delayed learning write while another row is selected, changes the autoload profile, checks deletion, cross-user/game/place isolation, legacy migration, malformed files, repeated write failure, backup recovery and manual export across sessions. This exercises Auto Walker’s storage logic with simulated host services. It cannot prove native HttpService or a particular device's storage behavior.

### Before and after in the offline fixtures

The reference was `8c49040`. In the 190-stud fixture the mesh failed twice. The three approach strips at offsets 0 and ±12 yielded no usable points. Walking to the approach never ran. Both local 155-stud guards then excluded the long route and the radial fallback missed the side bridge. The new connected search runs before those local jump scans. The guards remain in the local planners.

| Course | Passing cases | Observation |
| --- | ---: | --- |
| Two bridges | 32 / 32 | 144 or 190 studs, either direction, mirrored, rotated, 2.4 or 6 studs wide. Ordered contacts with zero jumps, tweens or void steps. |
| Linear, partially visible and corner courses | 156 / 156 | 30 linear, 18 partial and 108 diagonal trials. |
| Islands and approaches | 378 / 378 | 324 staggered island and 54 long approach trials. |
| Variable movement physics | 48 / 48 | Speed, acceleration, gravity, frame spacing and contact delay. |

The bridge matrix uses a point avatar with acceleration at 20 Hz. The latest first motion was frame 40. The largest whole crossing used 29,420 mock rays, including planning and travel. Separate tests remove a bridge before or during a run, block headroom, use a stale or unavailable mesh, cancel a plan, restart quickly and compare live-path on and off frame by frame.

A follow stop means a transition below 0.05 movement input after starting, while over 10 studs away. V2 repeatedly cancelled when the target moved over 6 studs, braked and waited through replanning plus a 0.35-second follow delay. The new controller steers over checked local floor and escalates to pathfinding around obstructions. Same target paths at 20 Hz follow.

| Target | Closing stops, V2 → new | Mesh requests, V2 → new | Max inward overshoot in studs, V2 → new |
| --- | ---: | ---: | ---: |
| Stationary | 0 → 0 | 1 → 0 | 0 → 0 |
| Running | 6 → 0 | 7 → 0 | 0 → 0.36 |
| Turn | 5 → 0 | 6 → 0 | 0 → 0.36 |
| Stop and go | 3 → 0 | 5 → 0 | 0 → 0.36 |
| Boundary jitter | 0 → 0 | 2 → 0 | 0.33 → 0 |

Both versions had zero moving frames during the last 45 ticks. The new controller briefly came up to 0.36 studs closer than the preferred distance, within the 3-stud tolerance.

On a 180-stud walk with seed 179, drift and strength at 100%, hops and detours disabled, V2 peaked at 0.81–0.82 studs to the side and reset its arc at short waypoints. At 20, 60 and 120 Hz the new Off, Mobile and PC peaks were 0, 2.88 and 1.97–1.98 studs. Their lateral direction changes numbered 0, 7 and 17, ignoring inputs of 0.075 or less. On a 2.1-stud beam at 30 Hz, Mobile peaked at 0.13 and PC at 0.01. These are position and steering measurements, not a visual assessment of a live avatar.

### Live checks still needed

1. In a blank Studio place insert [StudioCourse.server.lua](tests/StudioCourse.server.lua) as a Script under ServerScriptService and the walker as a LocalScript under StarterPlayerScripts. Leave the Course attribute unset. Disable Tween fallback, Human Mode and auto retry. Pick the green goal at `44, 100, 0`. Check Output for A, B, C, D and Goal. A MISS resets to Start. Repeat the short yellow side bridge to `-12, 100, 47`. Record and reverse a walk, interrupt a jump with a reset and inspect the trace. Check Smart entry and Stop during a search.
2. Set the server Script's string attribute **Course** to **Bridges** before Play. Spawn at `300, 100, 0`. Pick the top of Bridge finish at `490, 100, 0`. Turn on live path. Expect Bridge start → First bridge → Turn → Second bridge → Far shore → Bridge finish with no airborne event or MISS. Repeat with boolean attributes Wide or Reverse. For Reverse, pick Bridge start. With RemoveSecond true expect a safe stop with tween off.
3. Set **Course** to **Follow** and start a server with two players. Output identifies the second player, whose anchored avatar follows a rectangle at 10 studs/s with 5- and 3-second holds. On the first client disable Friends only and select that target. Try both modes, fixed and random. Once should finish and stay finished. Continuous should hold then resume. Try a reset, manual movement and Stop. For crowd tests save points at opposite corners, set Exactly 1 with a 12-stud radius and compare availability while the second player moves.
4. In the emulator, then on physical phones, tablets and desktop, rotate the screen, open the keyboard, filter routes and drag the header. Check labels, safe areas, tab hit targets, thumb controls and scrolling. Minimize during a retry and stop it. Reopen Help. Check marker placement and camera restoration. Only mock geometry and button handlers have run here.
5. Save as, set Autoload, change and Update a recording. Restart the client completely and check the saved route, jump, group order, preferences and inactive movement. In Session only, export before closing and import then load on restart. Test backup recovery only with disposable data.
6. In RNG RollAttacks confirm the shutdown menu is present, then check it is absent in another game. On a compatible client enable Server hop, save, and observe a genuine maintenance closure. Expect a cancellable countdown, a new public server when available or normal matchmaking. Check the instance ID and rerun the launcher. No live shutdown or teleport was performed.

The bounded planner can still miss very thin, moving or incompletely streamed geometry. Device performance, real contact physics, network ownership and visual smoothness require these live checks. Remove the course after testing. See [UI source notes](References/README.md) for provenance and refresh instructions.
