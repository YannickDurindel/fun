extends TestCase
## Arcade drift by road type and car: a loose or wet road slides earlier, further and lazier on
## less lock; rally cars hold a slide on the throttle there; the handbrake starts one in the cars
## that have one.

const HZ := 240

## A car of `kit` on a flat pad of road type `road` (with the grip TrackEnvironment gives it).
func _spawn_on(kit: String, road: String) -> Car:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	if road != "tarmac":
		ground.set_meta(&"road_type", StringName(road))
		ground.set_meta(&"grip", float(TrackEnvironment.SURFACE_PHYSICS[road][0]))
		ground.set_meta(&"drag", float(TrackEnvironment.SURFACE_PHYSICS[road][1]))
	add_child(ground)
	var car := (load("res://scenes/car/car.tscn") as PackedScene).instantiate() as Car
	car.handling = Car.HANDLING_ARCADE
	car.position = Vector3(0, 0.40, 0)
	add_child(car)
	CarKit.apply(car, kit)
	car.set_input_override(0.0, 0.0, 0.0)
	await physics_frames(HZ / 2)
	return car

func _launch(car: Car, kmh: float) -> void:
	car.linear_velocity = -car.global_transform.basis.z * (kmh / 3.6)
	car.angular_velocity = Vector3.ZERO
	await physics_frames(2)

func _free(car: Car) -> void:
	for c in get_children():
		c.queue_free()
	await physics_frames(2)

## Holds the inputs for `seconds`: did it slide, when did it start, peak body slip.
func _hold(car: Car, seconds: float, throttle: float, brake: float, steer: float, handbrake: float = 0.0) -> Dictionary:
	car.set_input_override(throttle, brake, steer, handbrake)
	var out := {"start_s": -1.0, "peak": 0.0, "drifting": false}
	for i in int(seconds * HZ):
		await get_tree().physics_frame
		if car.is_drifting and out["start_s"] < 0.0:
			out["start_s"] = (i + 1) / float(HZ)
		out["peak"] = maxf(out["peak"], absf(rad_to_deg(car.slip_angle)))
	out["drifting"] = car.is_drifting
	return out

## Brake + full lock from `kmh`.
func _brake_turn(kit: String, road: String, kmh: float, wet: float = 0.0) -> Dictionary:
	var car := await _spawn_on(kit, road)
	car.wetness = wet
	await _launch(car, kmh)
	var r := await _hold(car, 1.0, 0.0, 1.0, 1.0)
	r["lock"] = car.steer_surface
	r["looseness"] = car.looseness
	print("    %s on %s (wet %.1f) from %.0f km/h: slide after %.2f s, peak %.1f deg, loose %.2f, lock %.2f"
			% [kit, road, wet, kmh, r["start_s"], r["peak"], r["looseness"], r["lock"]])
	await _free(car)
	return r

func test_looseness_table() -> void:
	assert_true(DriftSurface.looseness(&"tarmac", 0.0) == 0.0, "dry tarmac")
	assert_true(DriftSurface.looseness(&"snow", 0.0) > DriftSurface.looseness(&"gravel", 0.0), "snow over gravel")
	assert_between(DriftSurface.looseness(&"tarmac", 1.0), 0.2, 0.6, "wet tarmac")

func test_loose_road_slides_earlier_and_on_less_lock() -> void:
	# 100 km/h is under the F1 car's entry speed on tarmac, over it on snow.
	var dry := await _brake_turn(CarKit.F1, "tarmac", 100.0)
	var snow := await _brake_turn(CarKit.F1, "snow", 100.0)
	assert_true(dry["start_s"] < 0.0, "no F1 slide at 100 km/h on tarmac")
	assert_true(snow["start_s"] > 0.0, "it slides on snow")
	assert_true(dry["lock"] == 1.0 and snow["lock"] < 0.6, "less steering lock on snow (%.2f)" % snow["lock"])
	var fast := await _brake_turn(CarKit.F1, "tarmac", 180.0)
	var wet := await _brake_turn(CarKit.F1, "tarmac", 180.0, 1.0)
	assert_true(wet["start_s"] > 0.0 and wet["start_s"] < fast["start_s"], "wet tarmac lets go sooner")

func test_rally_car_slides_bigger_on_gravel_and_holds_on_the_throttle() -> void:
	var tar := await _brake_turn(CarKit.RALLY, "tarmac", 100.0)
	var gravel := await _brake_turn(CarKit.RALLY, "gravel", 100.0)
	assert_true(gravel["start_s"] > 0.0 and gravel["start_s"] < tar["start_s"], "earlier on gravel")
	assert_true(gravel["peak"] > tar["peak"] + 4.0, "a bigger angle on gravel (%.1f vs %.1f deg)" % [gravel["peak"], tar["peak"]])
	for road: String in ["tarmac", "gravel"]:
		var car := await _spawn_on(CarKit.RALLY, road)
		await _launch(car, 100.0)
		await _hold(car, 0.5, 0.0, 1.0, 1.0)
		var after := await _hold(car, 1.0, 1.0, 0.0, 1.0)
		assert_true(after["drifting"] == (road == "gravel"), "throttle alone holds the slide only on gravel (%s)" % road)
		await _free(car)

func test_handbrake() -> void:
	for kit: String in [CarKit.RALLY, CarKit.DRIFT, CarKit.F1]:
		var car := await _spawn_on(kit, "tarmac")
		await _launch(car, 60.0)
		var r := await _hold(car, 0.8, 0.0, 0.0, 1.0, 1.0)
		print("    %s handbrake at 60 km/h: slide after %.2f s, peak %.1f deg" % [kit, r["start_s"], r["peak"]])
		if kit == CarKit.F1:
			assert_true(r["start_s"] < 0.0, "the F1 car has no handbrake")
		else:
			assert_true(r["start_s"] > 0.0 and r["start_s"] < 0.2, "%s: the handbrake starts a slide at once" % kit)
			assert_true(r["peak"] > 20.0, "%s: and a tight one (%.1f deg)" % [kit, r["peak"]])
		await _free(car)

## A flick against a leftover slide must not switch the drift on and off every tick.
func test_handbrake_flick_does_not_flicker() -> void:
	var car := await _spawn_on(CarKit.RALLY, "tarmac")
	await _launch(car, 90.0)
	await _hold(car, 0.6, 0.0, 0.0, 1.0, 1.0)
	car.set_input_override(0.0, 0.0, -1.0, 1.0)
	var changes := 0
	var was := car.is_drifting
	for i in HZ:
		await get_tree().physics_frame
		changes += 1 if car.is_drifting != was else 0
		was = car.is_drifting
	assert_true(changes <= 2, "one exit and one entry at most (%d changes)" % changes)
	await _free(car)

func test_kit_character() -> void:
	var f1 := await _brake_turn(CarKit.F1, "tarmac", 180.0)
	var kart := await _brake_turn(CarKit.KART, "tarmac", 100.0)
	var drift := await _brake_turn(CarKit.DRIFT, "tarmac", 100.0)
	var moto := await _brake_turn(CarKit.MOTO, "snow", 150.0)
	assert_true(kart["start_s"] > 0.0 and kart["peak"] < f1["peak"] + 1.0, "a kart makes small slides")
	assert_true(drift["peak"] > f1["peak"] + 10.0, "the drift car holds big angles")
	assert_true(moto["start_s"] < 0.0, "a bike never slides")
