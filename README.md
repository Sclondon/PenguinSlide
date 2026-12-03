# Fish & Slips

(Was Penguin Slide. The repo, the folders, the Pages link and the arcade cart keep the old
name. The shown name is set only in `project.godot`. Saves stay in the folder they have
always been in, which is set there too. On the web that folder starts with a small `godot`,
not `Godot`, so it has a setting of its own: without it every web player loses their save.)

A downhill penguin racer. Eight penguins belly-slide down an ice chute cut into a mountain,
from the clouds to the sea. Race the computer alone, or race friends online. Godot 4.7,
GDScript, Compatibility renderer (it is played as a web build), Jolt physics.

## The race

- Racers line up on a flat platform. On GO, run to its edge and jump down onto the slide. A
  jump near the edge, landed cleanly, gives a boost; no jump is a safe drop with none.
- Hold the button during the countdown: how long that press has lasted at GO decides a
  burst of running (0.5 to 1.3 s, best in the middle), nothing (less) or a spin-out (more).
- First over the FINISH line wins. On the slide you always move forward; you steer, brake,
  and use one button:
  - **hold on the ice**: tuck (faster, less grip); **let go**: jump
  - **hold in the air**: a trick, and then the next; let go before landing
  - **press while on your butt**: onto the belly and into a tuck (letting go doesn't jump)
- On gentle ground that can be walked on, a penguin that has slowed down gets up. On foot it
  goes where the stick points, as the camera sees it: a part push walks, a full push runs.
  Tap the button to jump; hold it while running and let go to dive onto the belly. Steep
  ground, or a surface that can't be walked on, puts it on its butt at the same speed, and
  there it stays. It only gets onto its belly by choice (the button, a dive, a running jump
  off the start platform) or by tumbling there, and it lands the way it was in the air.
- Speed comes from riding high on the outside wall of a bend, from close behind a rival, and
  from clean landings (more with tricks; a short hop pays little). Landing in the middle of a
  trick is a tumble. Streaks at the edge of the screen show when you are gaining.
- **Items** come in soap bubbles, in rows across the track. A bubble changes what it holds
  about once a second, and gives what it shows when it is touched. You hold one at a time.
  - **mackerel**: one boost. **Sardines**: three, one at a time.
  - **squid**: drops a slick behind you (only from the ground). **Snowball**: thrown ahead.
  - **pufferfish**: tossed ahead; it puffs up and bursts, and can get whoever threw it.
  - **shrimp**: everyone else shrinks for 4 s. At least 20 s between two in a race.
  - **ice crystal**: you are ice for 6 s: faster and slippier, nothing hurts you, and
    whoever you touch tumbles.
  - Shrimp and crystals come up seldom and briefly, never in the first row, and their bubble
    takes 25 s to come back (5 s for the rest). One set spot on each course, high on a bank,
    always holds a crystal; its bubble has a second ring.
- **Rolling hills** (not on any course yet; only in `waves_test`): the button shows a wave.
  Hold it going down into a dip and let go as you start to climb, and you go a little faster
  with each hill and fly off the tops. Press again in the air to drop sooner onto the next
  downhill side. There letting go doesn't jump and holding doesn't do a trick; a trick
  already under way carries on. Doing nothing always gets you through, and holding the whole
  way is slower than that. A new press in the air does a trick again 6 m past the last hill.
- Snowmen spin you out too. A hit on foot or on your butt is a tumble: it ends on your feet
  if you are slow on ground you can stand on, and on your belly if not.
- After any hit, or a botched trick, you are protected until 2 s after you are back in
  control, and you flash (a dither pattern) for exactly that long. Nothing can hit you, a
  shrimp doesn't shrink you, and slicks and thrown things aren't used up on you. Botching a
  trick meanwhile gives you no extra time. The spin-out from the countdown isn't a hit.
- Orange chevrons are boost pads. Ramps give the longest jumps.
- A paddle gets a slow penguin moving again, and a fence you can't see keeps everyone on the
  course. A penguin that is off the course or stuck is put back.
- Once the first racer is home the rest have 40 seconds.

Three courses: **Bunny Hill** (1.6 km, wide and gentle), **Glacier Gulch** (1.5 km,
switchbacks, and a small flat with a step, put in to try walking), **Summit Plunge** (1.9 km, steep and narrow). A race takes 60 to 90 seconds.
Three levels of rival. Computer racers use the same button and the same rules; they ease off
when well ahead of the players and dig in when behind, more so on easy.

## Online

ONLINE on the title screen: **quick race** (joins an open room or opens one), **make a
room** (a four-letter code to give to friends), **join by code** (an on-screen keypad, so a
phone needs no keyboard), or pick an open room from the list. Up to eight players in a room;
computer penguins fill the grid up to six. The host picks the course, opens the room to
everyone or keeps it code-only, and starts. After the results the host can race again or
take everyone back to the lobby. Friends can join a room at any time; if a race is on they
are in the next one.

How it works: every copy of the game runs its own penguin and tells the others where it is
15 times a second; the others draw it carrying on at its last speed, eased, so it moves
smoothly. The host's copy also runs the computer racers, calls the start and collects the
results, so everyone sees the same table. Race time is each copy's own, counted from its own
GO, so a slow connection costs nobody time. The copy that runs a racer decides what hits
that racer, and tells the others. Who gets a bubble, and when a shrink happens, is up to the
host: a copy says which item its racer saw, the host gives it to whoever asked first, and
until the answer comes it can't be used. `race_items.gd` starts with the whole list of who
decides what. Poses, tricks, cheers, the item held, being small or ice, and the start all
and the protection left travel in the state packets. The host picks everyone's look and sends it with the grid.

The Scareathon server only keeps the room and passes packets along
(`server/routes/penguins.js` and `server/penguins/rooms.js` in scareathon-v3). WebSocket
only, so it is the same in a browser.

- A connection that drops keeps its seat (45 s in a race) and takes it back by itself.
- A player who leaves mid-race: the computer finishes their race for them.
- The host leaves or drops: the next player becomes the host, their copy takes over the
  computer racers, and the race goes on.
- No server: ONLINE says "Couldn't reach the race server." and racing alone still works.

## Controls

| | on screen (touch or mouse) | keyboard | gamepad |
|---|---|---|---|
| steer, walk and run | a stick, centred wherever the thumb lands on the left half | WASD or arrows | left stick |
| brake (sliding) | pull that stick down | S or down | stick back |
| tuck, jump, trick, dive, start | the big button | Space | A |
| use an item | its picture, only while you hold one | E, F or Ctrl | B or right bumper |
| pause | the pause button | Esc or P | Start |

Putting yourself back on the track is in the pause menu. A finger that slides off the big
button, a pause, or the window losing focus lets go of everything without a jump. Menus work
with a mouse, touch, or the arrows / d-pad and Enter / A. Upright phones get a tall canvas.

## Layout

Everything is built in code; `scenes/main.tscn` is just `scripts/main.gd`, and
`scenes/Penguin.tscn` is the penguin's body and model.

- `scripts/main.gd`: the screens and the loop (title, online, lobby, race, results).
- `scripts/courses.gd`: **the courses as tables**: segments of [length, turn, slope], ramps. Start here to add one. Its header lists the rest a course can have: flat stretches on another surface, steps, gaps, and its start platform.
- `scripts/course.gd`: builds a course from its table: the trough, banks, fences, the mountain, gates, flags, where the bubbles are, pads, snowmen. `where()` is the one way to ask which part of the course a place is.
- `scripts/surfaces.gd`: **what each kind of ground is like**: whether it can be walked on, its grip and its look. A course can change them or add its own.
- `scripts/race.gd`: one race: racers, places, countdown, checkpoints, finish, respawns, thrown snowballs, results.
- `scripts/items.gd`: **the items, one row each**: model, icon, uses, and how often bubbles show them. `scripts/race_items.gd`: everything they do in a race. `scenes/item_bubble.tscn`: the bubble.
- `scripts/waves.gd`: **the shape of rolling hills**, one function from plain numbers, for any
  track. What the button does on them is the "Waves" part of `penguin.gd`: holding changes
  only the pull of the hills' own rise and fall, on the ground and in the air, never that of
  the whole slope (or holding would be free speed). Only a flight of 0.2 s or more after a
  new press earns the landing bonus: before that, tiny skips gave half the advantage.
  `hold_now` in `race.gd` is when to hold; the computer racers and the button's glow use it.
- `scripts/bot_names.gd`: the computer racers' names, only ever for show.
- `scripts/looks.gd`: what a penguin can look like, and the short look ids. The wardrobe screen is `scripts/ui/wardrobe.gd`.
- `shaders/flash.gdshader`: the flash. A penguin only wears it while it is protected, so the normal materials have no discard. One program for the body and all the clothes; each penguin has its own amount (an instance uniform). `safe_left` in `penguin.gd` is the only thing that decides who is protected, and `penguin_look.gd` draws from it. Keep it at 3 flashes a second or fewer: `flash_test` measures it.
- `scripts/warmup.gd`: draws everything once behind a plain cover as the game opens, so a browser compiles nothing in a race. What it draws must be in view on an upright phone, or it isn't drawn at all.
- `scripts/penguin.gd`: the slide physics, the button and the speed rules.
- `scripts/penguin_look.gd`: how a penguin looks, with `scenes/Penguin.tscn`; nothing else touches its meshes, so a new model only changes these two and `penguin_anim.gd`, which plays the clips. The physics is driven by `controls.gd` (the player), `ai_brain.gd` (the computer) or reports from another machine.
- `scripts/cloth.gd`: moves the cape, scarf ends and bobble, after the clips have posed the body
  (a `SkeletonModifier3D`). `cloth_pieces.gd` is its table; `course_wind.gd` is the wind, gentle
  and the same on every course for now. Only for show: never sent online. `penguin_look.gd`
  sets it up, feeds it every physics step, and resets it at every teleport and change of
  clothes; `CLOTH_ON` there turns it off everywhere. The skeleton now has more than meshes
  under it, so use `meshes_of()`.
  **Decision (Claude's pick, 2026-12-01): our own Verlet solver**, following GameCommon's
  `bunting`. A cape needs ties across its width, air on its faces and limits on its folds,
  and `SpringBoneSimulator3D` has none of those (going by its documented methods; it wasn't
  tried). `SoftBody3D` was ruled out by the brief, and shader movement can't collide.
- `models/penguin/penguin.glb`: the penguin and its six pieces of clothing, built by
  `tools/build_penguin.py` (`tools/penguin.blend`). When each clip plays:

  | clip | when |
  |---|---|
  | `stand`, `walk`, `run` | on foot, at the speed the feet match; `run` on the spot while the start button is held |
  | `slide`, `slide_left`, `slide_right` | on its belly, mixed by how hard it is turning (the clips do the roll) |
  | `tuck`, `brake` | the button held on its belly; the stick pulled down |
  | `butt_slide`, `butt_air` | on its butt, on the ground and in the air; changing to the belly is drawn as a small hop |
  | `trick_1`, `trick_2`, `trick_3` | the button held in the air, in turn; the clips do the turning over |
  | `tumble` | a hit or a hard bump on foot or on its butt, a blast, an ice racer's touch, or a trick not finished (these last in any pose); blends to `stand` at 0.583 s, or plays to the end |
  | `spin_out`, `spin_out_stand` | a hit on its belly; the start button held too long (the game does the spinning) |
  | `cheer_slide`, `cheer_stand` | a hit on someone, a clean trick, the finish; anything the player does cuts it short |
  | `flip` | not used |

  Looping is set in code, because importing turns it off.
- A look is an id, `l_<colour>_<head>_<body>`, saved and sent online (24 characters at most).
  **The numbers must never change meaning.** Ids from before that still work; `classic`,
  which the server can send, is always neutral. Players choose theirs; the computer racers'
  are random, with unused colours first and no two the same. Every texture has
  mipmaps. They need the wide gaps between the sheet's areas (the same numbers are in all
  three `tools/` scripts), or the feet's coral shows as a thin line down the back. A penguin that is ice wears two shared materials (`penguin_ice.png`,
  `clothes_ice.png`, from `tools/make_penguin_ice.py`) over its own. `tools/build_items.py`
  also makes `ice_skin.png`, which isn't used. `scenes/retired/` holds the first
  placeholder penguin: kept, unused, not exported.
