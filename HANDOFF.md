# Heavenly Macro handoff

Resume from the latest main of zryr/Heavenly-Universal. The single entry point is AutoWalker.lua. Read AutoWalker.md and this file before editing. Keep the filename, internal GUI ID and scoped V2 profiles compatible. The product name is now Heavenly Macro. The previous interrupted chat left no handoff I could find. Its last visible revision was edbfc20.

## What shipped in this update

- Level bridge support checks, short floor-signal grace, rerouting around a blocked stride, and recorded jumps that can replan from the real pad. Check V.recordedJump, V.drive, V.navigate and sample.
- A visible ARMED state and Stop, manual Pause by default with Stop and Ignore options, timed route switching, repeated-death acceleration and ordered stuck recovery. Check spawnState.monitor, interrupt and recover. Void uses tagged HeavenlyVoid edges, not an assumption that missing geometry is a drop.
- Global rules and independent point exceptions, camera capture, block avatar facing, forward idle with braking room, new mobile menus, drag reorder, multi-select, grouping, safe point replacement and re-recording. Check V.rule, V.setRule, V.arrive, V.initUI and V.initProfiles.
- Route crowd counts and switching, opponent filter, radius and highlights, fair shuffle, path and arrival prompts, session timers, configured staff joins and opt-in autostart. Automatic UI clicks are intentionally deferred in TODO/UI-click-macros.md.

## Next session

The user's screenshot and paste report a level bridge retry in RNG battles, Start after arrival despite respawn still being active, and a recorded mini-parkour jump failing where Select Platform worked. No original video files were attached here. The tests reproduce these classes of issue offline. Do not claim to have seen all 12 clips. Ask first for the level bridge and failed recording clips, preferably including the successful platform comparison, then any different failures. If all 12 are available, review them, record each file and timestamp, match each bug to a test and mark live-only observations.

Run the four commands in AutoWalker.md. This Cloud workspace had Lua 5.4, luau and luau-compile under /workspace/.heavenly-universal-toolchain/*/. Both full mocked suites passed during integration, including 32 two-bridge and 12 recorded gap cases. Later edits received targeted Lua and Luau checks for recovery, editor, crowd, prompts, session controls, profile persistence and related playback. Rerun all four on the exact release before the next changes.

Prioritize Studio and physical phone checks. Verify low-FPS bridge contacts and recording versus selected platform, Stop after armed arrival and death, actual touch scrolling/dragging and marker direction, long prompt holds, staff attributes, fileless teleport profile transfer and opt-in startup on a published test place. No live Roblox client or real server hop was run here. The receiving server must run the LocalScript. A single point's crowd estimate uses a straight approach. Recordings use their saved segments. Validate crowd behavior on large routes and streaming changes. Keep new automation opt-in.
