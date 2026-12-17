extends Node2D

const Library = preload("res://song_library.gd")
const Sheet = preload("res://notation.gd")
const INK = Color("080709")
const LIGHT = [Color("ff8942"), Color("c975ff"), Color("ff8741")]
const CORE = [Color("fff1d8"), Color("f6d6ff"), Color("ffecd1")]
const WINDOW = 0.128
const FONT_SIZE = 18
const UNFOCUSED = -1000000.0

@onready var piano: AudioStreamPlayer = $Piano
var library := Library.new()
var songs: Array = []
var pending := -1
var failed := -1
var awaiting_gesture := false
var status := ""
var sheet: Sheet
var voices: Array
var selected := -1
var hovered := -1
var focus_position := UNFOCUSED
var glow := GradientTexture2D.new()
var clock := 0.0
var latency := 0.0
var play_elapsed := 0.0
var start_wall := 0.0
var paused_seconds := 0.0
var pause_began := -1.0
var challenge := false
var finished := false
var target := 0
var hits := 0
var combo := 0
var feedback := ""
var feedback_at := -1.0
var font: Font = preload("res://NotoSansSC-UI.ttf")

func _ready() -> void:
	get_viewport().size_changed.connect(_resize)
	_resize()
	glow.gradient = Gradient.new()
	glow.gradient.offsets = PackedFloat32Array([0, .14, .38, .7, 1])
	glow.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,.74),
		Color(1,1,1,.35), Color(1,1,1,.08), Color.TRANSPARENT])
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(.5,.5)
	glow.fill_to = Vector2(1,.5)
	glow.width = 256
	glow.height = 256
	# Web sample playback can report a position about a second behind the music.
	piano.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	piano.finished.connect(_on_end)
	add_child(library)
	library.downloaded.connect(_downloaded)
	if OS.has_feature("web"):
		songs.append(library.bundled_song())
		awaiting_gesture = true
		_select(0)
	_load_library()

func _load_library() -> void:
	var entries := await library.load_songs()
	songs.append_array(entries)
	status = "" if library.errors.is_empty() else "Failed: " + ", ".join(library.errors)
	queue_redraw()
	if not songs.is_empty() and not OS.has_feature("web"):
		_select(0)

func _select(index: int) -> void:
	if index == pending:
		return
	library.cancel_download()
	pending = -1
	failed = -1
	queue_redraw()
	if selected == index:
		if not piano.playing and not finished and not piano.stream_paused:
			_start(false)
		return
	if not songs[index].has("audio"):
		pending = index
		library.download(songs[index].id)
		return
	selected = index
	piano.stop()
	piano.stream = songs[index].audio
	sheet = Sheet.new(songs[index].notes)
	voices = sheet.voices
	_start(challenge and not finished)

func _downloaded(song: Dictionary) -> void:
	var index := pending
	pending = -1
	if song.is_empty():
		failed = index
		if not piano.playing and not finished and not piano.stream_paused:
			_start(false)
		queue_redraw()
		return
	songs[index] = song
	_select(index)

func _roller(index: int) -> Dictionary:
	var focus := focus_position if focus_position > UNFOCUSED else 0.0
	var count := float(maxi(songs.size(), 1))
	var relative := fposmod(float(index) - focus + count * .5, count) - count * .5
	var distance := absf(relative)
	var depth := 1.0 / (1.0 + .22 * distance)
	var xscale := depth * (1.0 - .1 * minf(distance, 2.0))
	return {
		"relative": relative,
		"distance": distance,
		"depth": depth,
		"xscale": xscale,
		"alpha": clampf(1.0 - .25 * distance, 0.0, 1.0),
		"center": Vector2(500 + signf(relative) * 205.0 * pow(distance, .72), 85)
	}


func _tab(index: int) -> Rect2:
	var roller := _roller(index)
	var size := Vector2(240.0 * roller.xscale, 106.0 * roller.depth)
	return Rect2(roller.center - Vector2(size.x * .5, 53.0 * roller.depth), size)


func _song_at(point: Vector2) -> int:
	var best := -1
	var best_distance := 999.0
	for i in songs.size():
		if not _tab(i).has_point(point):
			continue
		var distance: float = _roller(i).distance
		if distance < best_distance:
			best = i
			best_distance = distance
	return best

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
	latency = AudioServer.get_output_latency()
	play_elapsed = 0
	start_wall = Time.get_ticks_msec() * .001
	paused_seconds = 0
	pause_began = -1
	feedback_at = -1
	piano.stream_paused = false
	piano.play()

func _on_end() -> void:
	if challenge:
		finished = true
		queue_redraw()
	elif pending < 0:
		if songs.size() == 1:
			_start(false)
		else:
			_select((selected + 1) % songs.size())

func _update_focus(delta: float) -> void:
	if songs.is_empty():
		return
	var count := float(songs.size())
	var raw_target := float(clampi(pending if pending >= 0 else selected, 0, songs.size() - 1))
	if focus_position <= UNFOCUSED:
		focus_position = raw_target
	# Choose the nearest representation of the target around the cyclic wheel,
	# so wrapping from the last song to the first scrolls one step forward.
	var target: float = raw_target + count * round((focus_position - raw_target) / count)
	var weight := 1.0 - exp(-delta * 7.0)
	focus_position = lerpf(focus_position, target, weight)
	if absf(focus_position - target) < .003:
		focus_position = fposmod(target, count)
	else:
		queue_redraw()


