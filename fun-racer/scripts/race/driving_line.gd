extends MeshInstance3D
## The driving line: a dashed ribbon along the racing line of the player's car (the plan the
## AutoBrake reads), coloured by how the current speed compares with the speed planned at
## that spot: green fine, yellow a bit fast, red too fast. Settings `gameplay/driving_line`:
## 0 off, 1 only the braking zones, 2 full.
##
## Cheap by design: one static mesh for the whole lap, built once (and again if the plan
## changes). Each vertex carries its distance round the lap, planned speed and braking flag;
## the shader does the colour and shows only the stretch ahead, so a frame costs two
## uniforms on the CPU.

const SHADER := preload("res://shaders/driving_line.gdshader")
const STEP: float = 4.0          ## m between cross-sections
const HALF_WIDTH: float = 0.4    ## m
const LIFT: float = 0.06         ## m above the road
## Planned speed falling faster than this (m/s per metre) is a braking zone.
const BRAKE_SLOPE: float = 0.06
## A braking zone is shown from this far before it starts (m).
const LEAD_IN: float = 45.0
const PLAN_CHECK: float = 0.5    ## s between looks for a changed plan

var mode: int = 0

var _car: Car
var _assist: AutoBrake
var _material := ShaderMaterial.new()
var _plan_key: float = -1.0
var _check: float = 0.0
var _s: float = -1.0

func setup(car: Car, assist: AutoBrake) -> void:
	name = "DrivingLine"
	_car = car
	_assist = assist

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material.shader = SHADER
	material_override = _material
	Settings.changed.connect(_on_setting_changed)
	_car.respawned.connect(func() -> void: _s = -1.0)
	_read_setting()

func _on_setting_changed(section: String, key: String) -> void:
	if section == "gameplay" and key == "driving_line":
		_read_setting()

func _read_setting() -> void:
	mode = clampi(int(Settings.get_value("gameplay", "driving_line")), 0, 2)
	visible = mode > 0 and mesh != null
	_material.set_shader_parameter(&"full", mode == 2)
	_check = 0.0

func _process(delta: float) -> void:
	if mode == 0 or _car == null or not is_instance_valid(_car):
		return
	_check -= delta
	if _check <= 0.0:
		_check = PLAN_CHECK
		refresh()
	if mesh == null:
		return
	_s = _assist.planner().closest_s(_car.global_position, _s)
	_material.set_shader_parameter(&"car_s", _s)
	_material.set_shader_parameter(&"car_speed", _car.linear_velocity.length())

## Builds the ribbon when there is a plan and it is not the one already drawn.
func refresh() -> void:
	var plan := _assist.planner()
	if not plan.ensure_plan() or plan.predicted_lap_time == _plan_key:
		return
	_plan_key = plan.predicted_lap_time
	mesh = build_mesh(plan)
	var data := plan.track.data
	_material.set_shader_parameter(&"lap_length", data.length if data.closed else 0.0)
	visible = mode > 0

## Braking flag per cross-section: where the planned speed falls, plus LEAD_IN before it.
static func braking_flags(speeds: PackedFloat32Array, step: float, closed: bool) -> PackedByteArray:
	var n := speeds.size()
	var flags := PackedByteArray()
	flags.resize(n)
	var lead := int(ceil(LEAD_IN / step))
	for i in n:
		if i + 1 >= n and not closed:
			continue
		if (speeds[i] - speeds[(i + 1) % n]) / step <= BRAKE_SLOPE:
			continue
		for k in range(lead + 1):
			var j := i - k
			if j < 0:
				if not closed:
					break
				j += n
			flags[j] = 1
	return flags

static func build_mesh(plan: Autopilot) -> ArrayMesh:
	var track := plan.track
	var data := track.data
	var road := track.get_node_or_null(^"Road")
	var measured := road != null and road.has_method(&"has_sections") and bool(road.call(&"has_sections"))
	var n := maxi(2, int(data.length / STEP))
	var step := data.length / n if data.closed else data.length / (n - 1)
	var speeds := PackedFloat32Array()
	speeds.resize(n)
	for i in n:
		speeds[i] = plan.target_speed_at(i * step)
	var flags := braking_flags(speeds, step, data.closed)
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()    # x: across (0 / 1), y: distance round the lap
	var uv2s := PackedVector2Array()   # x: planned speed (m/s), y: braking zone (0 / 1)
	var indices := PackedInt32Array()
	# A closed lap repeats the first cross-section at s = length, so the seam has no jump.
	var count := n + 1 if data.closed else n
	for i in count:
		var s := i * step
		var frame := data.sample(s)
		var off := plan.line_offset_at(s)
		for side: float in [-1.0, 1.0]:
			var lateral := off + side * HALF_WIDTH
			var p: Vector3 = road.call(&"surface_point", data.wrap_s(s), lateral) if measured \
					else frame.origin + frame.basis.x * lateral
			vertices.append(p + frame.basis.y * LIFT)
			uvs.append(Vector2(side * 0.5 + 0.5, s))
			uv2s.append(Vector2(speeds[i % n], flags[i % n]))
		if i + 1 < count:
			var a := i * 2
			indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out
