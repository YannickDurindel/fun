extends SceneTree
## Loads every playable event from a built web version, so a file missing from its packs shows:
##   godot --headless --main-pack SITE/index.pck -s /abs/path/check_build.gd -- --no-save --site=SITE
## One race per circuit (its track pack and the packs it borrows from mounted), and the car
## envelopes must match the shipped sources (else the browser would measure them again).

var _started := false

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false

func _run() -> void:
	var site := ""
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--site="):
			site = a.get_slice("=", 1)
		if a.begins_with("--only="):
			only = a.get_slice("=", 1)
	var catalog: GDScript = load("res://scripts/track/track_catalog.gd")
	var packs: GDScript = load("res://scripts/web/track_packs.gd")
	var envelope: GDScript = load("res://scripts/race/car_envelope.gd")
	var bad := 0
	for f in DirAccess.get_files_at("res://assets/car/specs"):
		if not f.ends_with(".tres"):
			continue
		var spec := "res://assets/car/specs/" + f
		var stored: Variant = JSON.parse_string(FileAccess.get_file_as_string(envelope.res_path(spec)))
		if not (stored is Dictionary) or stored.get("key", "") != envelope.spec_key(spec):
			bad += 1
			print("BAD envelope ", f)
	var game := root.get_node("Game")
	var manifest: Dictionary = packs.manifest()
	var done := {}
	var events := 0
	for info: Object in catalog.playable():
		events += 1
		var id: String = info.dir().get_file()
		if done.has(id) or (not only.is_empty() and not only.split(",").has(id)):
			continue
		done[id] = true
		if not manifest.has(id):
			bad += 1
			print("BAD no pack for ", id)
			continue
		for p: String in [id] + manifest[id]["deps"]:
			if not ProjectSettings.load_resource_pack(site.path_join(manifest[p]["file"]), true):
				bad += 1
				print("BAD cannot mount ", p)
		print("TRACK ", id)
		game.config.track_id = info.id
		var race: Node = load("res://scenes/race.tscn").instantiate()
		root.add_child(race)
		for i in 5:
			await physics_frame
		race.free()
		await process_frame
	print("CHECKED %d circuits for %d playable events, %d packs in the manifest, %d bad" % [done.size(), events, manifest.size(), bad])
	quit(1 if bad > 0 else 0)
