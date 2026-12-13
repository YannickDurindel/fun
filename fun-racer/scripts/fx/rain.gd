extends MultiMeshInstance3D
## Falling rain: streaks in a box that follows the camera, animated entirely in the vertex
## shader (one draw call, no per-drop CPU work: the target machine has integrated graphics).
## The streaks lean with the camera's own speed, as rain seen from a moving car does.

const DROPS: int = 2400
const BOX := Vector3(36.0, 18.0, 36.0)

## 0..1: how many of the drops show.
var intensity: float = 0.0:
	set(v):
		intensity = clampf(v, 0.0, 1.0)
		if multimesh != null:
			multimesh.visible_instance_count = int(DROPS * intensity)
		visible = intensity > 0.0

var _material: ShaderMaterial
var _last: Vector3
var _velocity := Vector3.ZERO
var _has_last := false

func _init() -> void:
	_material = ShaderMaterial.new()
	_material.shader = load("res://shaders/fx_rain.gdshader")
	_material.set_shader_parameter(&"box", BOX)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = DROPS
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in DROPS:
		var p := Vector3(rng.randf(), rng.randf(), rng.randf()) * BOX
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
	mm.visible_instance_count = 0
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader places the drops around the camera: never cull the whole set.
	custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	visible = false

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or delta <= 0.0 or not visible:
		return
	var at := cam.global_position
	var step := at - _last
	if _has_last and step.length() < 10.0:   # a camera cut is not motion
		_velocity = _velocity.lerp(step / delta, 1.0 - exp(-delta * 8.0))
	_last = at
	_has_last = true
	_material.set_shader_parameter(&"center", at - cam.global_basis.z * BOX.x * 0.3)
	_material.set_shader_parameter(&"view_velocity", _velocity)
