extends Node2D

const SONGS = [
	{"title": "献给爱丽丝", "artist": "贝多芬", "audio": preload("res://elise.ogg"),
		"notes": preload("res://score.gd").NOTES, "accent": Color("ffa05f")},
	{"title": "平凡之路", "artist": "朴树", "audio": preload("res://road.ogg"),
		"notes": preload("res://road.gd").NOTES, "accent": Color("cf85ff")},
	{"title": "天空之城", "artist": "久石让", "audio": preload("res://sky.ogg"),
		"notes": preload("res://sky.gd").NOTES, "accent": Color("78ceff")},
]
const Sheet = preload("res://notation.gd")
const INK = Color("080709")
const LIGHT = [Color("ff8942"), Color("c975ff"), Color("ff8741")]
const CORE = [Color("fff1d8"), Color("f6d6ff"), Color("ffecd1")]
const WINDOW = 0.128
const FONT_SIZE = 18

@onready var piano: AudioStreamPlayer = $Piano
var sheet: Sheet
var voices: Array
var selected := -1
var hovered := -1
var glow := GradientTexture2D.new()
var clock := 0.0
var latency := 0.0
var challenge := false
var finished := false
var target := 0
var hits := 0
var combo := 0
var feedback := ""
var feedback_at := -1.0
var font := SystemFont.new()

func _ready() -> void:
	get_viewport().size_changed.connect(_resize)
	_resize()
	font.font_names = PackedStringArray(["PingFang SC", "Heiti SC"])
	glow.gradient = Gradient.new()
	glow.gradient.offsets = PackedFloat32Array([0, .14, .38, .7, 1])
	glow.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,.74),
		Color(1,1,1,.35), Color(1,1,1,.08), Color.TRANSPARENT])
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(.5,.5)
	glow.fill_to = Vector2(1,.5)
	glow.width = 256
	glow.height = 256
	latency = AudioServer.get_output_latency()
	piano.finished.connect(_on_end)
	_select(0)

func _select(index: int) -> void:
	if selected == index:
		return
	selected = index
	piano.stop()
	piano.stream = SONGS[index].audio
	sheet = Sheet.new(SONGS[index].notes)
	voices = sheet.voices
	_start(challenge and not finished)

func _tab(index: int) -> Rect2:
	return Rect2(500 + (index - SONGS.size() * .5) * 280, 32, 280, 106)

func _song_at(point: Vector2) -> int:
	for i in SONGS.size():
		if _tab(i).has_point(point):
			return i
	return -1

func _resize() -> void:
	# Keep the original score centered and draw into the expanded margins.
	position = (get_viewport_rect().size - Vector2(1000, 1000)) * .5
	queue_redraw()

func _start(play: bool) -> void:
	challenge = play
	finished = false
	target = 0
	hits = 0
	combo = 0
	clock = 0
	feedback_at = -1
	piano.stream_paused = false
	piano.play()

func _on_end() -> void:
	if challenge:
		finished = true
		queue_redraw()
	else:
		_start(false)

func _process(_delta: float) -> void:
	if finished or piano.stream_paused:
		return
	# Interpolate between audio mixes, never rewind on a late buffer.
	clock = maxf(clock, piano.get_playback_position() + AudioServer.get_time_since_last_mix() - latency)
	while challenge and target < voices[0].size() and clock > voices[0][target].x + WINDOW:
		target += 1
		_judge("错过", false)
	queue_redraw()

func _judge(text: String, success: bool) -> void:
	feedback = text
	feedback_at = clock
	combo = combo + 1 if success else 0
	if success:
		hits += 1

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1, KEY_2, KEY_3: _select(event.keycode - KEY_1)
			KEY_LEFT, KEY_RIGHT:
				var direction := 1 if event.keycode == KEY_RIGHT else -1
				_select(wrapi(selected + direction, 0, SONGS.size()))
			KEY_F:
				var window := get_window()
				window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			KEY_R: _start(challenge)
			KEY_ESCAPE: _start(false)
			KEY_P:
				piano.stream_paused = not piano.stream_paused
				queue_redraw()
			KEY_SPACE: _tap()
	elif event is InputEventMouseMotion:
		hovered = _song_at(to_local(event.position))
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hovered >= 0 else Input.CURSOR_ARROW)
		queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var index := _song_at(to_local(event.position))
		if index >= 0:
			_select(index)
		else:
			_tap()

func _tap() -> void:
	if not challenge or finished:
		_start(true)
	elif not piano.stream_paused and target < voices[0].size():
		var error: float = clock - voices[0][target].x
		if absf(error) <= WINDOW:
			target += 1
			_judge("精准" if absf(error) < .063 else "命中", true)
		else:
			_judge("抢拍", false)

func _halo(p: Vector2, radius: Vector2, color: Color) -> void:
	draw_texture_rect(glow, Rect2(p - radius, radius * 2), false, color)

