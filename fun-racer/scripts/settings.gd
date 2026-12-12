extends Node
## Autoload `Settings`: persistent player settings (user://settings.cfg).
## Every key has a typed default below; unknown keys are rejected so typos fail loudly.
## Systems read with get_value(), react to `changed`, and never touch the file themselves.

signal changed(section: String, key: String)

const PATH := "user://settings.cfg"

## Version of the saved file; a file without it (or with a lower one) is migrated on load.
const VERSION: int = 2

## Assist levels: name -> the `gameplay` keys it sets. The steps of the settings screen and
## of race options; anything else reads as "custom" (assist_level()).
const ASSIST_PRESETS: Dictionary = {
	"beginner": {"aid_traction_control": 2, "aid_abs": 1, "aid_auto_gearbox": true,
			"aid_steering_help": 1, "aid_stability": 1, "auto_brake": 2, "driving_line": 2,
			"steering_assist": 1},
	"intermediate": {"aid_traction_control": 1, "aid_abs": 1, "aid_auto_gearbox": true,
			"aid_steering_help": 1, "aid_stability": 1, "auto_brake": 0, "driving_line": 1,
			"steering_assist": 0},
	"expert": {"aid_traction_control": 0, "aid_abs": 0, "aid_auto_gearbox": false,
			"aid_steering_help": 0, "aid_stability": 0, "auto_brake": 0, "driving_line": 0,
			"steering_assist": 0},
}

const DEFAULTS: Dictionary = {
	"graphics": {
		"fullscreen": false,
		"resolution": "1600x900",   # window size when not fullscreen
		"vsync": true,
		"fps_cap": 0,               # 0 = uncapped
		"msaa": 2,                  # Viewport.MSAA_*: 0 off, 1 2x, 2 4x, 3 8x
		"shadows": 2,               # 0 off, 1 low, 2 medium, 3 high
		"render_scale": 1.0,        # 3D resolution scale, 0.5 .. 1.0
		"scenery": 1,               # trackside scenery: 0 low, 1 medium, 2 high
		"track_look": "realistic",  # style of tracks opted in to the detailed look (TrackLook):
		                            # "generated" (procedural) or "realistic" (photographic)
	},
	"audio": {
		"master": 1.0,              # linear 0..1 per bus
		"engine": 0.8,
		"fx": 0.8,                  # tyres, wind
		"ui": 0.7,
	},
	"controls": {
		"key_steer_in_time": 0.40,  # s for keyboard steering to reach full lock
		"key_steer_out_time": 0.12, # s to recentre
		"gamepad_deadzone": 0.15,
		"rumble_strength": 0.7,     # gamepad vibration, 0 = off .. 1
		"bindings": {},             # action -> Array of serialized events (empty = defaults)
		# Phone as a controller (scripts/phone/phone_controller.gd). Nothing listens while off.
		"phone_enabled": false,
		"phone_port": 8080,         # HTTP + WebSocket
		"phone_https_port": 8443,   # same page over TLS (iPhone tilt); 0 = no HTTPS
		"phone_tilt_degrees": 30.0, # tilt for full lock, 15 .. 60
		"phone_deadzone": 0.04,     # steering ignored around the centre, 0 .. 0.3
		"phone_smoothing": 0.2,     # 0 = raw tilt, 1 = heavily filtered
	},
	"gameplay": {
		"speed_unit": "kmh",        # "kmh" or "mph"
		"show_input_display": true,
		"handling": "simulation",   # car physics: "arcade" or "simulation"
		# Assists (both handling models). The defaults are the BEGINNER preset (ASSIST_PRESETS).
		"auto_brake": 2,            # brake assist before corners: 0 off, 1 light, 2 medium, 3 strong
		"driving_line": 2,          # racing line on the road: 0 off, 1 braking points, 2 full
		"steering_assist": 1,       # 0 off, 1 light pull towards the racing line
		"assists_chosen": false,    # the first-run "how much help?" question has been answered
		"controls_hint_seen": false,  # the first-race controls overlay has been shown
		"settings_version": VERSION,  # see _migrate()
		"car_contact": false,       # bots are solid cars (true) or ghosts (false); next race
		# Driving aids of the simulation handling (ignored by arcade). Applied live.
		"aid_traction_control": 2,  # 0 off, 1 low, 2 high
		"aid_abs": 1,               # 0 off, 1 on
		"aid_auto_gearbox": true,
		"aid_steering_help": 1,     # 0 off, 1 on: speed-sensitive lock and input smoothing
		"aid_stability": 1,         # 0 off, 1 on: counter-steer and throttle help in a slide
		"last_race": {},            # RaceConfig.to_dict() of the last started race
	},
}

