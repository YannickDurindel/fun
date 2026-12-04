extends SceneTree
## Pictures of every vehicle kit on a plain studio floor, for judging the bodies.
## Run: tools/bin/godot --path . -s res://tools/car_studio.gd -- --out=/abs/dir [--kits=f1,gt] [--zoom=2]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := "res://shots/studio"
	var only := PackedStringArray()
	var zoom := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--zoom="):
			zoom = float(a.get_slice("=", 1))
		elif a.begins_with("--kits="):
			only = a.get_slice("=", 1).split(",")
	DirAccess.make_dir_recursive_absolute(out)
	var kit_script: Script = load("res://scripts/car/car_kit.gd")
	var kits: Array = ["f1"]
	var seen := {}
	var table: Dictionary = kit_script.get_script_constant_map()["KITS"]
	for k: String in table:
		if not seen.has(table[k]["body"]):
			seen[table[k]["body"]] = true
			kits.append(k)
	var stage := Node3D.new()
	root.add_child(stage)
	var sky: Node = (load("res://scenes/world/sky_environment.tscn") as PackedScene).instantiate()
	stage.add_child(sky)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = box.size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.33, 0.34, 0.36)
	mat.roughness = 0.85
	bm.material = mat
	mesh.mesh = bm
	floor_body.add_child(mesh)
	stage.add_child(floor_body)
	var cam := Camera3D.new()
	cam.fov = 32.0
	stage.add_child(cam)
	for kit: String in kits:
		if only.size() > 0 and not only.has(kit):
			continue
		var car: Node3D = (load("res://scenes/car/car.tscn") as PackedScene).instantiate()
		car.position = Vector3(0, 0.7, 0)
		stage.add_child(car)
		kit_script.call(&"apply", car, kit)
		for i in 90:
			await physics_frame
		var views := {"front": Vector3(-5.2, 2.0, -7.0), "rear": Vector3(5.6, 2.4, 6.8), "side": Vector3(-9.4, 1.0, 0.0)}
		for v: String in views:
			var target := car.global_position
			target.y = 0.55
			cam.global_position = target + views[v] / zoom
			cam.look_at(target)
			cam.make_current()
			for i in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s_%s.png" % [out, kit, v])
		print("studio: ", kit)
		car.queue_free()
		await process_frame
	print("studio done")
	quit()
