class_name TrackEnvironment
extends RefCounted
## Per-track look: time of day, sun, sky, fog, ground colours, kerbs, trees, floodlights.
## Read from `environment.json` in the track folder (hand-written per track); every key is
## optional. Without the file the track looks exactly as it always did and the sky scene is
## not touched.
##
## Merge order (later wins): DEFAULTS -> the preset named by "preset"
## (assets/tracks/_shared/environments/<preset>.json: temperate_day, desert, floodlit_night)
## -> the stock lighting of "time" (TIME_LIGHTING), when the file asks for another time than
## its preset has -> environment.json. A wrong key name gives a warning, so typos are noticed.
##
## Colours are [r, g, b] (0..1, as seen on screen) or "#rrggbb". The complete file:
##
##   {
##     "preset": "temperate_day",            // optional starting point, see above
##     "look": "detailed",                   // opt-in Real-Racing-style materials and lighting
##                                           // (TrackLook); "" = the plain look (default). The
##                                           // player picks its style (Options > Graphics >
##                                           // TRACK LOOK): "generated" or "realistic"
##     "realistic": {..},                    // keys of this file used only in the realistic
##                                           // style (merged over the others)
##     "time": "day",                        // "day" | "dusk" | "night"
##     "sun": {"azimuth_deg": 60,            // compass bearing TO the sun: 0 north, 90 east
##             "elevation_deg": 45,          // above the horizon
##             "color": [1.0, 0.95, 0.86], "energy": 1.5},   // at night this is the moon
##     "sky": {"top": [0.24, 0.45, 0.78], "horizon": [0.74, 0.81, 0.88],
##             "stars": 0.0,                 // 0..1 star brightness
##             "glow_color": [0.9, 0.55, 0.25], "glow": 0.0, // city glow at the horizon, 0..1
##             "hdri": "", "hdri_energy": 1.0},  // look "detailed", by day: photographed sky
##                                       // (TrackLook.hdri id; "" = its default), brightness
##     "ambient": {"color": [0.62, 0.64, 0.66], "energy": 1.0},   // light in the shade
##     "fog": {"color": [0.74, 0.81, 0.88], "begin": 250, "end": 2900},   // metres
##     "exposure": 1.0,
##     "glow": {"intensity": 0.35, "threshold": 1.1, "bloom": 0.03},     // bloom of bright things
##     "terrain_palette": {                  // land-cover class -> [colour a, colour b]
##       "grass": [[0.20, 0.35, 0.12], [0.29, 0.42, 0.15]],
##       "forest": [..], "water": [..], "sand": [..], "urban": [..], "farmland": [..],
##       "rock": [..], "gravel": [..], "scrub": [..], "beach": [..]},
##     "mowing_stripes": true,               // mowed bands beside the track
##     "verge": {"grass_color": [0.20, 0.36, 0.11], "dry_color": [0.33, 0.38, 0.16]},
##     "kerbs": {"a": [0.78, 0.07, 0.06], "b": [0.93, 0.93, 0.91], "sausage": [0.95, 0.78, 0.05]},
##     "trees": {"mix": {"conifer": 3, "broadleaf": 1},   // weights; {} = species from the data
##               "colors": {"conifer": [[0.07, 0.17, 0.08], [0.13, 0.26, 0.11]], ...},
##               "density": 1.0,             // 0..1 share of the baked trees that is shown
##               "scale": 1.0},              // height multiplier
##     "floodlights": {"enabled": false, "spacing_m": 60, "height_m": 28,
##                     "color": [1.0, 0.97, 0.90], "energy": 1.25, "reach_m": 90},
##     "water": {"color": [0.10, 0.26, 0.32], "deep_color": [0.03, 0.10, 0.16]},
##     "buildings": {"lit_windows": 0.35,    // share of windows lit at dusk / night
##                   "window_color": [1.0, 0.80, 0.52]},
##     "stands": {"seat_colors": [[0.10, 0.25, 0.60], [0.75, 0.10, 0.10], [0.80, 0.80, 0.82]],
##                "crowd": 0.6}              // 0..1 share of seats taken
##   }
##
## Floodlit circuits: the Mobile renderer cannot take hundreds of lights, so at night the
## scene's sun becomes one shadow-casting "floodlight key" that only lights the track corridor
## (everything but render layer LAYER_FAR) and a weak moon lights the rest; at dusk the sun
## stays and a shadowless fill does the same job. The terrain adds the same light within
## `reach_m` of the centreline in its shader (see Terrain), lamp heads are emissive (Scenery).

const FILE := "environment.json"
const PRESET_DIR := "res://assets/tracks/_shared/environments"
const SKY_SHADER_PATH := "res://shaders/scenery_sky.gdshader"
## Land-cover classes, in class-id order (landcover.png values).
const CLASSES: Array[String] = ["grass", "forest", "water", "sand", "urban", "farmland", "rock",
		"gravel", "scrub", "beach"]
