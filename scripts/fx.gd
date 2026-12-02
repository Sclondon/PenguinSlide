extends Node3D
## Every effect in a race, made of two things: shimmering dust (fx_dust.gdshader) and small 3D
## cloud puffs (cloud_puffs.gd, from GameCommon). Only for looks: nothing here changes a race,
## and nothing is sent online.
##
##   setup(spike)                     once, while the game loads: makes everything there will ever
##                                    be (`spike` is the pufferfish's puff_spike mesh)
##   set_light(colour)                each course's light, one colour, for the dust
##   tune(id, value)                  how much, how big and how bright, for each look (see TUNE)
##   warm(at) / clear()               behind the loading screen / between races
##   burst(id, at, way, mine, ...)    once
##   spray(owner, id, at, way, ...)   every frame it should be on; it stops when the calls do
##   step(at, up, ...)                a foot comes down
##   ring(id, at, up, mine, ground)   dust spreading along the track; `ground` bends it to it
##   streaks(power, at, way)          every frame, for the player's racer only
##   dizzy(owner, at, mine)           every frame, with `at` just above the head
##
## `mine` is the player's own racer, or something that hit it: those never give way to others'.
## Everyone else's get smaller and fewer with distance, then stop.
##
## All the dust is one MultiMesh, so one draw. An instance is a pinch of SPECKS specks let go
## together. It's written once, and the shader works out the rest from its age. The puffs work the
## same way. A spray's dust and puffs lie along the way its racer came (class Trail), so they
## follow bends, dips and crests.

const DUST_SHADER := preload("res://shaders/fx_dust.gdshader")
const PUFF_SHADER := preload("res://shaders/fx_puff.gdshader")
const Puffs := preload("res://scripts/cloud_puffs.gd")
const StarbitFx := preload("res://scripts/starbit_fx.gd")

## Specks in a pinch.
const SPECKS := 80
## The pool: [slots, pinches in each]. 132 + 30 + 48 + 80 + 48 + 18 = 356 pinches, 28480 specks, with
## every amount at 1. Above that, there are up to MOST_AMOUNT times as many.
const POOL := {
	"my_spray": [3, 44],		# the ground's, a boost's or ice's, and one changing over
	"their_spray": [3, 10],		# the nearest three rivals
	"ball_spray": [8, 6],		# snowballs: they never take a racer's
	"burst": [10, 8],
	"ring": [3, 16],
	"streaks": [1, 18],
}
## All the puffs there can be at an amount of 1, and how many are only for the player's effects.
## The player's trail alone needs the most: see FX.md for how these were worked out.
const PUFFS := 640
const MY_PUFFS := 390
const PUFF_LIFE := 0.75
## setup() makes room for this many times the usual amount, so nothing's made in a race.
const MOST_AMOUNT := 3.0
## What tune() can change, and the most it can be. 1 is as made, and 0 is none.
const TUNE := {
	"dust_amount": MOST_AMOUNT, "dust_size": 4.0, "dust_bright": 4.0,
	"puff_amount": MOST_AMOUNT, "puff_size": 4.0, "puff_bright": 4.0,
}
## A trail's points, and how far apart they are (m). fx_path.gdshaderinc has the same numbers.
const TRAILS := 14
const POINTS := 12
const GAP := 0.6
## How fast a trail slips back from its racer at a standstill, and at 35 m/s (m/s). The camera
## sees about 2 m of ground behind the feet, so faster than this hides it.
const SLIP := [1.5, 3.6]
## How big a snowball starts and how big it gets: its radius (m).
const BALL := [0.55, 1.6]
const HALOS := 3
## Pufferfish that can burst at once, and the spikes each throws (a mesh, not dust).
const SPIKE_SETS := 2
const SPIKES := 6
## A flying spike's shape, stretched so it looks like a spike from any side. Y is its length.
const SPIKE_SHAPE := Vector3(0.85, 2.4, 0.85)
## A ring with less room than this before the edge of the track isn't drawn (m).
const LEAST_RING := 0.7
## Others' effects are whole this near the camera, and gone from this far (metres).
const NEAR := 10.0
const FAR := 30.0
## A rival this much nearer takes a farther one's spray.
const CLOSER := 4.0
## Sprays, streaks and dizzy puffs carry on this long after a call (s). The game may call once a
## physics step, and a 120 Hz screen draws two frames in that time.
const GRACE := 0.04
## Floats in an instance: 12 for the transform, 4 for the colour, 4 of its own.
const STRIDE := 20
## The sizes of the shader's lists.
const MOST_DUSTS := 40
const MOST_KINDS := 10

## What each ground throws up. "dust" is how much (a share), "colours" the dust's (each pinch
## has one), "glint" and "fall" multiply the effect's own (a fall below 0 rises), and "glow" is
## how far the dust ignores the course's light. "puffs" is how many puffs (a share), and "puff"
## their colour.
const KINDS := {
	"ice": {"dust": 1.0, "colours": [Color(0.95, 0.99, 1.0), Color(0.76, 0.94, 1.0), Color(0.56, 0.86, 1.0)], "glint": 1.25, "fall": 0.9, "glow": 0.35,
			"puffs": 1.15, "puff": Color(0.84, 0.95, 1.0)},
	"snow": {"dust": 1.0, "colours": [Color(0.96, 0.99, 1.0), Color(0.86, 0.94, 1.0), Color(0.70, 0.86, 1.0)], "glint": 0.9, "fall": 0.85, "glow": 0.3,
			"puffs": 1.35, "puff": Color(0.96, 0.98, 1.0)},
	"water": {"dust": 1.25, "colours": [Color(0.20, 0.72, 0.98), Color(0.58, 0.94, 1.0), Color(0.92, 0.99, 1.0)], "glint": 1.2, "fall": 2.4, "glow": 0.4,
			"puffs": 1.25, "puff": Color(0.46, 0.88, 1.0)},
	"sand": {"dust": 1.0, "colours": [Color(0.82, 0.62, 0.34), Color(0.64, 0.44, 0.22), Color(0.98, 0.88, 0.64)], "glint": 0.14, "fall": 1.65, "glow": 0.5,
			"puffs": 1.30, "puff": Color(0.88, 0.68, 0.40)},
	"wood": {"dust": 0.95, "colours": [Color(0.84, 0.66, 0.42), Color(0.58, 0.40, 0.24), Color(0.96, 0.88, 0.72)], "glint": 0.22, "fall": 1.2, "glow": 0.35,
			"puffs": 1.15, "puff": Color(0.78, 0.62, 0.44)},
	"light": {"dust": 1.1, "colours": [Color(0.32, 1.0, 0.76), Color(0.18, 0.84, 0.96), Color(0.68, 0.46, 1.0)], "glint": 1.3, "fall": -0.25, "glow": 0.95,
			"puffs": 1.15, "puff": Color(0.58, 0.98, 0.88), "vivid": true},
	# anything on a course that looks underwater, except its sand: pass this kind instead
	"under": {"dust": 1.0, "colours": [Color(0.46, 0.88, 0.96), Color(0.96, 1.0, 0.98)], "glint": 0.75, "fall": -0.55, "glow": 0.55,
			"puffs": 1.1, "puff": Color(0.72, 0.94, 0.98)},
}
## A surface's "look" (surfaces.gd, and version 5's courses) to what it throws up.
const LOOKS := {
	"track_ice": "ice", "ice_floor": "ice", "ice": "ice", "glacier": "ice",
	"snow": "snow", "lip": "snow", "mountain": "snow", "cloud": "snow",
	"wet_chute": "water", "water": "water", "stream": "water",
	"sand": "sand", "dirt": "sand", "earth": "sand", "beach": "sand",
	"deck": "wood", "wood": "wood", "plank": "wood", "bridge": "wood",
	"aurora_ribbon": "light", "aurora": "light", "magic": "light",
}

const PINK: Array[Color] = [Color(1.0, 0.34, 0.6), Color(1.0, 0.7, 0.84)]
const VIOLET: Array[Color] = [Color(0.36, 0.2, 0.66), Color(0.66, 0.48, 0.98)]
const RAINBOW: Array[Color] = [Color(1.0, 0.34, 0.68), Color(0.2, 0.88, 0.6), Color(1.0, 0.78, 0.2), Color(0.24, 0.62, 1.0), Color(0.64, 0.42, 1.0)]
const PARTY: Array[Color] = [Color(1.0, 0.26, 0.32), Color(1.0, 0.78, 0.14), Color(0.2, 0.8, 0.42), Color(0.2, 0.56, 1.0), Color(0.92, 0.4, 0.9)]
const CLOTH: Array[Color] = [Color(1.0, 0.93, 0.74), Color(0.94, 0.64, 0.4)]

