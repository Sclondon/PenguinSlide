# The UI

Carved, painted wood with snow and wool. Each screen takes plain data through functions and gives back signals. None of
them reads the race, the network or the save. `scripts/hud.gd` (the race) and `scripts/menus.gd` (the rest) connect them
to the game, and `scripts/ui_link.gd` turns looks and courses into their data.

**Not used yet:** other kinds of penguin, the Grand Prix, jelly marks, held items (`controls.gd` still reads the "throw"
key itself, so don't use `item_key()` until it stops), tap to hold, ready in the lobby (the server doesn't keep it), and
pictures on the course screen, which shows the route large instead. `scripts/features.gd` has the switches.

- **Pieces:** `tools/build_ui.py` (Blender) makes `textures/ui/atlas_*.png`, `wardrobe_tall.png` and `wardrobe_wide.png`
  (the hut), `atlas.gd` and `tools/ui.blend`. **Rerun it all when a penguin's model, clips, colours or clothes change:**
  the heads, clothes, paint colours, penguin symbols and painted shadows come from them. It never draws its own penguins.

      blender -b --factory-startup --python tools/build_ui.py -- --penguin=<penguin.glb> --colours=<its pictures' folder> --kinds=<folder>

  Each option can be left out, and then it uses `models/penguin/`. `--kinds` has `penguin_<kind>.glb` and the pictures
  that go with it (`penguin_<kind>.png`, `penguin_<kind>_blue_1.png`...). **Any kind whose model is missing is left out
  of the atlas, and its head shows as ours.** `--only=<names>` redraws just those pieces (`scene_tall` and
  `scene_wide` are the hut) and doesn't save the .blend. `RETIRED` lists pieces that are kept in the script but not used.
  All four pictures are imported **with mipmaps**. The race's pieces go on the first atlas, to save draw calls.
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
  "cape"}`. The kinds are "ours", "emperor",
  "magellanic", "macaroni" and "chinstrap". The order matches `looks.gd`, whose ids have to be turned into this and back.

## Screens
| Screen | Give it | It says |
| --- | --- | --- |
| `race` | `show_race(data)`, `map.set_course()`, `map.set_racers()`, `countdown(3, 2, 1, then 0 for GO)`, `finish(place)`, `clear_finish()`, `set_live(bool)`, `set_swapped(bool)`, `let_go()`, `item_key(down)`, `set_tap_to_hold(bool)` | `steered(Vector2)`, `action_pressed`, `action_released`, `action_cancelled`, `item_used`, `item_hold_started`, `item_hold_ended`, `pause_pressed` |
| `title` | `stage.set_model(node)`, `set_player_name(the account's name, or "" for Guest)`, `show_grand_prix(bool)` (off) | `play_pressed`, `friends_pressed`, `wardrobe_pressed`, `grand_prix_pressed` |
| `wardrobe` | `stage.set_model(node)`, `set_look(look)`, `set_kinds(["ours"])` | `changed(look)`: dress the model to match, or give the stage a new one if the kind changed |
| `course` | `set_course({name, picture (leave it out for a large map), map, best})`, `set_level(1 to 3)` | `stepped(-1 or 1)`, `level_picked(level)`, `play_pressed` |
| `friends` | `set_rooms(null while looking, or [{code, host, look, course, players, max, racing}])`, `set_problem("", "lost", "full" or "gone")` | `quick_pressed`, `make_pressed`, `code_pressed`, `refresh_pressed`, `room_pressed(code)` |
| `keypad` | `open(text)`, for room codes only | `done(code)` |
| `lobby` | `set_room({code, players: [{name, look, host, me, ready, away}], host, open, ready, racing, can_start, course, level})` | `start_pressed`, `ready_changed(bool)`, `open_changed(bool)`, `course_stepped(by)`, `level_picked(level)`, `wardrobe_pressed`; `back` is leaving |
| `pause` | `set_state({alone, grand_prix, swapped})` | `track_pressed`, `restart_pressed`, `leave_pressed`, `swap_changed(bool)`; `back` is carrying on |
| `results` | `set_results({rows: [{name, look, time, me}], alone, host})`, with a time of -1 for not finishing | `again_pressed`, `next_pressed`, `lobby_pressed`; `back` is going home or leaving |
| `grand_prix` | `set_standings({race, races, rows: [{name, look, me, points, total, was}]})` or `set_podium([{name, look, model}])`, `set_can_go(bool)` | `next_pressed` |
| `dialog` | `ask([piece names])` | `answered(bool)`; `back` means no |

- **Names:** nothing in the UI can change a player's name.
- **Race data** (`show_race`, send any of it): `place` (1 to 8); `lap` with `laps`; `action` ("tuck", "jump", "dive" or
  "trick", and anything else shows tuck) with `held`; `on_foot`; `can_throw_ahead`; `link` ("", "lost", "back" for
  reconnecting, or "wait"); and `item` with the things below. **Whatever goes with something is only read alongside it,
  and goes back to normal if it's left out.** On the waves, send "tuck" the whole time.
- **Items:** `item` is any icon, or its file, or null or "" for none. If the file is missing, the board is bare but still
  works. `count` is a number to show (0 shows none), and `ready` is 0 to 1.
  - **Sardines:** `count` is the dashes left.
  - **Jellies:** before they're out, send the right icon with no `count`. After, send the single jelly with `out: true` and
    `count`. Each tap is one `item_used`. `can_throw_ahead` only adds a mark to the steering. The game checks the push.
  - **The shark, or anything held:** send `hold: true`. While riding, send `riding: true` and `ride_left` (1 down to 0) too,
    every frame. It gives one `item_hold_started`, then one `item_hold_ended`, whatever ends it: a lift, a lost
    touch, pausing, losing focus, the screen changing, the ride or the item. `riding: true` switches off the steering and
    the action button, and lets go of them. Afterwards, a thumb still resting on the steering side steers again from no push.
  - **Keys and gamepads:** call `item_key(true)` when the item's key or button goes down, and `item_key(false)` when it
    comes up, for every item. Use its signals, and **don't also read the "throw" action, or items will be used twice.**
  - `set_tap_to_hold(true)`: one tap starts a held item and the next stops it. It's off, and has no setting yet.
- **Places** are 1st to 8th, gilded for the first three, with `Kit.place()`. Laps, points and counts are plain numbers.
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