## Tree species the game can draw (SceneryTrees mesh order). The baked data's species ids
## are mapped onto these by Scenery (see Scenery.DATA_SPECIES).
const SPECIES: Array[String] = ["conifer", "broadleaf", "palm", "cypress", "bush"]
const TIMES: Array[String] = ["day", "dusk", "night"]
## Render layer (bit) of everything the floodlights do not reach: terrain, water, far scenery.
const LAYER_FAR: int = 1 << 11
## Name of the light apply() adds next to the track (the moon, or the dusk floodlight fill).
const EXTRA_LIGHT := "EnvLight"
const FLOOD_KEY_ELEVATION: float = 62.0   ## degrees, the floodlight key at night
const FLOOD_DUSK_SHARE: float = 0.45      ## floodlight strength at dusk

const DEFAULTS: Dictionary = {
	"preset": "",
	"look": "",
	"realistic": {},
	# What the road is made of ("tarmac", "gravel", "red_gravel", "sand", "snow": looks only)
	# and what lines it: "circuit" (kerbs, run-off, boards), "road" (a public road: no kerbs or
	# run-off) or "stage" (a rally stage: also no paint and no guard rail, only its posts).
	"surface": "tarmac",
	"roadside": "circuit", "verge_style": "",
	"time": "day",
	"sun": {"azimuth_deg": 60.0, "elevation_deg": 45.0, "color": [1.0, 0.95, 0.86], "energy": 1.5},
	"sky": {"top": [0.24, 0.45, 0.78], "horizon": [0.74, 0.81, 0.88], "stars": 0.0,
		"glow_color": [0.90, 0.55, 0.25], "glow": 0.0, "hdri": "", "hdri_energy": 1.0},
	"ambient": {"color": [0.62, 0.64, 0.66], "energy": 1.0},
	"fog": {"color": [0.74, 0.81, 0.88], "begin": 250.0, "end": 2900.0},
	"exposure": 1.0,
	"glow": {"intensity": 0.35, "threshold": 1.1, "bloom": 0.03},
	"terrain_palette": {
		"grass": [[0.20, 0.35, 0.12], [0.29, 0.42, 0.15]],
		"forest": [[0.09, 0.17, 0.07], [0.13, 0.23, 0.09]],
		"water": [[0.08, 0.20, 0.24], [0.10, 0.24, 0.28]],
		"sand": [[0.74, 0.65, 0.46], [0.82, 0.74, 0.55]],
		"urban": [[0.40, 0.40, 0.41], [0.50, 0.49, 0.47]],
		"farmland": [[0.44, 0.47, 0.20], [0.62, 0.55, 0.30]],
		"rock": [[0.42, 0.40, 0.37], [0.55, 0.52, 0.48]],
		"gravel": [[0.52, 0.47, 0.39], [0.63, 0.58, 0.48]],
		"scrub": [[0.30, 0.35, 0.17], [0.42, 0.42, 0.24]],
		"beach": [[0.84, 0.78, 0.60], [0.90, 0.85, 0.70]],
	},
	"mowing_stripes": true,
	"verge": {"grass_color": [0.20, 0.36, 0.11], "dry_color": [0.33, 0.38, 0.16]},
	"kerbs": {"a": [0.78, 0.07, 0.06], "b": [0.93, 0.93, 0.91], "sausage": [0.95, 0.78, 0.05]},
	"trees": {
		"mix": {},
		"colors": {
			"conifer": [[0.07, 0.17, 0.08], [0.13, 0.26, 0.11]],
			"broadleaf": [[0.14, 0.28, 0.08], [0.25, 0.38, 0.12]],
			"palm": [[0.16, 0.30, 0.10], [0.26, 0.38, 0.14]],
			"cypress": [[0.06, 0.15, 0.08], [0.10, 0.21, 0.10]],
			"bush": [[0.17, 0.28, 0.10], [0.28, 0.36, 0.15]],
		},
		"density": 1.0,
		"scale": 1.0,
	},
	"floodlights": {"enabled": false, "spacing_m": 60.0, "height_m": 28.0,
		"color": [1.0, 0.97, 0.90], "energy": 1.25, "reach_m": 90.0},
	"water": {"color": [0.10, 0.26, 0.32], "deep_color": [0.03, 0.10, 0.16]},
	"buildings": {"lit_windows": 0.35, "window_color": [1.0, 0.80, 0.52]},
	"stands": {"seat_colors": [[0.10, 0.25, 0.60], [0.75, 0.10, 0.10], [0.80, 0.80, 0.82]],
		"crowd": 0.6},
}

## What a time of day changes when the file does not say otherwise. "day" is the DEFAULTS.
const TIME_LIGHTING: Dictionary = {
	"day": {},
	"dusk": {
		"sun": {"azimuth_deg": 285.0, "elevation_deg": 7.0, "color": [1.0, 0.60, 0.36], "energy": 1.1},
		"sky": {"top": [0.13, 0.20, 0.42], "horizon": [0.93, 0.56, 0.36], "stars": 0.12, "glow": 0.0},
		"ambient": {"color": [0.62, 0.54, 0.62], "energy": 0.85},
		"fog": {"color": [0.80, 0.56, 0.44]},
		"glow": {"intensity": 0.55, "threshold": 1.0, "bloom": 0.05},
	},
	"night": {
		"sun": {"azimuth_deg": 140.0, "elevation_deg": 48.0, "color": [0.62, 0.72, 1.0], "energy": 0.22},
		"sky": {"top": [0.010, 0.016, 0.040], "horizon": [0.045, 0.055, 0.095], "stars": 1.0, "glow": 0.35},
		"ambient": {"color": [0.30, 0.37, 0.58], "energy": 0.24},
		"fog": {"color": [0.045, 0.055, 0.095]},
		"glow": {"intensity": 0.8, "threshold": 0.9, "bloom": 0.08},
	},
}
## Keys TIME_LIGHTING owns: a --time override replaces these and keeps the rest of the file.
const LIGHTING_KEYS: Array[String] = ["sun", "sky", "ambient", "fog", "exposure", "glow"]

