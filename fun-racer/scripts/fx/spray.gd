extends Node3D
## Spray thrown up behind cars on a wet road: one shared smoke pool (tyre_smoke.gd) fed by
## the four cars nearest the camera.

const TyreSmoke := preload("res://scripts/fx/tyre_smoke.gd")

const POOL: int = 320
const MIN_SPEED: float = 12.0    ## m/s: below this the water stays on the road
const FULL_SPEED: float = 60.0
const DRY_WETNESS: float = 0.2   ## below this there is nothing to throw up
const FULL_WETNESS: float = 0.7
const TINT := Color(0.72, 0.75, 0.78)
## Behind the car's origin, between the rear wheels, near the road.
const EMIT_AT := Vector3(0.0, -0.25, 2.3)

var cars: Array[Car] = []
var wetness: float = 0.0

var _pool: TyreSmoke

func _ready() -> void:
	_pool = TyreSmoke.new()
	add_child(_pool)
	_pool.set_pool_size(POOL)

## 0..1 of spray from a car at this speed on a road this wet.
static func strength(road_wetness: float, speed: float) -> float:
	return clampf((road_wetness - DRY_WETNESS) / (FULL_WETNESS - DRY_WETNESS), 0.0, 1.0) \
			* clampf((speed - MIN_SPEED) / (FULL_SPEED - MIN_SPEED), 0.0, 1.0)

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var from := cam.global_position if cam != null else Vector3.ZERO
	var near := cars.filter(func(c: Car) -> bool: return is_instance_valid(c) and c.is_inside_tree())
	near.sort_custom(func(a: Car, b: Car) -> bool:
		return a.global_position.distance_squared_to(from) < b.global_position.distance_squared_to(from))
	var positions := PackedVector3Array()
	var intensities := PackedFloat32Array()
	var normals := PackedVector3Array()
	var velocity := Vector3.ZERO
	var tints := PackedColorArray()
	for i in mini(near.size(), TyreSmoke.SOURCES):
		var car: Car = near[i]
		positions.append(car.global_transform * EMIT_AT)
		normals.append(car.global_basis.y)
		intensities.append(strength(wetness, car.speed_kmh / Car.KMH) * 0.7)
		tints.append(TINT)
		if i == 0:
			velocity = car.linear_velocity
	_pool.step(delta, positions, intensities, velocity, normals, tints)
