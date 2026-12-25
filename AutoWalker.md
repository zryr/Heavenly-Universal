# Heavenly Universal · Auto Walker V2

[AutoWalker.lua](AutoWalker.lua) is a single client entry point. For a Studio experience you control, use it as a LocalScript under StarterPlayer → StarterPlayerScripts. The test course is optional. No other scripts in the repository are required.

## First run

1. Open **Motion** and turn **Tween fallback** off to test walking alone. Parkour and automatic standing are enabled by default. The original fallback default is on.
2. On **Routes**, use **Save here**, **Pick target** or **Record walk**. Tap **Surface** to switch to the top of the selected part. Tap the desired route, then **Start**. **Stop** stays in the same place while waiting, paused or minimized.
3. Tap **Edit** for naming, copying, reordering or deleting. **Details** opens position, facing, color and checkpoint tools. Search filters the visible list without changing the playback order.
4. Open **Menu → Profiles**, enter a name and tap **Save as**. Use **Update** to replace a selected saved profile. A blank profile starts empty. Loading, importing and setting an autoload profile are separate actions.

Drag the title to move the panel. Minimize with the minus button. Manual movement cancels active navigation. **Appearance** controls scale, panel opacity and reduced motion.

## Movement and recovery

The walker tries the navigation mesh, checks floor continuity, then scans standing surfaces. Connected floor can lead sideways to a bridge. A disconnected course can yield a partial route. After a partial crossing the walker samples again from the new footing. A remembered approach does not override missing support, clearance or an unreachable jump.

A jump record contains measured takeoff and target coordinates, velocity when exposed by the character, movement parameters, closest approach, displacement, contact or failure, and the last successful adjustment. A fall without contact has no invented landing position. Nearby retries can reuse an older observation after the geometry and movement signature are checked again. Each workspace keeps up to 64 transitions. New measurements are batched separately from manual route edits.

- **Menu → Diagnostics** shows phase, recent observations, estimated capability and retry behavior. Enable the overlay for planned takeoffs and landings. **Show trace JSON** gives a copyable snapshot with up to 16 recent events. Review the coordinates before sharing it. **Reset learning** clears calibration, leaving routes intact.
- **Menu → Recovery** selects restart, checkpoint resume, next, random, restart routine or continue routine. Start waits for a living grounded or seated character. The **Respawn** checkbox controls the delay once the character is ready. Use whole seconds or units like `5s`, `20s-2m` and `30m-1h`. The separate idle respawn setting can begin a route after an otherwise idle respawn.
- Retries use 1, 2 and 4 seconds. Keep trying extends the delay to 10, 20, 40 and finally 60 seconds between attempts. Stop cancels the active ticket. Movement requires a running client.
- **Smart** tries the recording start first and checks other reachable contacts before tween fallback. **Beginning** always uses the first checkpoint in the chosen direction. **Nearest** prefers nearby checkpoints. Entry probes are limited to eight grounded candidates. A recorded jump is attached to its incoming segment. Use Details to edit an existing point, switch the incoming jump, add a wait, insert your current position, delete, or trim. The editor uses original recording order. Reverse playback builds a separate path.

## Workflows

| Menu | What to do |
| --- | --- |
| Groups | Create a group, select routes in the desired order and add the selection. Groups contain route IDs only. Random playback draws a group together. Enable its own shuffle for a different internal order. If groups overlap, the first group claims a route during a random draw. |
| Routines | Name a routine. Add selected points or recordings, groups, waits and a player selected in Follow. Tap a step to reorder, duplicate, disable, choose direction or set a delay and failure policy. Group delays apply to each expanded member. Skip advances one expanded step. Continuous follow holds the sequence until skipped. |
| Follow | Select a player in the current server. Choose once or continuous. Default distance is 7 studs with 3 studs of tolerance. The optional range draws a distance on starting follow. Movement seeks nearby ground and waits through a temporary loss of the target. Follow does not tween. |
| Human Mode | Turn on optional movement variation. Motion has the drift, hop and detour probabilities. Advanced controls set intensity, safe destination offsets, orientation and idle intervals. Idle behavior applies to standalone points and holds until stopped or disabled. The header counts observed drift and hops. |
| Map | Choose selected, enabled, all or off. Configure labels, arrows, connecting lines, checkpoint numbers, opacity and range. The display caps at 96 projected targets with a window of 30 checkpoints. Preview temporarily owns the camera. Return, timeout, changing characters or beginning a route restores it. |
| Profiles | Manage up to 20 named configurations per user, game and place. Autoload restores settings without issuing Start. Use Export for the current workspace, or paste JSON under a fresh name and choose Import, then Load. |

