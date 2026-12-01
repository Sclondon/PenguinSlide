# The UI

Carved, painted wood with snow and wool. Each screen takes plain data through functions and gives back signals. None of
them reads the race, the network or the save. **They aren't connected to the game yet.**

- **Pieces:** `tools/build_ui.py` (Blender) makes `textures/ui/atlas_*.png`, `atlas.gd` and `tools/ui.blend`. Rerun it
  when the penguin model or its colours change: the heads, clothes and colours are pictures of it. For more kinds of
  penguin, add their models to `KINDS` in that script, and then to the wardrobe's `set_kinds()`. The atlases must be
  imported **with mipmaps**.
- **Parts:** `kit.gd` (all drawing), `button`, `plate`, `sign`, `number`, `loop`, `row`, `levels`, `stage` (the 3D
  penguin), `steering`, `action_button`, `item_button` and `minimap`. Preload them; there are no class names.
- **Sizes** are in points: an upright phone is 375 wide. `place()` turns points into canvas units.
- **Names and codes** use Patrick Hand (SIL OFL, in `fonts/ui/`), then Godot's own font for Cyrillic and Greek.
  Chinese, Japanese and Korean haven't been tested.

## Using a screen
Add it to a `CanvasLayer`, then call its functions: its parts only exist once it's in the tree. Hide it with `visible`.
- `Kit.snow = false` takes the snow off, for sunny courses. Redraw any screen that's already showing.
- `Kit.insets` (left, top, right, bottom, as parts of the screen) is for notches. In a browser it isn't filled in for you.
- `Kit.phone = 1` uses phone sizes on a wide screen, and 0 uses big-screen sizes. -1 works it out from whether there's
  a touchscreen.
- Every screen has `back` (Escape, the gamepad's B or the back button). **The race never sends it:** its keys and
  gamepad buttons belong to the game. The title sends it too, but there's nothing to go back to.
- When a screen opens, it adds the gamepad's A and B to Godot's `ui_accept` and `ui_cancel`, for the whole game.
- A **look** is `{kind: "ours", colour: 0 to 4, head: "", "hat", "goggles" or "earmuffs", body: "", "scarf", "jumper" or
  "cape"}`. It's in the same order as `looks.gd`, whose ids have to be turned into this and back. `looks.gd` has no kinds yet.

## Screens
| Screen | Give it | It says |
| --- | --- | --- |
| `race` | `show_race(data)`, `map.set_course()`, `map.set_racers()`, `countdown(3, 2, 1, then 0 for GO)`, `finish(place)`, `clear_finish()`, `set_live(bool)`, `set_swapped(bool)`, `let_go()` | `steered(Vector2)`, `action_pressed`, `action_released`, `action_cancelled`, `item_used`, `pause_pressed` |
| `title` | `stage.set_model(node)`, `set_player_name(text)`, `show_grand_prix(bool)` (off) | `play_pressed`, `friends_pressed`, `wardrobe_pressed`, `name_pressed`, `grand_prix_pressed` |
| `wardrobe` | `stage.set_model(node)`, `set_look(look)`, `set_kinds(["ours"])` | `changed(look)`: dress the model to match |
| `course` | `set_course({name, picture, map, best})`, `set_level(1 to 3)` | `stepped(-1 or 1)`, `level_picked(level)`, `play_pressed` |
| `friends` | `set_rooms(null while looking, or [{code, host, look, course, players, max, racing}])`, `set_problem("", "lost", "full" or "gone")` | `quick_pressed`, `make_pressed`, `code_pressed`, `refresh_pressed`, `room_pressed(code)` |
| `keypad` | `open("code" or "name", text)` | `done(text)` |
| `lobby` | `set_room({code, players: [{name, look, host, me, ready, away}], host, open, ready, racing, can_start, course, level})` | `start_pressed`, `ready_changed(bool)`, `open_changed(bool)`, `course_stepped(by)`, `level_picked(level)`, `wardrobe_pressed`; `back` is leaving |
| `pause` | `set_state({alone, grand_prix, swapped})` | `track_pressed`, `restart_pressed`, `leave_pressed`, `swap_changed(bool)`; `back` is carrying on |
| `results` | `set_results({rows: [{name, look, time, me}], alone, host})`, with a time of -1 for not finishing | `again_pressed`, `lobby_pressed`; `back` is going home or leaving |
| `grand_prix` | `set_standings({race, races, rows: [{name, look, me, points, total, was}]})` or `set_podium([{name, look, model}])`, `set_can_go(bool)` | `next_pressed` |
| `dialog` | `ask([piece names])` | `answered(bool)`; `back` means no |

- **Race data** (`show_race`, send any of it): `place`; `lap` with `laps`; `action` ("tuck", "jump", "dive", "trick" or
  "wave") with `held` and `hold_now`; `on_foot`; `item` (a texture or null) with `uses` and `ready` (0 to 1); `link`
  ("", "lost", "back" for reconnecting, or "wait"). Whatever goes "with" something is only read alongside it.
- **Fingers:** the race screen handles them itself, so switch `touch_pad.gd` off when it's used. `steered` gives each way
  from -1 to 1, with down as 1, like `controls.touch_stick`. `action_cancelled` means
  `controls.cancel_action()`. Call `set_live(false)` while paused and `set_live(true)` afterwards.
- **Map** (the top of `minimap.gd` has the details): `{lines, dots, start: {at, way}}`, then racers as `{at, look, me,
  rim}`, first place first. Any units work if both use the same ones. It only shrinks them to fit and moves them, and
  doesn't turn anything or work out crossings. Don't give it lines with no points.
- **Podium:** the caller plays the models' clips. **The trophy is a stand-in** until it has its own design.

## Looking at them and testing
    godot --path . --audio-driver Dummy --position 400,1500 --resolution 480x400 -s res://tests/ui_preview.gd -- --out=<folder> --screens=race,title --sizes=390x844 --back=snow,beach,night
    godot --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/ui_preview.gd -- --show=lobby
    godot --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/ui_test.gd

Use any screen's name with `--show`. Add a number, such as `lobby:1` or `race:4`, for other made-up data.
