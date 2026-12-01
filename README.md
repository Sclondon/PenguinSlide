# Penguin Slide

A downhill penguin racer. Eight penguins belly-slide down an ice chute cut into a mountain,
from the clouds to the sea. Race the computer alone, or race friends online. Godot 4.7,
GDScript, Compatibility renderer (it is played as a web build), Jolt physics.

## The race

- First over the FINISH line wins. You always move forward; you steer, and use one button:
  - **hold on the ice**: tuck (faster, less grip); **let go**: jump
  - **hold in the air**: flip; let go before landing
- Speed comes from riding high on the outside wall of a bend, from close behind a rival, and
  from clean landings (more with flips; a short hop pays little). A flip still turning at the
  landing costs speed. Streaks at the edge of the screen show when you are gaining.
- A fish is a small boost straight away. Snowballs are picked up from the ice, one at a time,
  and thrown down the track: they spin out whoever they hit. Snowmen spin you out too.
- Orange chevrons are boost pads. Ramps give the longest jumps.
- A paddle gets a slow penguin moving again, and a fence you can't see keeps everyone on the
  course. A penguin that is off the course or stuck is put back.
- Once the first racer is home the rest have 40 seconds.

Three courses: **Bunny Hill** (1.6 km, wide and gentle), **Glacier Gulch** (1.5 km,
switchbacks), **Summit Plunge** (1.9 km, steep and narrow). A race takes 60 to 90 seconds.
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
GO, so a slow connection costs nobody time. Fish, snowballs and snowmen live in track
coordinates (metres along, metres across), which every copy works out the same way. The copy
that runs a racer decides what that racer picks up or is hit by and tells the others, so a
thing goes away for everyone or for no one (two racers reaching one thing within the network
delay can both get it). Tucks, flips, speed and a held snowball travel in the state packets.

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
| steer | drag sideways, starting anywhere on the left half | A/D or arrows | left stick |
| tuck, jump, flip | the big button | Space | A |
| throw a snowball | the snowball, only while you hold one | E, F or Ctrl | B or right bumper |
| pause | the pause button | Esc or P | Start |

Putting yourself back on the track is in the pause menu. A finger that slides off the big
button, a pause, or the window losing focus lets go of everything without a jump. Menus work
with a mouse, touch, or the arrows / d-pad and Enter / A. Upright phones get a tall canvas.

## Layout

Everything is built in code; `scenes/main.tscn` is just `scripts/main.gd`, and
`scenes/Penguin.tscn` is the penguin's body and model.

- `scripts/main.gd`: the screens and the loop (title, online, lobby, race, results).
- `scripts/courses.gd`: **the courses as tables**: segments of [length, turn, slope], ramps. Start here to add one.
- `scripts/course.gd`: builds a course from its table: the trough, banks, fences, the mountain, gates, flags, fish, snowballs, pads, snowmen. Answers "where on the track is this point?".
- `scripts/race.gd`: one race: racers, places, countdown, checkpoints, finish, respawns, snowballs, results.
- `scripts/penguin.gd`: the slide physics, the button and the speed rules.
- `scripts/penguin_look.gd`: how a penguin looks, with `scenes/Penguin.tscn`; nothing else touches its meshes, so a new model only changes these two. The physics is driven by `controls.gd` (the player), `ai_brain.gd` (the computer) or reports from another machine.
- `models/penguin/penguin.glb`: the penguin, its clips (`stand`, `slide`, `tuck`, `flip`; looped in
  code; the sliding ones already lay it down) and its six pieces of clothing. Built by
  `tools/build_penguin.py` (`tools/penguin.blend`). Every racer has the same body; the eight skin
  ids (saved and sent online, so never renamed) each pick clothes from `OUTFITS` in
  `penguin_look.gd`. `scenes/retired/` holds the old placeholder: kept, unused, not exported.
- `scripts/net.gd`, `scripts/netsync.gd`: the room connection, and what the copies send each other.
- `scripts/touch_pad.gd`: where the on-screen controls are and the fingers on them; it draws nothing. `scripts/hud.gd`: draws the race display and those controls (plain placeholders). `scripts/menus.gd`: every other screen.
- `scripts/chase_cam.gd`, `scripts/world.gd`, `scripts/sfx.gd`, `scripts/mats.gd`: camera; sky, sea, clouds, icebergs; sound (synthesised, no audio files); materials.
- `scripts/ocean.gd`, `cloud_field.gd`, `iceberg*.gd`, `shaders/`: the prototype's sea, clouds and icebergs, and the ice and snow shaders (one each, shared by every material in `mats.gd`, reading one small noise texture).

## Commands

    G="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"

    "$G" --path .                                                           # play
    # add --audio-driver Dummy to every check
    "$G" --headless --path . -s res://tests/parse_check.gd                   # every script loads
    "$G" --headless --path . -s res://tests/course_check.gd                  # every course builds and never crosses itself
    "$G" --headless --fixed-fps 60 --path . -s res://tests/solo_test.gd -- glacier hard    # a whole race alone (course, level)
    "$G" --headless --fixed-fps 60 --path . -s res://tests/hands_off_test.gd # no steering, stick held left, button mashing
    "$G" --path . -s res://tests/shots.gd -- <out dir> [390x844] [--touch] [course]   # screenshots (needs a window)

Online needs a rooms server. To test without the live one, run the site's route locally (a
checkout of scareathon-v3 with `npm ci` done in `server/`), then the two-copy test:

    node tools/dev_relay.mjs <scareathon-v3>/server 3112
    tools/online_test.sh                                 # a host and a guest, two races, about 2 minutes
    "$G" --path . -- --server=http://127.0.0.1:3112      # or play copies by hand against it

Web build (GitHub Pages would serve `build/`):

    "$G" --headless --path . --export-release "Web" build/index.html
    node tools/serve.mjs 8795        # http://127.0.0.1:8795/ (add ?server=http://127.0.0.1:3112 for a local relay)

A test that hits a script error never quits, so run them with a timeout and read the log.
Other flags: `--touch` (or `?touch`) shows the touch pad, `?name=...` sets the player's name.
If the packets in `netsync.gd`, the courses or the race rules change, bump its `PROTOCOL` (now 2).

## Notes for whoever tunes it

- The feel is in the `@export`s at the top of `penguin.gd`: `drag` sets the top speed a
  slope gives; `tuck_drag` and `tuck_turn` are what a tuck gives and costs; `jump_height`,
  `flip_rate` and `land_tolerance` set how hard a flip is; `land_kick`, `flip_kick`,
  `bank_accel`, `slipstream_accel` and `fish_kick` are what each trick pays. Slipstream
  distances and pickup reach are at the top of `race.gd`, the camera's in `chase_cam.gd`, the
  on-screen controls' sizes in `touch_pad.gd`, the computer racers' levels in `ai_brain.gd`.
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
- The computer racers' finishing gaps vary a lot from race to race: `solo_test`'s 25 s limit
  on the field's spread sometimes fails (2 of 17 runs of Glacier Gulch on normal).

## Not there yet

- No music; sounds are synthesised beeps and hisses.
- The race display, the menus and the watching crowd are placeholders. The three courses look alike, with no shortcuts.
- Online: no rejoining after a page reload (a new page is a new player), no chat, no
  spectator camera for someone who joins mid-race (they wait in the lobby).
- Nothing is sent to the arcade (no scores, no username from the site).
- Balance is tuned against the computer driving, not against people, and no real phone has
  been tried.

The first commit in this repository is the sandbox prototype this was built from (an island
playground with walk/slide/dive, growing snowballs and an ENet lobby).
