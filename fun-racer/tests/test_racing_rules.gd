extends TestCase
## Records per handling model and assists, standing-start and track-limit laps, the lap clock,
## stuck recovery, start lights, finishing order, and bots in traffic.

const SCENE := "res://scenes/race_red_bull_ring.tscn"
const BestRecord := preload("res://scripts/race/best_record.gd")
const TRACK := "red_bull_ring"

var _scene: Node
var race: RaceManager
var car: Car
var data: TrackData
var _saved: Dictionary = {}

func _setup(handling: StringName = Car.HANDLING_ARCADE, bots: int = 0, laps: int = 0, skip_countdown: bool = true) -> void:
	_saved = {"override": Bootstrap.handling_override, "autodrive": Bootstrap.autodrive, "bots": Game.config.bots,
			"mode": Game.config.mode, "laps": Game.config.laps, "brake": Settings.get_value("gameplay", "auto_brake")}
	Bootstrap.handling_override = handling
	Bootstrap.autodrive = false
	Bootstrap.skip_countdown = skip_countdown
	Game.config.bots = bots
	Game.config.mode = RaceConfig.MODE_RACE if laps > 0 else RaceConfig.MODE_TIME_ATTACK
	Game.config.laps = maxi(laps, 1)
	Settings.set_value("gameplay", "auto_brake", 0)
	_scene = spawn(SCENE)
	race = _scene.get_node("Track/Race") as RaceManager
	car = _scene.get_node("Car") as Car
	data = race.data
	race.persist_best = false
	race.clear_best()

func _teardown() -> void:
	Bootstrap.handling_override = _saved["override"]
	Bootstrap.autodrive = _saved["autodrive"]
	Game.config.bots = _saved["bots"]
	Game.config.mode = _saved["mode"]
	Game.config.laps = _saved["laps"]
	Settings.set_value("gameplay", "auto_brake", _saved["brake"])
	_scene.queue_free()
	await get_tree().process_frame

## Teleports the frozen car along the track (unwrapped s), `lateral` m right of centre.
func _drive(s_from: float, s_to: float, step: float = 25.0, lateral: float = 0.0) -> void:
	car.simulate = false
	car.linear_velocity = Vector3.ZERO
	var x := s_from
	while x < s_to:
		x = minf(x + step, s_to)
		car.global_transform = race.track.spawn_transform(x, lateral)
		await get_tree().physics_frame