## The merged settings (same shape as DEFAULTS).
var values: Dictionary = {}
## True when the track has an environment.json (or a --time override): only then is the sky
## scene changed.
var active: bool = false
var time: String = "day"
## What the weather tells the plans (see road_grip): road wetness 0..1, and the simulation
## compound they assume ("" = the arcade car). Set by Weather.
var wetness: float = 0.0
var plan_compound: StringName = &""

var _world_env: WorldEnvironment
var _old_environment: Environment
var _sun: DirectionalLight3D
var _old_sun: Dictionary = {}
var _extra_light: DirectionalLight3D
var _road_shaders: Dictionary = {}   ## shader -> original code (TrackLook road / grass / terrain)

## The environment of the track folder file `path` ("" or a missing file = the defaults).
## `time_override` ("day" / "dusk" / "night") forces that time's lighting.
static func load_file(path: String, time_override: String = "") -> TrackEnvironment:
	var env := TrackEnvironment.new()
	var file := {}
	if not path.is_empty() and FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			file = parsed
			env.active = true
		else:
			push_warning("TrackEnvironment: %s is not a JSON object, using the defaults" % path)
	var preset := {}
	var preset_name := str(file.get("preset", ""))
	if not preset_name.is_empty():
		var preset_path := PRESET_DIR.path_join(preset_name + ".json")
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(preset_path)) \
				if FileAccess.file_exists(preset_path) else null
		if parsed is Dictionary:
			preset = parsed
		else:
			push_warning("TrackEnvironment: unknown preset '%s' in %s" % [preset_name, path])
	_check_keys(preset, DEFAULTS, "preset " + preset_name)
	_check_keys(file, DEFAULTS, path)
	var file_time := str(file.get("time", preset.get("time", "day")))
	if not file_time in TIMES:
		push_warning("TrackEnvironment: unknown time '%s' in %s" % [file_time, path])
		file_time = "day"
	env.time = file_time
	var preset_time := str(preset.get("time", "day"))
	if not preset_time in TIMES:
		preset_time = "day"
	var v: Dictionary = DEFAULTS.duplicate(true)
	_merge(v, TIME_LIGHTING[preset_time])
	_merge(v, preset)
	if file_time != preset_time:
		# A day preset used for a dusk or night track: that time's stock lighting.
		_relight(v, file_time)
	_merge(v, file)
	if str(v.get("look", "")) == "detailed" and TrackLook.style() == TrackLook.REALISTIC \
			and file.get("realistic") is Dictionary:
		_check_keys(file["realistic"], DEFAULTS, path + "/realistic")
		_merge(v, file["realistic"])
	if not time_override.is_empty() and not time_override in TIMES:
		push_warning("TrackEnvironment: unknown --time=%s" % time_override)
	elif not time_override.is_empty():
		env.active = true
		if time_override != file_time:
			# Another time than the file describes: that time's stock lighting, the track's
			# own ground, kerbs, trees and floodlights.
			_relight(v, time_override)
			env.time = time_override
			if time_override == "night":
				(v["floodlights"] as Dictionary)["enabled"] = true
	v["time"] = env.time
	env.values = v
	return env

## Replaces the lighting keys of `v` by the stock lighting of `time`.
static func _relight(v: Dictionary, time: String) -> void:
	for key in LIGHTING_KEYS:
		v[key] = _copy(DEFAULTS[key])
	_merge(v, TIME_LIGHTING[time])

static func _merge(into: Dictionary, from: Dictionary) -> void:
	for key: Variant in from:
		if into.get(key) is Dictionary and from[key] is Dictionary:
			_merge(into[key], from[key])
		else:
			into[key] = _copy(from[key])

static func _copy(v: Variant) -> Variant:
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	if v is Array:
		return (v as Array).duplicate(true)
	return v

## Warns about keys DEFAULTS does not know (two levels deep; "mix" is free-form species).
static func _check_keys(d: Dictionary, known: Dictionary, where: String) -> void:
	for key: Variant in d:
		if not known.has(key):
			push_warning("TrackEnvironment: unknown key '%s' in %s" % [key, where])
		elif d[key] is Dictionary and known[key] is Dictionary and not (known[key] as Dictionary).is_empty():
			_check_keys(d[key], known[key], "%s/%s" % [where, key])
		elif key is String and key == "mix" and d[key] is Dictionary:
			for species: Variant in d[key]:
				if not species in SPECIES:
					push_warning("TrackEnvironment: unknown tree species '%s' in %s" % [species, where])

# ------------------------------------------------------------------------- typed access
## Colour of a JSON value: [r, g, b] / [r, g, b, a] or "#rrggbb".
static func to_color(v: Variant, fallback: Color = Color.MAGENTA) -> Color:
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 1.0)
	if v is String and Color.html_is_valid(v):
		return Color.html(v)
	return fallback

func section(key: String) -> Dictionary:
	var d: Variant = values.get(key)
	return d if d is Dictionary else {}

