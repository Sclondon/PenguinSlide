extends RefCounted
## The shape of a row of rolling hills, from plain numbers, so any track can use it:
##   along    metres from the start of the row
##   length   the whole row
##   count    how many hills
##   height   how tall the middle one is, crest to dip
##   grow     how much longer (and so taller, to keep its slopes) each is than the last
##   broad    0 (a plain wave) to 0.4 (broader dips)
## Every hill starts and ends level, on a crest, so they join each other, and whatever is
## before and after the row, without a kink. Outside the row it is all zero.


## [height, slope, curve]: metres up (a crest is 0 and everything else is below it), how
## steeply that rises, and how the slope changes (below 0 over a crest).
static func shape(along: float, length: float, count: int, height: float, grow := 0.0, broad := 0.0) -> Vector3:
	var hill := hill_at(along, length, count, height, grow)
	if hill == Vector3.ZERO:
		return Vector3.ZERO
	var k := TAU / hill.y
	var a := (along - hill.x) * k
	return -hill.z * Vector3(
		(1.0 - cos(a)) * 0.5 - broad * (1.0 - cos(2.0 * a)) * 0.125,
		k * (sin(a) * 0.5 - broad * sin(2.0 * a) * 0.25),
		k * k * (cos(a) * 0.5 - broad * cos(2.0 * a) * 0.5))


## How far down into a dip it is: 0 on a crest, 1 at the bottom.
static func dip(along: float, length: float, count: int, height: float, grow := 0.0, broad := 0.0) -> float:
	var hill := hill_at(along, length, count, height, grow)
	return clampf(-shape(along, length, count, height, grow, broad).x / hill.z, 0.0, 1.0) if hill.z > 0.0 else 0.0


## The hill there: [where it starts, its length, its height], or nothing outside the row.
static func hill_at(along: float, length: float, count: int, height: float, grow := 0.0) -> Vector3:
	if along < 0.0 or along >= length or count < 1:
		return Vector3.ZERO
	var total := 0.0
	for k in count:
		total += pow(1.0 + grow, k)
	var from := 0.0
	for k in count:
		var part := pow(1.0 + grow, k) / total
		if along < from + length * part or k == count - 1:
			return Vector3(from, length * part, height * part * count)
		from += length * part
	return Vector3.ZERO
