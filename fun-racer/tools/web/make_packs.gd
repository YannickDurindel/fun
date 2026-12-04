extends SceneTree
## Writes the packs split_pack.py planned:
##   godot --headless -s make_packs.gd -- PLAN.json OUT_DIR
## OUT_DIR/index.pck (the first download, with web_packs.json inside) and OUT_DIR/tracks/*.pck.
## Track pack names carry a hash of their content, so a browser never mixes two builds.

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var out: String = args[1]
	var files: String = plan["files_dir"]
	DirAccess.make_dir_recursive_absolute(out.path_join("tracks"))
	var manifest := {}
	for id: String in plan["packs"]:
		if id == "base":
			continue
		var tmp := out.path_join("tracks/%s.tmp" % id)
		_pack(tmp, files, plan["packs"][id], {})
		var file := "tracks/%s-%s.pck" % [id, FileAccess.get_sha256(tmp).left(8)]
		DirAccess.rename_absolute(tmp, out.path_join(file))
		var f := FileAccess.open(out.path_join(file), FileAccess.READ)
		manifest[id] = {"file": file, "size": f.get_length(), "deps": plan["deps"].get(id, [])}
	var list := files.path_join("../web_packs.json")
	FileAccess.open(list, FileAccess.WRITE).store_string(JSON.stringify(manifest))
	var extra: Dictionary = plan["thinned"].duplicate()
	extra["web_packs.json"] = list
	_pack(out.path_join("index.pck"), files, plan["packs"]["base"], extra)
	print("packed ", manifest.size(), " tracks")
	quit()

func _pack(path: String, files: String, names: Array, extra: Dictionary) -> void:
	var p := PCKPacker.new()
	_check(p.pck_start(path), path)
	names.sort()
	for n: String in names:
		_check(p.add_file("res://" + n, files.path_join(n)), n)
	for n: String in extra:
		_check(p.add_file("res://" + n, extra[n]), n)
	_check(p.flush(), path)

func _check(err: Error, what: String) -> void:
	if err != OK:
		printerr("make_packs: error %d on %s" % [err, what])
		quit(1)
		OS.crash("make_packs failed")