## The dust. "count" is how many pinches: let go at once by a burst, or, for a spray, alive at
## once at full power. "push" is least and most, along the way it's thrown (m/s), with "cone"
## how far off that each pinch can go (degrees).
## "spread", "area", "fall", "drag", "carry", "carry_drag", "flat", "speck", "long", "wander",
## "floor", "glint", "turn", "solid" and "shell" are in fx_dust.gdshader (moves, slows, looks
## and glints). "carry" and "carry_drag" are for bursts and streaks. A spray's dust slips back
## along its trail instead. "colours" is used instead of the ground's, and keeps its colour as
## it glints.
const DUST_BASE := {
	"count": 5, "life": 1.1, "push": [0.5, 1.5], "cone": 15.0, "spread": 0.9, "area": 0.2, "fall": 0.8, "drag": 2.5,
	"carry": 0.9, "carry_drag": 0.45, "flat": 0.2, "speck": 1.0, "long": 1.0, "wander": 0.07, "floor": 1.0,
	"glint": 1.0, "turn": 8.0, "solid": 1.0, "shell": 0.0,
}
const DUSTS := {
	# sprays (emitted in world space with low carry so the wake stays planted on the track)
	# butt slide: minimal narrow icy carving scuffs; belly slide ("tuck"): huge sparkling rooster-tail plume!
	"slide": {"count": 6, "life": 0.32, "push": [0.25, 0.75], "cone": 14.0, "spread": 0.32, "area": 0.10, "fall": 1.8, "flat": 0.75, "speck": 0.55, "carry": 0.04, "carry_drag": 6.0},
	"turn": {"count": 34, "life": 0.85, "push": [2.4, 5.0], "cone": 16.0, "spread": 0.9, "area": 0.2, "fall": 1.9, "carry": 0.1, "carry_drag": 4.5},
	"brake": {"count": 34, "life": 0.75, "push": [1.8, 4.0], "cone": 30.0, "spread": 1.2, "area": 0.22, "fall": 1.7, "carry": 0.12, "carry_drag": 4.5},
	"tuck": {"count": 56, "life": 1.05, "push": [1.4, 3.8], "cone": 34.0, "spread": 1.55, "area": 0.44, "fall": 0.65, "flat": 0.25, "speck": 1.42, "long": 2.0, "carry": 0.16, "carry_drag": 3.8},
	"run": {"count": 18, "life": 0.7, "push": [0.5, 1.3], "cone": 30.0, "carry": 0.1, "carry_drag": 4.5},
	"rev": {"count": 26, "life": 0.75, "push": [1.0, 2.6], "cone": 25.0, "carry": 0.0, "carry_drag": 4.0},
	"boost": {"count": 42, "life": 0.85, "push": [0.8, 2.2], "cone": 24.0, "spread": 0.9, "area": 0.3, "fall": 0.4, "long": 1.5, "carry": 0.15, "carry_drag": 4.0},
	"ice_trail": {"count": 36, "life": 0.95, "push": [0.8, 2.2], "cone": 36.0, "spread": 1.2, "area": 0.45, "speck": 1.2, "carry": 0.1, "carry_drag": 4.5},
	"ball_trail": {"count": 30, "life": 0.8, "push": [0.5, 1.4], "cone": 36.0, "area": 0.4, "carry": 0.1, "carry_drag": 4.5},
	"streaks": {"count": 18, "life": 0.7, "push": [0.0, 0.1], "spread": 0.2, "area": 0.8, "fall": 0.0, "carry": 0.8,
			"carry_drag": 0.4, "long": 1.4, "flat": 0.0, "floor": 0.0, "wander": 0.04, "speck": 1.1},
	# bursts
	"puff_dust": {"count": 5, "life": 0.9, "push": [0.6, 2.0], "cone": 60.0, "spread": 1.7, "area": 0.3},
	"land": {"count": 8, "life": 1.1, "push": [0.8, 2.2], "cone": 75.0, "spread": 2.8, "area": 0.5, "fall": 1.2},
	# a snowball's: "spread" and "area" are in shares of its radius
	"ball_hit": {"count": 5, "life": 0.6, "push": [0.2, 0.8], "cone": 70.0, "spread": 3.2, "area": 1.0, "flat": 0.0, "carry": 0.6, "speck": 1.2},
	"ball_bounce": {"count": 4, "life": 0.7, "push": [1.0, 3.0], "cone": 50.0, "spread": 1.8, "area": 0.4, "carry": 0.4},
	"ball_end": {"count": 3, "life": 0.7, "push": [0.2, 0.8], "cone": 60.0, "spread": 0.8, "area": 0.5, "carry": 0.3},
	"ink": {"count": 5, "life": 0.9, "push": [0.6, 1.8], "cone": 60.0, "spread": 1.5, "area": 0.3, "glint": 0.7, "colours": VIOLET},
	"pop": {"count": 8, "life": 1.1, "push": [0.0, 0.3], "spread": 1.2, "area": 0.75, "shell": 1.0, "flat": 0.0,
			"floor": 0.0, "carry": 0.98, "carry_drag": 0.1, "speck": 1.3, "colours": RAINBOW},
	"trick_pop": {"count": 16, "life": 0.85, "push": [0.4, 1.8], "spread": 2.4, "area": 0.65, "shell": 0.85, "flat": 0.0,
			"floor": 0.0, "carry": 0.78, "carry_drag": 0.35, "speck": 1.75, "long": 1.5, "wander": 0.22, "colours": PARTY},
	"trick_sparkle": {"count": 26, "life": 0.62, "push": [0.2, 1.0], "cone": 75.0, "spread": 1.25, "area": 0.52, "fall": 0.25,
			"flat": 0.0, "floor": 0.0, "carry": 0.45, "carry_drag": 1.6, "speck": 1.55, "long": 1.4, "wander": 0.20, "colours": PARTY},
	"puffer_burst": {"count": 8, "life": 1.1, "push": [0.8, 2.4], "cone": 80.0, "spread": 4.0, "area": 0.4, "fall": 1.8,
			"flat": 0.0, "carry": 0.0, "speck": 1.3},
	"size": {"count": 8, "life": 1.1, "push": [0.2, 0.8], "spread": 0.7, "area": 0.7, "shell": 1.0, "fall": 0.1, "flat": 0.0,
			"carry": 0.99, "carry_drag": 0.06, "speck": 1.3, "colours": PINK},
	"ice_on": {"count": 8, "life": 1.1, "push": [0.2, 0.8], "spread": 0.9, "area": 0.7, "shell": 1.0, "fall": 0.5, "flat": 0.0,
			"carry": 0.99, "carry_drag": 0.06, "speck": 1.4},
	"ice_off": {"count": 8, "life": 1.3, "push": [0.1, 0.5], "spread": 0.8, "area": 0.7, "shell": 1.0, "fall": 1.0, "flat": 0.0,
			"carry": 0.98, "carry_drag": 0.1, "speck": 1.2},
	"back": {"count": 8, "life": 1.3, "push": [0.5, 1.2], "spread": 0.6, "area": 0.75, "shell": 1.0, "fall": -0.3, "flat": 0.0, "speck": 1.3},
	"party": {"count": 8, "life": 1.9, "push": [1.0, 3.2], "cone": 55.0, "spread": 1.4, "area": 0.4, "fall": 2.2, "drag": 1.8,
			"carry": 0.0, "flat": 0.0, "speck": 1.6, "long": 1.8, "wander": 0.22, "floor": 0.0, "colours": PARTY},
	# version 5's launches
	"launch": {"count": 8, "life": 1.2, "push": [2.5, 9.0], "cone": 14.0, "spread": 1.1, "area": 0.45, "fall": 1.0, "drag": 1.6,
			"carry": 0.5, "flat": 0.0, "speck": 1.4},
	# rings: only "life", "speck", "wander" (how far off the ring) and the glints count
	"ring": {"life": 0.9, "speck": 1.2, "wander": 0.14},
	"ring_big": {"life": 1.1, "speck": 1.4, "wander": 0.2},
	"ring_wave": {"life": 1.1, "speck": 1.5, "wander": 0.18},
}

## The puffs. A spray lets one go for every "step" metres travelled, however fast, and also
## "rate" a second, so it isn't thin when it's slow. A burst lets go "count" at once.
## They slip back along the trail at a share of the racer's own slip ("slip", in EFFECTS), so
## how close together they are doesn't change with the frame rate, and hardly with speed.
## "push" is along the way it's thrown, "out" is sideways and "rise" is up: least and most
## (m/s). "size" is across (m); the penguin's foot is about 0.3. "middle" is the share
## that fills the middle, for a spray that has a `side`. "area" is how far apart they start (m),
## and "carry", for a burst, is the share of
## the racer's speed they're given. "colour" is used instead of the ground's.
const PUFF_BASE := {"step": 0.0, "rate": 0.0, "count": 0, "size": [0.24, 0.4], "push": [0.1, 0.5], "out": [0.2, 0.6], "rise": [0.05, 0.25],
	"area": 0.14, "carry": 0.9, "life": [0.7, 0.95], "middle": 0.0}

