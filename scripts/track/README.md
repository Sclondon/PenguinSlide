# The track core

The new looping courses: laps, split routes, launches, and plain meshes with matching collision. A course is a graph of
*pieces* that meet at *joints*. Once reported, a call here keeps its name and meaning. Any change is listed at the end.

- `track.gd`: the node. `track_data.gd`: one course's data. `track_map.gd`: **nearly every call**. `launch.gd`: the arcs.
  `track_mesh.gd`: meshes and collision.
- Data: `art/courses/courses.json` (the planner's) -> `node tools/make_courses.mjs` -> `data/courses/courses.json`. All
  the reading of shapes, edges, mounds and obstacles is in `tools/course_shape.mjs`. Both print whatever a plan lacks
  ("missing") and whatever doesn't join up ("problems"). Progress is the planner's own timings, sample by sample.
- `piece` is a number into `data.pieces`, `s` is metres along it, `lat` is metres right of its middle (level, not along
  the slope). Every height comes from one function, `_ground()`, plus `step_height()`. An edge is never higher or lower
  than the middle by rule, and the two halves needn't match.

## Calls

    const Track := preload("res://scripts/track/track.gd")
    const TrackMap := preload("res://scripts/track/track_map.gd")     # State, Frame, Place, the event numbers
    const Launch := preload("res://scripts/track/launch.gd")          # Flight, BODY, KEEP_SIDE, MOST_SIDE
    var track := Track.new(); add_child(track); track.build(id); var map := track.map; var data := track.data

Make each racer's `State`, `Frame`, `Flight` and `Place` once and pass them in: the calls fill them in and return them.

| # | Call | Gives |
| --- | --- | --- |
| 1 | `map.start(slot)` -> State, `map.grid_place(slot)` -> Transform3D | Grid place 0 to 7 (the penguin's middle, facing forward) |
| 2 | `map.advance(state, position, velocity, delta)` -> int | Once a physics step. Adds up `GATE LAP SPLIT LAUNCH LANDED MISSED FINISH`. Also sets `state.off`, `missed` and `height` (from the ground to `position`, straight out; a resting penguin is about 0.7). After `FINISH` it keeps following, and counts nothing |
| 3 | `map.where(position, hint = null, velocity = zero, out = null)` -> State | The same search without counting anything. With no hint it looks at the whole course (slower: not every step). `map.fits(piece, s, position, out)` checks a piece received online |
| 4 | `map.progress(state)`, `data.lap_time` | Laps done + 0 to 1 by expected time; below 0 before the line, `data.laps` at the finish, right in flights, held at a gate that was missed. Multiply by `lap_time` for seconds |
| 5 | `map.frame(piece, s, out)` -> Frame | `forward up right bend left_width right_width surface settings walkable`, without cross-slope, mounds or hills |
| 6 | `map.surface_point(piece, s, lat, lift = 0)`, `map.normal(piece, s, lat)`, `map.surface_height(...)`, `map.surface_name(piece, s, lat)`, `map.clearance(state, position)`, `map.roof_height(piece, s)` (INF outside), `map.limits(piece, s)` (left, right), `map.is_off(piece, s, lat, height)` | With everything. `lift` is straight up |
| | `map.gravity_side(piece, s, lat)` (m/s2, + right), `map.best_line(piece, s)`, `map.obstacles_ahead(piece, s, route, reach, found)` | `found` (an `Array[Vector3]`) gets [number in `data.blocks`, metres ahead, lat] |
| 7 | `map.ahead(piece, s, route, metres, out)` | Fills in out's `piece`, `s`, `index`; metres may be below 0. A launch is a piece: its length is the level distance, and `surface_point` on it is on the arc. `out` may be the state you read from |
| | `map.gap(a, b, reach = 80)` | Metres b is ahead of a (below 0: behind), or INF: too far, or on different ways. No route needed: it finds the way to b. It works across a shared floor |
| 8 | `map.next_split(state, reach)`, `map.next_launch(state, reach)` -> Vector2 | [number, metres], or [-1, 0]. `data.splits[n]["ways"]` has `id risk pieces seconds metres width surfaces`; `data.launches[n]` has its numbers |
| | `map.next_step_up(state, reach)`, `map.platform_gap(state)` | Metres, or -1; metres to the edge of the start platform, or -INF |
| 9 | `map.wave_at(piece, s, past = 0)` -> bool, `map.wave_shape(piece, s)`, `map.wave_dip(piece, s)` | From `scripts/waves.gd`. `past` carries on over a join. To look ahead, use `ahead()`, then `wave_shape(out.piece, out.s)` |
| 10 | (collision) | Layer 1: one body a surface, `Edges`, `Roof`, and one for each obstacle (also has `kind` metadata). Layer 3 (value 4): `Fences`, `SlipGate`. All have `surface` metadata with their full settings |
| 11 | `map.flight(launch, side, time, out)` -> Flight | `position` (the penguin's middle), `velocity`, `up`, `landed`. It depends only on its inputs |
| 12 | `map.safe_place(state, further = false, out = null)` -> Place | `transform standing speed`, **and moves `state` there**, with laps and gates unchanged. `further` is for the second reset in 8 s: the last gate. In a flight (`state.launch >= 0`) it's back before the launch, so there's no `was_flying` |
| 14 | `track.set_slip_open(open)` | The slip road's fence. The race decides when |
| 15 | `Track.courses()`, `Track.first_course()`, `track.bounds()`, `data.fingerprint`, `data.id`, `data.name`, `data.laps` | See "Course list" |

| 13 | `track.bubbles`, `track.pads` | Bubbles: `[{id, piece, s, lat, pos, set, wait, order, round, phase}]`, the fields race_items.gd uses plus `id` (its place in the list) and `piece`. `set` is an id from items.gd, or "". A `wait` of 0 means the usual wait. Pads: `[{id, piece, s, lat, pos}]`, drawn by the track, never on hills. Every copy makes the same ones |
| | `track.sections()` | Dev course only: `[{number, name, piece, s, lat, transform, speed, steady, features}]`. `steady` is what a tucked slide settles at there (m/s, from the planner's sums; 0: not a slide). Numbers can repeat: 3, 5 and 8 each have two |
| | `track.lines(kind)` | For a tool to draw, worked out only when asked for: `centre`, `best`, `flights`, `gates` -> `[{id, points}]`; `edges` -> `[{id, kind, points}]` |
| | `map.behind_gate(state)` | Still behind the slip road's fence, or too near it. After closing it, call `safe_place()` for anyone it's true for: it puts them just before the lap line, so they still cross it |

| 16 | `map.mini_point(state)`, `track.mini_lines()`, `data.mini` | `mini_point` is in pixels from the top left, always exactly on the line, in flights too. `mini_lines()` is `[{piece, points}]`, lowest first, with real gaps where one line passes under another: call it once and keep the result. `data.mini` has `width height line edge launches [[x, y]] lap [x, y, dx, dy]`. `tools/course_mini.mjs` makes these with the planner's recipe |

**Small jumps:** `map.next_jump(state)` -> Vector2 [number in `data.jumps`, metres to its edge], or [-1, 0] (also if you'd go
round its side). Just past an edge the metres are below 0. A plan can place them (`jumps` on a piece); where it has none,
`tools/course_jumps.mjs` picks up to three. On the new tracks, `penguin.gd` only jumps for a let-go from `jump_early`
before an edge to `jump_late` after it.

To load the dev course, call `track.build("dev_track")`: it has its own file, and is never in a list.

**A launch:** `advance()` returns `LAUNCH` and sets `state.launch`, `flight_time` and `side` (limited to `KEEP_SIDE`). From
then on it ignores the position and counts `flight_time` up by itself, so touching the pad again does nothing. Each step,
put the racer where `flight(state.launch, state.side, state.flight_time, out)` says. To steer, move `state.side`
(`advance()` limits it to `MOST_SIDE`). On `LANDED`, `state.launch` is already -1, so keep its number from the step before,
and call `flight()` with a time past its end (99 will do) to get the landing's place and speed. The 0.15 s blend, tricks and
no-pushing are `penguin.gd`'s. Online copies only need the launch, time and side.

**Splits:** `state.split` is the split whose ways haven't come apart yet, or -1. `SPLIT` is reported once, past the wedge or
outcrop. `state.route[n]` is the way taken (-1: not yet). Set it beforehand to say which way to look ahead. -1 means the
usual way, and it's cleared after the rejoin. On a shared floor each point belongs to one way, split by the line down the
middle. `state.apron` is the shared floor's number, the same on both ways, or -1.

**Gates:** at each joint on the lap, and on each piece, across everything inside `limits()`. Being off the course, or moving
more than 10 m in one step, passes none. Gates where racers can still change ways are moved to after the wedge. Going
back never un-passes a gate or takes off a lap. `MISSED` means a racer is 0.3 s past a gate they haven't passed. The race
decides when to put them back.

## What each thing in `course.gd` becomes

| Today | Now |
| --- | --- |
| `index`, `s`, `lat`, `height`, `cp` in race.gd's rows | one `State` a racer |
| `locate`, `coords`, `where` | `advance()` for racers, `where()` for anything else |
| `tangents[i]`, `ups[i]`, `curvature[i]`, `forward_at`, `walkable`, `half_width` | `frame()` |
| `height - profile() - 0.7` (`ground_clear`) | `state.height - Launch.BODY` |
| `surface_point`, `normal_at`, `grid_transform` | `surface_point`, `normal`, `grid_place` |
| `platform_edge - s` | `platform_gap(state)` |
| `step_up_ahead`, `waves_at(s, past)`, `wave_shape(s)` | `next_step_up(state, reach)`, `wave_at(piece, s, past)`, `wave_shape(piece, s)` |
| `s + metres`, `s_a - s_b` | `ahead()`, `gap()` |
| `checkpoints`, `finish_s`, `start_s`, `race_length` | what `advance()` returns, and `progress()` |
| `SEA_LEVEL`, the `lost` rule | `track.sea_level`, `state.off` |
| respawn's sums | `safe_place()` |
| `centers` (world.gd) | `track.bounds()` |
| `snowmen`, `take`, `items` | Gone: there are no snowmen on the new courses |
| `is_flat`, `flatness`, `edge_height`, `profile`, `ramps` | No single number now: use `normal()`, `limits()` and `surface_height()` |
| `terrain_height`, decor, arches | None: plain stages don't have them |

`tests/track_test.gd` has a short example (`_penguin()`): a real penguin doing laps with these calls. The small class `Hills`
in it stands in for a course in `penguin.gd`'s three calls about hills.

## Course list

`Track.courses()` has every course whose data converted with no problems and that is `playable` (all eight of the
game's are; the level editor calls it Listed). Being listed says nothing about having been
tested. Any course can be loaded by id.

**Shiverstone Peak:** `waves_1` has 23.7 m of straight run-out, under the planner's 25 m. With simple bodies at the
fastest speed they can tuck to (34.2 m/s, air slowdown 0), they came down at most 7.5 m into it, and never past the hills
at 0.05 or 0.1. Dashes, boosts, ice and good wave timing haven't been tested yet. `TrackData.list()` has every
course, with `playable` and `ready`. Any course can be loaded by id for tests.

## Checks

    node tests/make_small_course.mjs && node tools/make_courses.mjs tests/small_course.json tests/small_course_data.json
    godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/track_test.gd -- small penguin

The small course isn't in the game. After the `--`, use any of: `small`, `all`, a course id, `map` (no rolling bodies), or
`penguin`.
The `.json` data needs no export filter: an "all resources" pack includes it, and it loads from there (checked 2026-12-01
with the game's own preset, in a throwaway copy).

The dev course: `node tools/make_dev_track.mjs && node tools/make_courses.mjs tests/dev_track_plan.json data/courses/dev_track.json`.

## Changes to calls since they were reported

- No call has been renamed or removed. New: `track.bubbles`, `track.pads`, `track.sections()`, `track.lines()`,
  `track.triangles()`, `track.mini_lines()`, `map.behind_gate()`, `map.mini_point()`.
- `Track.courses()` now only returns courses that are ready. At first it returned every course, with a `ready` field.
  Since 2026-12-03 also only `playable` ones (all of the game's already were).
- `safe_place()` puts anyone shut in behind the closed slip road just before the lap line.

## Added for the level editor (2026-12-03)

Every existing course gives the same data and the same features as before (the converter's output is byte-identical,
and the features matched on all eight courses).

- `stage` on a course: which stage's look, sky and scenery it wears (`data.stage`, default its own id). Before, the
  look was picked by course id, so a new course had none.
- `set_piece` on a piece: `loop`, `shortcut`, `ramp`, `rail_left`, `rail_right`, `belt` or `ring`
  (`TrackFeatures.KINDS`) puts that set piece there by hand; a piece with one is skipped by the automatic picks.
- `variety: false` on a course turns off `_diversify_course()`, the load-time reshaping, so it races exactly as drawn.
  The game's courses leave it on; the editor's new courses start with it off.
- `tools/make_courses.mjs` with no arguments also reads `tools/courses/*.json` (the editor's saves), each replacing the
  course of its id; and a lap with no launch is ridden with `ride()` (`rideLap` crashed on one).
- `main.gd` takes `-- --drive=<data file> --course=<id>`: straight into a race on that course alone, for the test drive.

### Decision: the editor edits the game's own course format, through the game's own builder

What: the level editor reads and writes the planner's course format (joints, pieces, splits, lap) and shows each course
by running the real converter and `Track.build()`, the same code the race uses. Why: the user said Gemini's editor "has
got the gist right" but its generated terrain was unwanted; a course made in an editor with its own format and builder
never reached the game, and could look different from how it raced. Best practice: an editor shares the runtime's data
and code (one source of truth, what you see is what races), as Godot's own scene editor does. Alternatives: keep
Gemini's format and write an exporter (two builders to keep in step); hand edit `data/courses/courses.json` (it is the
converter's sampled output, not a source). Cost: a rebuild takes about 1.2 s, so drags show the editor's own lines and
the track rebuilds when a drag ends; it needs Node. Claude's call (the default in the brief), 2026-12-03.
