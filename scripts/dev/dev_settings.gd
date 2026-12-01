extends RefCounted
## Every number the dev panel can change, and where the game reads it. There is no second
## copy: a slider writes the same value the game uses. Defaults are read from the game before
## anything is changed, so they can't go out of date here.
##
## A row is [tab, where, label, unit, the slider's far end (0: worked out), tooltip]. `where`
## is <who>.<name>: pen (every penguin), look (how each is drawn), race, items, fx (the dust and clouds), cam, ai (the
## computer racers' levels), surf (the track's surfaces), cloth, wind, bubble, film (all the bubbles' one material).

const Look := preload("res://scripts/penguin_look.gd")
const ClothPieces := preload("res://scripts/cloth_pieces.gd")
const AiBrain := preload("res://scripts/ai_brain.gd")

const TABS: Array[String] = ["Slide", "Leaning", "Flapping", "Tuck and brake", "Jump and tricks", "On foot", "Start", "Waves", "Launches",
	"Surfaces", "Edges and bumps", "Items", "Protection and flash", "Cloth", "Camera", "Dust", "Computer racers"]

const ROWS := [
	["Dust", "fx.puff_amount", "Clouds: how many", "x", 3, "How many little clouds every trail, landing, boost and snowball leaves. 0: none. 1 (the default): as made. High: thick trails that take more drawing on phones. Changing it clears the dust for a moment."],
	["Dust", "fx.puff_size", "Clouds: size", "x", 4, "How big all those clouds are. 0: none. 1 (the default): as made. High: big clouds that can cover the track and the penguin."],
	["Dust", "fx.dust_amount", "Sparkle: how much", "x", 3, "How many icy specks there are in every effect with sparkling dust. 0: none. 1 (the default): as made. High: thick, glittery dust that takes more drawing on phones. Changing it clears the dust for a moment."],
	["Dust", "fx.dust_size", "Sparkle: size", "x", 4, "How big the icy specks look. 0: none. 1 (the default): as made. High: big flakes that can look like bits of paper."],

	["Slide", "pen.air_slow", "Air slowdown", "per second", 1, "It slows the penguin all the time, even with no hills or friction. 0 is fastest, and 0.1 is how it is now. High: everything feels like moving through water. It changes speeds on every slide, the waves, jumps, time on foot and lap times. It isn't the same as air drag, and it doesn't change the paths of launches. “Steady speed here” in the numbers on screen shows what you'd settle at on this slope."],
	["Slide", "pen.gravity", "Gravity", "m/s²", 0, "How hard everything is pulled down. Low: floaty, slow to speed up, long jumps. High: fast down slopes, heavy, short jumps. Also changes jumps and hills. Launch arcs are set by the track and don't change."],
	["Slide", "pen.drag", "Air drag", "", 0.03, "How much the air slows you, more the faster you go. It decides the speed each slope settles at. Low: keeps getting faster. High: everything feels slow and draggy. Computer racers use it too."],
	["Slide", "pen.turn_rate", "Steering", "radians/s", 0, "How fast you turn with the stick held right over. Low: wide, lazy turns. High: sharp, twitchy turns. Tucking and ice are shares of this."],
	["Slide", "pen.bank_accel", "Bank boost", "m/s²", 0, "The extra push for riding high on the outside of a banked bend, at its strongest. 0: no boost. High: taking the high line is much faster."],
	["Slide", "pen.paddle_accel", "Paddle push", "m/s²", 0, "How hard the penguin pushes itself along when it is slow. Low: slow to get going. High: quickly back up to paddling speed. It stops at the speed below."],
	["Slide", "pen.max_speed", "Top speed", "m/s", 0, "The fastest you can ever go without a boost. Low: cuts off fast slopes. High: only drag holds you back. Boosts have their own top speed below."],
	["Slide", "pen.paddle_speed", "Paddle up to", "m/s", 0, "Below this speed the penguin pushes itself along. High: gentle slopes never feel slow. 0: you can get stuck on flat ice."],
	["Slide", "pen.steer_ramp_speed", "Full steering from", "m/s", 0, "Steering fades out below this speed. Low: turns well even when slow. High: sluggish until you are moving fast."],
	["Slide", "pen.steer_limit_deg", "Steer away from the track", "degrees", 180, "The furthest the stick can point you off the way the track goes. Low: kept nearly straight. High: you can go right across or turn round."],
	["Slide", "pen.turn_back_deg", "Turned back past", "degrees", 180, "Facing further round than this, you are turned back towards the way down. Low: turned back early. High: you can face uphill."],
	["Slide", "pen.air_steer", "Steering in the air", "x", 0, "Steering in ordinary jumps, as a share of normal steering. 0: none. High: turns your jump a lot. It never adds speed. Launches have their own."],
	["Slide", "pen.bank_low_deg", "Bank boost starts at", "degrees", 90, "How steeply the ground must tilt under you, up towards the outside of the bend, before the boost starts. Low: even a slight bank helps. High: only near the top of steep banks."],
	["Slide", "pen.bank_high_deg", "Bank boost full at", "degrees", 90, "How steep the bank must be for the whole boost. Keep it above the one before. The gap between them is how gradually it builds."],
	["Slide", "pen.bank_min_speed", "Bank boost needs", "m/s", 0, "You must be going this fast to get the bank boost. 0: always. High: only when already fast."],
	["Slide", "pen.bank_min_bend", "Bank boost: gentlest bend", "1/m", 0.05, "How tight a bend must be to give any boost (1 divided by its radius). Low: even long, gentle bends. High: only tight ones."],
	["Slide", "pen.bank_full_bend", "Bank boost: full bend", "1/m", 0.1, "How tight a bend must be to give the whole boost. Low: gentle bends count fully. High: only tight bends do."],
	["Slide", "pen.slipstream_accel", "Slipstream push", "m/s²", 0, "The extra push for being close behind another racer. 0: none. High: much easier to catch up and pass."],
	["Slide", "race.slip_far", "Slipstream reach", "m", 0, "How far behind a racer you can be and still get pulled along. High: it works from further back."],
	["Slide", "race.slip_near", "Slipstream: nearest", "m", 0, "Closer than this, there is no slipstream. High: you have to hang back for it."],
	["Slide", "race.slip_lane", "Slipstream width", "m", 0, "How far to the side of the racer ahead you can be. High: easier to find."],
	["Slide", "pen.boost_accel", "Boost push", "m/s²", 0, "How hard the mackerel, sardines and boost pads push you. Low: a gentle shove. High: up to top speed at once."],
	["Slide", "pen.boost_max_speed", "Top speed with a boost", "m/s", 0, "The fastest a boost can take you. It also limits what good landings on the hills can add."],
	["Slide", "pen.pad_time", "Boost pad lasts", "s", 0, "How long a boost pad pushes for. Low: a quick shove. High: boosts you a long way. How hard it pushes is “Boost push”. Only tracks with boost pads use it."],
	["Slide", "pen.finish_friction", "Stopping after the finish", "", 3, "How quickly you slow down after finishing a race. Low: slides on a long way. High: stops almost at once."],

	["Leaning", "look.lean_most", "Biggest lean", "degrees", 90, "How far the body rolls into the hardest turns, including what the animations already do. 0: almost only turns flat, like a compass needle. High: nearly on its side. Only how it looks: speed, steering and hits stay the same."],
	["Leaning", "look.lean_by_steer", "How much steering counts", "x", 2, "How much of the lean comes from the stick. High: leans as soon as you steer, even if you aren't turning much. With the next one, about 1 in all gives the whole lean in a hard turn."],
	["Leaning", "look.lean_by_turn", "How much turning counts", "x", 2, "How much of the lean comes from really changing direction. High: leans when the turn really happens, and comes back if you can't turn any further."],
	["Leaning", "look.lean_in_time", "Time to lean", "s", 2, "How long it takes to lean over. Low: snappy. High: soft and slow. It never goes past and swings back."],
	["Leaning", "look.lean_out_time", "Time to come back", "s", 2, "How long it takes to come back level after a turn. Low: snaps back. High: rolls back slowly."],
	["Leaning", "look.lean_tuck", "Lean while tucked", "x", 2, "How much of the lean there is while tucked, before the weaker steering of a tuck, which makes it smaller too. 0: none. 1: the same rules as when it isn't tucked."],
	["Leaning", "look.lean_foot", "Lean while running", "degrees", 60, "The furthest it leans while running round a turn. 0: stays upright. High: looks like it's falling over."],
	["Leaning", "look.lean_slow", "Lean when slow", "x", 1, "How much of the lean there is when you're going slowly. 0: hardly any lean until you speed up. 1: the same at every speed."],
	["Leaning", "look.lean_full_speed", "Full lean from", "m/s", 0, "The speed where you get the whole lean. Low: leans fully even when slow. High: only when fast."],
	["Leaning", "look.lean_fold", "Inside flipper folds up", "x", 5, "How far the flipper on the inside of a turn folds up out of the ground. Low: it goes into the ground in hard turns. High: it sticks right up."],

	["Flapping", "look.flap_size", "Flap size", "degrees", 45, "How far the flippers flap each way while sliding. 0: still. High: looks like it's trying to fly."],
	["Flapping", "look.flap_rate_slow", "Flaps when slow", "flaps/s", 10, "How fast it flaps at the slower speed below. Low: lazy. High: a blur."],
	["Flapping", "look.flap_rate_fast", "Flaps when fast", "flaps/s", 10, "How fast it flaps at the faster speed below. Less than the one before means it calms down at speed."],
	["Flapping", "look.sweep_most", "Flippers point back", "degrees", 90, "How far back towards the feet the flippers point at full speed. 0: always straight out to the sides. High: flat against the body."],
	["Flapping", "look.sweep_from", "They start moving back at", "m/s", 0, "Slower than this, they stick straight out and flap at the slow rate. High: only fast slides sweep them back."],
	["Flapping", "look.sweep_full", "They're all the way back at", "m/s", 0, "At this speed and above, they're fully back and flap at the fast rate. Keep it above the one before."],
	["Flapping", "look.flap_turn", "Flapping in hard turns", "share", 2, "How much of the flap is left in the hardest turns. Low: the lean is easier to see. 1: the same as going straight."],
	["Flapping", "look.flap_butt", "Flapping on its butt", "share", 2, "How much of both the flap and pointing back there is on its butt. 0: none. 1: the same as on its belly."],
	["Flapping", "look.sweep_time", "Time to point back", "s", 3, "How long the flippers take to follow a change of speed. Low: they can twitch over bumps. High: slow and smooth."],
	["Flapping", "look.flap_ease", "Time to start and stop", "s", 2, "How long flapping and pointing back take to start and stop. Low: sudden. High: gentle."],

	["Tuck and brake", "pen.tuck_drag", "Tuck: drag", "x", 0, "Air drag while tucked, as a share of normal. Low: tucking makes you much faster. 1: tucking changes nothing. Above 1: it slows you down."],
	["Tuck and brake", "pen.tuck_turn", "Tuck: steering", "x", 0, "Steering while tucked, as a share of normal. Low: you can hardly turn. 1: no loss, so you'd always tuck."],
	["Tuck and brake", "pen.brake_drag", "Brake: slows by", "per second", 5, "How much of your speed the full brake takes off each second, on any slope. Low: weak. High: stops you sharply. Each surface has its own brake grip as well."],
	["Tuck and brake", "pen.brake_dead", "Brake: stick needed", "share", 0.95, "How far down the stick must be pulled before it brakes. Low: brakes by accident while steering. High: needs a firm pull."],
	["Tuck and brake", "pen.coyote_time", "Late jump allowed", "s", 2, "After you leave the ground, letting go of the button this soon still makes you jump. Low: strict. High: forgiving. It also decides when a press in the air is a tuck and not a trick."],

	["Jump and tricks", "pen.jump_height", "Jump height", "m", 0, "How high you jump from your belly. Gravity changes how long the jump lasts, but not its height."],
	["Jump and tricks", "pen.flip_rate", "Trick speed", "radians/s", 0, "How fast a trick turns while the button is held. Once round is about 6.3, so 10 is about 0.63 seconds. Low: tricks need a long jump. High: easy to fit several in."],
	["Jump and tricks", "pen.flip_kick", "Speed for each trick", "m/s", 0, "The speed added on a clean landing for each trick, up to three. Short jumps give less. High: tricks are the best way to get faster."],
	["Jump and tricks", "pen.land_kick", "Speed for a clean landing", "m/s", 0, "The speed added for landing cleanly, even with no trick. Short hops give less."],
	["Jump and tricks", "pen.botch_keep", "Speed kept after a botched trick", "share", 1, "How much speed you keep if you land part way through a trick. 0: stops you. 1: only the tumble costs you."],
	["Jump and tricks", "pen.land_tolerance", "Landing forgiveness", "radians", 3.2, "How far from level you can land without botching it. Low: must be almost flat. High: you can hardly fail."],
	["Jump and tricks", "pen.flip_grace", "Late press forgiveness", "radians", 6.3, "A trick that has only just started when you land becomes a tuck, not a botch. High: kinder to late presses."],
	["Jump and tricks", "pen.flip_level_rate", "Levelling out", "radians/s", 0, "How fast you come back level after letting go. High: safer to let go late."],
	["Jump and tricks", "pen.land_min_air", "Landing speed: shortest jump", "s", 0, "Jumps shorter than this add no landing speed. Low: every hop pays. High: only big jumps do."],
	["Jump and tricks", "pen.land_full_air", "Landing speed: full jump", "s", 0, "Jumps this long or longer get all the landing speed. Keep it above the one before."],
	["Jump and tricks", "pen.butt_drag", "On its butt: drag", "x", 0, "Air drag on its butt, against its belly. Above 1 it is slower, so getting back on the belly is worth it."],
	["Jump and tricks", "pen.cheer_time", "Cheer lasts", "s", 0, "How long the cheer after a trick or a hit is shown. Only how it looks."],
	["Jump and tricks", "look.hop_height", "Butt to belly hop", "m", 0, "How high the small hop looks when it rolls onto its belly. Only how it looks: the physics doesn't hop."],

	["On foot", "pen.run_speed", "Running speed", "m/s", 0, "How fast a full push of the stick runs. It decides how long flat parts and run-ups take. Very high values make the legs slide, because their speed is limited."],
	["On foot", "pen.foot_jump_height", "Jump height on foot", "m", 0, "How high a jump on foot goes. Below about 0.7 it can't get up the steps."],
	["On foot", "pen.foot_accel", "Getting going", "m/s²", 0, "How quickly you get up to speed and change direction. Low: heavy and slippery. High: instant. Each surface's foot grip changes it too."],
	["On foot", "pen.foot_stop", "Stopping", "m/s²", 0, "How quickly you stop when you let go of the stick. Low: skids. High: stops dead."],
	["On foot", "pen.dive_speed", "Dive speed", "m/s", 0, "The speed a dive onto the belly starts at (or what you were already doing, if that's more)."],
	["On foot", "pen.dive_hop", "Dive hop", "m/s", 0, "How hard a dive jumps up. Low: flat. High: a big leap."],
	["On foot", "pen.foot_air_accel", "Steering a jump on foot", "m/s²", 0, "How much the stick moves you in the air on foot. 0: none."],
	["On foot", "pen.tap_time", "Tap for a jump, hold for a dive", "s", 2, "Let go sooner than this to jump. Hold longer, while moving, to dive. Low: easy to dive by accident. High: you have to hold longer to dive."],
	["On foot", "pen.dive_min_speed", "Dive needs", "m/s", 0, "You must be moving this fast to dive. Slower than this, letting go jumps. The big dive off the start platform needs it too."],
	["On foot", "pen.dive_time", "Stay down after a dive", "s", 0, "How long a dive keeps you on your belly before you can stand up."],
	["On foot", "pen.belly_time", "Stay down after falling", "s", 0, "The same, after any other fall onto your belly."],
	["On foot", "pen.stand_speed", "Stand up below", "m/s", 0, "Slow down to less than this on gentle ground you can walk on, and you stand up. High: stands up while still sliding quite fast."],
	["On foot", "pen.drop_speed", "Knocked off its feet above", "m/s", 0, "Faster than this, it can't stay on its feet. Keep it well above standing up, or it can flick between the two."],
	["On foot", "pen.stand_slope_deg", "Stand up on slopes under", "degrees", 90, "The steepest ground it will stand up on. Keep it below the next one, or it can flick between the two."],
	["On foot", "pen.slide_slope_deg", "Slips over on slopes over", "degrees", 90, "Ground steeper than this takes it off its feet."],
	["On foot", "pen.stand_delay", "Wait before standing", "s", 3, "How long it must be slow before it stands up. High: fewer surprise stand-ups."],
	["On foot", "pen.slip_delay", "Wait before slipping", "s", 3, "How long ground that's too steep takes to make it slip over."],
	["On foot", "pen.fall_delay", "Wait before falling", "s", 3, "How long it can be in the air, over ground it can't stand on, before it goes down."],
	["On foot", "pen.foot_blend", "Walking fades in over", "s", 3, "How gradually the stick starts to walk after standing up. High: softer, but slower to react."],
	["On foot", "pen.stick_release", "Stick must come back to", "share", 1, "After standing up, a stick still pulled down for braking does nothing until it comes back this far. Low: it must be nearly let go."],
	["On foot", "pen.stick_dead", "Stick dead zone", "share", 0.95, "How far the stick must move before you walk. Low: reacts to tiny moves. High: needs a firm push."],

	["Start", "pen.start_early", "Good start from", "s", 0, "Hold the button at least this long before GO for a good start. The closer this is to the next one, the harder it is. Use “Race from the start” in Tools to try it."],
	["Start", "pen.start_late", "Spin-out after", "s", 0, "Hold longer than this before GO and you spin out. The best start is halfway between the two."],
	["Start", "pen.dash_speed_low", "Good start: least speed", "m/s", 0, "Your running speed after a good start that was only just in time."],
	["Start", "pen.dash_speed_high", "Good start: most speed", "m/s", 0, "Your running speed after a perfect start."],
	["Start", "pen.dash_time_low", "Good start: shortest", "s", 0, "How long the speed lasts after a good start that was only just in time."],
	["Start", "pen.dash_time_high", "Good start: longest", "s", 0, "How long it lasts after a perfect start."],
	["Start", "pen.start_spin_time", "Spin-out lasts", "s", 0, "How long you slip on the spot for holding too long."],
	["Start", "pen.edge_near", "Edge jump: distance", "m", 0, "Jump this close to the platform's edge for extra speed. Nearer gives more. High: easier."],
	["Start", "pen.edge_kick", "Edge jump: speed", "m/s", 0, "The most speed a jump right at the edge adds, if you land cleanly. 0: no reward."],

	["Waves", "pen.wave_down", "Holding: pull downhill", "x", 0, "How hard the down side of a hill pulls while the button is held. 1 is real. High: good timing builds up speed faster."],
	["Waves", "pen.wave_up", "Holding: pull uphill", "x", 0, "How hard the up side slows you while the button is held. Keep it well above the one before, or holding all the way is best and timing doesn't matter."],
	["Waves", "pen.wave_light", "Not holding: pull", "x", 0, "How hard hills pull, both up and down, when the button isn't held. Low: hills hardly change your speed."],
	["Waves", "pen.wave_bonus", "Bonus for a good landing", "m/s", 0, "The speed added for each smooth, timed landing in a row: one, then two, and so on. 0: none. High: a rhythm quickly gets very fast."],
	["Waves", "pen.wave_smooth_deg", "Smooth landing within", "degrees", 90, "How closely you must line up with the down side when you land. Low: only perfect landings. High: almost any landing."],
	["Waves", "pen.wave_margin", "Timing forgiveness", "s", 1, "A landing counts as if it was this much earlier or later, if that's better. It never moves you. High: kinder to late presses."],
	["Waves", "pen.wave_fly_heavy", "Weight in the air, holding", "x", 0, "How quickly you come down when you hold. High: dives onto the down side sooner. It doesn't add speed by itself."],
	["Waves", "pen.wave_fly_light", "Weight in the air, not holding", "x", 0, "How quickly you come down when you don't hold. Low: floats further."],
	["Waves", "pen.wave_stick", "Grip over the tops", "m/s²", 0, "How well it stays on the ground over the tops. Low: flies off easily. High: needs more speed to take off."],
	["Waves", "pen.wave_cap", "Bonus stops growing after", "landings", 20, "How many good landings in a row keep making the bonus bigger."],
	["Waves", "pen.wave_min_air", "Shortest flight for the bonus", "s", 3, "Flights shorter than this get no bonus. Low: small skips pay too, and pressing quickly over and over can work."],
	["Waves", "pen.wave_keep_least", "Rough landing keeps at least", "share", 1, "How much speed the worst landing keeps. Low: bad timing hurts a lot."],
	["Waves", "pen.wave_keep_most", "Rough landing keeps at most", "share", 1, "How much speed a landing that's only a little rough keeps. Keep it above the one before."],
	["Waves", "pen.wave_past", "No tricks for this far after", "m", 50, "For this far past the last hill, a press in the air still means “come down sooner”, not a trick."],

	["Launches", "pen.arc_steer_speed", "Steering to the side", "m/s", 0, "How fast the stick moves you sideways during a launch. 0: none. It never moves you past the safe limit, 7 m from the middle."],
	["Launches", "pen.arc_land_share", "Landing speed", "x", 0, "How much of the track's planned landing speed you land with. Low: a slow landing. High: fast away from it. It doesn't change the launch's path or time."],
	["Launches", "pen.arc_blend_time", "Easing onto the launch", "s", 2, "How long it takes to ease from where you were onto the launch's path. 0: snaps. High: drifts onto it."],
	["Launches", "cam.arc_up_deg", "Camera looks up at most", "degrees", 89, "How far the camera tips up as you go up. Low: stays level. High: follows the climb, but you see mostly sky."],
	["Launches", "cam.arc_down_deg", "Camera looks down at most", "degrees", 89, "How far the camera tips down as you come down. Low: it's harder to see the landing. High: looks steeply down at it."],

	["Edges and bumps", "surf.edge.friction", "Soft edge: friction", "", 5, "How much the soft strip at the edges slows you. Low: no real penalty for going wide. High: it nearly stops you."],
	["Edges and bumps", "pen.bump_speed", "Hard bump: speed lost", "m/s", 0, "Lose more speed than this at once to something solid, on foot or on your butt, and you tumble. Low: even small bumps knock you over. High: almost nothing does."],
	["Edges and bumps", "pen.tumble_time", "Tumble lasts", "s", 0, "How long a tumble lasts before you're in control again. The roll speeds up or slows down to fit."],
	["Edges and bumps", "pen.tumble_up_at", "Earliest up from a tumble", "s", 0, "When a slow tumble on gentle ground can end on its feet. Best with the roll at about 0.58 seconds, when it's upright."],
	["Edges and bumps", "race.off_after", "Put back after going off for", "s", 0, "How long you can be off the course, or past a gate you missed, before you're put back."],
	["Edges and bumps", "race.stuck_after", "Put back when stuck for", "s", 0, "How long you can hardly move, on your belly or butt, before you're put back."],

	["Items", "items.dash_time", "Dash lasts", "s", 0, "How long one mackerel, or one sardine, pushes you. How hard is “Boost push” in the Slide tab."],
	["Items", "race.ball_faster", "Snowball: extra speed", "m/s", 0, "How much faster a snowball goes than whoever threw it. High: it arrives quickly and is hard to dodge."],
	["Items", "items.puff_radius", "Pufferfish: blast size", "m", 0, "How far the burst reaches. The ring on the ground shows it."],
	["Items", "items.slick_radius", "Squid ink: size that hits", "m", 0, "How close to the middle of the ink you slip. This doesn't change how big it looks, which is further down."],
	["Items", "items.small_time", "Shrimp: small for", "s", 0, "How long the other racers stay small and slow."],
	["Items", "items.ice_time", "Ice crown lasts", "s", 0, "How long you stay as ice: faster, can't be hit, and knocking over anyone you touch."],
	["Items", "pen.foot_dash_speed", "Dash on foot: speed", "m/s", 0, "How fast the mackerel or sardines make you run when you're on foot."],
	["Items", "pen.foot_dash_share", "Dash on foot: length", "x", 0, "How long a dash lasts on foot, compared with one on your belly."],
	["Items", "race.ball_life", "Snowball: rolls for", "s", 0, "How long a snowball rolls before it breaks. How far it goes also depends on its speed."],
	["Items", "race.ball_least", "Snowball: slowest", "m/s", 0, "The slowest a thrown snowball rolls, however slow you are."],
	["Items", "items.puff_throw", "Pufferfish: thrown this far", "m", 0, "How far ahead it lands when you're standing still. It's thrown further the faster you go, so it keeps ahead of you."],
	["Items", "items.puff_flight", "Pufferfish: time in the air", "s", 0, "How long it takes to land. High: easier to see and dodge, and it lands further ahead the faster you go."],
	["Items", "items.puff_time", "Pufferfish: puffs up for", "s", 0, "How long it swells before it bursts. Low: hardly any warning."],
	["Items", "items.puff_direct", "Pufferfish: touch distance", "m", 0, "Getting this close sets it off early. The penguin's own half metre is added to it."],
	["Items", "items.puff_arc", "Pufferfish: throw height", "m", 0, "How high it goes through the air. It still lands in the same place."],
	["Items", "items.slick_life", "Squid ink: lasts", "s", 0, "How long ink stays on the track."],
	["Items", "items.slick_scale", "Squid ink: looks this big", "x", 0, "How big the ink looks. It doesn't change where it hits, so keep the two about the same."],
	["Items", "items.slick_behind", "Squid ink: left behind by", "m", 0, "How far behind you the ink lands. Low: right under you."],
	["Items", "items.slick_clear", "Squid ink: safe until", "m", 0, "Your own ink can't hit you until you've been this far away from it."],
	["Items", "items.slick_cap", "Squid ink: most on the track", "", 60, "When there are more than this, the oldest one disappears. A big number can slow a phone down."],
	["Items", "pen.small_scale", "Small: size", "x", 3, "How big a shrunk penguin looks. Its solid shape stays the same, so it can't get stuck in the ground."],
	["Items", "pen.small_speed", "Small: top speed", "x", 3, "The speed a shrunk penguin settles at, against normal. Low: the shrimp hurts more. 1: it's only smaller."],
	["Items", "pen.size_time", "Small: time to change", "s", 0, "How long it takes to shrink, and to grow back."],
	["Items", "items.shrink_gap", "Shrimp: wait between uses", "s", 0, "The least time between two shrimp, for everyone in the race. 0: no wait."],
	["Items", "pen.ice_drag", "Ice: drag", "x", 0, "Air drag as ice, against normal. Low: much faster."],
	["Items", "pen.ice_slip", "Ice: friction", "x", 0, "Friction as ice, against normal. Low: slides easily over snow and the edges."],
	["Items", "pen.ice_turn", "Ice: steering", "x", 0, "Steering as ice, against normal. Low: harder to control."],
	["Items", "pen.ice_run", "Ice: running", "x", 0, "Running speed as ice, against normal."],
	["Items", "pen.ice_grip", "Ice: foot grip", "x", 0, "Grip on foot as ice, against normal. Low: skids around."],
	["Items", "items.ice_touch", "Ice: touch distance", "m", 0, "How close someone must be to ice to be knocked over."],
	["Items", "pen.ice_warning", "Ice: flickers for the last", "s", 0, "How long it flickers before it ends. Only how it looks."],
	["Items", "items.wait_usual", "Bubble comes back after", "s", 0, "How long a popped bubble takes to come back. 0: straight away."],
	["Items", "items.wait_strong", "Bubble: after a strong item", "s", 0, "The same, after a shrimp or an ice crown."],
	["Items", "items.touch_reach", "Bubble: pick-up distance", "m", 0, "How close you must get to pop a bubble. High: easier to pick up."],
	["Items", "items.bubble_shadows", "Bubble shadows", "", 0, "Soft shadows on the ground under bubbles. Turn this off first if your phone is slow."],
	["Items", "film.wobble_amount", "Bubble: wobble all the time", "x", 4, "How far bubbles bulge and stretch all the time. 0: still and round. High: big, jelly-like shapes that can disappear at the edge of the screen. How close you must get to pop one doesn't change."],
	["Items", "film.wobble_speed", "Bubble: wobble speed", "x", 4, "How fast they wobble. Low: slow and lazy. High: quick and shaky. The shape jumps once each time you change this."],
	["Items", "film.wobble_variety", "Bubble: wobble variety", "x", 4, "How uneven and different from each other the wobbles are. Low: smooth and alike. High: lumpier."],
	["Items", "film.jiggle_strength", "Bubble: burst of wobble", "x", 4, "How big the extra wobble is when the food inside changes or someone rushes past. 0: no extra wobble."],
	["Items", "items.swap_jiggle", "Bubble: wobble on a change", "share", 1, "How much a bubble wobbles when the food inside changes. 0: none."],
	["Items", "items.jiggle_reach", "Bubble: wobbles within", "m", 0, "How close you must rush past, when you can't take it, to make it wobble. High: wobbles from further away."],
	["Items", "items.jiggle_speed", "Bubble: wobbles above", "m/s", 0, "How fast you must be going past to make it wobble. 0: at any speed."],
	["Items", "bubble.jiggle_fade", "Bubble: wobble dies away", "per second", 0, "How quickly a wobble stops. Low: jelly-like. High: one short shake."],
	["Items", "bubble.pop_time", "Bubble: pop lasts", "s", 0, "How long the skin takes to burst. Low: a quick snap. High: slow motion."],
	["Items", "items.grow_time", "Bubble: grows back over", "s", 0, "How long a new bubble takes to grow to full size."],
	["Items", "items.swing_deg", "Food: swing", "degrees", 180, "How far the food inside turns each way. 0: always side-on to you."],
	["Items", "items.swing_rate", "Food: swings a second", "per second", 0, "How often the food swings back and forth."],

	["Protection and flash", "pen.safe_time", "Protected after a hit for", "s", 0, "How long you can't be hit after you're back in control. You flash the whole time. 0: you can be hit again straight away. High: hits feel fairer, but items matter less."],
	["Protection and flash", "pen.stun_time", "Spin-out lasts", "s", 0, "How long a hit on your belly makes you spin out."],
	["Protection and flash", "pen.stun_keep", "Speed kept after a hit", "share", 1, "How much speed you keep after a hit. 0: stops you. 1: only the time spinning costs you."],
	["Protection and flash", "look.flash_rate", "Flashes a second", "per second", 3, "How often you flash while protected. 0: no flash at all."],
	["Protection and flash", "look.flash_peak", "How see-through", "share", 1, "How many of the tiny squares disappear at the middle of each flash. 0: none. 1: the penguin vanishes for a moment."],
	["Protection and flash", "look.flash_share", "How long each flash takes", "share", 1, "How much of each flash isn't solid. Low: short blinks. High: hardly ever solid."],
	["Protection and flash", "look.flash_end", "Solid by the end over", "s", 2, "How long the last flash takes to turn solid. High: you can see sooner that the protection is running out."],

	["Cloth", "cloth.on", "Moving clothes", "", 0, "Makes the cape, the ends of the scarf and the hat's bobble move. When off, they keep their own shape. Turning it off saves some of the phone's work."],
	["Cloth", "wind.speed", "Wind: speed", "m/s", 40, "How strong the wind is. Only clothes feel it, never the penguin. Your own speed blows on them too, and usually matters more."],
	["Cloth", "wind.gusts", "Wind: gusts", "share", 1, "0: a steady wind. 1: it comes and goes completely."],
	["Cloth", "cloth.cape.face", "Cape: caught by the wind", "1/m", 15, "How hard air pushes the cape when it blows straight onto it. Low: heavy. High: fills like a sail."],
	["Cloth", "cloth.cape.flutter", "Cape: flutter", "x", 8, "How much the cape ripples in the wind. 0: smooth."],
	["Cloth", "cloth.cape.gravity", "Cape: weight", "x", 5, "How heavy the cape is. Low: floats. High: hangs straight down."],
	["Cloth", "cloth.cape.spring", "Cape: holds its shape", "1/s²", 100, "How hard it goes back to the shape it was made in. Low: loose. High: stiff."],
	["Cloth", "cloth.cape.damping", "Cape: settles", "per second", 15, "How quickly any movement dies away. Low: keeps swinging. High: slow and calm."],
	["Cloth", "cloth.cape.swing", "Cape: swings up to", "degrees", 120, "How far the top of the cape can swing from its usual place. Very high: it can go through the body."],
	["Cloth", "cloth.cape.carry", "Cape: moves with the body", "share", 1, "How much of the body's own rocking just carries the cape with it. Low: the hem whips about when running. High: calmer, but less alive."],
	["Cloth", "cloth.scarf.face", "Scarf: caught by the wind", "1/m", 15, "How hard air pushes on the ends of the scarf. Low: heavy. High: streams out behind you."],
	["Cloth", "cloth.scarf.flutter", "Scarf: flutter", "x", 8, "How much the ends ripple in the wind. 0: smooth."],
	["Cloth", "cloth.scarf.gravity", "Scarf: weight", "x", 5, "How heavy the ends are. Low: float. High: hang straight down."],
	["Cloth", "cloth.scarf.spring", "Scarf: holds its shape", "1/s²", 100, "How hard the ends go back to their own shape. High: stiff."],
	["Cloth", "cloth.scarf.damping", "Scarf: settles", "per second", 15, "How quickly the ends stop moving. Low: keep swinging."],
	["Cloth", "cloth.hat.spring", "Bobble: stiffness", "1/s²", 1500, "How firmly the bobble is held up. Low: it flops about. High: hardly moves."],
	["Cloth", "cloth.hat.damping", "Bobble: settles", "per second", 25, "How quickly the bobble stops. Low: keeps wobbling. High: one small nod."],

	["Camera", "cam.distance", "Distance", "m", 0, "How far behind you the camera is. Low: you fill the screen. High: you see more, but it feels slower. It gets closer when you're small."],
	["Camera", "cam.height", "Height", "m", 0, "How high above you the camera is. Low: dramatic, but it hides the track. High: you can see more of what's coming."],
	["Camera", "cam.portrait_tilt_deg", "Looks down: upright phone", "degrees", 60, "How far the camera tips down when the phone is upright. Low: more sky. High: more track, but less of what's far away."],
	["Camera", "cam.base_fov", "View when slow", "degrees", 170, "How wide the view is when you're slow. High: wider, and it feels faster."],
	["Camera", "cam.fast_fov", "View at full speed", "degrees", 170, "How wide the view is at full speed. The bigger the gap from the slow view, the stronger the feeling of speed."],
	["Camera", "cam.turn_speed", "Turns to follow", "per second", 0, "How quickly the camera swings round after you. Low: lazy. High: stiff, and can make people feel sick."],
	["Camera", "cam.tilt_deg", "Looks down: sideways phone", "degrees", 60, "The same as the upright setting, for a sideways phone or a PC."],
	["Camera", "cam.portrait_fov", "Extra view: upright phone", "degrees", 100, "How much wider the view is on an upright phone, which shows less at the sides."],
	["Camera", "cam.surge_fov", "Extra view in a boost", "degrees", 100, "How much the view widens during a boost, a slipstream or a bank boost. 0: no effect."],
	["Camera", "cam.full_speed", "Full speed is", "m/s", 0, "The speed that gives the widest view and the greatest distance. Low: it feels fast early."],
	["Camera", "cam.fast_distance", "Extra distance when fast", "m", 0, "How much further back the camera goes at full speed. 0: none."],
	["Camera", "cam.look_ahead", "Looks ahead", "m", 60, "How far in front of you the camera looks. Low: at you. High: at the track ahead."],
	["Camera", "cam.foot_distance", "On foot: distance", "m", 0, "How far back the camera is when you're on foot."],
	["Camera", "cam.foot_height", "On foot: height", "m", 0, "How high the camera is when you're on foot."],
	["Camera", "cam.foot_ease", "On foot: changes over", "s", 0, "How long the camera takes to change between on foot and sliding. Low: a sudden change."],
	["Camera", "cam.foot_turn_deg", "On foot: fastest turn", "degrees/s", 360, "The fastest the camera turns when you're on foot. High: follows quickly, but it can be hard to walk straight."],
	["Camera", "cam.wave_follow", "Hills: rises and falls", "share", 1, "How much the camera goes up and down with the hills. 0: stays steady. 1: follows every hill and can make people feel sick."],
	["Camera", "cam.wave_look", "Hills: looks further ahead", "m", 60, "How much further ahead the camera looks on the hills, to show where you'll land."],
	["Camera", "cam.clearance", "Keep above the ground", "m", 0, "The closest the camera gets to the ground. Low: it can dip into bumps. High: it gets pushed up in dips."],

	["Computer racers", "ai.easy.pace.0", "Easy: slowest racer's drag", "x", 0, "The slowest racer's drag, against yours, on easy. Higher is slower. 1 is the same as you. This can't be tried yet: computer racers don't work on the new track."],
	["Computer racers", "ai.easy.pace.1", "Easy: fastest racer's drag", "x", 0, "The same, for the fastest racer. The others are spread between the two."],
	["Computer racers", "ai.normal.pace.0", "Normal: slowest racer's drag", "x", 0, "The slowest racer's drag, against yours, on normal. Higher is slower. This can't be tried yet."],
	["Computer racers", "ai.normal.pace.1", "Normal: fastest racer's drag", "x", 0, "The same, for the fastest racer. Below 1 is faster than you. This can't be tried yet."],
	["Computer racers", "ai.hard.pace.0", "Hard: slowest racer's drag", "x", 0, "The slowest racer's drag, against yours, on hard. Higher is slower. This can't be tried yet."],
	["Computer racers", "ai.hard.pace.1", "Hard: fastest racer's drag", "x", 0, "The same, for the fastest racer. Below 1 is faster than you. This can't be tried yet."],
	["Computer racers", "ai.easy.catch_up", "Easy: waits for you", "x", 0, "How much racers slow down when they're ahead of you, and speed up when they're behind. 0: they race at their own pace. High: always close. This can't be tried yet."],
	["Computer racers", "ai.normal.catch_up", "Normal: waits for you", "x", 0, "The same, on normal. This can't be tried yet."],
	["Computer racers", "ai.hard.catch_up", "Hard: waits for you", "x", 0, "The same, on hard. This can't be tried yet."],
	["Computer racers", "ai.easy.items", "Easy: uses items well", "share", 1, "How often they use an item at a good moment, and dodge one. 0: never. 1: always. This can't be tried yet."],
	["Computer racers", "ai.normal.items", "Normal: uses items well", "share", 1, "The same, on normal. This can't be tried yet."],
	["Computer racers", "ai.hard.items", "Hard: uses items well", "share", 1, "The same, on hard. This can't be tried yet."],
	["Computer racers", "ai.easy.wave", "Easy: hill timing is out by", "s", 2, "How early or late they can be on the hills. 0: perfect. High: they lose a lot of speed there. This can't be tried yet."],
	["Computer racers", "ai.normal.wave", "Normal: hill timing is out by", "s", 2, "The same, on normal. This can't be tried yet."],
	["Computer racers", "ai.hard.wave", "Hard: hill timing is out by", "s", 2, "The same, on hard. This can't be tried yet."],
	["Computer racers", "ai.easy.flips", "Easy: does tricks", "share", 1, "How often they try a trick when there's time. This can't be tried yet."],
	["Computer racers", "ai.normal.flips", "Normal: does tricks", "share", 1, "The same, on normal. This can't be tried yet."],
	["Computer racers", "ai.hard.flips", "Hard: does tricks", "share", 1, "The same, on hard. This can't be tried yet."],
]