- `scripts/net.gd`, `scripts/netsync.gd`: the room connection, and what the copies send each other.
- `scripts/ui/`: every screen, and how to rebuild its pieces (see its README). `scripts/hud.gd` connects the race screen and `scripts/menus.gd` the rest. `scripts/features.gd` switches on what isn't ready yet. Nobody can choose their name: the site calls `main.set_account_name()`, and until then they're "Guest". `touch_pad.gd` and `wardrobe.gd` are retired.
- `scripts/chase_cam.gd`, `scripts/world.gd`, `scripts/sfx.gd`, `scripts/mats.gd`: camera; sky, sea, clouds, icebergs; sound (synthesised, no audio files); materials.
- `scripts/ocean.gd`, `cloud_field.gd`, `iceberg*.gd`, `shaders/`: the prototype's sea, clouds and icebergs, and the ice and snow shaders (one each, shared by every material in `mats.gd`, reading one small noise texture).

## Commands

    G="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"

    "$G" --path .                                                           # play
    # add --audio-driver Dummy to every check
    "$G" --headless --path . -s res://tests/parse_check.gd                   # every script loads
    "$G" --headless --path . -s res://tests/course_check.gd                  # every course builds and never crosses itself
    "$G" --headless --fixed-fps 60 --path . -s res://tests/solo_test.gd -- glacier hard    # a whole race alone (course, level)
    "$G" --headless --fixed-fps 60 --path . -s res://tests/yard_test.gd      # the controls, on a small map of their own (under a minute)
    "$G" --headless --fixed-fps 60 --path . -s res://tests/items_test.gd     # every item, on the same map, and a host and a guest side by side
    "$G" --headless --fixed-fps 60 --path . -s res://tests/flash_test.gd     # being protected after a hit, and the flash that shows it
    "$G" --headless --fixed-fps 60 --path . -s res://tests/waves_test.gd     # rolling hills: four drivers (add -- numbers, or -- all)
    "$G" --headless --path . -s res://tests/names_test.gd                    # the computer racers' names
    "$G" --headless --path . -s res://tests/looks_test.gd                    # all 80 looks, old and bad ids
    "$G" --headless --fixed-fps 60 --path . -s res://tests/hands_off_test.gd # no steering, stick held left, button mashing
    "$G" --path . -s res://tests/shots.gd -- <out dir> [390x844] [--touch] [course]   # screenshots (needs a window)
    "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/ui_game_test.gd   # a trip through the real screens (needs a window)
    "$G" --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 -s res://tests/ui_test.gd   # every UI screen on its own (needs a window)

