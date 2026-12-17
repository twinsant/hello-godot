extends Node

signal downloaded(song: Dictionary)

var errors: PackedStringArray = []
var base_url := ""
var transfer: HTTPRequest

func _ready() -> void:
	if OS.has_feature("web"):
		base_url = JavaScriptBridge.eval("new URL('songs/', document.baseURI).href")

func bundled_song() -> Dictionary:
	return {"id": "elise", "title": "献给爱丽丝", "artist": "贝多芬",
		"accent": Color("ffa05f"), "audio": load("res://elise.ogg"),
		"notes": load("res://score.gd").NOTES}

func _local_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://songs")
	var folder := OS.get_executable_path().get_base_dir()
	if OS.has_feature("macos") and folder.ends_with(".app/Contents/MacOS"):
		folder = folder.get_base_dir().get_base_dir().get_base_dir()
	return folder.path_join("songs")

func _request() -> HTTPRequest:
	var request := HTTPRequest.new()
	request.timeout = 45
	request.download_chunk_size = 1048576
	request.body_size_limit = 33554432
	add_child(request)
	return request

func _index() -> PackedByteArray:
	if base_url.is_empty():
		return FileAccess.get_file_as_bytes(_local_dir().path_join("index.json"))
	var request := _request()
	var data := PackedByteArray()
	if request.request(base_url + "index.json") == OK:
		var result: Array = await request.request_completed
		if result[0] == HTTPRequest.RESULT_SUCCESS and result[1] == 200:
			data = result[3]
	request.queue_free()
	return data

func load_songs() -> Array:
	errors.clear()
	var raw := await _index()
	if raw.is_empty():
		errors.append("index.json")
		return []
	var ids = JSON.parse_string(raw.get_string_from_utf8())
	if not ids is Array or ids.is_empty():
		errors.append("index.json")
		return []
	var songs := []
	var seen := {}
	for item in ids:
		var entry: Dictionary = item if item is Dictionary else {"id": item}
		var id = entry.get("id")
		if not id is String or not id.is_valid_ascii_identifier() or seen.has(id):
			errors.append("index.json")
			continue
		seen[id] = true
		if not base_url.is_empty():
			if id == "elise":
				continue
			var size = entry.get("size", 0)
			songs.append({"id": id, "title": str(entry.get("title", id)),
				"artist": str(entry.get("artist", "")),
				"accent": Color.from_string(str(entry.get("accent", "")), Color("ffa05f")),
				"size": int(size) if typeof(size) in [TYPE_FLOAT, TYPE_INT] else 0})
			continue
		var filename: String = id + ".zip"
		var song := _read_zip(_local_dir().path_join(filename), id)
		if song.is_empty():
			errors.append(filename)
			push_warning("Missing or invalid song package: " + filename)
		else:
			songs.append(song)
	return songs

func cancel_download() -> void:
	if transfer != null:
		transfer.cancel_request()
		transfer.queue_free()
		transfer = null

func download(id: String) -> void:
	transfer = _request()
	transfer.request_completed.connect(_complete.bind(id, transfer), CONNECT_ONE_SHOT)
	if transfer.request(base_url + id + ".zip") != OK:
		cancel_download()
		downloaded.emit({})

func _complete(result: int, code: int, _headers: PackedStringArray, data: PackedByteArray,
		id: String, request: HTTPRequest) -> void:
	if request != transfer:
		return
	transfer.queue_free()
	transfer = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or data.is_empty():
		downloaded.emit({})
		return
	# ZIPReader accepts paths only. Keep the temporary file alive until close().
	var temp := FileAccess.create_temp(FileAccess.READ_WRITE, "song", "zip")
	if temp == null or not temp.store_buffer(data):
		downloaded.emit({})
		return
	temp.flush()
	downloaded.emit(_read_zip(temp.get_path_absolute(), id))

func _read_zip(path: String, id: String) -> Dictionary:
	var archive := ZIPReader.new()
	if archive.open(path) != OK:
		return {}
	var song := _decode(archive, id)
	archive.close()
	return song

func _decode(archive: ZIPReader, id: String) -> Dictionary:
	var meta = JSON.parse_string(archive.read_file("manifest.json").get_string_from_utf8())
	if not meta is Dictionary or meta.get("version") != 1 or meta.get("id") != id:
		return {}
	if meta.get("audio") != "audio.ogg" or meta.get("chart") != "chart.json":
		return {}
	for key in ["title", "artist", "accent"]:
		if not meta.get(key) is String or meta[key].strip_edges().is_empty():
			return {}
	if not Color.html_is_valid(meta.accent):
		return {}
	var audio := AudioStreamOggVorbis.load_from_buffer(archive.read_file(meta.audio))
	if audio == null or audio.get_length() <= 0:
		return {}
	audio.loop = false
	var rows = JSON.parse_string(archive.read_file(meta.chart).get_string_from_utf8())
	if not rows is Array or not _valid_chart(rows, audio.get_length()):
		return {}
	return {"id": id, "title": meta.title, "artist": meta.artist,
		"accent": Color.html(meta.accent), "audio": audio, "notes": rows}

static func _pitch(value: Variant) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] and value >= 0 and value <= 127 and value == floor(value)

static func _valid_chart(rows: Array, duration: float) -> bool:
	var last := [-1.0, -1.0]
	for row in rows:
		if not row is Array or row.size() != 5 or not row[4] is Array:
			return false
		for i in 4:
			if not typeof(row[i]) in [TYPE_FLOAT, TYPE_INT] or not is_finite(row[i]):
				return false
		if (row[1] != 0 and row[1] != 1) or not _pitch(row[2]) or row[3] <= 0:
			return false
		# Godot reads JSON numbers as floats; notation indexes by integer pitch.
		row[1] = int(row[1])
		row[2] = int(row[2])
		if row[0] < 0 or row[0] >= duration or row[0] <= last[row[1]]:
			return false
		last[row[1]] = row[0]
		for i in row[4].size():
			if not _pitch(row[4][i]):
				return false
			row[4][i] = int(row[4][i])
	return last[0] >= 0
