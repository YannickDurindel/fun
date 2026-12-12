extends TestCase
## Ease of play: simulation by default (and old saves moved to it once), the assist presets,
## the driving line, the steering assist, keyboard pedal ramps, device detection, the
## controls overlay, rumble, the brake lamp and the pause menu's extra triggers.
## (The runner starts every test from a plain car: arcade, no assists.)

const SettingsScript := preload("res://scripts/settings.gd")
const DrivingLine := preload("res://scripts/race/driving_line.gd")
const Rumble := preload("res://scripts/fx/rumble.gd")
const ControlsHint := preload("res://scripts/ui/controls_hint.gd")
const SCENE := "res://scenes/race_red_bull_ring.tscn"

func _fresh_settings() -> Node:
	var s: Node = SettingsScript.new()
	s.set(&"_values", SettingsScript.DEFAULTS.duplicate(true))
	s.set(&"persist", false)
	return s

func test_defaults_are_simulation_beginner() -> void:
	var s := _fresh_settings()
	assert_true(s.get_value("gameplay", "handling") == "simulation", "new player: simulation")
	assert_true(s.assist_level() == "beginner", "new player: beginner, got " + s.assist_level())
	for level: String in ["intermediate", "expert", "beginner"]:
		s.apply_assist_preset(level)
		assert_true(s.assist_level() == level, "preset %s reads back" % level)
	s.set_value("gameplay", "aid_abs", 0)
	assert_true(s.assist_level() == "custom", "one toggle by hand -> custom")
	s.free()

func test_old_save_moves_to_simulation_once() -> void:
	var cf := ConfigFile.new()
	cf.set_value("gameplay", "handling", "arcade")
	cf.set_value("gameplay", "auto_brake", 0)
	var s := _fresh_settings()
	s.read_config(cf)
	assert_true(s.get_value("gameplay", "handling") == "simulation", "a save without a version is migrated")
	assert_true(s.get_value("gameplay", "steering_assist") == 0, "no steering assist sprung on an old player")
	assert_true(s.get_value("gameplay", "settings_version") == SettingsScript.VERSION, "and marked")
	s.free()
	cf.set_value("gameplay", "settings_version", SettingsScript.VERSION)
	s = _fresh_settings()
	s.read_config(cf)
	assert_true(s.get_value("gameplay", "handling") == "arcade", "arcade chosen afterwards sticks")
	s.free()

func test_assist_choice_and_race_options_row() -> void:
	var screen := spawn("res://scenes/menu/race_options.tscn") as RaceOptionsScreen
	await get_tree().process_frame
	assert_true(screen.assist_choice == null, "no question in automated runs")
	Settings.apply_assist_preset("expert")
	Settings.set_value("gameplay", "assists_chosen", false)
	screen.ask_assists()
	await get_tree().process_frame
	await get_tree().process_frame
	var choice := screen.assist_choice
	assert_true(get_viewport().gui_get_focus_owner() == choice.buttons[0], "BEGINNER has the focus")
	choice.buttons[0].pressed.emit()
	await get_tree().process_frame
	var row: OptionRow = screen.rows[&"assists"]
	assert_true(Settings.assist_level() == "beginner" and row.value_text() == "BEGINNER", "chosen: " + row.value_text())
	assert_true(bool(Settings.get_value("gameplay", "assists_chosen")) and screen.assist_choice == null, "asked once")
	row.step(1)
	assert_true(Settings.assist_level() == "intermediate", "the row applies a preset")
	Settings.set_value("gameplay", "driving_line", 0)
	screen.call(&"_show_level")
	assert_true(row.value_text() == "CUSTOM", "row shows CUSTOM: " + row.value_text())
	Settings.reset("gameplay")

func test_settings_level_row_follows_toggles() -> void:
	var screen := spawn("res://scenes/menu/settings.tscn") as SettingsScreen
	await get_tree().process_frame
	screen.show_tab("gameplay")
	Settings.apply_assist_preset("intermediate")
	assert_true(screen.assist_stepper.text() == "INTERMEDIATE", screen.assist_stepper.text())
	screen.row("gameplay", "driving_line").stepper.step(1)
	assert_true(screen.assist_stepper.text() == "CUSTOM", "toggle -> CUSTOM: " + screen.assist_stepper.text())
	screen.assist_stepper.step(-1)
	assert_true(Settings.assist_level() == "expert", "left of CUSTOM is EXPERT: " + Settings.assist_level())
	Settings.reset("gameplay")