func _head(p: Vector2, lane: int, age: float, beats: float, sharp: bool) -> void:
	var zoom := Sheet.scale_at(p.x)
	var lit := age >= 0
	if lit:
		var flash := exp(-age * 7)
		_halo(p + Vector2(0,5), Vector2(53,23)*zoom, Color(LIGHT[lane], .74 + .25*flash))
		_halo(p, Vector2(28,15)*zoom, Color(CORE[lane], .69))
	var color: Color = CORE[lane] if lit else INK
	draw_set_transform(p, -.22, Vector2(1,.56)*zoom)
	if sharp:
		for offset in [-3, 3]:
			draw_line(Vector2(-22+offset,-10), Vector2(-19+offset,15), INK, 1.6, true)
			draw_line(Vector2(-29,offset+5), Vector2(-13,offset), INK, 2.5, true)
	if beats >= 2:
		draw_arc(Vector2.ZERO, 10, 0, TAU, 32, color, 6, true)
	else:
		draw_circle(Vector2.ZERO, 12.5, color, true, -1, true)
	if beats in [.375,.75,1.5,3]:
		draw_circle(Vector2(21,-5), 3, INK, true, -1, true)
	draw_set_transform(Vector2.ZERO)

func _notes(lane: int) -> void:
	var notes: Array = voices[lane]
	var start: float = clock - (Sheet.ORIGIN[lane] + position.x + 300.0) / Sheet.SPEED
	for i in range(notes.bsearch(Vector2(start, 0)), notes.size()):
		var dt: float = notes[i].x - clock
		if Sheet.ORIGIN[lane] + dt * Sheet.SPEED > 1250 + position.x: break
		var mark: Sheet.Mark = sheet.marks[lane][i]
		var outer: int = mark.steps.max() if mark.direction < 0 else mark.steps.min()
		var top := Sheet.point(dt, lane, outer)
		var tip := Sheet.point(dt, lane, mark.stem)
		var zoom := Sheet.scale_at(top.x)
		var width := 2.0 * zoom
		if mark.beats < 4:
			draw_line(top, tip, INK, width, true)
		if mark.beams:
			var next := Sheet.point(notes[i+1].x - clock, lane, mark.stem)
			for b in mark.beams:
				var shift := Vector2(8,3) * zoom * b * mark.direction
				draw_line(tip+shift, next+shift, INK, 5.2*zoom, true)
				if dt < 0:
					draw_line(tip+shift, next+shift, Color("63351d80"), 3.1*zoom, true)
		elif not mark.joined and mark.beats < 1:
			var bend := Vector2(14,-10) * zoom
			var tail := tip + Vector2(-4,22) * zoom * mark.direction
			var curve := PackedVector2Array()
			for k in 12:
				curve.append(tip.bezier_interpolate(tip+bend, tail+bend, tail, k/11.0))
			draw_polyline(curve, INK, width*1.6, true)
		for side in [-1,1]:
			var extent: int = mark.steps.max() if side == 1 else -mark.steps.min()
			for step in range(6,extent+1,2):
				var ledger := Sheet.point(dt,lane,step*side)
				var span := Vector2(19,-19*Sheet.SLOPE[lane])*zoom
				draw_line(ledger-span, ledger+span, INK, width, true)
		for k in mark.steps.size():
			var p := Sheet.point(dt,lane,mark.steps[k])
			_head(p, lane, -dt, mark.beats, mark.sharps[k])
			if challenge and lane == 0 and i == target and k == 0:
				draw_arc(p, 17 + clampf(dt,0,.55)*45, 0, TAU, 48, CORE[0], 2, true)

func _flight(lane: int, t: float, airborne := true) -> Vector2:
	var notes: Array = voices[lane]
	var j := notes.bsearch(Vector2(t, 0))
	var a: Vector2 = notes[j-1] if j else Vector2(0, notes[0].y)
	if j == notes.size():
		return Sheet.point(a.x-clock, lane, a.y)
	var b: Vector2 = notes[j]
	var u := clampf((t-a.x)/(b.x-a.x), 0, 1)
	var floor_point := Sheet.point(t-clock, lane, lerpf(a.y,b.y,u))
	if not airborne: return floor_point
	var height := clampf((b.x-a.x)*108, 25, 132)
	return floor_point - Vector2(0, 4*u*(1-u)*height)

func _reflection(lane: int) -> void:
	var floor_point := _flight(lane, clock, false)
	var height := floor_point.y - _flight(lane, clock).y
	var spread := 1 + height / 155
	var strength := .38 if lane == 1 else .81
	draw_set_transform(floor_point + Vector2(0,12), -.12)
	_halo(Vector2.ZERO, Vector2(174,90)*spread, Color(LIGHT[lane], strength*.55))
	_halo(Vector2.ZERO, Vector2(113,54)*spread, Color(LIGHT[lane], strength*.62/spread))
	draw_set_transform(Vector2.ZERO)