func color(sec: String, key: String) -> Color:
	return to_color(section(sec).get(key), to_color((DEFAULTS[sec] as Dictionary).get(key)))

func number(sec: String, key: String) -> float:
	var v: Variant = section(sec).get(key)
	if v is float or v is int:
		return float(v)
	return float((DEFAULTS[sec] as Dictionary).get(key, 0.0))

## True for "look": "detailed" (TrackLook materials and lighting).
func detailed() -> bool:
	return str(values.get("look", "")) == "detailed"

## Style of the detailed look ("generated" / "realistic", the player's choice), "" without it.
func look_style() -> String:
	return TrackLook.style() if detailed() else ""

func is_night() -> bool:
	return time == "night"

## 0 by day, 0.6 at dusk, 1 at night: how much lit windows and lamps show.
func night_amount() -> float:
	return 1.0 if time == "night" else (0.6 if time == "dusk" else 0.0)

func mowing_stripes() -> bool:
	return bool(values.get("mowing_stripes", true))

## The two palette colours of every land-cover class, in class-id order.
func palette(index: int) -> PackedColorArray:
	var out := PackedColorArray()
	var pal := section("terrain_palette")
	for c in CLASSES:
		var pair: Variant = pal.get(c)
		var def: Array = (DEFAULTS["terrain_palette"] as Dictionary)[c]
		if not (pair is Array and (pair as Array).size() >= 2):
			pair = def
		out.append(to_color((pair as Array)[index], to_color(def[index])))
	return out

## The two foliage colours of a tree species.
func tree_colors(species: String) -> Array[Color]:
	var def: Array = ((DEFAULTS["trees"] as Dictionary)["colors"] as Dictionary)[species]
	var pair: Variant = (section("trees").get("colors", {}) as Dictionary).get(species)
	if not (pair is Array and (pair as Array).size() >= 2):
		pair = def
	return [to_color((pair as Array)[0], to_color(def[0])), to_color((pair as Array)[1], to_color(def[1]))]

## Species weights of "trees"/"mix" in species-id order; empty when the data's species are used.
func tree_mix() -> PackedFloat32Array:
	var mix: Variant = section("trees").get("mix")
	var out := PackedFloat32Array()
	if not (mix is Dictionary) or (mix as Dictionary).is_empty():
		return out
	var total := 0.0
	for s in SPECIES:
		var w := maxf(0.0, float((mix as Dictionary).get(s, 0.0)))
		out.append(w)
		total += w
	return out if total > 0.0 else PackedFloat32Array()

func seat_colors() -> Array[Color]:
	var out: Array[Color] = []
	var list: Variant = section("stands").get("seat_colors")
	if list is Array:
		for c: Variant in list:
			out.append(to_color(c, Color(0.5, 0.5, 0.5)))
	while out.size() < 3:
		out.append(out.back() if not out.is_empty() else Color(0.2, 0.3, 0.6))
	return out

## True when the lamps are on: floodlights enabled and it is not day.
func floodlit() -> bool:
	return bool(section("floodlights").get("enabled", false)) and time != "day"

## Colour x strength of the floodlights on the ground (black when they are off). The terrain
## shader adds it near the track; the lights apply() sets up use the same value.
func flood_light() -> Color:
	if not floodlit():
		return Color.BLACK
	var c := color("floodlights", "color")
	var e := number("floodlights", "energy") * (1.0 if is_night() else FLOOD_DUSK_SHARE)
	return Color(c.r * e, c.g * e, c.b * e)

## Unit vector towards the sun (or the moon).
func sun_direction() -> Vector3:
	return direction(number("sun", "azimuth_deg"), number("sun", "elevation_deg"))

## Unit vector for a compass bearing (0 = north = -Z, 90 = east = +X) and an elevation.
static func direction(azimuth_deg: float, elevation_deg: float) -> Vector3:
	var az := deg_to_rad(azimuth_deg)
	var el := deg_to_rad(elevation_deg)
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))

# ------------------------------------------------------------------------- sky scene
## Applies sun, sky, fog, ambient light and tone mapping to the sky scene `sky_root` (a node
## with a DirectionalLight3D and a WorldEnvironment child, scenes/world/sky_environment.tscn)
## and adds the moon / floodlight fill under `light_parent`. The Environment resource is
## duplicated first; restore() puts everything back. Either node may be null.
func apply(sky_root: Node, light_parent: Node) -> void:
	restore()
	if sky_root != null:
		for c in sky_root.get_children():
			if c is WorldEnvironment and _world_env == null:
				_world_env = c
			elif c is DirectionalLight3D and _sun == null:
				_sun = c
	var flood := floodlit()
	var night_flood := flood and is_night()
	if _sun != null:
		_old_sun = {"basis": _sun.global_basis, "color": _sun.light_color, "energy": _sun.light_energy,
			"mask": _sun.light_cull_mask, "sky_mode": _sun.sky_mode}
		if night_flood:
			# The shadow-casting light becomes the floodlights: only the track corridor.
			_aim(_sun, direction(number("sun", "azimuth_deg") + 90.0, FLOOD_KEY_ELEVATION))
			_sun.light_color = color("floodlights", "color")
			_sun.light_energy = number("floodlights", "energy")
			_sun.light_cull_mask = 0xFFFFF & ~LAYER_FAR
			_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		else:
			_aim(_sun, sun_direction())
			_sun.light_color = color("sun", "color")
			_sun.light_energy = number("sun", "energy")
	if flood and light_parent != null:
		_extra_light = DirectionalLight3D.new()
		_extra_light.name = EXTRA_LIGHT
		_extra_light.shadow_enabled = false
		light_parent.add_child(_extra_light)
		if night_flood:
			# The moon: weak, everywhere, and the light the sky shader draws.
			_aim(_extra_light, sun_direction())
			_extra_light.light_color = color("sun", "color")
			_extra_light.light_energy = number("sun", "energy")
		else:
			_aim(_extra_light, direction(number("sun", "azimuth_deg") + 180.0, 78.0))
			_extra_light.light_color = color("floodlights", "color")
			_extra_light.light_energy = number("floodlights", "energy") * FLOOD_DUSK_SHARE
			_extra_light.light_cull_mask = 0xFFFFF & ~LAYER_FAR
			_extra_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	if _world_env != null and _world_env.environment != null:
		_old_environment = _world_env.environment
		var e := _old_environment.duplicate(true) as Environment
		_configure(e)
		_world_env.environment = e
	if detailed():
		_apply_detailed(light_parent)

