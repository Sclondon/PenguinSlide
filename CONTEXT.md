# Penguin Slide — Project Context / Handoff

A penguin sliding game inspired by the slide sections in **Super Mario 64** (Cool Cool
Mountain penguin slide / Princess's Secret Slide). This doc is a pick-up-later summary of
the current state, architecture, decisions, and knobs.

- **Engine:** Godot **4.7.2** (stable). Renderer: **GL Compatibility**. Physics: **Jolt**.
- **Main scene:** `res://scenes/Playground.tscn` (set in `project.godot`).
- **Direction:** full 3D, chase camera behind the penguin. Movement is physics-based
  (RigidBody). No external art — everything is primitive meshes + procedural shaders.

## How to run / iterate
- Open in the Godot editor and press **F5** (runs `Playground.tscn`), or run headless via the
  Godot MCP tools (`run_project` / `get_debug_output` / `stop_project`). A clean launch with
  **no errors and no warnings** is the standard smoke test — it catches shader compile
  failures, script parse errors and bad scene references in one shot.
- All movement "feel" values are `@export`s on the penguin — tune live in the Inspector.
- **Controls:** WASD / arrows / left-stick = move (camera-relative); **Space / A** = jump;
  **Ctrl / B** = toggle slide (belly down/up); **Shift / X** = dive; **mouse / right stick** =
  look; **Esc** = release the mouse (click to recapture); **R / Back** = reset to start.
  HUD shows State / Surface / Speed / Grade / Fish.

## File map
```
scenes/
  Playground.tscn   MAIN. Island: snow floor + start mesa, three Track instances, fish,
                    snowballs, ocean, clouds, the Penguin, HUD, lights/sky.
  Penguin.tscn      RigidBody3D + capsule + primitive mesh + Camera + GroundCast + SnowSpray.
  Track.tscn        Reusable half-pipe track (see "Track authoring"). Instance it to add tracks.
  Collectible.tscn  Spinning/bobbing fish pickup.
  Snowball.tscn     Rollable, growable, shatterable snowball.
  SnowBurst.tscn    One-shot snow puff, self-freeing. Spawned when a snowball bursts.
  Slide.tscn        Milestone-1 slide course (procedural). LEGACY — unreferenced, not the
                    main scene. Along with course_builder.gd it is dead content.
scripts/
  penguin.gd        Movement controller (the heart of the game). RigidBody3D.
  camera_follow.gd  Chase camera: mouse/stick look, obstruction avoidance, tamed auto-follow.
  hud.gd            State / Surface / Speed / Grade / Fish readout.
  track.gd          @tool. Half-pipe cross-section generator (on Track.tscn root Path3D).
  collectible.gd    Fish pickup: idle spin/bob, pop on touch, group-based counting.
  snowball.gd       Growth on snow, volume-scaled mass, burst + shatter on fast wall hits.
  ocean.gd          Keeps the wave plane snapped under the camera.
  cloud_field.gd    MultiMesh cloud field: spawn, drift, wrap, reshape.
  snow_burst.gd     Sizes a burst puff to the ball that made it, then frees itself.
  race_manager.gd   Race timing, checkpoint order, ranking. Tracks anything in group "racer".
  race_area.gd      One trigger volume: start, checkpoint or goal (set by `kind`).
  ai_brain.gd       Simple AI racer. Emits INPUT, not motion -- see "Who is driving".
  snow_mound.gd     Smashable snow heap; explodes into small snowballs above a speed.
  iceberg.gd        Builds one faceted iceberg from a jittered polygon at runtime.
  iceberg_field.gd  Scatters bergs around the island; near ones solid, far ones scenery.
  network_manager.gd Autoloaded as `Net`. Host/join/leave + LAN discovery. TRANSPORT SEAM.
  net_brain.gd      Routes a player's input over the network (client -> host).
  arena.gd          Spawns a penguin per player on session start; parks the solo penguin.
  lobby.gd          Host/join UI, built in code. F1 toggles it.
  course_builder.gd LEGACY. Builds the Slide.tscn course procedurally. Dead content.
shaders/
  noise.gdshaderinc SHARED. hash13 / vnoise / fbm / veins / checker_tint. `#include`d by the
                    surface shaders — this works fine in GL Compatibility.
  ice.gdshader      Track ice: mottled base, frost, crack veins, fresnel sheen, sparkle.
  snow.gdshader     Non-ice ground and snowballs: drifts, sparkle, matte. `object_space` bool
                    must be set for anything that MOVES, or world noise swims through it.
  ocean.gdshader    Stylized sea: summed sine waves, toon bands, crest + shore foam.
  cloud.gdshader    Stylized cloud puffs, shaded from the cloud LAYER not the sphere.
  checker.gdshader  World-space triplanar checkerboard. LEGACY — the ice/snow shaders now
                    carry their own faint `checker_strength` gauge instead.
```

## Movement controller — `scripts/penguin.gd` (RigidBody3D)
Physics-based: the body is a real `RigidBody3D` on Jolt with **rotation locked** (no tumbling;
the belly-lean is a visual effect on the mesh). `gravity_scale = 0` — we apply our own gravity
in code for a predictable feel. Control writes `linear_velocity` each `_physics_process`.

**State machine** (`WALK` / `SLIDE` / `AIR`, plus a `_diving` flag):
- **WALK** (grounded, grade <= `walk_max_slope_deg` 32deg): camera-relative movement; "grips"
  by overwriting horizontal velocity each frame → no slope-slipping. Coasts off ledges. Jump here.
- **SLIDE**: **inclined-plane physics** — gravity pulls down the fall line; kinetic friction
  opposes motion as `mu * gravity * cos(slope)`; input steers the heading (authority scales
  with speed → no low-speed spin-out). Momentum carries you up half-pipe walls and back.
- **AIR**: gravity + air steering that only **redirects** existing horizontal momentum (never
  adds speed / touches vertical → you can't fly). Land → WALK or SLIDE.
- **Dive**: a forward lunge (`dive_speed`) into a committed, very-slippery slide.

**Sliding is a TOGGLE, not a consequence.** `Ctrl / B` flips `_slide_mode`; a slide never ends
itself just because you ran out of speed. Ground steeper than `walk_max_slope_deg` forces a
slide regardless, and `walk_slope_margin_deg` (4deg) of hysteresis stops ground hovering at the
limit flip-flopping every frame. While sliding below `push_max_speed` you can **paddle with
your flippers** (`push_accel`, authority fading to zero at that speed, projected onto the
slope), so a slide on the flat isn't a dead end.

**Surface friction is data-driven.** Any collider — or ancestor of one — in the group **`snow`**
uses `snow_friction` / `snow_dive_friction`; everything else is ice (`ice_friction` /
`dive_friction`). Untagged geometry defaults to ice, so the tracks needed no tagging.

**Ground detection:** a downward `RayCast3D` child (`GroundCast`); only floor-like normals
(`n.y > 0.1`) count. Plus an **anti-snag** that restores horizontal momentum if an edge briefly
eats it (unless a real wall is ahead), and **CCD disabled** (it made fast bodies snag on lips).

### Physics model notes (important)
- **Gravity is a plain dial** (default **15**). It sets fall speed / weight only.
- **Jump is height-based:** `jump_height` (m). Launch velocity = `sqrt(2*gravity*jump_height)`,
  so the jump reaches that height **regardless of gravity**. (Historical gotcha: the old fixed
  `jump_force` made huge floaty jumps when gravity was lowered.)
- **Frictions are COEFFICIENTS (mu)**, not raw decel. Slide critical angle = `atan(mu)`: below
  it you coast to rest, above it gravity accelerates you. Friction scales with gravity, so the
  feel stays consistent if you retune gravity.

### Tuning cheat-sheet (all `@export` on Penguin)
| Symptom | Knob |
| --- | --- |
| Jumps too floaty / too much hangtime | raise `gravity` (18-22); jump height won't change |
| Jump too high/low | `jump_height` |
| Ice too slippery / too grippy | `ice_friction` (mu) |
| Snow doesn't slow you enough | raise `snow_friction` (mu) |
| Dive glides too far / not far | `dive_friction` / `snow_dive_friction` |
| Can't get going again from a stop while sliding | `push_accel`, `push_max_speed` |
| Steering too twitchy at speed | `turn_rate`, `steer_ramp_speed` |
| Belly floats / sinks when prone | `prone_drop` |
| Walk↔slide threshold / state flicker | `walk_max_slope_deg`, `walk_slope_margin_deg` |
| Too much / too little snow spray | `spray_min_speed`, `spray_full_speed`, `spray_walk_scale` |

## Camera — `scripts/camera_follow.gd`
On the Camera3D child of the penguin, `top_level = true`. Yaw/pitch from mouse or right stick;
`distance` + `height` fold into a boom length and a resting pitch.

**Two things keep it out of the ground.** The **pivot** is smoothed and the boom hung off it
rigidly — never lerp the camera position itself, or it lags *through* surfaces. And a ray from
the penguin to the boom tip pulls the camera in when terrain is in the way (instantly IN, eased
back OUT via `recover_speed`).

**Auto-follow is deliberately heavily damped**, because chasing the penguin's velocity is a
**feedback loop**: WALK and air-control both derive `move_dir` from the camera basis, so the
camera turning re-defines "forward", which curves your path, which turns the camera further.
`penguin.gd::is_camera_steering()` reports when that's happening and auto-follow simply stands
down (`auto_follow_while_steering` off by default). On top of that there are four independent
brakes — `auto_follow_min_speed` (above walk speed, so walking never triggers it), an angular
deadzone, an ease-in weight, and a hard `auto_follow_max_deg_per_sec` cap. SLIDE steers from
raw `input.x`, not the camera, so it is loop-free and auto-follow runs there.

The camera reaches `is_camera_steering()` through a cached **`Callable`**, not a typed
reference — see Gotchas.

## Track authoring — `scenes/Track.tscn` + `scripts/track.gd`
A **single reusable object**: the root is a `Path3D` (the route — edit its Curve3D directly in
the viewport) carrying `track.gd` (`@tool`), and a child `CSGPolygon3D "Pipe"` extrudes a
half-pipe cross-section along it.
- **Cross-section params** (on the root, live-updating): `track_width`, `track_depth`,
  `wall_steepness` (1 = straight-V, 2 = U, higher = flat bottom / steep walls), `border_width`,
  `base_thickness`, `wall_segments`.
- **Route:** select the instance, edit the Path3D curve points directly. Per-point **Tilt**
  banks that section.
- **Add a track:** instance `Track.tscn` again; everything is on the root.
- **CRITICAL flag:** the `Pipe` CSGPolygon uses **`path_local = true`**. Required because Pipe
  is a child of the Path3D — with `false` the mesh double-transforms and drifts.
- **Authoring curves by hand:** `Curve3D._data` is 9 floats per point —
  `in.xyz, out.xyz, position.xyz`. Zero handles give faceted corners; for smooth track use
  Catmull-Rom handles (`out = (P[i+1] - P[i-1]) / 6`, `in = -out`).

## The Playground island
`Course/Floor` (x -80..80, **y -8..0**, z -40..245) and `Course/Mesa` (plateau top y = 45) are
both in group `snow`. Three `Track.tscn` instances run off the mesa at x = -34 / 0 / +34:
**TrackStraight** (steady grade, speed/friction), **TrackSlalom** (S-curves, per-point tilt
banking), **TrackPlunge** (steep chute into an up-kicker that launches you airborne). 12 fish,
5 snowballs, an ocean at y = -2 and a cloud field at y ~95.

The floor slab is **8 units thick on purpose** — at the old 1 unit, the y = -2 waterline left a
visible gap of daylight underneath the island.

## Collectibles, snowballs, sea and sky
- **Collectibles** (`Collectible.tscn`): Area3D fish, joins group `collectible`, pops and frees
  itself on touch. Bookkeeping is **group-only** — `hud.gd` counts the group (total captured on
  the first `_process` frame, not `_ready`, so every collectible has joined). Dropping more fish
  into any scene needs zero wiring.
- **Snowballs** (`Snowball.tscn`): plain RigidBody3D. Grows **without limit** while rolling over
  group `snow`; mass scales with radius cubed, so it self-limits (a heavy ball can't be pushed —
  but gravity doesn't care, so you can still send a monster down a track). Hitting a wall above
  `burst_speed` spawns a `SnowBurst` puff and **shatters into 2-3 smaller balls** whose combined
  volume is `shatter_volume_keep` of the parent's. The chain terminates by construction at
  `shatter_min_radius`; `burst_grace` stops a shard bursting on its first frame.
- **Ocean** (`ocean.gdshader` + `ocean.gd`): an 800x800 plane snapped under the camera. Waves
  are **vertical-only** summed sines, which is the key trick — since xz is untouched, the
  height field is re-evaluated in the *fragment* stage and the analytic normal there is exactly
  right, so normal quality is independent of tessellation. Shore foam comes from a **2D box SDF**
  against the island footprint (`island_center` / `island_half` must match `Course/Floor`), which
  needs no depth texture. Purely visual — no collision.
- **Clouds** (`cloud.gdshader` + `cloud_field.gd`): one MultiMesh for the whole sky. Clouds drift
  on `wind` and **wrap** inside `field_size`, reshuffling their puffs on wrap so the same
  silhouette never returns. Puffs breathe on two sine terms. Shaded from the cloud **layer's**
  vertical gradient (`cloud_base_y` / `cloud_layer_height`, keep in sync with the field) rather
  than each sphere's own normal — that is what makes a cluster of spheres read as one soft mass.

## Who is driving -- input abstraction (matters for multiplayer)
The penguin does NOT read `Input` directly. `penguin.gd::_poll_input()` returns one frame of
intent (`move`, and the `jump`/`dive`/`slide`/`reset` edges), taken from the `brain` export if
one is set and from the local device otherwise. So the player, the AI and -- later -- a network
peer all drive the SAME controller through the same one-frame struct, which means rivals run
through identical physics and no controller code has to change to add them.

`ai_brain.gd` is deliberately dumb: look ahead along the track Curve3D, work out whether the aim
point is left or right of the current travel direction, push the stick that way. Everything else
-- friction, banking, momentum up the trough walls -- falls out of the existing physics for free.

A brain-driven penguin still carries the shared Camera3D, so `camera_follow.gd` shuts itself down
when its parent has a brain. Without that the last camera to load steals `current` and you watch
the race through a rival -- and it grabs the mouse too.

## Racing
`race_manager.gd` (group "race_manager") discovers its route automatically from RaceArea volumes
in the "race_area" group: one START, checkpoints sorted by their `index`, one GOAL. It tracks
anything in group "racer" -- penguins add themselves -- so adding rivals never means touching it.
Ranking is checkpoints-passed first, distance-to-next-gate breaking ties, finishers always ahead
of runners. Out-of-order checkpoints are ignored rather than penalised, so bouncing back through
a gate you already took cannot corrupt your progress. The Slalom track is wired end to end as the
worked example; duplicate the RaceArea instances onto the other tracks to extend it.

## Multiplayer
**Host-authoritative.** The host simulates every penguin, snowball and mound; clients freeze
their bodies and display replicated state. Any player can host -- the host is simply peer 1 and
plays as well.

The input abstraction is what makes this cheap: a client reads its own device, ships one frame of
intent to the host over RPC, and the host feeds it into that player's penguin. Movement code is
identical for local, AI and remote players.

    client --(input RPC)--> host --(physics)--> host --(state sync)--> clients

- `Net` (autoload) owns the session. `_make_server_peer` / `_make_client_peer` are the ONLY
  transport-specific code -- everything else uses the transport-agnostic high-level API, so
  adding WebSocket/WebRTC later touches just those two functions.
- **ENet cannot work in a web export** (browsers have no raw UDP), and LAN discovery is likewise
  desktop-only. A browser could join over WebSocket but could never host; browser hosting needs
  WebRTC plus a signalling server you deploy.
- `penguin.gd` / `snowball.gd` recompute "am I remote?" every physics step, so joining or leaving
  a session flips behaviour without a reload.
- Players spawn through a MultiplayerSpawner with a custom `spawn_function`, so the controlling
  peer id is baked in at construction -- it decides input routing AND which machine owns the camera.
- Runtime debris (shards, burst puffs) is parented to the node in group `debris_root`, which a
  MultiplayerSpawner watches, or clients would never see it.
- **Testing:** `godot -- --host` and `godot -- --join <ip>` skip the lobby; add `--verbose` for
  session logging. Two headless instances with `--fixed-fps 60` is a solid smoke test. Without
  `--fixed-fps`, headless runs thousands of frames a second and `--quit-after` ends almost instantly.

## Known gotchas / open items
- **UID warnings** when launching outside the editor ("invalid UID ... using text path") are
  benign: the `.uid` sidecars on disk are correct, only `.godot/uid_cache.bin` is stale. They
  clear when the editor reimports. When adding a brand-new scene by hand, just omit the `uid=`
  attribute on references to it.
- **Don't add `class_name` and rely on it in a sibling script.** Global class names only resolve
  once the *editor* has scanned the project, so headless runs fail to parse with "Could not find
  type". `camera_follow.gd` therefore reaches the penguin through a cached `Callable` guarded by
  `has_method`. (Calling an unknown method on a statically-typed var is a *parse* error in
  GDScript 4, not a runtime one — hence the Callable rather than a plain duck-typed call.)
- **Jolt reports contacts one step late.** In `_integrate_forces`, `state.linear_velocity` has
  already absorbed the collision response, so measuring impact speed there reads near zero.
  `snowball.gd` keeps a 3-frame velocity ring buffer recorded in `_physics_process` (which runs
  *before* the step) and takes the maximum.
- **`get_contact_count()` needs contacts enabled.** `snowball.gd` sets both `contact_monitor` and
  `max_contacts_reported` in `_ready`.
- **A scene cannot reference itself** as an `ext_resource`, so `snowball.gd` resolves its shard
  scene at runtime via `scene_file_path` (cached in a `static var`) rather than an exported
  PackedScene.
- **Never touch the scene tree inside `_integrate_forces`** — `snowball.gd` defers its spawn.
- **PathFollow banking twist:** on very steep track descents the cross-section can twist
  (up-vector flip); correct with per-point Tilt or keep grades moderate.
- **Track troughs are gentler than they look.** Steepest wall normal at the rim is n.y 0.71
  (straight) / 0.57 (slalom) / 0.34 (plunge) — relevant to `snowball.gd::wall_normal_max`.
- **GL Compatibility limits:** no depth texture, no volumetric fog, no screen-texture refraction.
  Use `CPUParticles3D`, not GPU. `fog_mode = 1` (depth) works and is what keeps the 175m course
  fog-free while still dissolving the ocean horizon. Both new shaders are `unshaded` to sidestep
  any doubt about custom `light()` functions in Compatibility.
- **Node-typed `@export`s do NOT resolve from hand-written NodePaths in a .tscn.** Writing
  `spawner = NodePath("../PlayerSpawner")` for an `@export var spawner: MultiplayerSpawner`
  silently leaves it null. Export a `NodePath` and `get_node_or_null()` it in `_ready` instead --
  see `arena.gd`. This cost real debugging time; the symptom is a null with no error.
- **In perl one-liners, escape `@` in replacement text.** `@export` is read as an empty array and
  vanishes, silently corrupting a script. Same class of bug as unescaped `
`.
- **Give every `ext_resource` a UNIQUE numeric prefix in its id.** Two entries sharing one (e.g.
  `3_checker` and `3_snow`) survive a hand edit but collide when the editor re-saves: an id gets
  dropped and materials silently rebind to the WRONG shader. This actually happened -- the cloud
  material came back pointing at `checker.gdshader`. If a material suddenly looks wrong after an
  editor save, audit the ext_resource ids first.
- **Ocean horizon is fog, not geometry.** If the sea "fades to grey", it is `fog_depth_end` in the
  Environment, not the plane size. Scaling the Ocean NODE also breaks things -- `ocean.gd`
  snaps to `quad_size`, which must match the MESH size / subdivisions, so grow the PlaneMesh and
  leave the node at unit scale. The camera `far` plane (8000) also has to clear the plane.
- `Slide.tscn` + `course_builder.gd` are dead content, safe to delete.

## Roadmap / not yet built
Finish line + lap timer, the M64 "race the big penguin" mode, sound, real animation (only the
pose-lean exists), main menu / multiple curated courses, drown/respawn on falling in the sea.

## Working preferences
- Iterate **in the existing Playground scene**; don't spin up new scenes or add extra
  scaffolding (finish lines, markers) unless asked.
- Keep movement values as tunable `@export`s; the user tunes feel live in-editor.
