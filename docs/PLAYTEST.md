# Playtest log — 2026-11-28

Studio play-solo session driven through the Studio MCP (`test.rbxl`, synced with
`make studio-sync`). One line per finding. Status: `FOUND` / `FIXED (commit)` /
`WONTFIX (why)` / `UNVERIFIED (why)`.

## Environment notes

- Studio cannot fetch avatar/animation assets (`HTTP 403`, `MeshContentProvider ... could not
  fetch`): environment, not game code. The character renders as default blocks.
- The MCP `user_keyboard_input` tool does not deliver key events to `UserInputService` /
  `ContextActionService` in this session (mouse clicks work). Keyboard shortcuts (Enter on the
  title, B, F, Escape) were checked by reading code, not by pressing keys.

- Harness (session 2): `require` from `execute_luau` gets a fresh copy of every module, not the
  running services. A Script created at run time (`Instance.new("Script")`, `Source` set, parented
  to ServerScriptService) shares the game's module cache: it can call `MovementService.verify`,
  `PlayerDataService.update`, `ShardService.spawnAt`… Report through attributes; never commit it.
- `screen_capture` with `camera_position` / `look_at_position` works during Play; a Scriptable
  camera set from `execute_luau` is reset by the next capture.
- `video_capture` times out in this Studio.

## Still needs a real 2-player test