## The opt-in detailed look (TrackLook): road material, tone mapping, sun shadows.
func _apply_detailed(track: Node) -> void:
	if _sun != null:
		_old_sun["shadow"] = [_sun.directional_shadow_mode, _sun.directional_shadow_max_distance,
				_sun.directional_shadow_split_1, _sun.directional_shadow_blend_splits,
				_sun.shadow_blur, _sun.shadow_bias, _sun.shadow_normal_bias,
				_sun.directional_shadow_split_2, _sun.directional_shadow_split_3,
				_sun.directional_shadow_fade_start]
		TrackLook.sun(_sun)
	var e := applied_environment()
	if e != null:
		TrackLook.environment(e, self)
		var pano := TrackLook.day_sky(self)
		if _sun != null and not pano.is_empty():
			# The sun stands where the photographed sky has it: the track's azimuth (the sky is
			# turned to it), the photo's elevation and colour.
			_aim(_sun, direction(number("sun", "azimuth_deg"), float(pano["sun_elevation_deg"])))
			_sun.light_color = to_color(pano["sun_color"], _sun.light_color)
	if track is Node3D:
		var realistic := look_style() == TrackLook.REALISTIC
		_road_shaders = TrackLook.road(track, realistic)
		if realistic:
			TrackLook.grass(track, _road_shaders)
			TrackLook.terrain(track, _road_shaders)
			TrackLook.runoff(track)
			TrackLook.barriers(track)
			TrackLook.car_reflections(track)
			TrackLook.scenery_ao(_road_shaders)
			load("res://scripts/track/track_dressing.gd").build(track)
			TrackLook.scenery_trees.call_deferred(track)
			if not TrackLook.day_sky(self).is_empty():
				TrackLook.sun_flare(track, _sun, _sun.light_color if _sun != null else Color.WHITE)
		loose_surface(track)
		if rough_roadside():
			rough_verge(track)
		if str(values.get("roadside", "circuit")) == "stage":
			if realistic_stage():
				load("res://scripts/track/stage_roadside.gd").build(track, self)

## Wild verges: every rally stage, and any track with "verge_style": "rough".
func rough_roadside() -> bool:
	return str(values.get("roadside", "circuit")) == "stage" or str(values.get("verge_style", "")) == "rough"

## True when the stage dressing (tussocks, stones, banks) belongs to this look.
func realistic_stage() -> bool:
	return look_style() == TrackLook.REALISTIC

## Wild ground in place of the lawn beside a gravel stage.
func rough_verge(track: Node) -> void:
	var key := str(values.get("surface", "tarmac"))
	var road_node := track.get_node_or_null(^"Road")
	if road_node == null or key == "sand" or key == "snow":
		return
	var shader := load(VERGE_SHADER_PATH) as Shader
	var earth: Color = (LOOSE_SURFACES[key][1] as Color) if LOOSE_SURFACES.has(key) else Color(0.38, 0.30, 0.20)
	var made := {}
	for node: Node in road_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for surf in mi.mesh.get_surface_count():
			var old := mi.get_active_material(surf) as ShaderMaterial
			if Scenery.surface_name(mi.mesh, surf) != "grass" or old == null or old.shader == shader:
				continue
			if not made.has(old):
				var m := ShaderMaterial.new()
				m.shader = shader
				m.set_shader_parameter(&"mottle", load(TrackLook.MACRO_TEX))
				m.set_shader_parameter(&"grass_color", color("verge", "grass_color"))
				m.set_shader_parameter(&"dry_color", color("verge", "dry_color"))
				m.set_shader_parameter(&"earth_color", earth)
				made[old] = m
			mi.set_surface_override_material(surf, made[old])

