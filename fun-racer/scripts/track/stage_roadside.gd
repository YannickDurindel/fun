extends RefCounted
## The roadside of a rally or rally-raid stage (environment.json "roadside": "stage"): grass
## tussocks and stones beside the road and earth banks along the line of the (invisible)
## barrier. Models from cad/blender/stage_props.py. Visual only, no collision of its own.

const DIR := "res://assets/tracks/_shared/stage/"
const NODE_NAME := "StageRoadside"
const CHUNK: float = 120.0
const RANGE: float = 170.0        ## m beyond a chunk at which its tussocks and stones vanish
const MAX_OUT: float = 17.0       ## m beyond the road edge they reach
## Per surface: [tussocks per metre of road, stones per metre, stone colour, bank colour].
const LOOKS := {
	"gravel": [2.6, 0.45, Color(0.47, 0.43, 0.38), Color(0.44, 0.34, 0.23)],
	"red_gravel": [1.6, 0.55, Color(0.50, 0.32, 0.23), Color(0.52, 0.29, 0.17)],
	"sand": [0.12, 0.30, Color(0.55, 0.41, 0.28), Color(0.72, 0.55, 0.36)],
	"snow": [0.18, 0.08, Color(0.45, 0.46, 0.48), Color(0.90, 0.92, 0.96)],
	"tarmac": [1.8, 0.20, Color(0.50, 0.49, 0.46), Color(0.38, 0.31, 0.21)],
}

static func build(track: Node3D, env: Object) -> Node3D:
	var ts := track.get_node_or_null(^"Trackside")
	var data := track.get("data") as TrackData
	if ts == null or data == null or not ts.has_method(&"barrier_offset") \
			or track.get_node_or_null(NodePath(NODE_NAME)) != null:
		return null
	var surface := str(env.values.get("surface", "tarmac"))
	var look: Array = LOOKS.get(surface, LOOKS["tarmac"])
	var meshes: Array[Mesh] = [_mesh("tussock"), _mesh("rock_a"), _mesh("rock_b")]
	if meshes.has(null):
		return null
	var grass: Color = env.color("verge", "grass_color")
	var dry: Color = env.color("verge", "dry_color")
	if surface == "sand" or surface == "snow":
		grass = Color(0.42, 0.34, 0.18)
		dry = Color(0.55, 0.45, 0.27)
	var space := track.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(track.get("track_id")))
	var batches := {}     # Vector2i(chunk, mesh) -> [Array[Transform3D], Array[Color]]
	var counts: Array[float] = [float(look[0]), float(look[1]) * 0.6, float(look[1]) * 0.4]
	for kind in 3:
		var n := int(data.length * counts[kind])
		for i in n:
			var s := rng.randf() * data.length
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var edge: float = data.width_at(s) * 0.5
			# Thickest near the road, thinning outwards.
			var d := edge + 0.5 + pow(rng.randf(), 1.7) * MAX_OUT
			var wall := float(ts.call(&"barrier_offset", s, side))
			if absf(d - (wall + 0.6)) < 1.0:
				continue
			var p := _ground(ts, space, s, side, d)
			var size: float
			var col: Color
			if kind == 0:
				size = rng.randf_range(0.18, 0.55) * (1.0 + 0.5 * float(d > edge + 4.0))
				col = grass.lerp(dry, rng.randf()) * rng.randf_range(0.8, 1.25)
			else:
				size = rng.randf_range(0.10, 0.34) + pow(rng.randf(), 7.0) * (1.1 if d > edge + 2.5 else 0.2)
				col = (look[2] as Color) * rng.randf_range(0.75, 1.2)
			col.a = 1.0
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.75, 1.15), size))
			var key := Vector2i(int(s / CHUNK), kind)
			if not batches.has(key):
				batches[key] = [[], []]
			(batches[key][0] as Array).append(Transform3D(b, p + Vector3.DOWN * 0.03))
			(batches[key][1] as Array).append(col)
	var root := Node3D.new()
	root.name = NODE_NAME
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	var blade := mat.duplicate() as StandardMaterial3D
	blade.cull_mode = BaseMaterial3D.CULL_DISABLED
	for key: Vector2i in batches:
		var xfs: Array = batches[key][0]
		var centre := Vector3.ZERO
		for t: Transform3D in xfs:
			centre += t.origin
		centre /= xfs.size()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[key.y]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			var t: Transform3D = xfs[i]
			t.origin -= centre
			mm.set_instance_transform(i, t)
			mm.set_instance_color(i, batches[key][1][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = centre
		mmi.material_override = blade if key.y == 0 else mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = RANGE + CHUNK * 0.5
		root.add_child(mmi)
	_banks(root, ts, space, data, look[3], rng)
	track.add_child(root)
	return root

static func _mesh(name: String) -> Mesh:
	var scene := load(DIR + name + ".glb") as PackedScene
	if scene == null:
		return null
	var root := scene.instantiate()
	var found: Mesh = null
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		found = (n as MeshInstance3D).mesh
		break
	root.free()
	return found

static func _ground(ts: Node, space: PhysicsDirectSpaceState3D, s: float, side: float, d: float) -> Vector3:
	var xf: Transform3D = ts.call(&"frame_at", s)
	var p: Vector3 = ts.call(&"lateral_point", s, side, d, xf)
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 30.0, p + Vector3.DOWN * 50.0)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		p.y = (hit["position"] as Vector3).y
	return p

## Earth banks over stretches of both sides, just outside the barrier line.
static func _banks(root: Node3D, ts: Node, space: PhysicsDirectSpaceState3D, data: TrackData,
		colour: Color, rng: RandomNumberGenerator) -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Cross-section: (m outwards from the barrier line, share of the height).
	var profile: Array[Vector2] = [Vector2(0.05, -0.15), Vector2(0.35, 0.62), Vector2(0.85, 1.0),
			Vector2(1.5, 0.66), Vector2(2.3, -0.2)]
	for side: float in [-1.0, 1.0]:
		var s := rng.randf_range(10.0, 80.0)
		while s < data.length - 30.0:
			var end := minf(s + rng.randf_range(25.0, 160.0), data.length - 5.0)
			var steps := maxi(3, int((end - s) / 3.0))
			var height := rng.randf_range(0.45, 1.25)
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var prev: Array = []
			for i in steps + 1:
				var at := lerpf(s, end, float(i) / steps)
				var fade := minf(1.0, minf(i, steps - i) / 3.0)
				var wall := float(ts.call(&"barrier_offset", at, side))
				var base := _ground(ts, space, at, side, wall - 0.5)
				var h := height * fade * rng.randf_range(0.75, 1.25)
				var ring: Array = []
				for k in profile.size():
					var xf: Transform3D = ts.call(&"frame_at", at)
					var v: Vector3 = ts.call(&"lateral_point", at, side, wall + profile[k].x + rng.randf_range(-0.12, 0.12), xf)
					v.y = base.y + profile[k].y * h - (0.12 if fade <= 0.0 else 0.0)
					ring.append([v, colour * rng.randf_range(0.72, 1.18)])
				if not prev.is_empty():
					for k in profile.size() - 1:
						for c: Array in [prev[k], ring[k], ring[k + 1], prev[k], ring[k + 1], prev[k + 1]]:
							var col: Color = c[1]
							col.a = 1.0
							st.set_color(col)
							st.add_vertex(c[0])
				prev = ring
			st.generate_normals()
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.material_override = mat
			mi.visibility_range_end = 900.0
			root.add_child(mi)
			s = end + rng.randf_range(15.0, 140.0)