## What each effect is made of: the dust's name in DUSTS, and its puffs. "slip" is how fast its
## trail slips back, as a share of SLIP.
const EFFECTS := {
	# on while something is happening (world-space Mario Kart style wakes left behind on the track)
	# Ringtail-style chunky 3D cloud-puff wakes: butt slide leaves crisp sculpted puff puffs;
	# belly slide ("tuck") throws a lush billowing double-row cloud ribbon!
	"slide": {"dust": "slide", "puffs": {"step": 1.15, "rate": 4.2, "size": [0.16, 0.28], "push": [0.20, 0.55], "out": [0.16, 0.36], "rise": [0.08, 0.22], "area": 0.08, "life": [0.34, 0.52], "middle": 0.15, "carry": 0.06}},
	"turn": {"dust": "turn", "puffs": {"step": 0.48, "rate": 11.0, "size": [0.28, 0.48], "push": [1.2, 2.6], "out": [0.7, 1.6], "rise": [0.30, 0.72], "area": 0.14, "life": [0.48, 0.72], "carry": 0.08}},
	"brake": {"dust": "brake", "puffs": {"step": 0.48, "rate": 18.0, "size": [0.30, 0.50], "push": [0.8, 1.8], "out": [1.0, 2.2], "rise": [0.26, 0.65], "area": 0.16, "life": [0.48, 0.70], "carry": 0.1}},
	"tuck": {"dust": "tuck", "puffs": {"step": 0.26, "rate": 14.0, "size": [0.36, 0.62], "push": [0.8, 2.0], "out": [1.05, 2.25], "rise": [0.38, 0.92], "area": 0.22, "life": [0.62, 0.95], "middle": 0.45, "carry": 0.12}},
	"rev": {"dust": "rev", "puffs": {"rate": 16.0, "size": [0.16, 0.28], "push": [0.8, 1.8], "out": [0.3, 0.7], "rise": [0.15, 0.4], "life": [0.35, 0.5], "carry": 0.0}},
	"run": {"dust": "run"},
	"boost": {"dust": "boost", "puffs": {"step": 0.5, "rate": 8.0, "size": [0.2, 0.34], "push": [0.6, 1.6], "out": [0.5, 1.2], "rise": [0.15, 0.45], "area": 0.1, "life": [0.45, 0.68], "middle": 0.25, "carry": 0.12}},
	"ice_trail": {"dust": "ice_trail", "puffs": {"step": 0.9, "size": [0.18, 0.3], "life": [0.38, 0.55], "carry": 0.08}},
	# a snowball's: sizes, speeds and "area" are in shares of its radius. "round" is all round it
	"ball_trail": {"dust": "ball_trail", "ball": true, "puffs": {"step": 0.85, "rate": 6.0, "size": [0.48, 0.8], "push": [0.3, 0.9], "out": [0.4, 1.0],
			"rise": [0.15, 0.4], "area": 0.14, "life": [0.4, 0.6], "middle": 0.25, "carry": 0.08}},
	# once
	"jump": {"dust": "puff_dust", "puffs": {"count": 14, "size": [0.26, 0.42], "out": [0.8, 1.6], "area": 0.3, "carry": 0.85}},
	"land": {"dust": "land", "puffs": {"count": 22, "size": [0.29, 0.48], "out": [1.4, 2.2], "area": 0.48, "carry": 0.94, "life": [0.675, 0.825]}},
	"bump": {"dust": "puff_dust", "puffs": {"count": 8, "size": [0.18, 0.31], "out": [0.35, 1.0], "area": 0.18}},
	"boost_on": {"dust": "puff_dust", "puffs": {"count": 12, "size": [0.22, 0.37], "out": [0.4, 1.1], "area": 0.24, "carry": 0.92}},
	# the shark's: its size is given as a "radius"
	"shark": {"dust": "ball_trail", "ball": true, "puffs": {"step": 0.7, "rate": 12.0, "size": [0.3, 0.52], "push": [0.6, 1.5], "out": [0.8, 1.8], "rise": [0.25, 0.6], "life": [0.45, 0.68], "middle": 0.2, "carry": 0.1}},
	"shark_splash": {"dust": "ball_bounce", "ball": true, "puffs": {"count": 22, "size": [0.4, 0.75], "out": [1.0, 2.2], "push": [0.5, 1.8], "area": 0.6, "carry": 0.0}},
	"ball_hit": {"dust": "ball_hit", "kind": "snow", "ball": true, "puffs": {"count": 26, "size": [0.7, 1.1], "out": [0.6, 1.5], "push": [0.0, 0.5],
			"area": 0.75, "carry": 0.6, "life": [0.36, 0.56], "round": true}},
	"ball_clumps": {"dust": "", "kind": "snow", "ball": true, "puffs": {"count": 8, "size": [0.16, 0.28], "out": [2.4, 3.8], "push": [0.3, 1.2],
			"area": 0.8, "carry": 0.6, "life": [0.4, 0.58], "round": true}},
	"ball_bounce": {"dust": "ball_bounce", "kind": "snow", "ball": true, "puffs": {"count": 12, "size": [0.4, 0.7], "out": [0.8, 1.9], "push": [0.6, 2.0],
			"area": 0.35, "carry": 0.4, "life": [0.4, 0.6]}},
	"ball_end": {"dust": "ball_end", "kind": "snow", "ball": true, "puffs": {"count": 9, "size": [0.35, 0.6], "out": [0.3, 0.9], "push": [0.0, 0.4],
			"area": 0.4, "carry": 0.3, "life": [0.45, 0.65]}},
	"ink": {"dust": "ink", "glow": true, "puffs": {"count": 14, "size": [0.22, 0.38], "out": [0.4, 1.2], "colour": Color(0.5, 0.36, 0.84), "carry": 0.85}},
	"pop": {"dust": "pop"},
	"trick_pop": {"dust": "trick_pop", "glow": true, "puffs": {"count": 14, "size": [0.16, 0.34], "out": [1.4, 3.0], "push": [0.4, 1.4],
			"area": 0.45, "carry": 0.65, "life": [0.24, 0.44], "round": true, "colour": Color(1.0, 0.96, 0.68)}},
	"trick_sparkle": {"dust": "trick_sparkle", "glow": true},
	"puffer_land": {"dust": "puff_dust", "puffs": {"count": 10, "size": [0.2, 0.34], "out": [0.6, 1.2], "carry": 0.0}},
	"puffer_burst": {"dust": "puffer_burst", "kind": "water", "puffs": {"count": 26, "size": [0.34, 0.6], "out": [1.0, 3.2], "push": [0.5, 2.0],
			"area": 0.5, "carry": 0.0}},
	"size": {"dust": "size", "glow": true},
	"ice_on": {"dust": "ice_on", "kind": "ice"},
	"ice_off": {"dust": "ice_off", "kind": "ice"},
	"back": {"dust": "back"},
	"party": {"dust": "party", "glow": true},
	# version 5's launches: puffs at the pad, and dust thrown up
	"catapult": {"dust": "launch", "kind": "snow", "puffs": {"count": 24, "size": [0.36, 0.6], "out": [1.0, 2.2], "push": [0.3, 1.6], "area": 0.5, "carry": 0.2}},
	"geyser": {"dust": "launch", "kind": "ice", "puffs": {"count": 22, "size": [0.34, 0.56], "out": [0.8, 2.0], "push": [0.3, 1.4], "area": 0.5, "carry": 0.1}},
	"jet": {"dust": "launch", "kind": "water", "puffs": {"count": 22, "size": [0.34, 0.56], "out": [0.8, 2.0], "push": [0.3, 1.4], "area": 0.5, "carry": 0.1}},
	"gust": {"dust": "launch", "kind": "light", "puffs": {"count": 16, "size": [0.3, 0.5], "out": [0.6, 1.6], "push": [0.5, 3.0], "area": 0.4, "carry": 0.2}},
	"bubbles": {"dust": "launch", "kind": "under", "colours": RAINBOW, "puffs": {"count": 16, "size": [0.3, 0.5], "out": [0.6, 1.6], "push": [0.5, 2.4], "area": 0.4, "carry": 0.2}},
	"sail": {"dust": "launch", "kind": "wood", "colours": CLOTH,
			"puffs": {"count": 20, "size": [0.32, 0.54], "out": [0.8, 1.8], "push": [0.3, 1.6], "area": 0.4, "carry": 0.2, "colour": Color(0.98, 0.9, 0.74)}},
	"steam": {"dust": "launch", "kind": "under", "colours": [Color(0.9, 0.96, 1.0)],
			"puffs": {"count": 26, "size": [0.36, 0.62], "out": [0.8, 2.0], "push": [0.4, 1.8], "area": 0.5, "carry": 0.1, "colour": Color(0.96, 0.98, 1.0)}},
}
## Rings of dust on the track, and some puffs that roll out with it. "reach" is its radius at
## the end (m).
const GROUND := {
	"land": {"dust": "ring", "reach": 1.8},
	"wave": {"dust": "ring_wave", "reach": 2.4, "puffs": 18},
	"puffer_burst": {"dust": "ring_big", "reach": 4.0, "colours": [Color(0.24, 0.66, 1.0), Color(0.8, 0.97, 1.0)], "puffs": 20},
	"shrimp": {"dust": "ring_big", "reach": 4.0, "colours": PINK, "puffs": 24, "puff": Color(1.0, 0.7, 0.84)},
}