Online needs a rooms server. To test without the live one, run the site's route locally (a
checkout of scareathon-v3 with `npm ci` done in `server/`), then the two-copy test:

    node tools/dev_relay.mjs <scareathon-v3>/server 3112
    tools/online_test.sh                                 # a host and a guest, two races, about 4 minutes
    "$G" --path . -- --server=http://127.0.0.1:3112      # or play copies by hand against it

Web build (GitHub Pages would serve `build/`):

    "$G" --headless --path . --export-release "Web" build/index.html
    node tools/serve.mjs 8795        # http://127.0.0.1:8795/ (add ?server=http://127.0.0.1:3112 for a local relay)

A test that hits a script error never quits, so run them with a timeout and read the log.
Other flags: `--touch` (or `?touch`) uses phone sizes on a wide screen.
If the packets in `netsync.gd`, the courses or the race rules change, bump its `PROTOCOL` (5 for version 5, not published yet; the live version 4 is 4).

## The level editor (PC)

`Launch_Level_Editor.bat` (or `"$G" --path . res://level_editor/level_editor.tscn`). It edits the game's own courses,
drawn by the game's own track code, so what it shows is what races. Needs Node (it runs `tools/make_courses.mjs`).

- **Top bar:** the course (open, new, duplicate; a dot means unsaved), save, undo, redo; the piece tools (add a piece
  after, cut in two, join with the next, split into two ways, merge a split back, close the lap with a launch, delete
  the last piece); lines on or off, top view, frame; the red play button test-drives it in the real game.
