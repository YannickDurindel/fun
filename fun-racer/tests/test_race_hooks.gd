extends TestCase
## The hooks race systems use: TrackZones and the new RaceConfig keys.

func test_zone_contains_wraps_at_the_line() -> void:
	assert_true(TrackZones.contains(10.0, 4900.0, 100.0, 5000.0), "after the line")
	assert_true(TrackZones.contains(4950.0, 4900.0, 100.0, 5000.0), "before the line")
	assert_true(not TrackZones.contains(2000.0, 4900.0, 100.0, 5000.0), "outside")
	assert_true(TrackZones.load_file("res://no/such/zones.json").is_empty(), "no file, no zones")

func test_race_config_keeps_the_new_keys() -> void:
	var a := RaceConfig.new()
	a.weather = &"rain"
	a.damage = true
	a.tyre = &"wet"
	a.session = &"weekend"
	var b := RaceConfig.new()
	b.apply_dict(JSON.parse_string(JSON.stringify(a.to_dict())))
	assert_true(b.weather == &"rain" and b.damage and b.tyre == &"wet" and b.session == &"weekend", "round trip")
	b.apply_dict({"weather": "hail", "tyre": "slick"})
	assert_true(b.weather == &"dry" and b.tyre == &"auto", "unknown values fall back")

func test_limiter_and_handbrake() -> void:
	var car := await spawn("res://scenes/car/car.tscn") as Car
	car.speed_limit_ms = 20.0
	car.forward_speed = 30.0
	car.throttle = 1.0
	car._apply_speed_limit()
	assert_true(car.throttle == 0.0 and car.brake_input > 0.9, "over the limit: no power, brakes")
	car.set_input_override(0.0, 0.0, 0.0, 1.0)
	await physics_frames(2)
	assert_true(car.handbrake == 1.0, "the override carries the handbrake")