class Slot:
	## Its first pinch, how many it has, and which it writes next.
	var first := 0
	var amount := 0
	var next := 0
	## Frames until a burst starts. Taking one that's still going hides it first, then starts a
	## frame later, so the two never show together.
	var wait := 0
	## Seconds until its last speck has gone.
	var left := 0.0
	var mine := false
	var about: Dictionary
	var at := Vector3.ZERO
	var way := Vector3.UP
	var velocity := Vector3.ZERO
	var side := Vector3.ZERO
	var up := Vector3.UP
	var size := 1.0
	var share := 1.0
	var asked := 0.0
	## The rest are only for sprays.
	var owner := -1
	var id := ""
	var kind := ""
	var called := false
	var fresh := 0.0
	var far := 0.0
	var power := 0.0
	var room := INF
	## What its sizes are shares of: a snowball's radius, or 1.
	var radius := 1.0
	var trail: Trail
	## Pinches and puffs it hasn't let go yet.
	var owed := 0.0
	var owed_puffs := 0.0
	var dust_side := 1.0
	var puff_side := 1.0


## Where a spray's racer has just been: a point now, and one for every GAP metres of the way it
## came. Its dust and puffs lie along it.
class Trail:
	## From 1. 0 means none, in the shaders.
	var number := 1
	var fresh := true
	var at := Vector3.ZERO
	var since := 0.0
	var ahead := Vector3.FORWARD
	var side := Vector3.RIGHT
	var up := Vector3.UP


class Halo:
	var owner := -1
	var mine := false
	var fresh := 0.0
	var power := 0.0
	var at := Vector3.ZERO


## The one for the race that's on, if there is one.
static var shared: Node
## The dev panel's (see TUNE).
var dust_amount := 1.0:
	set(value):
		dust_amount = value
		tune("dust_amount", value)
var dust_size := 1.0:
	set(value):
		dust_size = value
		tune("dust_size", value)
var puff_amount := 1.0:
	set(value):
		puff_amount = value
		tune("puff_amount", value)
var puff_size := 1.0:
	set(value):
		puff_size = value
		tune("puff_size", value)
var dust_material: ShaderMaterial
var puff_material: ShaderMaterial
var puffs: Node3D

## Pool name -> its slots.
var _slots := {}
## "id/kind" -> everything worked out from the tables.
var _made := {}
var _ring_made := {}
## Every trail's points, as the shaders want them.
var _trail_at := PackedVector4Array()
var _trail_up := PackedVector4Array()
var _trail_side := PackedVector4Array()
var _trails_moved := false
## The same, as the shaders read them (fx_path.gdshaderinc).
var _trail_image: Image
var _trail_texture: ImageTexture
var _tuned := {}
var _most := 1.0
## Whole times more pinches and puffs than usual, to allow for the amounts.
var _dust_times := 1
var _puff_times := 1
var _dust: MultiMeshInstance3D
var _buffer := PackedFloat32Array()
var _dirty := false
var _clock := 1.0
var _halos: Array[Halo] = []
var _halo_turn := 0.0
var _spikes: Array[CPUParticles3D] = []
var _spike_left: Array[float] = []
var _spike_wait: Array[int] = []
var _spike_mine: Array[bool] = []
var _streak_power := 0.0
var _streak_want := 0.0
var _streak_fresh := 0.0
var _streak_way := Vector3.FORWARD
var _warming := false
var _seed := 0.0


## `most` is the highest amount tune() will allow. The dev page needs MOST_AMOUNT. With 1,
## there's only room for the usual amount, so there's less to send to the graphics card.
func setup(spike: Mesh, most := MOST_AMOUNT) -> void:
	_most = clampf(most, 1.0, MOST_AMOUNT)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# after every call this frame
	process_priority = 100
	dust_material = ShaderMaterial.new()
	dust_material.shader = DUST_SHADER
	puff_material = ShaderMaterial.new()
	puff_material.shader = PUFF_SHADER
	_send_tables()
	for id: String in EFFECTS:
		for kind: String in KINDS:
			_made[id + "/" + kind] = _work_out(id, kind)
	for id: String in GROUND:
		for kind: String in KINDS:
			_ring_made[id + "/" + kind] = [GROUND[id].get("colours", KINDS[kind]["colours"]),
					_dust_code(GROUND[id]["dust"], kind), -1.0 if GROUND[id].has("colours") else 1.0]
	var total := 0
	var trails := 0
	for group: String in POOL:
		_slots[group] = []
		for k in int(POOL[group][0]):
			var slot := Slot.new()
			total += int(POOL[group][1])
			if group.ends_with("spray"):
				trails += 1
				slot.trail = Trail.new()
				slot.trail.number = trails
			_slots[group].append(slot)
	for points: PackedVector4Array in [_trail_at, _trail_up, _trail_side]:
		points.resize(TRAILS * POINTS)
	_make_dust(total * ceili(_most))
	puffs = Puffs.new()
	puffs.blobs = PUFFS
	puffs.kept = MY_PUFFS
	puffs.most = PUFFS * ceili(_most)
	puffs.life = PUFF_LIFE
	puffs.carry_drag = 3.5
	puffs.material = puff_material
	puffs.process_priority = 101		# after this
	add_child(puffs)
	for id: String in TUNE:
		_tuned[id] = 1.0
	_lay_out()
	_send_trails()
	for k in HALOS:
		_halos.append(Halo.new())
	for k in SPIKE_SETS:
		_make_spikes(spike)


func set_light(colour: Color) -> void:
	dust_material.set_shader_parameter(&"light_tint", colour)


## Changes one of TUNE's settings: 1 is as made, and 0 is none. For the dev page. Going past a
## whole number of times the usual amount shares the pools out again. That takes away all the
## dust and puffs there are now, but makes nothing new.
func tune(id: String, value: float) -> void:
	if _tuned.is_empty():
		return		# not set up yet
	var limit := float(TUNE[id])
	_tuned[id] = clampf(value, 0.0, minf(limit, _most) if id.ends_with("amount") else limit)
	_lay_out()


func tuned(id: String) -> float:
	return _tuned[id]


func _lay_out() -> void:
	var dust_times := maxi(1, ceili(_tuned["dust_amount"]))
	var puff_times := maxi(1, ceili(_tuned["puff_amount"]))
	if dust_times != _dust_times or (_slots["ring"][0] as Slot).amount == 0:
		clear()
		_dust_times = dust_times
		var total := 0
		for group: String in POOL:
			for slot: Slot in _slots[group]:
				slot.first = total
				slot.amount = int(POOL[group][1]) * _dust_times
				total += slot.amount
	if puff_times != _puff_times:
		_puff_times = puff_times
		puffs.limit(PUFFS * _puff_times, MY_PUFFS * _puff_times)
	dust_material.set_shader_parameter(&"amount", _tuned["dust_amount"] / _dust_times)
	dust_material.set_shader_parameter(&"size_by", _tuned["dust_size"])
	dust_material.set_shader_parameter(&"bright", _tuned["dust_bright"])
	puff_material.set_shader_parameter(&"size", _tuned["puff_size"])
	puff_material.set_shader_parameter(&"bright", _tuned["puff_bright"])


## Draws one of each kind of thing in front of the camera, so nothing is compiled in a race.
## Call it behind the loading screen, wait at least 10 frames, then clear().
func warm(at: Vector3) -> void:
	_warming = true
	burst("puffer_burst", at, Vector3.UP, true)
	for k in 8:
		puffs.puff(at, Vector3.ZERO, 0.1, Color.WHITE, Vector3.UP, Vector3.ZERO, true, 0.0, 5.0)