- **Left:** every piece in lap order, splits with their ways. Click one to select it.
- **Right:** what is selected. A course: name, laps, stage, Listed (the game lists it), Variety (the game's load-time
  reshaping; off on new courses, so they race as drawn). A joint: place, heading, slope, width. A piece: its two
  joints, length, turn, drop, shaping points, cross-section shape, banking, roof and bridge, edges, ground, a set
  piece, hills and items. Sliders take typed numbers past their ends.
- **In the view:** click a piece or joint. On a joint: drag the yellow disc to move it, the teal arrow for height, the
  orange knob to turn, the pink knobs for width (Shift snaps). On a piece: drag its points. Wheel zooms, right drag
  orbits (or Alt + left), middle or Shift + right drag pans.
- **Keys** (all also buttons): Ctrl+Z / Ctrl+Y undo and redo, Ctrl+S save, F frame the selection, Home frame all,
  T top view, Delete removes the last piece, Esc clears the selection, F5 test drive.
- **Saving** writes `tools/courses/<id>.json` and reruns `node tools/make_courses.mjs`, so it lands in
  `data/courses/courses.json`. A file there replaces the planner's (or `more_courses.json`'s) course of the same id;
  move it out to go back. Leaving a course or closing with unsaved changes asks first.
- Gemini's first editor is retired in `level_editor/retired/`. Checks in `level_editor/tests/`: `ops_check.gd` (every
  change through the converter and the track), `roundtrip.gd` (saves every course unchanged; rerun the converter and
  `git diff data/`, then move the files out of `tools/courses/`), `drive_check.gd` (a test drive on autopilot),
  `shot.gd` (a picture).

## The dev page