## The only numbers that are limited, with why (lowest, highest, reason).
const LIMITS := {
	"fx.puff_amount": [0.0, 3.0, "room is only made for three times as many"],
	"fx.dust_amount": [0.0, 3.0, "room is only made for three times as many"],
	"fx.puff_size": [0.0, 4.0, "bigger would fill the screen"],
	"fx.dust_size": [0.0, 4.0, "bigger would fill the screen"],
	"pen.steer_ramp_speed": [0.01, INF, "the game divides by it"],
	"pen.bank_full_bend": [0.0001, INF, "the game divides by it"],
	"pen.max_speed": [1.0, 150.0, "faster than that, it can go through the ground"],
	"pen.boost_max_speed": [1.0, 150.0, "faster than that, it can go through the ground"],
	"pen.gravity": [0.0, 200.0, "more can push it through the ground"],
	"pen.brake_dead": [0.0, 0.95, "at 1 the brake could never be used"],
	"pen.stick_dead": [0.0, 0.95, "at 1 you could never walk"],
	"pen.start_late": [0.05, INF, "the game divides by it"],
	"pen.start_spin_time": [0.05, INF, "the game divides by it"],
	"pen.stun_time": [0.05, INF, "the game divides by it"],
	"pen.tumble_time": [0.05, INF, "the game divides by it"],
	"pen.small_scale": [0.05, 5.0, "at 0 there is nothing to draw"],
	"pen.small_speed": [0.1, 5.0, "the game divides by it"],
	"race.slip_lane": [0.1, INF, "the game divides by it"],
	"race.ball_faster": [0.0, 300.0, "faster ones can skip past racers"],
	"items.puff_flight": [0.05, INF, "the game divides by it"],
	"items.puff_time": [0.05, INF, "the game divides by it"],
	"items.grow_time": [0.02, INF, "the game divides by it"],
	"items.slick_scale": [0.05, INF, "at 0 there is nothing to draw"],
	"items.slick_cap": [1.0, 200.0, "more would slow the game down"],
	"items.swing_rate": [0.0, 3.0, "faster could bother people sensitive to flickering"],
	"bubble.pop_time": [0.02, INF, "the game divides by it"],
	"look.flash_rate": [0.0, 3.0, "more than 3 flashes a second can be dangerous for some people"],
	"look.flap_size": [0.0, 90.0, "more would go through the body"],
	"look.flap_rate_slow": [0.0, 10.0, "faster is only a blur"],
	"look.flap_rate_fast": [0.0, 10.0, "faster is only a blur"],
	"look.sweep_most": [0.0, 90.0, "more would go through the body"],
	"look.flap_turn": [0.0, 2.0, "more would go through the body"],
	"look.flap_butt": [0.0, 2.0, "more would go through the body"],
	"look.flash_peak": [0.0, 1.0, "it's a share"],
	"look.flash_share": [0.01, 1.0, "the game divides by it"],
	"look.flash_end": [0.01, INF, "the game divides by it"],
	"cam.full_speed": [1.0, INF, "the game divides by it"],
	"cam.base_fov": [5.0, 120.0, "the picture breaks near 180 with the extras added"],
	"cam.fast_fov": [5.0, 120.0, "the picture breaks near 180 with the extras added"],
	"cam.surge_fov": [0.0, 25.0, "the picture breaks near 180 with the rest added"],
	"cam.portrait_fov": [0.0, 25.0, "the picture breaks near 180 with the rest added"],
	"cam.distance": [0.5, INF, "any closer is inside the penguin"],
	"cam.foot_distance": [0.5, INF, "any closer is inside the penguin"],
	"cam.arc_up_deg": [0.0, 80.0, "the picture can turn over near 90"],
	"cam.arc_down_deg": [0.0, 80.0, "the picture can turn over near 90"],
	"wind.gusts": [0.0, 1.0, "it's a share"],
	"cloth.cape.carry": [0.0, 1.0, "it's a share"],
	"cloth.cape.swing": [0.0, 170.0, "more would turn it inside out"],
	"cloth.cape.spring": [0.0, 1500.0, "more makes the cloth shake"],
	"cloth.scarf.spring": [0.0, 1500.0, "more makes the cloth shake"],
	"cloth.hat.spring": [0.0, 1500.0, "more makes the cloth shake"],
	"cloth.cape.damping": [0.0, 30.0, "more makes the cloth shake"],
	"cloth.scarf.damping": [0.0, 30.0, "more makes the cloth shake"],
	"cloth.hat.damping": [0.0, 30.0, "more makes the cloth shake"],
}

