extends RefCounted

# A staff step is a line-to-space move, not a chromatic semitone.
const DEGREE = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]
const CENTERS = [40, 25, 32]
const ORIGIN = [540.0, 365.0, 727.0]
const HEIGHT = [476.0, 346.0, 631.0]
const SLOPE = [.405, .36, .457]
const SPEED = 380.0

class Mark:
	var beats: float
	var steps: Array[int] = []
	var sharps: Array[bool] = []
	var stem: float
	var direction := -1
	var beams := 0
	var joined := false

var voices := [[], [], []]
var marks := [[], [], []]

func _init(rows: Array) -> void:
	for row in rows:
		var lane := 0 if row[1] == 0 else (1 if row[2] <= 48 else 2)
		var mark := Mark.new()
		mark.beats = row[3]
		for pitch: int in [row[2]] + row[4]:
			mark.steps.append(floori(pitch / 12.0) * 7 + DEGREE[pitch % 12] - CENTERS[lane])
			mark.sharps.append(pitch % 12 in [1, 3, 6, 8, 10])
		voices[lane].append(Vector2(row[0], mark.steps[0]))
		marks[lane].append(mark)
	for lane in 3:
		_group(lane)

func _group(lane: int) -> void:
	var notes: Array = voices[lane]
	var symbols: Array = marks[lane]
	var first := 0
	while first < notes.size():
		var last := first
		var bottom: int = symbols[first].steps.min()
		var top: int = symbols[first].steps.max()
		while last + 1 < notes.size() and last - first < 3:
			var gap: float = notes[last+1].x - notes[last].x
			if gap > .41 or symbols[last].beats >= 1 or symbols[last+1].beats >= 1:
				break
			last += 1
			bottom = mini(bottom, symbols[last].steps.min())
			top = maxi(top, symbols[last].steps.max())
		for i in range(first, last+1):
			var mark: Mark = symbols[i]
			# Turn low groups inward so the beam stays clear of the next staff.
			if bottom < -4 and top < 4:
				mark.direction = 1
				mark.stem = maxi(top + 7, 0)
			else:
				mark.stem = mini(bottom - 7, 0)
			mark.joined = last > first
			if i < last:
				mark.beams = 2 if maxf(mark.beats, symbols[i+1].beats) <= .375 else 1
		first = last + 1

static func scale_at(x: float) -> float:
	return clampf(1.0 - (x - 500) * .00025, .66, 1.4)

static func staff(x: float, lane: int, step: float) -> Vector2:
	return Vector2(x, HEIGHT[lane] - (x - 500) * SLOPE[lane] - step * 6.4 * scale_at(x))

# Project pitch along the same oblique axis as stems and measure lines.
static func point(time: float, lane: int, step: float) -> Vector2:
	var x: float = ORIGIN[lane] + time * SPEED
	return staff(x - step * 8.0 * scale_at(x), lane, step)