func _process(_delta: float) -> void:
	_update_focus(_delta)
	if pending >= 0:
		queue_redraw()
	if selected < 0 or finished or piano.stream_paused or not piano.playing:
		return
	var playback := piano.get_playback_position()
	if OS.has_feature("web"):
		if awaiting_gesture:
			if playback <= .001:
				return
			awaiting_gesture = false
		play_elapsed = Time.get_ticks_msec() * .001 - start_wall - paused_seconds
		# Web playback positions are quantized and can lag badly in some browsers.
		# Local ZIP audio is already fully buffered, so frame time is steadier;
		# delay it by the output pipeline and one small startup cushion.
		clock = maxf(0, play_elapsed - latency - .03)
	else:
		# A suspended audio context can have a primed buffer but no audible frames.
		if playback <= latency:
			return
		awaiting_gesture = false
		# Interpolate between audio mixes, never rewind on a late buffer.
		clock = maxf(clock, playback + AudioServer.get_time_since_last_mix() - latency)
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
	var key: bool = event is InputEventKey and event.pressed and not event.echo
	var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if key and event.keycode >= KEY_1 and event.keycode <= KEY_9 and event.keycode - KEY_1 < songs.size():
		_select(event.keycode - KEY_1)
		return
	if selected < 0:
		if click or (key and event.keycode == KEY_R):
			_load_library()
		return
	if awaiting_gesture and ((key and event.keycode in [KEY_ENTER, KEY_SPACE]) or (click and _song_at(to_local(event.position)) < 0)):
		awaiting_gesture = false
		_start(false)
		return
	if key:
		match event.keycode:
			KEY_LEFT, KEY_RIGHT:
				var direction := 1 if event.keycode == KEY_RIGHT else -1
				var origin := pending if pending >= 0 else selected
				_select(wrapi(origin + direction, 0, songs.size()))
			KEY_F:
				var window := get_window()
				window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			KEY_R: _start(challenge)
			KEY_ESCAPE: _start(false)
			KEY_P:
				piano.stream_paused = not piano.stream_paused
				if OS.has_feature("web"):
					var now := Time.get_ticks_msec() * .001
					if piano.stream_paused:
						pause_began = now
					elif pause_began >= 0:
						paused_seconds += now - pause_began
						pause_began = -1
				queue_redraw()
			KEY_SPACE: _tap()
	elif event is InputEventMouseMotion:
		hovered = _song_at(to_local(event.position))
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hovered >= 0 else Input.CURSOR_ARROW)
		queue_redraw()
	elif click:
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
	if beats in [.375,.75,1.5,3.0]:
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
	var height := maxf(0.0, floor_point.y - _flight(lane, clock).y)
	# Short hops should visibly spread the light without washing out high arcs.
	var lift := height / (height + 65.0)
	var radius := Vector2(62, 28).lerp(Vector2(425, 220), lift) * Sheet.scale_at(floor_point.x)
	var strength := .74 if lane == 1 else 1.0
	draw_set_transform(floor_point, -.12)
	_halo(Vector2.ZERO, radius, Color(LIGHT[lane], strength * (.69 - .60 * lift)))
	var focus := 1.0 / (1.0 + height / 32.0)
	_halo(Vector2.ZERO, radius * .52, Color(LIGHT[lane], strength * .89 * focus))
	_halo(Vector2.ZERO, radius * .32, Color(CORE[lane], .9 * focus * focus))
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

func _faded(color: Color, alpha: float) -> Color:
	color.a *= alpha
	return color