## Stops and hides everything.
func clear() -> void:
	_warming = false
	for group: String in _slots:
		for slot: Slot in _slots[group]:
			_free_slot(slot)
	_streak_power = 0.0
	_streak_want = 0.0
	_streak_fresh = 0.0
	_dust.hide()
	puffs.clear()
	for k in _spikes.size():
		_free_spikes(k)
	for it in _halos:
		it.owner = -1
		it.power = 0.0
	# so the numbers stay small, and exact
	_clock = 1.0


## One tint from a course's entry in skies.json: its sun and ambient colours, mixed by their
## energy. Those don't say how bright it should look, so `brightness` does (night is 0.82).
static func light_of(sky: Dictionary, brightness := 1.0) -> Color:
	var total := Vector3.ZERO
	for id: String in ["sun", "ambient"]:
		var c: Array = sky[id]["color"]
		total += Vector3(c[0], c[1], c[2]) * float(sky[id]["energy"])
	total *= brightness / maxf(0.01, maxf(total.x, maxf(total.y, total.z)))
	return Color(total.x, total.y, total.z)


static func _radius_of(about: Dictionary, radius: float) -> float:
	if not about["ball"]:
		return 1.0
	return clampf(radius, 0.1, 3.0) if radius > 0.0 else float(BALL[0])


## The kind of ground (KINDS) for a surface's "look".
static func kind_of(look: String) -> String:
	return LOOKS.get(look, "snow")


## `way` is the direction it bursts (usually the ground's normal), `velocity` the racer's.
## `scale_by` is how hard: it changes how many, how big and how fast. `up` is the way the
## ground faces. `radius` is how big a snowball is now, for `ball_hit` (at its middle),
## `ball_end` (where it touches the ground) and `ball_bounce` (where it touches the wall:
## `way` and `up` are both the way the wall faces). Returns false if it's too far off or
## there's no room.
func burst(id: String, at: Vector3, way := Vector3.UP, mine := false, kind := "snow",
		velocity := Vector3.ZERO, scale_by := 1.0, up := Vector3.ZERO, radius := 0.0) -> bool:
	var share := 1.0 if mine else _share(_distance(at))
	var about: Dictionary = _made.get(id + "/" + kind, {})
	if share <= 0.0 or about.is_empty():
		return false
	var slot := _take("burst", mine)
	if slot == null:
		return false
	_free_slot(slot)
	slot.mine = mine
	slot.about = about
	slot.left = float(about["lasts"]) + 0.1
	slot.at = at
	slot.way = way.normalized() if way.length_squared() > 0.0001 else Vector3.UP
	slot.up = up.normalized() if up.length_squared() > 0.0001 else slot.way
	# along the ground only: a landing's own fall would take it all under the track
	slot.velocity = velocity.slide(slot.up) if about["grounded"] else velocity
	slot.size = scale_by
	slot.radius = _radius_of(about, radius)
	slot.share = share
	slot.asked = _clock
	slot.wait = 2
	if id == "puffer_burst":
		_throw_spikes(at, way, mine)
	if id == "ball_hit":
		burst("ball_clumps", at, way, mine, kind, velocity, scale_by, up, radius)
	return true


## Call every frame it should be on. `owner_id` is the racer's. A racer can have more than one
## kind at a time, as long as there's room. `power` (0..1) is how strong: for a slide, speed
## over 35 m/s. For a `ball_trail`, `owner_id` is the snowball's and `radius` how big it is
## now. `at` is where it touches the ground, and `side` is its right x 0.7 of that. `room` is how far it is to the track's nearer edge: its puffs stay inside that.
## `ground` takes a point and gives back the nearest one on the track's surface. With it, the
## trail bends up the sides of a half-pipe. With a `side`, it comes from `at` plus and minus that in turn, and leans out
## that way too, like the wake either side of a boat. `up` is the way the ground faces.
func spray(owner_id: int, id: String, at: Vector3, way: Vector3, velocity := Vector3.ZERO,
		power := 1.0, mine := false, kind := "snow", side := Vector3.ZERO, up := Vector3.UP,
		room := INF, ground := Callable(), radius := 0.0) -> void:
	var far := 0.0 if mine else _distance(at)
	var share := _share(far)
	var about: Dictionary = _made.get(id + "/" + kind, {})
	if share <= 0.0 or power <= 0.0 or about.is_empty():
		return
	var slot := _spray_slot(owner_id, id, kind, mine, far)
	if slot == null:
		return
	slot.called = true
	slot.about = about
	slot.far = far
	slot.left = float(about["lasts"]) + 0.1
	slot.at = at
	slot.way = way.normalized() if way.length_squared() > 0.0001 else up
	slot.up = up.normalized()
	slot.velocity = velocity.slide(slot.up) if about["grounded"] else velocity
	slot.side = side
	slot.room = room
	slot.radius = _radius_of(about, radius)
	slot.power = minf(power, 1.0)
	slot.share = share


## A foot comes down: a little ring of puffs, and a pinch of dust. `strength` is 0.6 for a walk
## and 1 for a run.
func step(at: Vector3, up := Vector3.UP, mine := false, kind := "snow", strength := 1.0,
		velocity := Vector3.ZERO) -> void:
	var share := 1.0 if mine else _share(_distance(at))
	var ground: Dictionary = KINDS[kind]
	if share <= 0.3 or float(ground["puffs"]) <= 0.0:
		return
	puffs.ring(at, _some(6), 0.9 * strength, lerpf(0.16, 0.26, strength) * share, 0.25, 0.07, ground["puff"], up, velocity.slide(up) * 0.4, mine)


## `ground` takes a point and gives back the nearest one on the track's surface. Without one,
## it lies flat. It's called 24 times, all of them now. `room` is how far it is to the track's
## edge: the ring stops there. `power` (0..1) is how good a wave landing was, say: how much
## dust, and how wide. `kind` is the ground's, for rings that don't have their own colour.
func ring(id: String, at: Vector3, up := Vector3.UP, mine := false, ground := Callable(),
		room := INF, power := 1.0, kind := "ice") -> bool:
	var about: Dictionary = GROUND[id]
	var reach := minf(float(about["reach"]) * lerpf(0.6, 1.0, power), room)
	var share := 1.0 if mine else _share(_distance(at))
	if reach < LEAST_RING or share <= 0.0:
		return false
	var slot := _take("ring", mine)
	if slot == null:
		return false
	_free_slot(slot)
	slot.mine = mine
	slot.left = float(_dust_of(about["dust"])["life"]) + 0.1
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var place := Transform3D(Basis(side, up, side.cross(up)), at + up * 0.04)
	var ends: Array[Vector3] = []
	for k in 8:
		var turn := k * TAU / 8.0
		# straight up from the ring, not from the ground: a few steps get there
		var rise := 0.0
		if ground.is_valid():
			for again in 3:
				var under: Vector3 = ground.call(place * Vector3(cos(turn) * reach, rise, sin(turn) * reach))
				rise = clampf((place.affine_inverse() * under).y + 0.04, -reach, reach)
		ends.append(place.basis * Vector3(cos(turn) * reach, rise, sin(turn) * reach))
	var made: Array = _ring_made[id + "/" + kind]
	var colours: Array = made[0]
	for k in slot.amount:
		_write(slot, 0, place.origin, ends[(k + 1) % 8], ends[k % 8], up, _clock, colours[k % colours.size()],
				share * lerpf(0.4, 1.0, power), -float(made[1]), lerpf(0.85, 1.3, power) * float(made[2]), 0.0)
	var many := _some(float(about.get("puffs", 0)) * share * lerpf(0.5, 1.0, power))
	for k in many:
		# out to near the ring's edge, by the time they've gone
		var turn := (k + randf() * 0.6) * 8.0 / many
		var to := ends[int(turn) % 8].lerp(ends[(int(turn) + 1) % 8], fmod(turn, 1.0)) * 0.85
		puffs.puff(place.origin + to * 0.15, to * 1.8, randf_range(0.34, 0.56) * minf(1.0, reach / 2.0), about.get("puff", KINDS[kind]["puff"]),
				up, Vector3.ZERO, mine, 0.0, 0.9)
	return true


## Long specks that stream back past the player's racer (a slipstream, a boost). `at` is its
## middle, `way` its velocity.
func streaks(power: float, at: Vector3, way: Vector3) -> void:
	_streak_want = clampf(power, 0.0, 1.0)
	_streak_fresh = GRACE
	_streak_way = way
	(_slots["streaks"][0] as Slot).at = at