## Colours (road, ruts, loose edges, roughness) of the loose surfaces.
const LOOSE_SURFACES := {
	"gravel": [Color(0.50, 0.41, 0.30), Color(0.39, 0.31, 0.23), Color(0.62, 0.53, 0.40), 0.97],
	"red_gravel": [Color(0.55, 0.30, 0.18), Color(0.42, 0.22, 0.13), Color(0.66, 0.40, 0.25), 0.97],
	"sand": [Color(0.74, 0.57, 0.37), Color(0.60, 0.44, 0.28), Color(0.84, 0.68, 0.47), 1.0],
	"snow": [Color(0.80, 0.83, 0.88), Color(0.58, 0.57, 0.56), Color(0.94, 0.95, 0.98), 0.75],
}
const DIRT_SHADER_PATH := "res://shaders/road_dirt.gdshader"

## Per loose surface: [tyre grip as a share of tarmac, extra rolling drag m/s^2].
const SURFACE_PHYSICS := {
	"gravel": [0.62, 0.25],
	"red_gravel": [0.62, 0.25],
	"sand": [0.55, 0.9],
	"snow": [0.40, 0.4],
}

## Grip the arcade Car loses on a fully wet road (car.gd).
const ARCADE_WET_LOSS: float = 0.3
## Simulation plans keep this much in hand on a fully wet road: tyres run off their
## temperature window there and the slide is less forgiving.
const SIM_WET_MARGIN: float = 0.1

## Tyre grip of this track's road as a share of dry tarmac (environment.json "surface" and
## the weather): what the autopilot plans with.
func road_grip() -> float:
	return float(SURFACE_PHYSICS.get(str(values.get("surface", "tarmac")), [1.0])[0]) * wet_grip()

## Share of the dry grip left by the wetness, for the car the plans are about.
func wet_grip() -> float:
	var w := clampf(wetness, 0.0, 1.0)
	if w <= 0.0:
		return 1.0
	if plan_compound == &"":
		return 1.0 - ARCADE_WET_LOSS * w
	return SimTyreCompounds.grip(plan_compound, w) * (1.0 - SIM_WET_MARGIN * w)

## Marks the road's collision bodies with the grip and drag of a loose surface; Car reads them
## (visual or not, so headless runs drive the same).
func apply_grip(track: Node) -> void:
	var key := str(values.get("surface", "tarmac"))
	var road_node := track.get_node_or_null(^"Road")
	if road_node == null or not SURFACE_PHYSICS.has(key):
		return
	for body: Node in road_node.find_children("*", "StaticBody3D", true, false):
		body.set_meta(&"grip", float(SURFACE_PHYSICS[key][0]))
		body.set_meta(&"drag", float(SURFACE_PHYSICS[key][1]))
		body.set_meta(&"road_type", StringName(key))
const VERGE_SHADER_PATH := "res://shaders/verge_rough.gdshader"

## environment.json "surface": the tarmac of the road mesh is drawn as gravel, sand or snow.
func loose_surface(track: Node) -> void:
	var key := str(values.get("surface", "tarmac"))
	var road_node := track.get_node_or_null(^"Road")
	if road_node == null or not LOOSE_SURFACES.has(key):
		return
	var look: Array = LOOSE_SURFACES[key]
	var made := {}
	for node: Node in road_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for surf in mi.mesh.get_surface_count():
			var old := mi.get_active_material(surf) as ShaderMaterial
			if old == null or old.shader == null or old.shader.resource_path == DIRT_SHADER_PATH:
				continue
			if key != "gravel" and key != "red_gravel" and Scenery.surface_name(mi.mesh, surf) == "grass":
				# No lawn beside a track through sand or snow: the verge is the same stuff, untrodden.
				if not made.has(old):
					var v := ShaderMaterial.new()
					v.shader = load(DIRT_SHADER_PATH) as Shader
					var ground: Color = look[2]
					for p: StringName in [&"base_color", &"rut_color", &"loose_color"]:
						v.set_shader_parameter(p, ground.darkened(0.06))
					v.set_shader_parameter(&"roughness_value", look[3])
					v.set_shader_parameter(&"track_length", -100.0)
					v.set_shader_parameter(&"aggregate", load(TrackLook.MACRO_TEX))
					made[old] = v
				mi.set_surface_override_material(surf, made[old])
				continue
			if not old.shader.resource_path.ends_with("road_tarmac.gdshader"):
				continue
			if not made.has(old):
				var m := ShaderMaterial.new()
				m.shader = load(DIRT_SHADER_PATH) as Shader
				m.set_shader_parameter(&"base_color", look[0])
				m.set_shader_parameter(&"rut_color", look[1])
				m.set_shader_parameter(&"loose_color", look[2])
				m.set_shader_parameter(&"roughness_value", look[3])
				for p: StringName in [&"aggregate", &"track_length"]:
					var v: Variant = old.get_shader_parameter(p)
					if v != null:
						m.set_shader_parameter(p, v)
				made[old] = m
			mi.set_surface_override_material(surf, made[old])

# ------------------------------------------------------------------------- weather
const WET_ROAD_UNIFORM := "\nuniform float wetness = 0.0;"
## Appended to the fragment() of a road shader without a "wetness" uniform: darker and
## glossy, with shallow pools (sines of the lap UVs: no texture, no extra pass).
const WET_ROAD_CODE := """	if (wetness > 0.0) {
		float wet_pool = smoothstep(0.3, 0.7, 0.5 + 0.5 * sin(UV.x * 0.13) * sin(UV.y * 0.8 + UV.x * 0.041));
		ROUGHNESS = mix(0.9, mix(0.24, 0.07, wet_pool), wetness);
		SPECULAR = 0.5;
		ALBEDO *= 1.0 - wetness * (0.4 + 0.15 * wet_pool);
	}
"""
var _wet_shaders: Dictionary = {}     ## shader -> original code
var _wet_materials: Array[ShaderMaterial] = []
var _cloud_base: Dictionary = {}      ## sky settings before set_overcast()

