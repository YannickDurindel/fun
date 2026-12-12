extends TestCase
## DRS zones: the data of the F1 circuits and the rules of DrsRules.

const SCENE := "res://scenes/race_red_bull_ring.tscn"
const SimWidgets := preload("res://scripts/ui/sim_widgets.gd")

func _data(id: String) -> TrackData:
	return TrackData.load_track("res://assets/tracks/%s/track.json" % id)

func _rules(file: Dictionary) -> DrsRules:
	var rules := DrsRules.new()
	add_child(rules)
	rules.set_physics_process(false)
	rules.setup(_data("red_bull_ring"), file)
	return rules

func _car() -> Car:
	var car := await spawn("res://scenes/car/car.tscn") as Car
	car.simulate = false
	return car

func _row(car: Car, progress: float, laps: int) -> Dictionary:
	return {"car": car, "progress": progress, "laps": laps}

func test_every_f1_circuit_has_zones_on_straights() -> void:
	var calendar: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/tracks/calendar.json"))
	for t: Dictionary in calendar["tracks"]:
		var id: String = t["id"]
		var data := _data(id)
		var rules := DrsRules.new()
		rules.setup(data, TrackZones.load_file("res://assets/tracks/%s/zones.json" % id))
		assert_true(not rules.zones.is_empty(), id + " has DRS zones")
		for z in rules.zones:
			var run := fposmod(z["end_s"] - z["start_s"], data.length)
			assert_between(run, 150.0, 1500.0, id + " zone length")
			assert_between(fposmod(z["start_s"] - z["detect_s"], data.length), 1.0, 900.0, id + " detection before the zone")
			for turn: Dictionary in data.turns:
				assert_true(float(turn["min_radius"]) >= 60.0
						or not TrackZones.contains(turn["s_apex"], z["start_s"], z["end_s"], data.length),
						"%s: %s is inside a zone" % [id, turn["id"]])
		rules.free()

func test_zones_follow_their_turn() -> void:
	var rules := _rules({"drs": [{"detect_s": 10, "start_s": 100, "end_s": 200, "ref": "T1", "ref_s": _data("red_bull_ring").turns[0]["s_apex"] + 30.0}]})
	assert_between(rules.zones[0]["start_s"], 69.9, 70.1, "moved with the turn")
	assert_true(rules.zones[0]["detect_s"] > 4000.0, "wrapped behind the line")

func test_race_needs_lap_three_the_gap_and_the_zone() -> void:
	var rules := _rules({"drs": [{"detect_s": 1000, "start_s": 1100, "end_s": 1400}]})
	var a := await _car()
	var b := await _car()
	var lap := rules._length
	# [lap, seconds b crosses detection after a, b may open in the zone]
	var cases: Array[Array] = [[1, 0.5, false], [2, 0.5, true], [3, 1.6, false], [4, 0.9, true]]
	for c: Array in cases:
		var base: float = c[0] * lap
		var t: float = c[0] * 100.0
		rules.update([_row(a, base + 990, c[0]), _row(b, base + 940, c[0])], true, t - 0.1)
		rules.update([_row(a, base + 1010, c[0]), _row(b, base + 970, c[0])], true, t)
		rules.update([_row(a, base + 1050, c[0]), _row(b, base + 1005, c[0])], true, t + c[1])
		assert_true(not b.drs_allowed, "lap %d: not before the zone" % (c[0] + 1))
		rules.update([_row(a, base + 1200, c[0]), _row(b, base + 1150, c[0])], true, t + 3.0)
		assert_true(b.drs_allowed == c[2], "lap %d, %.1f s behind: allowed %s" % [c[0] + 1, c[1], b.drs_allowed])
		assert_true(not a.drs_allowed, "the car in front never gets it")
		rules.update([_row(a, base + 1500, c[0]), _row(b, base + 1450, c[0])], true, t + 6.0)
		assert_true(not b.drs_allowed, "shut after the zone")

func test_a_lapped_car_counts_as_the_car_ahead() -> void:
	var rules := _rules({"drs": [{"detect_s": 1000, "start_s": 1100, "end_s": 1400}]})
	var leader := await _car()
	var backmarker := await _car()
	var lap := rules._length
	rules.update([_row(leader, 5 * lap + 940, 5), _row(backmarker, 4 * lap + 990, 4)], true, 0.0)
	rules.update([_row(leader, 5 * lap + 970, 5), _row(backmarker, 4 * lap + 1010, 4)], true, 0.1)
	rules.update([_row(leader, 5 * lap + 1010, 5), _row(backmarker, 4 * lap + 1050, 4)], true, 0.6)
	rules.update([_row(leader, 5 * lap + 1150, 5), _row(backmarker, 4 * lap + 1190, 4)], true, 2.0)
	assert_true(leader.drs_allowed, "behind a backmarker")

func test_free_practice_is_free_inside_zones_only() -> void:
	var rules := _rules({"drs": [{"detect_s": 1000, "start_s": 1100, "end_s": 1400}]})
	var car := await _car()
	rules.update([_row(car, 1200, 0)], false, 0.0)
	assert_true(car.drs_allowed, "inside")
	rules.update([_row(car, 2000, 0)], false, 1.0)
	assert_true(not car.drs_allowed, "outside")

## In the race scene: zones apply, a press outside does not latch, the HUD knows.
func test_time_attack_scene_uses_the_zones() -> void:
	var override := Bootstrap.handling_override
	Bootstrap.handling_override = Car.HANDLING_SIMULATION
	var bots := Game.config.bots
	Game.config.bots = 0
	var scene := spawn(SCENE)
	var race := scene.get_node("Track/Race") as RaceManager
	race.persist_best = false
	var car := scene.get_node("Car") as Car
	var rules := scene.get_node("DrsRules") as DrsRules
	assert_true(not rules.zones.is_empty(), "the Red Bull Ring has zones")
	await physics_frames(10)
	var z: Dictionary = rules.zones[0]
	var widgets := scene.get_node("UI/HUD/SimWidgets") as SimWidgets
	for inside: bool in [false, true]:
		var at := fposmod(z["start_s"] + (50.0 if inside else -150.0), rules._length)
		car.global_transform = race.track.spawn_transform(at, 0.0)
		race.s = at
		# The real action: the car reads it every tick (set_drs_button would be overwritten).
		Input.action_press(&"drs")
		await physics_frames(10)
		assert_true(car.sim.state.in_drs, "the press reaches the sim")
		assert_true(car.sim.state.drs_request == inside, "flap asked for only inside")
		assert_true(car.drs_allowed == inside, "allowed at s %.0f: %s" % [at, car.drs_allowed])
		if not inside:
			assert_true(not car.sim.aids._drs_on, "the press is not remembered")
		Input.action_release(&"drs")
		await physics_frames(2)
		await get_tree().process_frame
		await get_tree().process_frame
		assert_true(widgets.drs_available == inside, "HUD availability")
	scene.queue_free()
	Game.config.bots = bots
	Bootstrap.handling_override = override
	await get_tree().process_frame