## Starbit burst with glowing line trails when a faster racer bonks another out of the way.
func bonk(at: Vector3, push: Vector3, velocity := Vector3.ZERO, power := 1.0, mine := false) -> void:
	var share := 1.0 if mine else _share(_distance(at))
	if share <= 0.05:
		return
	StarbitFx.spawn(self, at, push, velocity, clampf(power, 0.4, 1.5))


## Three tiny puffs that circle above a spun-out racer's head, for as long as it's called.
func dizzy(owner_id: int, at: Vector3, mine := false) -> void:
	if not mine and _share(_distance(at)) <= 0.0:
		return
	var best: Halo = null
	for it in _halos:
		if it.owner == owner_id:
			best = it
			break
		if it.owner < 0:
			best = it
	if best == null and mine:
		best = _halos[0]
		best.power = 0.0
	if best == null:
		return
	best.owner = owner_id
	best.mine = mine
	best.fresh = GRACE
	best.at = at


## The most specks and puffs there can be on screen right now, for checks.
func live() -> Vector2i:
	var total := 0
	for group: String in _slots:
		for slot: Slot in _slots[group]:
			if slot.left > 0.0:
				total += slot.amount * SPECKS
	return Vector2i(total, puffs.live())


func _process(delta: float) -> void:
	_clock += delta
	for slot: Slot in _slots["burst"]:
		if slot.wait > 0:
			slot.wait -= 1
			if slot.wait == 0:
				_go(slot)
	for k in _spikes.size():
		if _spike_wait[k] > 0:
			_spike_wait[k] -= 1
			if _spike_wait[k] == 0:
				_spikes[k].restart()
				_spikes[k].emitting = true
	var last := 0
	_run_streaks(delta)
	for group: String in _slots:
		for slot: Slot in _slots[group]:
			if slot.called:
				slot.called = false
				slot.fresh = GRACE
				_let_go(slot, minf(delta, 0.1))
			elif slot.fresh > delta:
				slot.fresh -= delta
				slot.at += slot.velocity * delta
				_let_go(slot, delta)
			elif slot.left > 0.0 and not _warming:
				slot.left -= delta
				if slot.left <= 0.0:
					_free_slot(slot)
			if slot.left > 0.0:
				last = maxi(last, slot.first + slot.amount)
	if _trails_moved:
		_send_trails()
	_dust.visible = last > 0
	if last > 0:
		if _dirty:
			_dust.multimesh.buffer = _buffer
			_dirty = false
		_dust.multimesh.visible_instance_count = last
		dust_material.set_shader_parameter(&"now", _clock)
	if _warming:
		return
	for k in _spikes.size():
		if _spike_left[k] > 0.0:
			_spike_left[k] -= delta
			if _spike_left[k] <= 0.0:
				_free_spikes(k)
	_halo_turn = fposmod(_halo_turn + delta * 4.5, TAU)
	for it in _halos:
		if it.owner < 0:
			continue
		it.power = move_toward(it.power, 1.0 if it.fresh > 0.0 else 0.0, delta * 5.0)
		it.fresh -= delta
		if it.power <= 0.0:
			it.owner = -1
			continue
		for k in 3:
			var turn := _halo_turn + k * TAU / 3.0
			puffs.hold(it.at + Vector3(cos(turn) * 0.36, 0.03 * sin(turn * 2.0), sin(turn) * 0.36), 0.24 * it.power, Color(0.97, 0.98, 1.0))


## A whole number of these, on average, with the puffs' amount.
func _some(many: float) -> int:
	return floori(many * float(_tuned["puff_amount"]) + randf())


## Starts a burst.
func _go(slot: Slot) -> void:
	var about := slot.about
	var late := slot.velocity * float(about["carry"]) * (_clock - slot.asked)
	var count := ceili(float(about["count"]) * minf(slot.size, 1.0) * slot.share) * _dust_times
	for k in (mini(count, slot.amount) if int(about["code"]) > 0 else 0):
		_pinch(slot, slot.at + late, slot.way, _clock, slot.share, slot.size, -slot.radius if about["ball"] else 0.03)
	var puff: Dictionary = about["puffs"]
	if puff.is_empty():
		return
	var side := _side_of(slot.up)
	var across := side.cross(slot.up)
	var by := slot.size * slot.radius
	# a big snowball has up to 1.8 times as many
	var more := 1.0
	if about["ball"]:
		more = lerpf(1.0, 1.8, clampf((slot.radius - BALL[0]) / (BALL[1] - BALL[0]), 0.0, 1.0))
	count = _some(float(puff["count"]) * more * minf(slot.size, 1.5) * slot.share * float(about["puff_share"]))
	var start := randf() * TAU
	for k in count:
		var turn := start + (k + randf() * 0.5) * TAU / count
		var out := side * cos(turn) + across * sin(turn)
		if puff.has("round"):
			out = (out + slot.up * randf_range(-0.35, 1.9)).normalized()
		var drift := out * _between(puff["out"]) + slot.way * _between(puff["push"]) + slot.up * _between(puff["rise"])
		puffs.puff(slot.at + late + out * float(puff["area"]) * by * randf_range(0.1 if puff.has("round") else 0.6, 1.1), drift * by,
				_between(puff["size"]) * by * lerpf(0.6, 1.0, slot.share), puff.get("colour", about["puff"]), slot.up,
				slot.velocity * float(puff["carry"]), slot.mine, 0.0, _between(puff["life"]))


## Lets go what a spray owes for this frame, directly in world space so the snow spray and puffs
## stay planted along the path the racer carved instead of moving forward with them.
func _let_go(slot: Slot, delta: float) -> void:
	var about := slot.about
	var speed := slot.velocity.length()
	var up := slot.up
	var ahead := slot.velocity.slide(up)
	if ahead.length_squared() < 0.25:
		ahead = -slot.way.slide(up)
	if ahead.length_squared() < 0.0001:
		ahead = _side_of(up)
	else:
		ahead = ahead.normalized()
	var right := ahead.cross(up).normalized()
	var side_v := slot.side
	var side_len := side_v.length()
	var has_side := side_len > 0.05
	var lat_dir := side_v / side_len if has_side else right

	var rate := minf(float(about["count"]) * _dust_times, slot.amount) / float(about["life"]) * lerpf(0.55, 1.0, slot.power)
	rate *= 1.0 if slot.mine else minf(1.0, slot.share * 1.2)
	slot.owed += rate * delta
	while slot.owed >= 1.0:
		slot.owed -= 1.0
		slot.dust_side = -slot.dust_side
		var ago := slot.owed / rate
		var span := 1.0 / rate
		var to := side_v * slot.dust_side if has_side else Vector3.ZERO
		var spawn_at := slot.at - slot.velocity * (ago + span) + to + up * 0.05
		var push_dir := slot.way + (lat_dir * slot.dust_side * 0.9 if has_side else Vector3.ZERO) + up * 0.35
		var push := _near_way(push_dir, float(about["cone"])) * _between(about["push"]) * lerpf(0.75, 1.0, slot.power)
		var colours: Array = about["colours"]
		_write(slot, 0, spawn_at, slot.velocity, push, up, maxf(0.01, _clock - ago - span), colours[randi() % colours.size()],
				float(about["dust_share"]), float(about["code"]), float(about["keep"]) * lerpf(0.9, 1.05, slot.power) * lerpf(0.7, 1.0, slot.share), span)

	var puff: Dictionary = about["puffs"]
	if puff.is_empty():
		return
	var each := float(puff["rate"]) * (1.0 if float(puff["step"]) > 0.0 else slot.power)
	if float(puff["step"]) > 0.0:
		each += speed / float(puff["step"])
	# a rival's trail has about a third as many, and they don't last as long
	var own := 1.0 if slot.mine or about["ball"] else 0.35
	var by := slot.radius
	each *= float(about["puff_share"]) * float(_tuned["puff_amount"]) * own * slot.share
	if each <= 0.0:
		return
	slot.owed_puffs += each * delta
	while slot.owed_puffs >= 1.0:
		slot.owed_puffs -= 1.0
		slot.puff_side = -slot.puff_side
		var sign := slot.puff_side
		var ago := slot.owed_puffs / each
		var base_at := slot.at - slot.velocity * ago
		var middle := randf() < float(puff["middle"]) and has_side
		var flank := (side_v * sign * randf_range(0.65, 1.15)) if (has_side and not middle) else (side_v * randf_range(-0.35, 0.35) if has_side else Vector3.ZERO)
		var jitter := (lat_dir * randf_range(-1.0, 1.0) - ahead * randf_range(-0.4, 0.8)) * float(puff["area"]) * by
		var world_at := base_at + flank + jitter
		var lasts := _between(puff["life"]) * (1.0 if own == 1.0 else 0.75)
		var out_dir := (lat_dir * sign) if has_side else (slot.way.slide(up).normalized() if slot.way.slide(up).length_squared() > 0.01 else lat_dir * sign)
		var out_speed := _between(puff["out"]) * by * (0.2 if middle else 1.0)
		var drift := slot.way * _between(puff["push"]) * by + out_dir * out_speed + up * _between(puff["rise"]) * by
		var size := _between(puff["size"]) * by * lerpf(0.78, 1.06, slot.power) * lerpf(0.6, 1.0, slot.share)
		var carried := slot.velocity * float(puff.get("carry", 0.08))
		puffs.puff(world_at, drift, size, puff.get("colour", about["puff"]), up, carried, slot.mine and not about["ball"],
				ago, lasts, 0)