func _motion(value: float) -> InputEventJoypadMotion:
	var ev := InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = JOY_AXIS_LEFT_X
	ev.axis_value = value
	return ev

func test_full_stick_is_not_a_keyboard() -> void:
	var source := Bootstrap.input_source
	Input.action_press(&"steer_left")   # full strength, as a stick at its stop reads
	source.note(_motion(-1.0))
	assert_true(source.device == &"gamepad", "the stick makes the pad the device in use")
	assert_true(not Bootstrap.is_steer_digital(), "full stick travel is analog")
	assert_true(not Bootstrap.is_pedal_digital(), "on a pad the pedals are followed directly")
	source.note(_motion(0.0))
	assert_true(Bootstrap.is_steer_digital(), "stick at rest, action held: keys")
	Input.action_release(&"steer_left")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_UP
	key.pressed = true
	source.note(key)
	assert_true(source.device == &"keyboard" and Bootstrap.is_pedal_digital(), "a key switches back")

func test_controls_hint_labels_follow_the_device() -> void:
	var keys := ControlsHint.rows_for(&"keyboard")
	var pad := ControlsHint.rows_for(&"gamepad")
	assert_true(keys[0][1] == InputBindings.slot_label("accelerate", 0), "keyboard label: %s" % keys[0][1])
	assert_true(pad[0][1] == "RT", "gamepad label: %s" % pad[0][1])
	assert_true(pad.any(func(r: Array) -> bool: return r[0] == "CAMERA" and r[1] == "Ⓨ"), "camera on Y")
	assert_true(not ControlsHint.wanted(), "not in automated runs")

func test_braking_flags_cover_the_zone_and_lead_in() -> void:
	var v := PackedFloat32Array()
	v.resize(100)
	v.fill(60.0)
	for i in range(50, 60):
		v[i] = 60.0 - (i - 49) * 3.0
	for i in range(60, 100):
		v[i] = 30.0
	var f := DrivingLine.braking_flags(v, 4.0, false)
	assert_true(f[55] == 1 and f[49] == 1 and f[40] == 1, "braking zone and its lead-in")
	assert_true(f[20] == 0 and f[80] == 0, "nothing on the straight or after")

func _race(handling: StringName) -> Node:
	Game.config.bots = 0
	Bootstrap.handling_override = handling
	var scene := spawn(SCENE)
	await physics_frames(3)
	return scene

func _end(scene: Node) -> void:
	Bootstrap.handling_override = &""
	scene.queue_free()
	await get_tree().process_frame

func test_line_and_steering_assist() -> void:
	var bots := Game.config.bots
	var scene := await _race(&"arcade")
	var car := scene.get_node("Car") as Car
	var track := scene.get_node("Track") as Track
	var line: MeshInstance3D = scene.get_node("DrivingLine")
	assert_true(not line.visible, "line off by setting")
	Settings.set_value("gameplay", "driving_line", 2)
	line.call(&"refresh")
	assert_true(line.visible and line.mesh != null and line.mesh.get_surface_count() == 1, "line built and shown")
	# 3 m off the line, hands off: the assist steers back towards it.
	var ab := car.auto_brake
	ab.planner().ensure_plan()
	var s := track.data.start_s + 40.0
	var off := ab.planner().line_offset_at(s)
	var side := -1.0 if off > 0.0 else 1.0   # towards the middle of the road
	var xf := track.spawn_transform(s, off + side * 3.0)
	car.simulate = false
	car.global_transform = xf
	car.forward_speed = 30.0
	car._steer_max = 0.1
	assert_true(ab.steer_assist(car, 0.0) == 0.0, "off by setting")
	Settings.set_value("gameplay", "steering_assist", 1)
	var out := ab.steer_assist(car, 0.0)
	assert_true(out * side < -0.005 and absf(out) <= AutoBrake.ASSIST_MAX + 0.001, "pulls back to the line: %.3f" % out)
	var half := ab.steer_assist(car, 0.3) - 0.3
	assert_true(absf(half) <= absf(out) + 0.1 and half != 0.0, "fading: %.3f" % half)
	assert_true(ab.steer_assist(car, 0.8) == 0.8, "firm steering is left alone")
	Game.config.bots = bots
	await _end(scene)