## What persists

Profiles store up to 60 routes with stable IDs, settings, ordered groups, routines, follow preferences and calibration. Saving a picked part snapshots its current world coordinates. A moving part stays attached during the current session only. Recorded seats are resolved again near their saved position. Saved camera direction is optional and used by preview.

When the host provides `isfile`, `readfile` and `writefile`, the script uses `Heavenly-<game>-<place>-<user>.json` and a verified .bak.json backup. Loading checks scope, version, numeric bounds and references. The reader accepts scoped V1 route data with XYZ triples. Catalog size is limited to 4,000,000 bytes. If both copies are unreadable the script uses session storage and leaves the originals alone. A backup can be one revision behind.

**Session only** means the current client has no durable file storage. Standard Studio LocalScripts use this mode. Copy the JSON export before closing the session. Manual changes need Save as or Update. Learning is flushed on a short delay and at clean shutdown when storage is available. An abrupt close can lose the latest observations. There is no cloud sync.

## Verification

From the repository root, use either of these commands.

```sh
lua5.4 tests/AutoWalker.spec.lua
python3 tests/run_luau.py --luau /path/to/luau
```

The Python runner assembles the same mock suites into temporary Luau files. The test doubles model character events, GUI state, a deep-copy serialization boundary, failed writes and simplified movement on synthetic surfaces. The four-pad fixtures approximate the supplied screenshots. No coordinates were extracted from the game.

| Offline suite | Passed |
| --- | ---: |
| Behavior and regression checks | 202 |
| Linear courses | 30 |
| Partially visible courses | 18 |
| Diagonal corner jumps | 108 |
| Staggered islands | 324 |
| Long approaches | 54 |
| Variable speed, acceleration, gravity, frame spacing and contact delay | 48 |

The same cases passed under Lua 5.4 and the [Luau compiler and VM](https://github.com/luau-lang/luau/commit/658989e5a686c2983fc47bbf28c20a4733aef232). Nominal frame rates are 20, 30, 45, 60, 90 and 120 FPS. These results cover the offline fixtures only. They do not verify Roblox character collisions, streamed geometry, network ownership, native JSON, touch rendering or game-specific physics.

## Studio check

1. In a blank test place, add the client as described above and [StudioCourse.server.lua](tests/StudioCourse.server.lua) as a Script under ServerScriptService. The fixture runs only in Studio. It places the character at the starting platform and returns it there after a fall.
2. Play with Tween fallback, Human Mode and auto retry off. Pick the green platform beyond the four blue stepping stones. Its center is at `44, 100, 0`. Start. In Output, look for contacts on A, B, C, D and Goal. A reset after a fall counts as a miss.
3. Return to Start. Pick the green platform at `-12, 100, 47` across the yellow side bridge. Confirm no jump or tween is needed. Repeat from another start angle and after changing the avatar or WalkSpeed.
4. For a miss, save the trace, enable retry, and compare takeoff, velocity, closest approach and landing across attempts. Confirm that a changed course invalidates stale learning. Repeat with recording entry, reverse, Stop during search and death during a jump.
5. Test portrait and landscape touch controls, preview restoration and two-client Follow separately. Remove the fixture from the test place after use.

The Studio course and device checks remain unverified. The planner uses bounded surface samples. Very narrow beams, changing collision, moving platforms, custom jumps and partial streaming can still block a route.