## A direction in the world as (right, up, back) along a trail.
func trail_way(trail: Trail, way: Vector3) -> Vector3:
	return Vector3(way.dot(trail.side), way.dot(trail.up), -way.dot(trail.ahead))


## Moves a spray's trail on to where its racer is now.
func _follow(slot: Slot, ground: Callable) -> void:
	var trail := slot.trail
	var first := (trail.number - 1) * POINTS
	var ahead := slot.velocity.slide(slot.up)
	if ahead.length_squared() < 0.25:
		ahead = -slot.way.slide(slot.up)
	if ahead.length_squared() < 0.0001:
		ahead = trail.ahead.slide(slot.up)
	trail.ahead = ahead.normalized() if ahead.length_squared() > 0.0001 else _side_of(slot.up)
	trail.up = slot.up
	trail.side = trail.ahead.cross(slot.up).normalized()
	var moved := slot.at - trail.at
	# a new one, or it's jumped: make up the way it came
	if trail.fresh or moved.length() > slot.velocity.length() * 0.25 + 1.5:
		if not trail.fresh:
			puffs.clear(trail.number)
		trail.fresh = false
		trail.since = GAP
		for k in POINTS:
			_put_point(first + k, slot.at - trail.ahead * GAP * k, trail, 0.0)
	else:
		# how far it went along the ground, not from side to side
		var gone := moved.length()
		var before := trail.at
		var total := trail.since + gone
		while total > GAP:
			# the last point that's fixed is GAP behind the new one
			var part := clampf((GAP - trail.since) / maxf(gone, 0.0001), 0.0, 1.0)
			for k in range(POINTS - 1, 1, -1):
				_trail_at[first + k] = _trail_at[first + k - 1]
				_trail_up[first + k] = _trail_up[first + k - 1]
				_trail_side[first + k] = _trail_side[first + k - 1]
			before = before.lerp(slot.at, part)
			gone = slot.at.distance_to(before)
			_put_point(first + 1, before, trail, _bend(before, trail, ground) if ground.is_valid() else _trail_at[first].w)
			trail.since = 0.0
			total = gone
		trail.since = total
	_put_point(first, slot.at, trail, _trail_at[first + 1].w)
	_trail_up[first].w = trail.since
	trail.at = slot.at
	_trails_moved = true


func _put_point(k: int, at: Vector3, trail: Trail, bend: float) -> void:
	_trail_at[k] = Vector4(at.x, at.y, at.z, bend)
	_trail_up[k] = Vector4(trail.up.x, trail.up.y, trail.up.z, 0.0)
	_trail_side[k] = Vector4(trail.side.x, trail.side.y, trail.side.z, 0.0)


## How much the ground curves up to the sides of a point (m, for each metre out squared).
func _bend(at: Vector3, trail: Trail, ground: Callable) -> float:
	var middle: Vector3 = ground.call(at)
	var left: Vector3 = ground.call(at - trail.side * 0.9)
	var right: Vector3 = ground.call(at + trail.side * 0.9)
	return clampf(((left + right) * 0.5 - middle).dot(trail.up) / 0.81, -0.5, 0.5)


func _send_trails() -> void:
	_trails_moved = false
	var data := PackedFloat32Array()
	data.resize(TRAILS * POINTS * 12)
	for k in TRAILS * POINTS:
		var i := k * 12
		for part in 3:
			var v: Vector4 = [_trail_at, _trail_up, _trail_side][part][k]
			data[i + part * 4] = v.x
			data[i + part * 4 + 1] = v.y
			data[i + part * 4 + 2] = v.z
			data[i + part * 4 + 3] = v.w
	if _trail_image == null:
		_trail_image = Image.create_from_data(POINTS * 3, TRAILS, false, Image.FORMAT_RGBAF, data.to_byte_array())
		_trail_texture = ImageTexture.create_from_image(_trail_image)
		for material: ShaderMaterial in [dust_material, puff_material]:
			material.set_shader_parameter(&"trail_points", _trail_texture)
	else:
		_trail_image.set_data(POINTS * 3, TRAILS, false, Image.FORMAT_RGBAF, data.to_byte_array())
		_trail_texture.update(_trail_image)


func _run_streaks(delta: float) -> void:
	_streak_power = move_toward(_streak_power, _streak_want if _streak_fresh > 0.0 else 0.0, delta * 5.0)
	_streak_fresh -= delta
	var slot: Slot = _slots["streaks"][0]
	if _streak_power <= 0.01 or _streak_way.length_squared() < 1.0:
		return
	var about: Dictionary = _dust_of("streaks")
	slot.left = float(about["life"]) + 0.1
	var rate := float(about["count"]) * _dust_times / float(about["life"]) * _streak_power
	slot.owed += rate * minf(delta, 0.1)
	var ahead := _streak_way.normalized()
	var side := ahead.cross(Vector3.UP).normalized()
	var over := side.cross(ahead)
	while slot.owed >= 1.0:
		slot.owed -= 1.0
		var ago := slot.owed / rate
		# either side of the racer and over it, never below
		var turn := randf_range(-0.2, PI + 0.2)
		var from := slot.at + (side * cos(turn) + over * (sin(turn) * 0.8)) * randf_range(1.0, 1.5) + ahead * randf_range(0.3, 1.8)
		_write(slot, 0, from - _streak_way * ago, _streak_way, Vector3.ZERO, over, _clock - ago, KINDS["snow" if randf() < 0.5 else "ice"]["colours"][0],
				1.0, float(_dust_code("streaks", "ice")), 1.0, 1.0 / rate)


## One pinch of a burst's dust.
func _pinch(slot: Slot, at: Vector3, way: Vector3, born: float, share: float, size: float, covers: float) -> void:
	var about := slot.about
	var push := _near_way(way, float(about["cone"])) * _between(about["push"]) * size
	var colours: Array = about["colours"]
	_write(slot, 0, at, slot.velocity, push, slot.up, born, colours[randi() % colours.size()],
			float(about["dust_share"]) * share, float(about["code"]), float(about["keep"]) * lerpf(1.0, size, 0.5), covers)


func _between(ends: Array) -> float:
	return randf_range(ends[0], ends[1])


