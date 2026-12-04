class_name TrackPacks
extends RefCounted
## Track files in the browser version. The web build ships the game, the cars and a thinned
## centreline of every track (for the menu maps) in the first download; the rest of each track
## (road, scenery, textures) is a pack of its own, fetched when a race on it starts
## (tools/web/build_web.sh makes them).
## Outside that build there is no manifest, so needed() is always false.
## Packs are kept in the browser's memory for the session; reloading the page fetches them
## again from the browser cache.

const MANIFEST := "res://web_packs.json"
const DIR := "/tmp"
const CHUNK := 4 * 1024 * 1024

static var _manifest: Variant = null
static var _loaded := {}

## Pack id -> {"file": String, "size": bytes, "deps": [pack ids]}.
static func manifest() -> Dictionary:
	if _manifest == null:
		var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST)) \
				if FileAccess.file_exists(MANIFEST) else null
		_manifest = m if m is Dictionary else {}
	return _manifest

## Packs still missing before a race on `info` can load.
static func missing(info: TrackInfo) -> PackedStringArray:
	var out: PackedStringArray = []
	var id := info.dir().get_file()
	if not manifest().has(id):
		return out
	for p: String in [id] + (manifest()[id].get("deps", []) as Array):
		if manifest().has(p) and not _loaded.has(p):
			out.append(p)
	return out

## Downloads and mounts what missing(info) lists. `progress` is called with 0..1. False when a
## download failed (a later call tries again).
static func fetch(host: Node, info: TrackInfo, progress: Callable) -> bool:
	var ids := missing(info)
	var total := 0.0
	for id in ids:
		total += float(manifest()[id]["size"])
	var done := 0.0
	for id in ids:
		var entry: Dictionary = manifest()[id]
		var path := DIR.path_join(str(entry["file"]).get_file())
		var request := HTTPRequest.new()
		request.accept_gzip = false   # the browser already decompresses
		request.download_chunk_size = CHUNK
		host.add_child(request)
		var result: Array = []
		request.request_completed.connect(func(r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
			result.append_array([r, code, body]))
		if request.request(_url(str(entry["file"]))) != OK:
			request.queue_free()
			return false
		while result.is_empty():
			progress.call((done + request.get_downloaded_bytes()) / maxf(total, 1.0))
			await host.get_tree().process_frame
		request.queue_free()
		if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200 or not _mount(path, result[2], int(entry["size"])):
			push_error("TrackPacks: cannot get %s (result %d, status %d)" % [entry["file"], result[0], result[1]])
			return false
		_loaded[id] = true
		done += float(entry["size"])
	return true

## Writes a downloaded pack to `path` and adds its files to res://, replacing the first
## download's thinned centreline.
static func _mount(path: String, body: PackedByteArray, size: int) -> bool:
	if body.size() != size:
		push_error("TrackPacks: %s has %d bytes, expected %d" % [path.get_file(), body.size(), size])
		return false
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null or not f.store_buffer(body):
		push_error("TrackPacks: cannot write %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	f.close()
	if not ProjectSettings.load_resource_pack(path, true):
		push_error("TrackPacks: cannot mount %s" % path)
		return false
	return true

## Absolute address of a file next to the page.
static func _url(file: String) -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URL('%s', document.baseURI).href" % file, true))
	return file