## Surfaces' own settings: [name, label, far end, tooltip].
const SURFACE := [
	["friction", "friction", 3.0, "How much it slows you on your belly. Low: slides for ever. High: stops you. It also decides how steep a slope has to be before you start to slide."],
	["brake", "brake grip", 5.0, "The extra friction with the brake full on. Low: you can't stop on slopes. High: holds you on steep ones."],
	["foot_grip", "grip on foot", 5.0, "How well your feet grip to start, stop and turn. 1 is firm ground. Low: skids around like ice."],
]


signal changed

var main: Node
## key -> {tab, label, unit, most, tip, default, value}
var all := {}
var order: Array[String] = []
var presets := {}

var _waiting := {}
var _film_material: ShaderMaterial


func _init(owner: Node) -> void:
	main = owner


## Where the dev page keeps its files: apart from the player's save, and from a test's.
static func file(name: String) -> String:
	var folder := "user://dev_test" if OS.get_cmdline_user_args().has("--dev-test") else "user://dev"
	DirAccess.make_dir_recursive_absolute(folder)
	return folder.path_join(name)


## Call once the first race is made, before anything is changed: it reads the defaults.
func read_defaults() -> void:
	for row: Array in ROWS:
		_add(row[0], row[1], row[2], row[3], float(row[4]), row[5])
	var surfaces: Dictionary = main.track.data.surfaces
	for id: String in surfaces:
		for line: Array in SURFACE:
			if id == "edge" and line[0] == "friction":
				continue  # it's in Edges and bumps
			if surfaces[id].has(line[0]):
				_add("Surfaces", "surf.%s.%s" % [id, line[0]], "%s: %s" % [id.capitalize(), line[1]], "", line[2], line[3])
	presets = _read(file("presets.json"))
	# what is kept is plain {key: value}, so a setting that no longer exists is left out
	var kept := _read(file("current.json"))
	for key: String in kept:
		if all.has(key):
			_take(key, kept[key])
	apply_all()