func _draw_songs() -> void:
	var order := []
	for i in songs.size():
		order.append(i)
	order.sort_custom(func(a, b): return _roller(a).distance > _roller(b).distance)
	for i in order:
		var roller := _roller(i)
		if roller.center.x < -150 or roller.center.x > 1150:
			continue
		var song: Dictionary = songs[i]
		var alpha: float = roller.alpha
		var base_accent: Color = song.accent
		var accent := _faded(base_accent, alpha)
		var color := _faded(base_accent.lightened(.72), alpha) if selected == i or hovered == i else _faded(Color("b9afac"), alpha)
		draw_set_transform(roller.center, 0, Vector2(roller.xscale, roller.depth))
		if selected == i:
			_halo(Vector2.ZERO, Vector2(157, 70), _faded(base_accent, .14 * alpha))
			draw_line(Vector2(-54,44), Vector2(54,44), accent, 2)
		draw_string(font, Vector2(-120,-7), song.title,
			HORIZONTAL_ALIGNMENT_CENTER, 240, 30, color)
		var detail := str(song.artist)
		if i == pending:
			var request := library.transfer
			var received := request.get_downloaded_bytes()
			var total := request.get_body_size()
			if total <= 0:
				total = song.size
			var bar := Rect2(-96, 40, 192, 3)
			draw_rect(bar, Color(accent, .18))
			if total > 0:
				var ratio := clampf(float(received) / total, 0, 1)
				detail = "%d%%   %.1f / %.1f MB" % [ratio*100, received/1e6, total/1e6]
				bar.size.x *= ratio
			else:
				detail = "%.2f MB" % (received/1e6)
				bar.position.x += 72 * (1 + sin(Time.get_ticks_msec() * .005))
				bar.size.x = 48
			draw_rect(bar, accent)
			color = _faded(base_accent.lightened(.6), alpha)
		elif i == failed:
			detail = "Failed  ·  点击重来"
			color = _faded(Color("ffad89"), alpha)
		elif song.has("audio"):
			detail += "   /   " + _time_label(song.audio.get_length())
		else:
			var arrow := Vector2(91,-18)
			draw_line(arrow-Vector2(0,8), arrow+Vector2(0,5), accent, 2, true)
			draw_polyline(PackedVector2Array([arrow+Vector2(-5,0), arrow+Vector2(0,5), arrow+Vector2(5,0)]), accent, 2, true)
			draw_line(arrow+Vector2(-7,10), arrow+Vector2(7,10), accent, 2, true)
			if song.size > 0:
				detail += "   /   %.1f MB" % (song.size/1e6)
		draw_string(font, Vector2(-120,25), detail,
			HORIZONTAL_ALIGNMENT_CENTER, 240, 17, color)
		draw_set_transform(Vector2.ZERO)

func _draw_beacons(bounds: Rect2) -> void:
	# Inhale for two seconds, then ease out over three.
	var phase := fposmod(clock, 5.0)
	var pulse := smoothstep(0.0, 2.0, phase) * (1.0 - smoothstep(2.0, 5.0, phase))
	# Project evenly spaced lights toward a vanishing point above the score.
	var travel := clock * .87
	var left := floori(travel - log(1.0 + (520 - bounds.position.x) / 1900.0) / .108)
	for i in range(left, ceili(travel) + 10):
		var depth := exp((travel - i) * .108)
		var x := 500.0 + 1900.0 * (1.0 - depth)
		var p := Vector2(x, 158 - (x - 500) * .265)
		if p.y < bounds.position.y - 20: break
		var title_fade := smoothstep(115, 170, p.y) + smoothstep(410, 465, absf(x - 500))
		var energy := (.018 + .96 * pulse) * minf(title_fade, 1.0) * minf(depth, 1.0)
		_halo(p, Vector2(18, 11) * depth, Color(1, .11, .015, .32 * energy))
		_halo(p, Vector2(7, 5) * depth, Color(1, .19, .035, .82 * energy))
		draw_circle(p, 1.55 * depth, Color(1, .64, .31, energy), true, -1, true)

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
	_draw_beacons(bounds)
	if status != "":
		_label(status, 505 if selected < 0 else 174, 18, Color("f5e2c8"))
	if selected < 0:
		_label("R 重来", 570, 26, CORE[0])
		return
	for lane in 3:
		if not voices[lane].is_empty():
			_reflection(lane)
	for lane in 3:
		for step in range(-4,5,2):
			draw_line(Sheet.staff(bounds.position.x,lane,step), Sheet.staff(bounds.end.x,lane,step), INK, 1.95, true)
		_notes(lane)
	for lane in 3:
		if not voices[lane].is_empty():
			_comet(lane)
	var ivory := Color("f5e2c8")
	_draw_songs()
	if awaiting_gesture:
		_label("点击 / 空格   欣赏", 845, 26, CORE[0])
	elif finished:
		_label("演奏结束    %d / %d" % [hits, voices[0].size()], 845, 34, ivory)
	elif piano.stream_paused:
		_label("已暂停    P 继续", 845, 26, ivory)
	elif challenge:
		_label("命中 %d / %d      连击 %d" % [hits,voices[0].size(),combo], 855, 23, ivory)
		_label(feedback, 807, 28, Color(ivory, maxf(0,1-(clock-feedback_at)*2.8)))
	var hint := "空格 / 点击   加入演奏      ·      P   暂停"
	if awaiting_gesture:
		hint = "点击选曲"
	if challenge:
		hint = "金色光点落下时按空格或点击    ·    P 暂停    ·    R 重来    ·    Esc 欣赏"
	if finished:
		hint = "空格再来一次    ·    Esc 欣赏"
	_label("← → 选曲    ·    " + hint + "    ·    F 全屏切换", 926, FONT_SIZE, Color("d5c6bc"))
	draw_string(font, Vector2(240,961), _time_label(clock), HORIZONTAL_ALIGNMENT_RIGHT, 54, 16, ivory)
	draw_string(font, Vector2(706,961), _time_label(piano.stream.get_length()), HORIZONTAL_ALIGNMENT_LEFT, 54, 16, ivory)
	draw_line(Vector2(310,955),Vector2(690,955),Color("423b39"),2)
	draw_line(Vector2(310,955),Vector2(310+380*clock/piano.stream.get_length(),955),ivory,2)
