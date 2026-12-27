# Heavenly Universal | Future work

The active milestone covers Percentage Speed Boost, Auto Walker and the controls they need. Broader feature ideas remain deferred. These are design and research notes for Roblox experiences where the developer controls the gameplay. No upstream scripts were executed.

## Heavenly Macro

- [ ] Complete the live device and server checks in [HANDOFF.md](HANDOFF.md).
- [ ] Add [UI clicks linked to points](TODO/UI-click-macros.md) in a later release.

## Auto Walker V2 follow-up

- [x] Implement the two-bridge search, moving-player Follow, Mobile and PC steering, live plans, filtered destinations and the task-based UI in the standalone client. Exercise them offline with both Lua and Luau.
- [x] Verify fresh-process profile restoration, failure recovery, delayed learning and manual transfer with JSON files and simulated host services.
- [x] Add opt-in shutdown recovery to Auto Walker only in RNG RollAttacks. Keep wider rollout deferred.
- [x] Import complete pinned WindUI and Sirius file trees and verify paths, modes and blob IDs. See [reference notes](References/README.md).
- [ ] Ask Sirius upstream whether Corridon Capital's newer source header is covered by the repository MIT grant. Update the pin only after clarification. Review individual icon licenses before considering the separately pinned WindUI icon submodule.
- [ ] Run the [live checklist](AutoWalker.md#live-checks-still-needed) in Studio and on devices. Measure bridge frame times and avatar contacts, assess follow motion across network latency and verify narrow-screen touch controls.
- [ ] On a supported host, test local profile files across a full client restart and observe a real RNG RollAttacks maintenance event. Confirm the new server ID, manual reload and inactive autoload state.

## 1. Heavenly UI

- [ ] Keep the Heavenly Universal product name. Give the reusable controls their own HeavenlyUI folder in the same repository. Start with a theme, window, tabs, sections, toggle, precise slider, list editor and status banner. Add broader components only when another feature needs them.
- [x] Keep the original dark panels and blue accent in Auto Walker. Keep the destination and Stop accessible while folded. Add reduced motion, saved preferences and layout reset.
- [ ] Add docking and remember the position separately for portrait and landscape.
- [ ] Add settings search, favorites, remappable shortcuts, high contrast and a reset dialog to the future shared UI.
- [ ] Check small Android screens, iPad landscape, mouse and keyboard. Verify a scroll gesture never reorders a route unless it begins on the drag handle.

### Long-press menu for every toggle

- [ ] Long-press a toggle on touch or right-click it on desktop to open Hide, Pin and Set shortcut. A normal tap still toggles once. Cancel the hold when the finger starts scrolling. Releasing after a long press must not change the setting.
- [ ] Hide removes the row without changing its value. Add a Hidden controls list with Restore and Restore all.
- [ ] Pin creates one floating on/off widget that works while the main panel is minimized. Keep the widget, menu and shortcut synchronized. Support unpinning, drag to reposition, screen-edge bounds, rotation and reset. A drag must never trigger a tap.
- [ ] Give each widget an opacity slider and live preview. Keep a global default and a reset action. Save pin, opacity and position per profile.
- [ ] Set shortcut accepts keys and combinations such as Ctrl+A or Ctrl+Shift+K. Show the captured combination before saving, flag conflicts, and support clear or rebind. Ignore key repeat and typing in chat or text fields, including Ctrl+A for Select All.

### Relevant patterns from the source review

| Reference | What it provides | Use in Heavenly UI |
| --- | --- | --- |
| [Existing Heaven interface](https://github.com/zryr/Heavenly-Universal/blob/698c209dcdaf3c15a593a3137699d3719dd203b2/Heavenly-Aimbot.lua) | Draggable header, minimize button, slider with input, accent #87CEEB, background #1C1D24, panel #282A34 | Keep the palette and precise input. Extract presentation separately from feature logic. |
| [Your WindUI example](https://github.com/zryr/Libraries/blob/137c8d723ce476d8720e85e6d2d0d87cc671c5c0/Windui%20Example.lua) and [upstream WindUI](https://github.com/Footagesus/WindUI) | Window, sections, tabs, groups, descriptions, theme and configuration examples | Pair each toggle with its explanation. Hide infrequent options under Advanced. |
| [Sirius source](https://github.com/SiriusSoftwareLtd/Sirius/blob/request/source.lua) | SmartBar, panel switching, shortcut settings and notification cooldowns | Use a compact control bar. Combine repeated route failures into one status with Retry. |
| [Sirius Rayfield Gen2](https://github.com/SiriusSoftwareLtd/docs/blob/main/rayfield-gen2/index.mdx) | Sidebar layout, collapsible sections, saved values, live themes | Use a sidebar when space permits. Give saved settings stable IDs so labels can change. |

These are design references. Implement the controls with local Studio modules. Check licensing and dependencies before reusing any source. No standalone Heavenly UI package was verified in the files reviewed.

## 2. Hitboxes and training targets

- [ ] Build a Studio training overlay with size, transparency, team filter, part selection and reset. Test R6, R15, NPCs, custom rigs and respawns. Draw the detection volume independently of character physics.
- [ ] Compare box and radius overlap queries for nearby targets with swept casts for fast swings. Test false hits at corners, missed hits between frames, duplicate hits on multi-part rigs and frame time on mobile. The server decides valid hits.
- [ ] Publish a compatibility table by rig and detection method. A visual change on one client cannot establish what another game's server will accept.

### What the references establish

The pasted sample repeatedly connects frame and jump handlers on toggle, resets parts to fixed dimensions, and mixes numeric and Vector3 size settings. One pasted loader has an extra quote. The linked Hitbox-mobs revision starts with different settings from the pasted sample. Treat them as separate inputs.

The supplied RScripts v1.1 source records original part properties, a useful cleanup pattern. UniversalHBE marks its default version unsupported and its rewrite in development. Neither establishes cross-game compatibility. Compare [MuchachoHitbox](https://github.com/CatSushi/MuchachoHitbox) for spatial queries with [ShapecastHitbox](https://github.com/x-up/ShapecastHitbox) for swept shapes. Check performance and rig assumptions before adopting either.

## 3. Visual navigation and training overlays

- [ ] For teammates, objectives and developer-designated training targets, offer highlights, outline and fill, boxes, names, distance, health, tracers, line origins, off-screen arrows and radar. Give each a separate toggle and preview.
- [ ] Add team colors, range filtering, occlusion rules, adjustable refresh rate, radar zoom, north-up or camera-up rotation, edge indicators, icon limits and mobile scaling. Respect the visibility rules of the experience.
- [ ] Compare a lightweight 2D marker layer with a viewport minimap. Start with [Roblox's minimap](https://github.com/Roblox/creator-docs/blob/main/content/en-us/resources/battle-royale/minimap-system.md), [ShouxTech markers](https://github.com/ShouxTech/roblox-minimap) and [a viewport example](https://github.com/KorkinIgor/Roblox_MiniMap/blob/main/LocalScript.txt). Measure update cost with 10, 30 and 60 markers.

## 4. Input accessibility and practice mode

- [ ] Let players select a supported in-game button or action, choose a repeat interval, and start or stop repeating it. Provide a visible indicator and an emergency stop. Clear it on death, focus loss or menu changes.
- [ ] For an opt-in practice arena, evaluate auto-attack against designated NPCs. Include radius, target priority, line of sight, cooldown display and optional latency-aware feedback. Keep timing and action validation on the server.
- [ ] Make the attack button and repeat control call the same game-owned action. This keeps the player's fingers free for moving and looking around. Verify simultaneous joystick, camera and attack input. A generic adapter for arbitrary third-party buttons and remotes is outside this Studio design.
- [ ] Later, consider multi-step macros for registered actions, with an editor, bounded repeat count, preview and cancellation. Leave macro recording out of the first repeat-action version.

## 5. Movement experiments and utilities

- [ ] Evaluate developer-authored shortcuts for unreachable destinations. Offer explicit choices such as walk only, ride a moving platform or use a designated teleport pad. Show the choice before travel. Test an unavailable destination and a disappearing platform. Interpolation alone does not guarantee a clear route.
- [ ] Separate sandbox options for jump strength, repeated jumps, fixed speed, translation-based movement, collision testing, camera FOV, rejoin and cooldown testing. Keep these independent of Percentage Speed Boost. Restore the latest valid settings on exit.
- [x] Add versioned route profiles, checkpoint editing and measured jump history in [Auto Walker V2](AutoWalker.md). Device storage depends on the host. Studio can use JSON import and export.
- [ ] Validate the Studio course with touch controls on R6, R15 and custom movement controllers. Collect traces for failed crossings and check streamed or moving landmarks before playback.

## 6. Admin tools

- [ ] Record the requested Infinite Yield and IY Remake launch buttons as pending review. The linked remake describes a fan project and a modular build. No launcher is included. For Studio, first identify the commands actually needed and implement approved operations with server-side role checks and an activity log.