func _add(tab: String, key: String, label: String, unit: String, most: float, tip: String) -> void:
	var value: Variant = _get_now(key)
	if value == null:
		push_error("Dev panel: nothing called %s" % key)
		return
	var start: Variant = value if value is bool else float(value)
	if most <= 0.0 and not value is bool:
		most = maxf(absf(float(value)) * 6.0, 1.0)
	all[key] = {"tab": tab, "label": label, "unit": unit, "most": most, "tip": tip, "default": start, "value": start, "whole": value is int}
	order.append(key)


func is_changed(key: String) -> bool:
	var row: Dictionary = all[key]
	return row["value"] != row["default"] if row["default"] is bool else not is_equal_approx(row["value"], row["default"])


func count(tab := "") -> int:
	var n := 0
	for key in order:
		n += int((tab == "" or all[key]["tab"] == tab) and is_changed(key))
	return n


func put(key: String, value: Variant) -> void:
	if _take(key, value):
		_apply(key)
		save_soon()


func reset(key: String) -> void:
	put(key, all[key]["default"])


func reset_all() -> void:
	for key in order:
		all[key]["value"] = all[key]["default"]
	apply_all()
	save_soon()


## Remembers a value if it makes sense. False if it doesn't.
func _take(key: String, value: Variant) -> bool:
	var row: Dictionary = all[key]
	if row["default"] is bool:
		if not value is bool:
			return false
		row["value"] = value
		return true
	if not (value is float or value is int) or not is_finite(float(value)):
		return false
	var limit: Array = LIMITS.get(key, [0.0, INF])
	value = clampf(float(value), float(limit[0]), float(limit[1]))
	row["value"] = roundf(value) if row["whole"] else value
	return true


