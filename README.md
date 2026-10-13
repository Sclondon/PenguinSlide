# Penguin Slide

A downhill penguin racer. Eight penguins belly-slide down an ice chute cut into a mountain,
from the clouds to the sea. Race the computer alone, or race friends online. Godot 4.7,
GDScript, Compatibility renderer (it is played as a web build), Jolt physics.

## The race

- Slide down the trough; the first over the FINISH line wins. Three checkpoints on the way.
- The penguin paddles by itself, so the only thing you must do is steer. Walls bank you
  round the bends; a fence you can't see keeps you on the course.
- Fish float in rows. You can hold three. Spend one on a **boost**, or on a **snowball**
  that runs down the track ahead of you and spins out whoever it hits.
- Orange chevrons are boost pads. Ramps throw you into the air. Snowmen spin you out.
- Once the first racer is home the rest have 40 seconds. Whoever is still out did not finish.

Three courses: **Bunny Hill** (1.1 km, wide and gentle), **Glacier Gulch** (1.5 km,
switchbacks), **Summit Plunge** (1.9 km, steep and narrow). Three levels of rival: easy,
normal, hard. Computer racers ease off when they are well ahead of the players and dig in
when behind, more so on easy.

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
GO, so a slow connection costs nobody time. Fish, snowmen and snowballs live in track
coordinates (metres along, metres across), which every copy works out the same way, so only
"a snowball was thrown" has to be sent.

The Scareathon server only keeps the room and passes packets along
(`server/routes/penguins.js` and `server/penguins/rooms.js` in scareathon-v3). WebSocket
only, so it is the same in a browser.

- A connection that drops keeps its seat (45 s in a race) and takes it back by itself.
- A player who leaves mid-race: the computer finishes their race for them.
- The host leaves or drops: the next player becomes the host, their copy takes over the
  computer racers, and the race goes on.
- No server: ONLINE says "Couldn't reach the race server." and racing alone still works.

## Controls

| | keyboard | gamepad | touch |
|---|---|---|---|
| steer | A/D or arrows | left stick | drag on the left half |
| brake | S or down | stick back | pull the drag down |
| jump | Space | A | JUMP |
| boost (a fish) | Shift or Enter | X or right trigger | BOOST |
| snowball (a fish) | E, F or Ctrl | B or right bumper | THROW |
| back on track | R | Back | |
| pause / menu | Esc or P | Start | the pause button |
| look sideways | | right stick | |

Menus work with a mouse, touch, or the arrows / d-pad and Enter / A. Upright phones get a
tall canvas so text stays readable; the touch pad appears at the first touch.

## Layout

Everything is built in code; `scenes/main.tscn` is just `scripts/main.gd`, and
`scenes/Penguin.tscn` is the penguin's body and mesh.

- `scripts/main.gd`: the screens and the loop (title, online, lobby, race, results).
- `scripts/courses.gd`: **the courses as tables**: segments of [length, turn, slope], ramps. Start here to add one.
- `scripts/course.gd`: builds a course from its table: the trough, banks, fences, the mountain, gates, flags, fish, pads, snowmen. Answers "where on the track is this point?".
- `scripts/race.gd`: one race: racers, places, countdown, checkpoints, finish, respawns, snowballs, results.
- `scripts/penguin.gd`: the slide physics and the penguin's looks. Driven by `controls.gd` (the player), `ai_brain.gd` (the computer) or reports from another machine.
- `scripts/net.gd`, `scripts/netsync.gd`: the room connection, and what the copies send each other.
- `scripts/hud.gd`: place, clock, minimap, fish, and the touch pad. `scripts/menus.gd`: every other screen.
- `scripts/chase_cam.gd`, `scripts/world.gd`, `scripts/sfx.gd`, `scripts/mats.gd`: camera; sky, sea, clouds, icebergs; sound (synthesised, no audio files); materials.
- `scripts/ocean.gd`, `cloud_field.gd`, `iceberg*.gd`, `shaders/`: the prototype's sea, clouds, icebergs and ice/snow shaders, unchanged.

## Commands

    G="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"

    "$G" --path .                                                           # play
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
If the packets in `netsync.gd` change, bump its `PROTOCOL`.

## Notes for whoever tunes it

- The feel is in the `@export`s at the top of `penguin.gd`: `gravity`, `ice_friction` (a
  coefficient: slide deceleration is mu * g * cos slope), `drag` (sets the top speed a slope
  gives), `turn_rate`, `steer_limit_deg` (how far the stick can point you off the track's
  direction; it is why holding the stick over never turns you round), boost and jump.
- A course must not pass within 70 m of itself seen from above: the mountain under the
  higher stretch would bury the lower. `course_check.gd` checks. Put ramps on straights.
- Penguins are on physics layer 2, the world on 1, the unseen fences on 3 (value 4). Only
  penguins collide with fences; the camera and ground rays ignore them.
- Don't add `class_name` and rely on it across scripts: headless runs only know global
  classes the editor has scanned. Scripts `preload` each other instead.
- Compatibility renderer: no depth texture, no screen texture, CPUParticles only.

## Not there yet

- No music; sounds are synthesised beeps and hisses.
- The penguin has poses, not animation.
- Online: no rejoining after a page reload (a new page is a new player), no chat, no
  spectator camera for someone who joins mid-race (they wait in the lobby).
- Nothing is sent to the arcade (no scores, no username from the site).
- Balance is tuned against the computer driving, not against people.

The first commit in this repository is the sandbox prototype this was built from (an island
playground with walk/slide/dive, growing snowballs and an ENet lobby).