Bump (knockback, dropped shard, escape trail, "💨 Run!" message, whoosh) · steal from an open
base and deliver it home · bump a thief (Starling flies home) · a locked base refuses steals ·
beginner protection (< 2 Starlings) · two carriers fighting over a shard (drop protection) ·
the movement envelope on a real network (other players' replication, real latency).

## Findings

| # | Area | Finding | Status |
|---|---|---|---|
| 1 | Boot | TestRunner: 234 specs pass in Studio (`TestsFailed = 0`). | OK |
| 2 | Bases | Hatched Starlings were invisible: the client pinned every pedestal Starling to the world origin (under the plaza) because the tag replicated before the model's parts. | FIXED (a8e3062) |
| 3 | HUD | Pickup/info toasts are drawn over the comet banner (toasts at a fixed 190 px, the top column grows to ~270 px with the comet banner). Now stacked above the carry pill. | FIXED (b32450c) |
| 4 | Title | The Roblox chat window is drawn over the title screen (top-left), on top of the logo area. | FIXED (b06265e) |
| 5 | Onboarding | First shower: only 4 of 16 shards were in the Meadow (the rest show 🔒); the nearest grabbable one was 108 studs from the spawn. Now a new player gets a welcome drop: 3 commons 24-70 studs from their base. | FIXED (e7a5e0e) |
| 6 | Title | After PLAY the camera kept the orbit's direction: often a close-up of a fence from inside the plot, the plot sign filling the top-left. Now behind the player, facing its base and the meadow. | FIXED (b06265e) |
| 7 | Shop | Escape does not close the shop (Roblox reserves Escape; the handler only saw a processed key). The open modal now closes when the Roblox menu opens, and on gamepad B. | UNVERIFIED (2a7f6ed; session 2 retried: an MCP Escape key press neither opens the Roblox menu nor reaches the game, the shop stays open; X / click-outside verified) |
| 8 | Shop | Purchases work (Crystal Desert 400 → "UNLOCKED", Lava Fields shows 8K, status line in the shop). Locked zones only showed a 🔒, not their price: now "🔒 💰 8K" (and "🔒 💰 1M" on a locked rebirth), seen in Studio. | OK / FIXED (5e77451) |
| 9 | Input | Mouse wheel does not reach the game through the MCP either (scrolled the shop with CanvasPosition). | ENV |
| 10 | Menus | ⚙️ Settings toggles work: with sounds OFF no Sound is created on a pickup toast; guide OFF hides the golden trail while carrying. Settings were per session only (reset on rejoin): now saved with the player's data (`SetSetting`, schema v5) and applied from the first PlayerState. | OK / FIXED (5a72310. Studio, session 2: toggling sounds and guide OFF stores `sounds=false, guide=false` in the server data, no error from SettingsService; with sounds OFF two toasts created no Sound; with guide OFF carrying a shard shows no beam; back ON, the beam returns. A rejoin cannot be checked in Studio: the in-memory store forgets everything between play tests) |
| 11 | Menus | 📊 Stats, 🎁 Gifts (claim → +150, ✓ on day 1, "NEXT IN 19:59:58", badge cleared), 🐾 Index (silhouettes; Epic filled after delivery with "+2% income forever"), 🏆 Top, 📅 Events countdowns all render and update. Only one panel at a time (a rail click while a panel is open hits the dim and closes it). | OK |
| 12 | Hazards | Lava burned silently (no flash, sound or message) and a fall left the camera on the empty void for 5 s with no explanation. Now: red flash + "ouch", "Lava! Get out" toast, death toast with the reason and lost shards, 3 s respawn. | FIXED (1115104, aa278f3) |
| 13 | World | Terrain textures fail to load in this Studio (HTTP 403 on terrain material assets): lava renders flat red with a green fringe, basalt near-black. Terrain look cannot be judged here. Session 2: still 262 × HTTP 403 per boot (basalt now renders teal), and `rbxassetid://10066921516 … User is moderated` (an engine sound, not ours) — the Studio account itself needs checking (owner). | ENV |
| 14 | Events | Comet warning said "Lava Fields", crash banner said "Crystal Desert". Not a bug: my capture was taken 217 s later, after the *next* comet (file timestamps). Re-checked with server + client event logs: warning, target, impact, core and banner all agree; one scheduler (one NextMeteorAt per shower). | WONTFIX (test artefact) |
| 15 | Bases | The collect-pad billboard ("💰 n / STEP HERE TO COLLECT", 8 × 2.4 studs) fills a third of the screen when you stand in your base and runs under the carry pill; other players' pads show it too. Now 5 × 1.6 studs and only your own is shown. | FIXED (ed833d9) |
| 16 | HUD | The coin counter and level badge sat under the Roblox chat window (top-left), hidden whenever chat shows. The left column (coins, level, lock pill, menu rail) is now one stack below the chat region. | FIXED (ed833d9) |
| 17 | Sky islands | Jump pad island 1: launched from (224, 15, 48), landed at (349, 33, 64) next to the target (352, 33, 64); "BACK TO LAND" return pad present. | OK |
| 18 | Hazards | Void: falling off the island kills below -110 and respawns at the plot; lava: 25 HP/s, death after ~4.7 s. | OK |
| 19 | Shards | The 🔒 badge over shards of locked zones never rendered (BillboardGui under a Model, no Adornee; AlwaysOnTop layer also invisible in Studio). | FIXED (f7a9210) |
| 20 | Onboarding | Walking into a 🔒 shard did nothing and said nothing. Now a toast names the zone to unlock and its price. | FIXED (f7a9210) |
| 21 | Feedback | Level ups and coin gains were silent. Now: "LEVEL UP!" toast + rising chime + badge pop; coin pill pops on gains. | FIXED (7d282e8) |
| 22 | Audio | Only 11 built-in sounds exist in `content/sounds` (jump, land, explosion, oof/ouch, slider, water, swim, falling, footsteps, get up); there is no music and no ambience. Cues are now told apart by pitch; real music/ambience needs uploaded audio (user action). | WONTFIX (needs assets) |
| 23 | Feedback | Found by reading code (main session): toasts sent while the title screen shows were drawn under it and expired (3.2 s) unseen, so the offline earnings message ("Your Starlings earned 💰… while you were away!", sent as the data loads) was never read. Now held until PLAY (newest 4). | FIXED (c287293. Studio, session 2: offline earnings forced by re-firing `PlayerDataService.loaded` with `lastSeen` 1 h ago while the title showed: no toast under the title, "Your Starlings earned 💰27K while you were away!" appeared after PLAY. The real path needs a published place with saved data) |
| 24 | Look | Morning changes, from player height: grass blades (Terrain.Decoration) show; mixed materials and the earth band are there; decor never blocks walking (non-colliding, walked through meadow/desert); map build 25-42 ms. But the whole island sat in a dark navy violet dusk (ClockTime 19.6) and the props were boxes ("le terrain est vraiment moche"). Now a bright cartoon afternoon (ClockTime 15, softer bloom, a bit more saturation) with the dusk kept for comets, round trees, pointed crystals, round volcanoes, warmer rock and sand. Since 2e95c4c (main session) the props are run-time meshes; these Part props are the fallback. | FIXED (9e0d16c) |
| 25 | Perf | Client FPS cannot be measured here: Studio renders at ~15 FPS when its window is not focused, even facing empty sky (heartbeat 60). Client: 3,060 Workspace descendants, 2,107 BaseParts (1,253 decor parts). Server boot: map 25-42 ms; MeshService then builds 39 meshes in 2.2 s (one boot: 7.9 s, Decor 7.2 s) before upgrading the 108 props. | UNVERIFIED (FPS: needs a focused Studio or a real client) |
| 26 | Feedback | Dead moments: the wait before a shower was silent, a shower started with no message, a Starling hatching at home was only a toast. Now the last five seconds tick (higher and higher) and the countdown pops, a shower whistles and toasts "☄️ METEOR SHOWER! n shards are falling!" (seen in Studio), a new Starling chimes with a golden ring, a comet turns the sky to a violet dusk (SkyMood, previewed in Studio). | FIXED (ee5faea) |
| 27 | Shop | REBIRTH opened the shop with the rebirth card cut off. The first fix (local units) did not hold in Studio: CanvasPosition is in screen pixels and is clamped when set; the scroll ran mid-bounce and stayed clamped. Now scrolls after the pop-in; the whole rebirth card shows. | FIXED (5e77451, 387a235) |
| 28 | Anti cheat | Owner's note "Anti cheat": pickups, steals and bumps had no movement check (only the delivery trip was checked), so a client could teleport or speed to shards. Now a server movement envelope (MovementService): untrusted positions cannot pick up, deliver, steal or bump until an honest trip could have got there; nobody is kicked. Studio: a 182-stud teleport onto a shard waited 7.3 s (honest walk 7.5 s), logged once; honest walks, deliveries, both pad flights (0 untrusted in 91-112 samples after the replication-burst fix) and a walk right after a respawn picked up with no warning. Lock console now checks distance and trust. Respawn hole found in review and closed by the main session. | FIXED (1120841, 2ca0a69) |
| 29 | Bump | Escape boost through a harness (`CharacterService.boost` on my character): WalkSpeed 16.9 → 22.8 (×1.35) for 3 s, then back to 16.9. Knockback now also whooshes. The trail and the "💨 Run!" message only come from a real bump. | OK (80fd4a6) / 2-PLAYER |
| 30 | Models | Run-time meshes (2e95c4c): 108/108 props carry `Mesh`, 443 decor MeshParts, no MeshService warning. Trees, crystal clusters, basalt columns, sky pillars, arches (walked straight through the opening), volcano (cone, lava rivers, crater fire and smoke), floating islands: right way up, on the ground, no missing faces seen. | OK |
| 31 | Models | Starling facing: mesh Starlings had their face on +Z (builder contract: -Z) while the pedestal anchors were turned to the back wall, so meshes faced the entrance by accident and the Part fallback always faced the wall. Now meshes and Parts face the entrance (measured: eyes 0.9-1.2 studs towards it; captured with all four rarities), and a carried Starling built like RaidService's looks forward (0.91). | FIXED (24fa5be with the main session) |
| 32 | Models | Shards after a shower: glass shell, neon core, beacon; Rare/Epic satellite, Legendary crown spikes, Mythic and comet core orbit ring, Cosmic twinkles. Carry and deliver work. But the Meadow grass hid the lower half of every shard; they now float above it. | OK / FIXED (4cefdf6) |
| 33 | Models | The 🐾 Index shows Part Starlings while pedestals show meshes: the Index is built before MeshService has generated the meshes. Now the Index rebuilds its Starlings once `Models.Starling` replicates (`StarlingViewport.onMeshesReady`). | FIXED (bcd5ed7; to check in Studio) |
| 34 | Onboarding | Welcome drop seen in Studio: 3 commons fell 32-46 studs outside a new player's base 6 s after joining (plus 1 from the shower). | OK (e7a5e0e) |
| 35 | Progression | Rebirth end to end through the real shop (harness only set last zone + 1M coins): "Rebirth #1! Permanent bonus: +50% income", coins, vault, zones, upgrades and Starlings reset, pedestals emptied, multiplier ×1.5, next rebirth 2M. It was celebrated by a toast only: now double chime, big ring, badge pop (9 sounds, badge 1.5 in Studio). | OK / FIXED (11fd9ef) |
| 36 | Raids | Base lock at the console (6.9 studs): "🔒 BASE LOCKED", shield up. A prompt fired from 28.5 studs never reaches the server (engine refuses it client-side), so the server distance check (RaidRules.withinReach, specs) cannot be exercised here. Steals, raid deliveries, bumps, knockback, the escape trail and "💨 Run!" need a second player. | OK / 2-PLAYER |