## Why a number is limited, or "".
func limit_text(key: String) -> String:
	if not LIMITS.has(key):
		return "" if all[key]["default"] is bool else "It can't go below 0."
	var limit: Array = LIMITS[key]
	if is_inf(limit[1]):
		return "It can't go below %s: %s." % [show(limit[0]), limit[2]]
	return "Kept between %s and %s: %s." % [show(limit[0]), show(limit[1]), limit[2]]


static func show(value: Variant) -> String:
	if value is bool:
		return "on" if value else "off"
	var v := float(value)
	var places := 1 if absf(v) >= 100.0 else (5 if absf(v) < 0.1 else 3)
	var out := String.num(v, places)
	return out.rstrip("0").rstrip(".") if out.contains(".") else out


# ---------------------------------------------------------------- where each one lives

## Everything a setting is read from: [object or dictionary, name], one for each.
func _homes(key: String) -> Array:
	var parts := key.split(".")
	var name := parts[parts.size() - 1]
	var homes: Array = []
	match parts[0]:
		"pen", "look":
			for node: Node in main.get_tree().get_nodes_in_group(&"penguin"):
				homes.append([node if parts[0] == "pen" else node.look, name])
		"race":
			homes.append([main.race, name])
		"fx":
			homes.append([main.race.fx, name])
		"items":
			homes.append([main.race.items, name])
		"cam":
			homes.append([main.cam, name])
		"bubble":
			for bubble: Dictionary in main.race.items.bubbles:
				homes.append([bubble["film"], name])
		"wind":
			homes.append([Look.wind, name])
		"surf":
			# (the other track may not have this one)
			if main.track.data.surfaces.has(parts[1]):
				homes.append([main.track.data.surfaces[parts[1]], name])
		"cloth":
			if parts.size() > 2:
				homes.append([ClothPieces.TABLE[parts[1]], name])
		"ai":
			var level: Dictionary = AiBrain.LEVELS[parts[1]]
			homes.append([level, name] if parts.size() == 3 else [level[parts[2]], int(name)])
	return homes