func test_assisted_sim_car_keeps_abs_and_lamp() -> void:
	var bots := Game.config.bots
	Settings.set_value("gameplay", "aid_abs", 0)
	var scene := await _race(&"simulation")
	var car := scene.get_node("Car") as Car
	await physics_frames(2)
	assert_true(not car.sim.aids.anti_lock, "ABS off as chosen")
	Settings.set_value("gameplay", "auto_brake", 2)
	await physics_frames(2)
	assert_true(car.sim.aids.anti_lock, "brake assist forces ABS on")
	Settings.set_value("gameplay", "auto_brake", 0)
	await physics_frames(2)
	assert_true(not car.sim.aids.anti_lock, "and gives the choice back")
	var hud := scene.get_node("UI/HUD")
	car.simulate = false
	car.auto_brake.brake = 0.4
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true((hud.get(&"brake_lamp") as Control).visible, "lamp lit while the assist brakes")
	car.auto_brake.brake = 0.0
	await get_tree().create_timer(0.4).timeout
	await get_tree().process_frame
	assert_true(not (hud.get(&"brake_lamp") as Control).visible, "lamp out")
	Settings.set_value("gameplay", "aid_abs", 1)
	Game.config.bots = bots
	await _end(scene)

func test_keyboard_pedals_ramp() -> void:
	var bots := Game.config.bots
	var scene := await _race(&"arcade")
	var car := scene.get_node("Car") as Car
	var key := InputEventKey.new()
	key.physical_keycode = KEY_UP
	key.pressed = true
	Bootstrap.input_source.note(key)
	Input.action_press(&"accelerate")
	await physics_frames(4)
	assert_true(car.throttle > 0.0 and car.throttle < 0.5, "ramping: %.2f" % car.throttle)
	await physics_frames(40)
	assert_true(car.throttle == 1.0, "full after 0.12 s: %.2f" % car.throttle)
	Input.action_release(&"accelerate")
	Game.config.bots = bots
	await _end(scene)

func test_rumble_mix() -> void:
	var car := (load("res://scenes/car/car.tscn") as PackedScene).instantiate() as Car
	add_child(car)
	car.simulate = false
	car.forward_speed = 40.0
	assert_true(Rumble.mix(car, false, false) == Vector2.ZERO, "smooth asphalt: nothing")
	car.wheels[0].contact = true
	car.wheels[0].surface = &"kerb"
	assert_true(Rumble.mix(car, false, false).x > 0.3, "kerb buzzes")
	car.wheels[0].locked = true
	assert_true(Rumble.mix(car, false, false).y >= 0.6, "lock-up thumps")
	assert_true(Rumble.mix(car, true, false) == Vector2.ONE, "a hit is full")
	car.queue_free()

func test_pause_on_disconnect_and_restart_reload() -> void:
	var bots := Game.config.bots
	var scene := await _race(&"arcade")
	var menu := scene.get_node("UI").find_child("PauseMenu", true, false)
	assert_true(menu != null, "pause menu in the race")
	assert_true(not menu.call(&"handling_changed"), "same handling: plain restart")
	Bootstrap.handling_override = &"simulation"
	assert_true(menu.call(&"handling_changed"), "handling changed: reload")
	var source := Bootstrap.input_source
	source.note(_motion(1.0))
	menu.call(&"on_joy_connection_changed", 3, false)
	assert_true(not menu.call(&"is_open"), "another pad going is nothing")
	menu.call(&"on_joy_connection_changed", 0, false)
	assert_true(menu.call(&"is_open"), "the pad in use disconnects: pause")
	menu.call(&"resume")
	source.note(_motion(0.0))
	var key := InputEventKey.new()
	key.physical_keycode = KEY_UP
	key.pressed = true
	source.note(key)
	Game.set_paused(false)
	Game.config.bots = bots
	await _end(scene)