https://sclondon.github.io/PenguinSlide/dev/ (or `godot --path . -- --dev` on a PC): the dev course or Shiverstone Peak,
with a panel (`scripts/dev/`) for every number in the game. Settings are in `dev_settings.gd`: each slider writes the value
the game itself reads. Nothing in it goes online or touches a player's save, and the game's own export leaves it out. It
uses `build/`'s engine files, checked by fingerprint, and has its own browser database: see `tools/make_dev_page.mjs`. To
update it: `godot --headless --export-pack "Dev" dev/dev.pck && node tools/make_dev_page.mjs`. Check it with
`tests/dev_test.gd` and `tests/race_test.gd`. The new tracks are off in the game (`NEW_TRACKS` in `main.gd`).

## Notes for whoever tunes it

- The feel is in the `@export`s at the top of `penguin.gd`: `drag` sets the top speed a
  slope gives; `tuck_drag` and `tuck_turn` are what a tuck gives and costs; `jump_height`,
  `flip_rate` and `land_tolerance` set how hard a flip is; `land_kick`, `flip_kick`,
  `bank_accel`, `slipstream_accel` and `fish_kick` are what each trick pays. Slipstream
  distances and pickup reach are at the top of `race.gd`, the camera's in `chase_cam.gd`, the
  on-screen controls' sizes in `scripts/ui/`, the computer racers' levels in `ai_brain.gd`.
- Getting up and going down have gaps between them (the "Getting up and down" exports in
  `penguin.gd`), so a penguin can't flicker at the edges. Ground that can be walked on but
  is too steep to get up on always slides (see `_slide`): its full friction used to hold a
  penguin there, able to do neither. `yard_test` checks the whole width of the track for
  such places, so put any new kind of ground in its map.
- On foot the camera follows only the track's direction. The stick is read through the
  camera, so a camera that followed the penguin would feed back into the steering.
- Letting go of a tuck always jumps. Sliding the finger off the button ends it without one.
- A course must not pass within 70 m of itself seen from above: the mountain under the
  higher stretch would bury the lower. `course_check.gd` checks. Put ramps on straights.
- Penguins are on physics layer 2, the world on 1, the unseen fences on 3 (value 4). Only
  penguins collide with fences; the camera and ground rays ignore them.
- Don't add `class_name` and rely on it across scripts: headless runs only know global
  classes the editor has scanned. Scripts `preload` each other instead.
- Compatibility renderer: no depth texture, no screen texture, CPUParticles only.

- A rival close behind is hidden, name and all, when it would cover the screen; nothing level
  with you or ahead ever is. Of names that overlap only the nearest shows. The distances are
  the `hide_*` exports and `tag_size` in `chase_cam.gd`. It is a plain hide, not see-through
  materials, to keep phones quick.
- **`solo_test` does not pass reliably** (Glacier Gulch, normal). Its 25 s limit on the
  field's spread has not been changed. Version 4 failed it at 34.1 s in its first run, the
  worst so far, then met every check in one run after a bug in the item messages was fixed
  (13.0 s; the bug doesn't explain the spread). Twelve more races with a separate script gave
  8.0, 10.2, 10.9, 11.5, 12.3 and 25.3 s with items, and 11.9, 13.9, 15.1, 17.3, 18.1 and
  26.4 s without. Those include estimated times, and six of each is too few to be sure
  whether items matter. Version 3's final code failed a check in 3 of 6 runs (the limit
  twice, at 25.5 and 26.1 s); version 2 went over it in 2 of 17. Everyone finishes.
- The fix: 13 places on the test map (walkable ground at about 13 to 19 degrees) held a
  penguin still on its belly, able neither to slide nor to get up, and one racer spent about
  13 s stuck in a race. `yard_test` found 13 before the fix and none after.

- Computer racers only start a trick when there is time to finish it. Before that, up to
  three in a race botched one off the start platform.

## Not there yet

- The cloth: in a hard turn a small patch of the body can show through the cape; it stretches in
  a spin-out; the scarf cuts into the body, worst on its butt. In the wardrobe, the edge of the
  picture cuts off the cape's hem at some angles on an upright phone.
- The waves: pressing 0.12 s late keeps 35% of good timing's lead at 20 m/s; the test asks for half.
- No music; sounds are synthesised beeps and hisses.
- The race display, the menus and the watching crowd are placeholders. The three courses look alike, with no shortcuts.
- Online: no rejoining after a page reload (a new page is a new player), no chat, no
  spectator camera for someone who joins mid-race (they wait in the lobby).
- Nothing is sent to the arcade (no scores, no username from the site).
- Balance is tuned against the computer driving, not against people, and no real phone has
  been tried.

The first commit in this repository is the sandbox prototype this was built from (an island
playground with walk/slide/dive, growing snowballs and an ENet lobby).