func _get_now(key: String) -> Variant:
	if key == "cloth.on":
		return Look.cloth_on
	if key.begins_with("film."):
		# the one material every bubble shares; a setting nobody has changed reads as null
		var value: Variant = _film().get_shader_parameter(key.get_slice(".", 1))
		return 1.0 if value == null else value
	if key.begins_with("bubble."):
		# there may be no bubble yet: ask a new one
		var one: Node = load("res://scenes/item_bubble.tscn").instantiate()
		var value: Variant = one.get(key.get_slice(".", 1))
		one.free()
		return value
	for home: Array in _homes(key):
		return home[0].get(home[1]) if not home[0] is Array else home[0][home[1]]
	return null


func _film() -> ShaderMaterial:
	if _film_material == null:
		var one: Node = load("res://scenes/item_bubble.tscn").instantiate()
		_film_material = one.get_node("Film").material_override
		one.free()
	return _film_material


func _apply(key: String) -> void:
	var value: Variant = all[key]["value"]
	if key.begins_with("film."):
		_film().set_shader_parameter(key.get_slice(".", 1), value)
	elif key == "cloth.on":
		Look.cloth_on = value
		_waiting["cloth"] = 0.1
	else:
		for home: Array in _homes(key):
			if home[0] is Object:
				home[0].set(home[1], int(value) if all[key]["whole"] else value)
			else:
				home[0][home[1]] = value
		if key.begins_with("cloth."):
			# it's made again once, after the last of a run of changes
			_waiting["cloth"] = 0.25
	changed.emit()