func test_records_are_kept_per_handling() -> void:
	var info := TrackCatalog.find(TRACK)
	var arcade := info.best_path(Car.HANDLING_ARCADE)
	var sim := info.best_path(Car.HANDLING_SIMULATION)
	assert_true(arcade == "user://best_%s.json" % TRACK, "arcade keeps the old name: " + arcade)
	assert_true(sim != arcade and sim.ends_with(".sim.json"), "simulation has its own file: " + sim)
	assert_true(GhostData.path_for(TRACK, Car.HANDLING_ARCADE).ends_with("/%s.ghost" % TRACK), "arcade ghost name")
	assert_true(GhostData.path_for(TRACK, Car.HANDLING_SIMULATION).ends_with("/%s.sim.ghost" % TRACK), "sim ghost name")
	var records := spawn("res://scenes/menu/records.tscn")
	var dir := OS.get_temp_dir().path_join("fun_racer_rules_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(dir)
	records.set(&"best_dir", dir)
	GhostData.dir_override = dir.path_join("ghosts")
	for pair: Array in [[Car.HANDLING_ARCADE, 70.0, 0], [Car.HANDLING_SIMULATION, 80.0, 1 | 4]]:
		var f := FileAccess.open(BestRecord.path(TRACK, pair[0], dir), FileAccess.WRITE)
		f.store_string(JSON.stringify({"best_lap": pair[1], "best_assists": pair[2]}))
		f.close()
	for pair: Array in [[Car.HANDLING_ARCADE, 70.0, "NONE"], [Car.HANDLING_SIMULATION, 80.0, "AUTO BRAKE, ABS"]]:
		records.set(&"handling", pair[0])
		var rec: Dictionary = records.call(&"read_record", info)
		assert_between(rec["best_lap"], pair[1] - 0.001, pair[1] + 0.001, "%s best" % pair[0])
		assert_true(BestRecord.assists_text(rec["assists"]) == pair[2], "assists: " + BestRecord.assists_text(rec["assists"]))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	GhostData.dir_override = ""

func test_standing_lap_sets_no_record_and_assists_are_kept() -> void:
	_setup(Car.HANDLING_ARCADE)
	assert_true(race.standing_lap, "from the grid")
	var finished: Array[bool] = []
	race.lap_completed.connect(func(_l: int, _t: float, _d: float, _h: bool, best: bool) -> void: finished.append(best))
	await _drive(race.s, data.length + 20.0)
	assert_true(race.laps_completed == 1 and race.best_lap < 0.0, "standing lap is no best (%.1f)" % race.best_lap)
	assert_true(finished == ([false] as Array[bool]), "not announced as best")
	assert_true(race.best_sectors.size() >= 2 and race.best_sectors[0] < 0.0, "no S1 record from the grid")
	assert_true(race.results()["best"] < 0.0 and not race.results()["is_record"], "no best in the results")
	# Assists on for a moment in lap 2: the lap keeps them.
	Settings.set_value("gameplay", "auto_brake", 2)
	await _drive(data.length + 20.0, data.length + 100.0)
	Settings.set_value("gameplay", "auto_brake", 0)
	await _drive(data.length + 100.0, data.length * 2.0 + 20.0)
	assert_true(race.best_lap > 0.0 and race.best_sectors[0] > 0.0, "flying lap counts")
	assert_true(race.best_assists == 1, "auto brake remembered (%d)" % race.best_assists)
	assert_true(race.results()["best_lap_index"] == 1, "best is lap 2")
	await _teardown()

func test_track_limits_invalidate_the_lap() -> void:
	_setup()
	await _drive(race.s, data.length + 20.0)   # standing lap
	var told := [0]
	race.track_limits_exceeded.connect(func() -> void: told[0] += 1)
	# Just off the edge but with wheels still on: fine.
	var edge := data.width_at(100.0) * 0.5
	await _drive(data.length + 20.0, data.length + 40.0, 0.25, edge + 0.5)
	assert_true(race.lap_valid, "two wheels off is allowed")
	await _drive(data.length + 40.0, data.length + 60.0, 0.25, edge + 6.0)
	assert_true(not race.lap_valid and told[0] == 1, "wholly off the road")
	await get_tree().process_frame
	await _drive(data.length + 60.0, data.length * 2.0 + 20.0)
	assert_true(race.laps_completed == 2 and race.best_lap < 0.0, "invalid lap sets no best")
	assert_true(race.best_sectors[0] < 0.0, "nor sectors")
	assert_true(race.lap_flags[1] == "invalid" and race.lap_valid, "flagged; the next lap is clean")
	await _teardown()

func test_recrossing_the_line_keeps_the_clock() -> void:
	_setup()
	await _drive(race.s, data.length + 20.0)
	var start := race.lap_start_time
	# A respawn behind the line, then over it again.
	await _drive(data.length - 30.0, data.length - 10.0, 5.0)
	race.s = data.length - 10.0
	await _drive(data.length - 10.0, data.length + 30.0, 5.0)
	assert_true(race.lap_start_time == start, "lap clock not reset")
	# A whole lap with the first checkpoint cut is a lap of its own: the clock starts again.
	var cp := race.checkpoints[0]
	var missed := [0]
	race.lap_invalidated.connect(func() -> void: missed[0] += 1)
	await _drive(data.length + 30.0, data.length + cp - 40.0)
	await _drive(data.length + cp + 40.0, data.length * 2.0 + 20.0)
	assert_true(race.lap_start_time > start and missed[0] == 1, "new lap after a cut first checkpoint")
	await _teardown()

func test_simulation_respawn_keeps_the_wheels_turning() -> void:
	_setup(Car.HANDLING_SIMULATION)
	await physics_frames(2)
	var cp := race.checkpoints[0]
	car.global_transform = race.track.spawn_transform(cp - 6.0)
	await get_tree().physics_frame
	race.s = data.closest_s(car.global_position)
	car.simulate = true
	car.sim.set_speed(40.0)
	car.set_input_override(0.3, 0.0, 0.0)
	await physics_frames(60)
	assert_true(race.next_checkpoint == 1, "checkpoint passed")
	car.respawn()
	await physics_frames(4)
	assert_between(car.linear_velocity.length(), 34.0, 46.0, "speed after respawn")
	assert_between(car.sim.state.omega[2] * car.wheel_radius(2), 30.0, 50.0, "rear wheel surface speed")
	assert_true(car.sim.state.gear > 1, "in a gear that fits (%d)" % car.sim.state.gear)
	car.clear_input_override()
	await _teardown()

func test_stuck_and_tipped_cars_respawn() -> void:
	_setup()
	await physics_frames(5)
	var count := [0]
	car.respawned.connect(func() -> void: count[0] += 1)
	# Held by its own frozen body: throttle down, no speed.
	car.freeze = true
	car.set_input_override(1.0, 0.0, 0.0)
	await physics_frames(int(240 * 2.5))
	assert_true(count[0] == 0, "not before 3 s")
	await physics_frames(240)
	assert_true(count[0] == 1, "stuck car respawned (%d)" % count[0])
	car.set_input_override(0.0, 0.0, 0.0)
	car.global_transform = car.global_transform.rotated_local(Vector3.FORWARD, deg_to_rad(80.0))
	await physics_frames(int(240 * 2.2))
	assert_true(count[0] == 2, "tipped car respawned (%d)" % count[0])
	car.freeze = false
	car.clear_input_override()
	await _teardown()

func test_start_lights_and_revving() -> void:
	_setup(Car.HANDLING_ARCADE, 0, 0, false)
	var steps: Array[int] = []
	race.countdown_changed.connect(func(n: int) -> void: steps.append(n))
	Input.action_press(&"accelerate")
	await physics_frames(int(240 * 1.9))
	assert_true(steps == ([2, 3, 4, 5] as Array[int]), "lights come on one by one: %s" % str(steps))
	assert_true(car.rpm > car.idle_rpm + 2000.0, "the engine revs on the grid (%.0f)" % car.rpm)
	assert_true(race.state == RaceManager.State.COUNTDOWN, "held")
	var panel := _scene.get_node("UI/RacePanel")
	assert_true(panel.call(&"lights_shown") == 5, "five red lights")
	await physics_frames(int(240 * 0.7))
	assert_true(race.state == RaceManager.State.RACING and steps.back() == 0, "lights out")
	await get_tree().process_frame
	assert_true(panel.call(&"lights_shown") == 0, "lights gone")
	Input.action_release(&"accelerate")
	await _teardown()

func test_finishing_order() -> void:
	_setup(Car.HANDLING_ARCADE, 3, 1)
	await physics_frames(5)
	await _drive(race.s, data.length + 20.0)
	await physics_frames(360)
	var results := _scene.get_node("UI/Results")
	var rows: Array = results.call(&"order_rows")
	assert_true(rows.size() == 4, "four classified: %s" % str(rows))
	if rows.size() == 4:
		assert_true(String(rows[0]).begins_with("1|YOU|"), "the player won: " + String(rows[0]))
		assert_true(String(rows[1]).split("|")[2].begins_with("+"), "gap of a car still racing: " + String(rows[1]))
	var mgr := _scene.get_node("Bots") as BotManager
	assert_between(mgr.get_standings()[0]["finish_time"], race.flag_time - 1e-4, race.flag_time + 1e-4, "flag time")
	assert_between(race.results()["total"], race.flag_time - 1e-4, race.flag_time + 1e-4, "total is the race time")
	await _teardown()

func _park_on(car_a: Car, car_b: Car) -> void:
	car_a.simulate = false
	car_a.freeze = false
	car_a.global_transform = car_b.global_transform

func test_sim_bot_opens_drs_on_a_straight() -> void:
	_setup(Car.HANDLING_SIMULATION, 1)
	var mgr := _scene.get_node("Bots") as BotManager
	mgr.rails_distance = 0.0
	await physics_frames(10)
	var opened := false
	var closed_after := false
	for i in 240 * 30:
		await get_tree().physics_frame
		if mgr.bots[0].drs_open:
			opened = true
		elif opened:
			closed_after = true
			break
	assert_true(opened, "DRS opened on a straight")
	assert_true(closed_after, "and shut again for the corner")
	assert_true(mgr.drivers[0].respawns == 0, "without leaving the road")
	await _teardown()
