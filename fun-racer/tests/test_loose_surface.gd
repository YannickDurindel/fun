extends TestCase
## Loose rally surfaces (environment.json "surface"): less tyre grip and more drag on the road,
## and an autopilot that plans for it.

func test_grip_per_surface() -> void:
	for pair: Array in [["tarmac", 1.0], ["gravel", 0.62], ["sand", 0.55], ["snow", 0.40]]:
		var env := TrackEnvironment.new()
		env.values["surface"] = pair[0]
		assert_true(is_equal_approx(env.road_grip(), pair[1]), "%s grip %.2f" % [pair[0], env.road_grip()])

func test_car_reads_a_loose_road() -> void:
	var car := spawn("res://scenes/main.tscn").get_node("Car") as Car
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	body.add_child(shape)
	body.set_meta(&"surface", "asphalt")
	body.set_meta(&"grip", 0.4)
	body.set_meta(&"drag", 0.4)
	car.read_surface(0, body, 0)
	assert_true(is_equal_approx(car.surface_grip(0), 0.4) and is_equal_approx(car.surface_drag(0), 0.4), "snow road")
	body.set_meta(&"surface", "grass")
	car.read_surface(0, body, 0)
	assert_true(car.surface_grip(0) <= 0.401, "the verge of a snow road grips no better than the road")
	body.remove_meta(&"grip")
	body.set_meta(&"surface", "asphalt")
	car.read_surface(0, body, 0)
	assert_true(is_equal_approx(car.surface_grip(0), 1.0), "tarmac unchanged")
	body.free()