## After a new race, whose racers start with the game's own numbers.
func apply_all() -> void:
	for key in order:
		# the surfaces of a track that has just been loaded are right already
		if is_changed(key) or (_get_now(key) != null and _get_now(key) != all[key]["value"]):
			_apply(key)


## A new bubble starts with the game's own numbers.
func apply_to_bubble(film: Node) -> void:
	for key in order:
		if key.begins_with("bubble."):
			film.set(key.get_slice(".", 1), all[key]["value"])


## Leaves the game's own numbers everywhere, for whatever comes after.
func put_game_back() -> void:
	for key in order:
		var mine: Variant = all[key]["value"]
		all[key]["value"] = all[key]["default"]
		if key.begins_with("cloth.") or key.begins_with("wind.") or key.begins_with("ai."):
			_apply(key)
		all[key]["value"] = mine


## `delta` in real seconds.
func tick(delta: float) -> void:
	for what: String in _waiting.keys():
		_waiting[what] -= delta
		if _waiting[what] > 0.0:
			continue
		_waiting.erase(what)
		if what == "cloth":
			for node: Node in main.get_tree().get_nodes_in_group(&"penguin"):
				node.look.rebuild_cloth()
		else:
			save_now()


# ---------------------------------------------------------------- keeping them

func save_soon() -> void:
	_waiting["save"] = 0.6