## Makes the road of `track` look `amount` wet (0..1). restore() undoes it.
func set_wet_road(track: Node, amount: float) -> void:
	if _wet_materials.is_empty():
		var road_node := track.get_node_or_null(^"Road")
		if road_node == null:
			return
		for node: Node in road_node.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			for surf in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(surf) as ShaderMaterial
				if mat == null or mat.shader == null or mat in _wet_materials \
						or Scenery.surface_name(mi.mesh, surf) == "grass":
					continue
				if _add_wetness(mat.shader):
					_wet_materials.append(mat)
	for mat in _wet_materials:
		mat.set_shader_parameter(&"wetness", clampf(amount, 0.0, 1.0))

## True when `shader` takes a "wetness" uniform (added to its code if it has none).
func _add_wetness(shader: Shader) -> bool:
	var code := shader.code
	if code.contains("uniform float wetness"):
		return true
	var head := code.find(";", code.find("shader_type"))
	var i := code.find("{", code.find("void fragment()"))
	if head < 0 or not code.contains("void fragment()") or i < 0:
		return false
	var depth := 0
	while i < code.length():
		if code[i] == "{":
			depth += 1
		elif code[i] == "}":
			depth -= 1
			if depth == 0:
				break
		i += 1
	if depth != 0:
		return false
	_wet_shaders[shader] = code
	shader.code = code.insert(i, WET_ROAD_CODE).insert(head + 1, WET_ROAD_UNIFORM)
	return true

## Clouds the sky over, `amount` 0..1: grey sky and fog, a weak sun with faint shadows, the
## haze closer in. `sky_root` as in apply(). restore() undoes it.
func set_overcast(amount: float, sky_root: Node) -> void:
	if sky_root == null:
		return
	if _cloud_base.is_empty():
		for c in sky_root.get_children():
			if c is WorldEnvironment and _world_env == null:
				_world_env = c
			elif c is DirectionalLight3D and _sun == null:
				_sun = c
		if _world_env == null or _world_env.environment == null:
			return
		if _old_environment == null:   # a track without environment.json: nothing applied yet
			_old_environment = _world_env.environment
			_world_env.environment = _old_environment.duplicate(true)
		if _sun != null and _old_sun.is_empty():
			_old_sun = {"basis": _sun.global_basis, "color": _sun.light_color, "energy": _sun.light_energy,
					"mask": _sun.light_cull_mask, "sky_mode": _sun.sky_mode}
		var env := _world_env.environment
		_cloud_base = {"sky": env.sky.sky_material if env.sky != null else null,
				"ambient": env.ambient_light_color, "ambient_energy": env.ambient_light_energy,
				"fog": env.fog_light_color, "begin": env.fog_depth_begin, "end": env.fog_depth_end,
				"saturation": env.adjustment_saturation, "overcast_sky": ProceduralSkyMaterial.new()}
		if _sun != null:
			_cloud_base.merge({"sun": _sun.light_color, "sun_energy": _sun.light_energy,
					"shadow": _sun.shadow_opacity})
	var a := clampf(amount, 0.0, 1.0)
	var e := _world_env.environment
	var horizon := color("sky", "horizon")
	# As bright as the clear sky of this time of day would be.
	var light := clampf(horizon.get_luminance() / 0.8, 0.07, 1.0)
	var grey := Color(0.66, 0.68, 0.71) * light
	if e.sky != null:
		var sky := _cloud_base["overcast_sky"] as ProceduralSkyMaterial
		sky.sky_top_color = color("sky", "top").lerp(Color(0.44, 0.47, 0.52) * light, a)
		sky.sky_horizon_color = horizon.lerp(grey, a)
		sky.ground_horizon_color = sky.sky_horizon_color
		sky.ground_bottom_color = Color(0.2, 0.21, 0.2) * light
		sky.sun_angle_max = lerpf(20.0, 0.0, a)
		e.sky.sky_material = sky
	e.ambient_light_color = (_cloud_base["ambient"] as Color).lerp(grey, a * 0.6)
	e.ambient_light_energy = float(_cloud_base["ambient_energy"]) * (1.0 + 0.1 * a)
	e.fog_light_color = (_cloud_base["fog"] as Color).lerp(grey, a)
	e.fog_depth_begin = float(_cloud_base["begin"]) * (1.0 - 0.6 * a)
	e.fog_depth_end = lerpf(_cloud_base["end"], minf(_cloud_base["end"], 1600.0), a)
	e.adjustment_saturation = float(_cloud_base["saturation"]) - 0.2 * a
	if _sun != null:
		# The floodlight key at night is a lamp, not the sun: clouds hardly touch it.
		var lamp := floodlit() and is_night()
		_sun.light_color = (_cloud_base["sun"] as Color).lerp(Color(0.85, 0.88, 0.93), 0.0 if lamp else a)
		_sun.light_energy = float(_cloud_base["sun_energy"]) * (1.0 - (0.1 if lamp else 0.65) * a)
		_sun.shadow_opacity = float(_cloud_base["shadow"]) * (1.0 - (0.2 if lamp else 0.65) * a)
	var flare := sky_root.get_parent().find_child("LookSunFlare", true, false) if sky_root.get_parent() != null else null
	if flare != null:
		flare.set(&"visible", a < 0.4)

