extends TestCase
## Weather (scripts/race/weather.gd): wetness on every car, matching tyres and grip for the
## plans, a wet road and sky, and wet laps filed apart from dry ones.

const BestRecord := preload("res://scripts/race/best_record.gd")

func _reset(weather: StringName = &"dry", tyre: StringName = &"auto") -> void:
	Game.config.weather = weather
	Game.config.tyre = tyre
	Game.config.bots = 0

func test_wetness_and_compounds() -> void:
	assert_true(Weather.wetness_at(&"dry", 50.0) == 0.0, "dry")
	var damp := Weather.wetness_at(&"damp", 0.0)
	var rain := Weather.wetness_at(&"rain", 0.0)
	assert_true(damp > 0.0 and rain > damp, "damp < rain")
	var start := Weather.wetness_at(&"changeable", 0.0, 300.0)
	var peak := Weather.wetness_at(&"changeable", 150.0, 300.0)
	assert_true(peak > start + 0.5, "changeable weather changes: %.2f -> %.2f" % [start, peak])
	assert_true(Weather.compound_for(start) == &"medium", "starts on slicks")
	assert_true(Weather.compound_for(damp) == &"intermediate", "inters on a damp road")
	assert_true(Weather.compound_for(rain) == &"wet", "wets in the rain")

func test_plan_grip_follows_the_wetness() -> void:
	var env := TrackEnvironment.new()
	assert_true(env.road_grip() == 1.0, "dry tarmac")
	env.wetness = 0.85
	assert_between(env.road_grip(), 0.7, 0.8, "arcade in the rain")
	env.plan_compound = &"wet"
	var wets := env.road_grip()
	env.plan_compound = &"medium"
	assert_true(env.road_grip() < wets - 0.15, "slicks grip far less than wets in the rain")
	env.wetness = 0.0
	assert_true(env.road_grip() == 1.0, "no wetness, no change")

func test_wet_records_are_filed_apart() -> void:
	var dry := BestRecord.path("x", &"simulation")
	BestRecord.condition = BestRecord.WET
	var wet := BestRecord.path("x", &"simulation")
	var ghost := GhostData.path_for("x", &"arcade")
	BestRecord.condition = ""
	assert_true(wet != dry and wet.ends_with("best_x.wet.sim.json"), "wet record: " + wet)
	assert_true(ghost.ends_with("x.wet.ghost"), "wet ghost: " + ghost)

## A race scene in the rain: the car is wet, on wets, planning with less grip, under a grey
## sky on a glossy road; leaving puts everything back.
func test_rain_race() -> void:
	_reset(&"rain")
	var settings := get_node("/root/Settings")
	settings.call(&"set_value", "gameplay", "handling", "simulation")
	var shader := load("res://assets/tracks/red_bull_ring/road_tarmac.gdshader") as Shader
	var code := shader.code
	var scene := spawn("res://scenes/race.tscn")
	await physics_frames(4)
	var car := scene.get_node("Car") as Car
	var track := scene.get_node("Track") as Track
	var weather := track.get_node_or_null(^"Weather") as Weather
	assert_true(weather != null, "a rainy race has weather")
	if weather != null:
		assert_true(car.wetness > 0.8, "the car is on a wet road")
		assert_true(car.sim != null and car.sim.state.compound == &"wet", "full wets fitted")
		assert_true(track.environment.road_grip() < 0.8, "the autopilot plans for the wet")
		assert_true(weather.get_node_or_null(^"Rain") != null and (weather.get_node(^"Rain") as Node3D).visible, "rain falls")
		assert_true(BestRecord.path("red_bull_ring", &"arcade").ends_with(".wet.json"), "wet records")
		assert_true(track.environment._wet_materials.size() > 0, "the road is wet")
		for mat: ShaderMaterial in track.environment._wet_materials:
			assert_true(float(mat.get_shader_parameter(&"wetness")) > 0.8, "wet road material")
			assert_true(mat.shader.get_shader_uniform_list().any(
					func(u: Dictionary) -> bool: return u["name"] == "wetness"), "the shader still compiles")
	scene.free()
	assert_true(BestRecord.condition == "", "dry records again")
	assert_true(shader.code == code, "the road shader is put back")
	_reset()

## The plan slows down for the rain, and a changeable race re-plans as the road gets wet.
func test_autopilot_slows_and_replans() -> void:
	_reset()
	var dry := spawn("res://scenes/race.tscn")
	await physics_frames(2)
	var plan := (dry.get_node("Car") as Car).auto_brake.planner()
	assert_true(plan.ensure_plan(), "a plan")
	var dry_lap := plan.predicted_lap_time
	dry.free()
	_reset(&"changeable")
	var scene := spawn("res://scenes/race.tscn")
	await physics_frames(2)
	var car := scene.get_node("Car") as Car
	var weather := scene.get_node("Track/Weather") as Weather
	plan = car.auto_brake.planner()
	assert_true(plan.ensure_plan(), "a plan")
	var early := plan.predicted_lap_time
	var race := scene.get_node("Track/Race") as RaceManager
	race.start_now()
	race.race_time = weather.period * 0.5
	await physics_frames(90)
	assert_true(car.wetness > 0.6, "it has rained: %.2f" % car.wetness)
	assert_true(plan.predicted_lap_time > early + 2.0 and plan.predicted_lap_time > dry_lap + 3.0,
			"slower plan in the wet: dry %.1f, start %.1f, rain %.1f" % [dry_lap, early, plan.predicted_lap_time])
	scene.free()
	_reset()

func test_chosen_tyre_on_a_dry_day() -> void:
	_reset(&"dry", &"soft")
	var settings := get_node("/root/Settings")
	settings.call(&"set_value", "gameplay", "handling", "simulation")
	var scene := spawn("res://scenes/race.tscn")
	await physics_frames(4)
	var car := scene.get_node("Car") as Car
	assert_true(car.sim.state.compound == &"soft", "the player's choice")
	assert_true(car.wetness == 0.0 and (scene.get_node("Track") as Track).environment.road_grip() == 1.0, "still dry")
	scene.free()
	_reset()