func save_now() -> void:
	_waiting.erase("save")
	_write(file("current.json"), _changes())


func _changes() -> Dictionary:
	var out := {}
	for key in order:
		if is_changed(key):
			out[key] = all[key]["value"]
	return out


func save_preset(name: String) -> void:
	presets[name] = _changes()
	_write(file("presets.json"), presets)


func rename_preset(from: String, to: String) -> void:
	if presets.has(from) and to != from:
		presets[to] = presets[from]
		presets.erase(from)
		_write(file("presets.json"), presets)


func delete_preset(name: String) -> void:
	presets.erase(name)
	_write(file("presets.json"), presets)


func load_preset(name: String) -> void:
	for key in order:
		all[key]["value"] = all[key]["default"]
	var kept: Variant = presets.get(name)
	if kept is Dictionary:
		for key: Variant in kept:
			if all.has(key):
				_take(key, kept[key])
	apply_all()
	save_soon()


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


func _write(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "\t"))
		file.close()


# ---------------------------------------------------------------- as text

const TITLE := "Fish & Slips changes"

## What has changed, with old and new numbers, for people to read and for read_text().
func as_text() -> String:
	var lines: Array[String] = [TITLE]
	for key in order:
		if is_changed(key):
			var row: Dictionary = all[key]
			lines.append("%s / %s: %s -> %s%s" % [row["tab"], row["label"], show(row["default"]), show(row["value"]), "" if row["unit"] == "" else " " + row["unit"]])
	if lines.size() == 1:
		lines.append("Nothing has been changed.")
	return "\n".join(lines)


## Reads what as_text() wrote: only names and numbers, and nothing is ever run. Everything
## else goes back to normal, unless no line was any good (then nothing changes). Gives back
## {"used": how many, "skipped": [why each line was left out]}.
func read_text(text: String) -> Dictionary:
	var names := {}
	for key in order:
		names[("%s / %s" % [all[key]["tab"], all[key]["label"]]).to_lower()] = key
	var found := {}
	var skipped: Array[String] = []
	var lines := text.substr(0, 60000).split("\n")
	for k in mini(lines.size(), 600):
		var line := lines[k].strip_edges()
		if line == "" or line == TITLE or line == "Nothing has been changed.":
			continue
		var shown := line.substr(0, 60)
		var arrow := line.rfind("->")
		var colon := line.rfind(":", arrow) if arrow > 0 else -1
		if colon < 1:
			skipped.append("“%s”: can't read it" % shown)
			continue
		var name := line.substr(0, colon).strip_edges().to_lower()
		if not names.has(name):
			skipped.append("“%s”: no setting has that name" % shown)
			continue
		var key: String = names[name]
		var word := line.substr(arrow + 2).strip_edges().get_slice(" ", 0)
		var value: Variant = null
		if all[key]["default"] is bool:
			value = true if word == "on" else (false if word == "off" else null)
		elif word.length() < 16 and not word.to_lower().contains("e") and word.is_valid_float() and is_finite(word.to_float()):
			value = word.to_float()
		if value == null:
			skipped.append("“%s”: “%s” won't work here" % [shown, word.substr(0, 20)])
			continue
		found[key] = value
	if not found.is_empty():
		for key in order:
			all[key]["value"] = all[key]["default"]
		for key: String in found:
			_take(key, found[key])
			if not all[key]["default"] is bool and not is_equal_approx(float(all[key]["value"]), float(found[key])):
				skipped.append("%s: %s changed to %s. %s" % [all[key]["label"], show(found[key]), show(all[key]["value"]), limit_text(key)])
		apply_all()
		save_soon()
	return {"used": found.size(), "skipped": skipped}