## Undoes apply(), set_overcast() and set_wet_road(): the sky scene gets its own Environment
## and sun values back, the road its own shaders.
func restore() -> void:
	for mat in _wet_materials:
		mat.set_shader_parameter(&"wetness", null)
	_wet_materials.clear()
	for sh: Shader in _wet_shaders:
		sh.code = _wet_shaders[sh]
	_wet_shaders.clear()
	if is_instance_valid(_sun) and _cloud_base.has("shadow"):
		_sun.shadow_opacity = _cloud_base["shadow"]
	_cloud_base = {}
	if is_instance_valid(_world_env) and _old_environment != null:
		_world_env.environment = _old_environment
	if is_instance_valid(_sun) and not _old_sun.is_empty():
		if _sun.is_inside_tree():
			_sun.global_basis = _old_sun["basis"]
		_sun.light_color = _old_sun["color"]
		_sun.light_energy = _old_sun["energy"]
		_sun.light_cull_mask = _old_sun["mask"]
		_sun.sky_mode = _old_sun["sky_mode"]
		if _old_sun.has("shadow"):
			var sh: Array = _old_sun["shadow"]
			_sun.directional_shadow_mode = sh[0]
			_sun.directional_shadow_max_distance = sh[1]
			_sun.directional_shadow_split_1 = sh[2]
			_sun.directional_shadow_blend_splits = sh[3]
			_sun.shadow_blur = sh[4]
			_sun.shadow_bias = sh[5]
			_sun.shadow_normal_bias = sh[6]
			_sun.directional_shadow_split_2 = sh[7]
			_sun.directional_shadow_split_3 = sh[8]
			_sun.directional_shadow_fade_start = sh[9]
	if is_instance_valid(_extra_light):
		_extra_light.queue_free()
	TrackLook.unroad(_road_shaders)
	_road_shaders = {}
	_world_env = null
	_old_environment = null
	_sun = null
	_old_sun = {}
	_extra_light = null

## The Environment apply() installed (null before apply or without a sky scene).
func applied_environment() -> Environment:
	return _world_env.environment if is_instance_valid(_world_env) and _old_environment != null else null

## Pushes the fog back so a camera `distance` metres away still sees the ground (--overview).
## `sky_root` as in apply(): used when nothing was applied (a track without environment.json),
## the Environment is then copied here so restore() can undo it.
func push_fog_back(distance: float, sky_root: Node = null) -> void:
	var e := applied_environment()
	if e == null and sky_root != null:
		for c in sky_root.get_children():
			if c is WorldEnvironment and (c as WorldEnvironment).environment != null:
				_world_env = c
				_old_environment = _world_env.environment
				e = _old_environment.duplicate(true) as Environment
				_world_env.environment = e
				break
	if e != null:
		e.fog_depth_begin = maxf(e.fog_depth_begin, distance * 1.3)
		e.fog_depth_end = maxf(e.fog_depth_end, distance * 4.0)

static func _aim(light: DirectionalLight3D, to_light: Vector3) -> void:
	var up := Vector3.UP if absf(to_light.y) < 0.99 else Vector3.FORWARD
	light.global_basis = Basis.looking_at(-to_light, up)

func _configure(e: Environment) -> void:
	var top := color("sky", "top")
	var horizon := color("sky", "horizon")
	if e.sky != null:
		if time == "day" and number("sky", "stars") <= 0.0 and number("sky", "glow") <= 0.0:
			var mat := e.sky.sky_material as ProceduralSkyMaterial
			if mat != null:
				mat.sky_top_color = top
				mat.sky_horizon_color = horizon
				mat.ground_bottom_color = horizon
				mat.ground_horizon_color = horizon
		else:
			var mat := ShaderMaterial.new()
			mat.shader = load(SKY_SHADER_PATH)
			mat.set_shader_parameter("top_color", top)
			mat.set_shader_parameter("horizon_color", horizon)
			mat.set_shader_parameter("stars", number("sky", "stars"))
			mat.set_shader_parameter("glow_color", color("sky", "glow_color"))
			mat.set_shader_parameter("glow", number("sky", "glow"))
			mat.set_shader_parameter("sun_glow", 1.0 if time == "dusk" else 0.25)
			e.sky.sky_material = mat
	e.ambient_light_color = color("ambient", "color")
	e.ambient_light_energy = number("ambient", "energy")
	e.fog_light_color = color("fog", "color")
	e.fog_depth_begin = number("fog", "begin")
	e.fog_depth_end = number("fog", "end")
	e.tonemap_exposure = float(values.get("exposure", 1.0))
	e.glow_intensity = number("glow", "intensity")
	e.glow_hdr_threshold = number("glow", "threshold")
	e.glow_bloom = number("glow", "bloom")
	if time != "day":
		e.fog_sun_scatter = 0.0
		# By day the ambient light is the sky scene's mix of this colour and the sky; at dusk
		# and at night it is exactly the colour asked for, whatever the sky shader shows.
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