func _side_of(up: Vector3) -> Vector3:
	return up.cross(Vector3.BACK if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()


## Writes a pinch over the slot's oldest, on a trail (from 1) or not (0). See the top of fx_dust.gdshader for what goes where.
func _write(slot: Slot, trail: int, at: Vector3, first: Vector3, second: Vector3, up: Vector3, born: float, colour: Color,
		share: float, code: float, size: float, covers: float) -> void:
	var i := (slot.first + slot.next) * STRIDE
	slot.next = (slot.next + 1) % slot.amount
	_seed = fposmod(_seed + 0.6180340, 1.0)
	var when := born if up.y >= 0.0 else -born
	_buffer[i] = first.x
	_buffer[i + 1] = second.x
	# a trail has no need of a way up, so its number + 1 goes there: no real x is that big
	_buffer[i + 2] = up.x if trail == 0 else trail + 1.0
	_buffer[i + 3] = at.x
	_buffer[i + 4] = first.y
	_buffer[i + 5] = second.y
	_buffer[i + 6] = up.z
	_buffer[i + 7] = at.y
	_buffer[i + 8] = first.z
	_buffer[i + 9] = second.z
	_buffer[i + 10] = when
	_buffer[i + 11] = at.z
	_buffer[i + 12] = colour.r
	_buffer[i + 13] = colour.g
	_buffer[i + 14] = colour.b
	_buffer[i + 15] = share
	_buffer[i + 16] = code
	_buffer[i + 17] = size
	_buffer[i + 18] = _seed
	_buffer[i + 19] = covers
	_dirty = true


func _free_slot(slot: Slot) -> void:
	if slot.left > 0.0:
		for k in slot.amount:
			_buffer[(slot.first + k) * STRIDE + 15] = 0.0
		_dirty = true
	slot.left = 0.0
	slot.wait = 0
	if slot.trail != null:
		# its puffs lie on a trail that's about to be someone else's
		if not slot.trail.fresh:
			puffs.clear(slot.trail.number)
		slot.trail.fresh = true
	slot.owner = -1
	slot.mine = false
	slot.called = false
	slot.fresh = 0.0
	slot.next = 0
	slot.owed = 0.0
	slot.owed_puffs = 0.0
	slot.side = Vector3.ZERO


## A random direction within this many degrees of `way`.
func _near_way(way: Vector3, degrees: float) -> Vector3:
	way = way.normalized()
	var side := way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
	return way.rotated(side, deg_to_rad(degrees) * sqrt(randf())).rotated(way, randf() * TAU)


func _throw_spikes(at: Vector3, way: Vector3, mine: bool) -> void:
	var best := -1
	for k in _spikes.size():
		if _spike_left[k] <= 0.0:
			best = k
			break
		if (mine or not _spike_mine[k]) and (best < 0 or _spike_left[k] < _spike_left[best]):
			best = k
	if best < 0:
		return
	# moved now and started next frame: otherwise it throws its first ones from where it was
	_spikes[best].emitting = false
	_spikes[best].direction = way
	_spikes[best].global_position = at
	_spikes[best].show()
	_spike_mine[best] = mine
	_spike_left[best] = 0.7
	_spike_wait[best] = 2


func _free_spikes(k: int) -> void:
	_spikes[k].emitting = false
	_spikes[k].hide()
	_spike_left[k] = 0.0
	_spike_wait[k] = 0
	_spike_mine[k] = false


func _distance(at: Vector3) -> float:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position.distance_to(at) if cam != null else 0.0


func _share(far: float) -> float:
	return clampf((FAR - far) / (FAR - NEAR), 0.0, 1.0)


## A free slot, then someone else's that's nearest its end. The player's own may also take one
## of their own.
func _take(group: String, mine: bool) -> Slot:
	for slot: Slot in _slots[group]:
		if slot.left <= 0.0:
			return slot
	for own: bool in ([false, true] if mine else [false]):
		var best: Slot = null
		for slot: Slot in _slots[group]:
			if slot.mine == own and (best == null or slot.left < best.left):
				best = slot
		if best != null:
			return best
	return null


func _spray_slot(owner_id: int, id: String, kind: String, mine: bool, far: float) -> Slot:
	var free: Slot = null
	var farthest: Slot = null
	var balls: bool = _made[id + "/" + kind]["ball"]
	for slot: Slot in _slots["ball_spray" if balls else ("my_spray" if mine else "their_spray")]:
		if slot.owner == owner_id and slot.id == id and slot.kind == kind:
			return slot
		if slot.left <= 0.0:
			free = slot
		elif farthest == null or slot.far > farthest.far:
			farthest = slot
	# the player's own wait for one to finish; a nearer rival takes a farther one's
	if free == null and not mine and farthest != null and farthest.far > far + CLOSER:
		_free_slot(farthest)
		free = farthest
	if free == null:
		return null
	free.owner = owner_id
	free.id = id
	free.kind = kind
	free.mine = mine
	return free


func _dust_of(id: String) -> Dictionary:
	var about: Dictionary = DUST_BASE.duplicate()
	about.merge(DUSTS[id], true)
	return about


## Which dust and which ground, in one number, from 1.
func _dust_code(id: String, kind: String) -> int:
	return KINDS.keys().find(kind) * 64 + DUSTS.keys().find(id) + 1


func _send_tables() -> void:
	var lists: Array[PackedVector4Array] = [PackedVector4Array(), PackedVector4Array(), PackedVector4Array(), PackedVector4Array()]
	for list in lists:
		list.resize(MOST_DUSTS)
	var k := 0
	for id: String in DUSTS:
		var d := _dust_of(id)
		lists[0][k] = Vector4(d["life"], d["spread"], d["area"], d["fall"])
		lists[1][k] = Vector4(d["drag"], d["carry"], d["carry_drag"], d["flat"])
		lists[2][k] = Vector4(d["speck"], d["long"], d["wander"], d["floor"])
		lists[3][k] = Vector4(d["glint"], d["turn"], d["solid"], d["shell"])
		k += 1
	var grounds := PackedVector4Array()
	grounds.resize(MOST_DUSTS)
	k = 0
	for kind: String in KINDS:
		grounds[k] = Vector4(KINDS[kind]["glint"], KINDS[kind]["fall"], KINDS[kind]["glow"], 0.0)
		k += 1
	lists.append(grounds)
	# one texture, as the shader reads it: a row for each list
	var data := PackedFloat32Array()
	for list in lists:
		for v in list:
			data.append_array([v.x, v.y, v.z, v.w])
	var table := Image.create_from_data(MOST_DUSTS, lists.size(), false, Image.FORMAT_RGBAF, data.to_byte_array())
	dust_material.set_shader_parameter(&"dust_table", ImageTexture.create_from_image(table))


func _work_out(id: String, kind: String) -> Dictionary:
	var effect: Dictionary = EFFECTS[id]
	var ground_id: String = effect.get("kind", kind)
	var ground: Dictionary = KINDS[ground_id]
	# "": no dust
	var none := str(effect["dust"]) == ""
	var about := _dust_of("puff_dust" if none else str(effect["dust"]))
	about["colours"] = effect.get("colours", about.get("colours", ground["colours"]))
	about["code"] = 0 if none else _dust_code(effect["dust"], ground_id)
	# coloured dust keeps its colour as it glints: its size is below 0, for the shader
	var coloured: bool = effect.has("colours") or (not none and DUSTS[effect["dust"]].has("colours")) or ground.has("vivid")
	about["keep"] = -1.0 if coloured else 1.0
	about["ball"] = effect.has("ball")
	about["slip"] = effect.get("slip", 1.0)
	about["dust_share"] = 1.0 if effect.has("colours") or (not none and DUSTS[effect["dust"]].has("colours")) else ground["dust"]
	about["grounded"] = float(about["floor"]) > 0.0
	about["puff"] = ground["puff"]
	about["puffs"] = {}
	about["lasts"] = about["life"]
	about["puff_share"] = 0.0
	if effect.has("puffs"):
		var puff: Dictionary = PUFF_BASE.duplicate()
		puff.merge(effect["puffs"], true)
		about["puffs"] = puff
		about["puff_share"] = 1.0 if puff.has("colour") else float(ground["puffs"])
		about["lasts"] = maxf(about["life"], puff["life"][1])
	return about


func _make_dust(total: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for k in SPECKS:
		# four corners, none of them where a square's would be
		var turn := random.randf() * TAU
		for c in 4:
			var a := turn + (c + random.randf_range(-0.3, 0.3)) * TAU / 4.0
			var far := random.randf_range(0.38, 0.75)
			points.append(Vector3(cos(a) * far, sin(a) * far, k))
			uvs.append(Vector2(-1 if c in [0, 3] else 1, -1 if c < 2 else 1))
		indices.append_array([k * 4, k * 4 + 1, k * 4 + 2, k * 4, k * 4 + 2, k * 4 + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.use_custom_data = true
	many.mesh = mesh
	many.instance_count = total
	# wide enough for any track, and nothing to work out each frame
	many.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	_buffer.resize(total * STRIDE)
	many.buffer = _buffer
	_dust = MultiMeshInstance3D.new()
	_dust.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_dust.top_level = true
	_dust.multimesh = many
	_dust.material_override = dust_material
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.visible = false
	add_child(_dust)


func _make_spikes(spike: Mesh) -> void:
	if spike == null:
		return
	var tool := SurfaceTool.new()
	tool.append_from(spike, 0, Transform3D(Basis.from_scale(SPIKE_SHAPE), Vector3.ZERO))
	tool.set_material(spike.surface_get_material(0))
	var node := CPUParticles3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.mesh = tool.commit()
	node.emitting = false
	node.visible = false
	node.amount = SPIKES
	node.one_shot = true
	node.explosiveness = 1.0
	node.local_coords = false
	node.lifetime = 0.6
	node.lifetime_randomness = 0.3
	node.spread = 75.0
	node.initial_velocity_min = 3.5
	node.initial_velocity_max = 5.5
	node.gravity = Vector3.DOWN * 13.0
	node.scale_amount_max = 1.3
	node.particle_flag_align_y = true
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_aabb = AABB(Vector3.ONE * -20.0, Vector3.ONE * 40.0)
	add_child(node)
	_spikes.append(node)
	_spike_left.append(0.0)
	_spike_wait.append(0)
	_spike_mine.append(false)