func _comet(lane: int) -> void:
	var head := _flight(lane, clock)
	var prev := head
	var edge := Vector2.ZERO
	# A tapered ribbon avoids the bright seams of overlapping line caps.
	for i in range(1, 65):
		var t := clock - i*.009
		if t < 0: break
		var p := _flight(lane,t)
		var strength := 1.0 - i/65.0
		var normal := (p-prev).orthogonal().normalized()
		if i == 1: edge = normal*3.5
		var next_edge := normal*(.42+3.08*strength*strength)
		var tint := Color(LIGHT[lane].lerp(CORE[lane], sqrt(strength)), pow(strength,.32))
		draw_primitive(PackedVector2Array([prev-edge,prev+edge,p+next_edge,p-next_edge]),
			PackedColorArray([tint]), PackedVector2Array())
		if i%3 == 0:
			_halo(p, Vector2(14,12), Color(LIGHT[lane], strength*.12))
		edge = next_edge
		prev = p
	_halo(head, Vector2(14,12), Color(LIGHT[lane],.46))
	draw_circle(head, 3.5, CORE[lane], true, -1, true)

func _label(text: String, y: float, size: int, color: Color) -> void:
	draw_string(font, Vector2(0,y), text, HORIZONTAL_ALIGNMENT_CENTER, 1000, size, color)

func _time_label(seconds: float) -> String:
	return "%d:%02d" % [int(seconds / 60), int(seconds) % 60]

func _draw_songs() -> void:
	for i in SONGS.size():
		var song: Dictionary = SONGS[i]
		var rect := _tab(i)
		var center := rect.get_center()
		var accent: Color = song.accent
		var color := accent.lightened(.72) if selected == i or hovered == i else Color("b9afac")
		if i > 0:
			draw_line(Vector2(rect.position.x,57), Vector2(rect.position.x,111), Color("63575a"), 1)
		if selected == i:
			_halo(center, Vector2(157, 70), Color(accent, .14))
			draw_line(center + Vector2(-54,44), center + Vector2(54,44), accent, 2)
		draw_string(font, rect.position + Vector2(0,46), song.title,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 30, color)
		var detail := "%s   /   %s" % [song.artist, _time_label(song.audio.get_length())]
		draw_string(font, rect.position + Vector2(0,78), detail,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 17, color)

func _draw() -> void:
	var bounds := Rect2(-position, get_viewport_rect().size)
	draw_rect(bounds, Color("09090e"))
	draw_set_transform(Vector2(500,500), -.39)
	_halo(Vector2.ZERO, Vector2(2300,640), Color("685c58"))
	_halo(Vector2.ZERO, Vector2(1850,300), Color("464345"))
	draw_set_transform(Vector2.ZERO)
	for i in int(bounds.size.x * .14):
		var star := bounds.position + Vector2(fposmod(i*213.73-clock*6,bounds.size.x), fmod(i*i*17.27,210))
		draw_circle(star, .5 + i%3*.35, Color(1,.86,.76,.21+.16*sin(i+clock)))
	for lane in 3:
		_reflection(lane)
	for lane in 3:
		for step in range(-4,5,2):
			draw_line(Sheet.staff(bounds.position.x,lane,step), Sheet.staff(bounds.end.x,lane,step), INK, 1.95, true)
		_notes(lane)
	for lane in 3:
		_comet(lane)
	var ivory := Color("f5e2c8")
	_draw_songs()
	if finished:
		_label("演奏结束    %d / %d" % [hits, voices[0].size()], 845, 34, ivory)
	elif piano.stream_paused:
		_label("已暂停    P 继续", 845, 26, ivory)
	elif challenge:
		_label("命中 %d / %d      连击 %d" % [hits,voices[0].size(),combo], 855, 23, ivory)
		_label(feedback, 807, 28, Color(ivory, maxf(0,1-(clock-feedback_at)*2.8)))
	var hint := "空格 / 点击   加入演奏      ·      P   暂停"
	if challenge:
		hint = "金色光点落下时按空格或点击    ·    P 暂停    ·    R 重来    ·    Esc 欣赏"
	if finished:
		hint = "空格再来一次    ·    Esc 欣赏"
	_label("← → 选曲    ·    " + hint + "    ·    F 全屏切换", 926, FONT_SIZE, Color("d5c6bc"))
	draw_string(font, Vector2(240,961), _time_label(clock), HORIZONTAL_ALIGNMENT_RIGHT, 54, 16, ivory)
	draw_string(font, Vector2(706,961), _time_label(piano.stream.get_length()), HORIZONTAL_ALIGNMENT_LEFT, 54, 16, ivory)
	draw_line(Vector2(310,955),Vector2(690,955),Color("423b39"),2)
	draw_line(Vector2(310,955),Vector2(310+380*clock/piano.stream.get_length(),955),ivory,2)