## When false nothing is read from or written to disk (tests).
var persist: bool = true

var _values: Dictionary = {}
## "section/key" of every setting the loaded file did not have (a save from an older version).
var missing_on_load: Array[String] = []

func _ready() -> void:
	_values = DEFAULTS.duplicate(true)
	if Bootstrap.dev_run:
		persist = false   # automated run: neither read nor write the player's settings
	load_from_disk()

func has_key(section: String, key: String) -> bool:
	return DEFAULTS.has(section) and (DEFAULTS[section] as Dictionary).has(key)

func get_value(section: String, key: String) -> Variant:
	if not has_key(section, key):
		push_error("Settings: unknown key %s/%s" % [section, key])
		return null
	return _values[section][key]

func default_value(section: String, key: String) -> Variant:
	return DEFAULTS[section][key] if has_key(section, key) else null

## Sets a value, emits `changed` if it differs. Call save() to persist.
func set_value(section: String, key: String, value: Variant) -> void:
	if not has_key(section, key):
		push_error("Settings: unknown key %s/%s" % [section, key])
		return
	if typeof(value) != typeof(DEFAULTS[section][key]) and not (value is float and DEFAULTS[section][key] is int) \
			and not (value is int and DEFAULTS[section][key] is float):
		push_error("Settings: wrong type for %s/%s" % [section, key])
		return
	if _values[section][key] == value:
		return
	_values[section][key] = value
	changed.emit(section, key)

## The assist level the current settings amount to: "beginner", "intermediate", "expert"
## or "custom". For records and the menus.
func assist_level() -> String:
	for level: String in ASSIST_PRESETS:
		var preset: Dictionary = ASSIST_PRESETS[level]
		if preset.keys().all(func(k: String) -> bool: return get_value("gameplay", k) == preset[k]):
			return level
	return "custom"

func apply_assist_preset(level: String) -> void:
	if not ASSIST_PRESETS.has(level):
		return
	for key: String in ASSIST_PRESETS[level]:
		set_value("gameplay", key, ASSIST_PRESETS[level][key])

## Restores a whole section to its defaults.
func reset(section: String) -> void:
	if not DEFAULTS.has(section):
		return
	for key: String in DEFAULTS[section]:
		var d: Variant = DEFAULTS[section][key]
		if d is Dictionary:
			d = (d as Dictionary).duplicate(true)
		elif d is Array:
			d = (d as Array).duplicate(true)
		set_value(section, key, d)

func save() -> void:
	if not persist:
		return
	var cf := ConfigFile.new()
	for section: String in _values:
		for key: String in _values[section]:
			cf.set_value(section, key, _values[section][key])
	cf.save(PATH)

func load_from_disk() -> void:
	if not persist:
		return
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		read_config(cf)

## Takes the values of a loaded settings file (public for tests).
func read_config(cf: ConfigFile) -> void:
	for section: String in DEFAULTS:
		for key: String in DEFAULTS[section]:
			if not cf.has_section_key(section, key):
				missing_on_load.append(section + "/" + key)
			else:
				var v: Variant = cf.get_value(section, key)
				if typeof(v) == typeof(DEFAULTS[section][key]) or (v is float and DEFAULTS[section][key] is int) \
						or (v is int and DEFAULTS[section][key] is float):
					_values[section][key] = v
	_migrate(int(cf.get_value("gameplay", "settings_version", 1)))

## One-time changes to saves of older versions (which wrote every key, defaults included).
func _migrate(from: int) -> void:
	if from < 2:
		# Simulation became the default handling; choosing arcade again afterwards sticks.
		_values["gameplay"]["handling"] = "simulation"
		# Steering assist is a beginner's aid: off until the player picks it.
		_values["gameplay"]["steering_assist"] = 0
		_values["gameplay"]["driving_line"] = 1
	_values["gameplay"]["settings_version"] = VERSION
