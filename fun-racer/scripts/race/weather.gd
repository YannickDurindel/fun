class_name Weather
extends Node
## The weather of one race (RaceConfig.weather: dry, damp, rain, changeable), a child of the
## Track, added by attach(). It owns the wetness over time and hands it to everything that
## cares: every Car (`wetness`, both handling models read it), the starting tyres of the
## simulation cars, the autopilot plans (through TrackEnvironment.road_grip(), then a re-plan
## when the grip has moved), the road and sky look (TrackEnvironment), rain and spray.
## Wet laps and ghosts are filed apart from dry ones (BestRecord.condition).
## Dev flag (after `--`): --weather=dry|damp|rain|changeable overrides it for this run.

const BestRecord := preload("res://scripts/race/best_record.gd")
const Rain := preload("res://scripts/fx/rain.gd")
const Spray := preload("res://scripts/fx/spray.gd")

const DAMP_WETNESS: float = 0.35
const RAIN_WETNESS: float = 0.85
## Changeable: from nearly dry to intermediate weather and back. The peak stays low enough to
## be driven on the slicks a race may have started on.
const CHANGE_MIN: float = 0.05
const CHANGE_MAX: float = 0.7
const CHANGE_PERIOD: float = 300.0   ## s for dry -> wet -> dry (random for a player)
## Wetness from which the automatic choice fits intermediates / full wets: about where each
## compound starts to grip more than the one before it (SimTyreCompounds).
const INTERMEDIATE_FROM: float = 0.25
const WET_FROM: float = 0.67
## Changeable: the plans see the wetness in steps of this (rounded up), so they are rebuilt a
## few times as it rains rather than all the time.
const PLAN_STEP: float = 0.1
const LOOK_EVERY: float = 0.25   ## s between updates of the plans and the sky

var kind: StringName = &"dry"
var wetness: float = 0.0
var period: float = CHANGE_PERIOD

var _track: Track
var _race: RaceManager
var _clock: float = 0.0
var _next_look: float = 0.0
var _tyres: Dictionary = {}      ## Car -> compound fitted here
var _replan: Array = []          ## autopilots still to re-plan, one per tick
var _rain: Rain
var _spray: Spray

## The weather a race started now has.
static func current_kind() -> StringName:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--weather=") and StringName(arg.get_slice("=", 1)) in RaceConfig.WEATHERS:
			return StringName(arg.get_slice("=", 1))
	return Game.config.weather

## Road wetness `t` seconds after the start.
static func wetness_at(weather: StringName, t: float, cycle: float = CHANGE_PERIOD) -> float:
	match weather:
		&"damp":
			return DAMP_WETNESS
		&"rain":
			return RAIN_WETNESS
		&"changeable":
			return lerpf(CHANGE_MIN, CHANGE_MAX, 0.5 - 0.5 * cos(TAU * t / cycle))
	return 0.0

## How hard it is raining (0..1). A damp road is after the rain.
static func rain_at(weather: StringName, road_wetness: float) -> float:
	match weather:
		&"rain":
			return 1.0
		&"changeable":
			return clampf((road_wetness - 0.2) / 0.45, 0.0, 1.0)
	return 0.0

## How overcast the sky is (0..1).
static func cloud_at(weather: StringName, road_wetness: float) -> float:
	match weather:
		&"damp":
			return 0.7
		&"rain":
			return 1.0
		&"changeable":
			return clampf(0.25 + road_wetness, 0.0, 1.0)
	return 0.0

static func compound_for(road_wetness: float) -> StringName:
	if road_wetness >= WET_FROM:
		return SimTyreCompounds.WET
	if road_wetness >= INTERMEDIATE_FROM:
		return SimTyreCompounds.INTERMEDIATE
	return SimTyreCompounds.MEDIUM

## Called by the Track once its children are ready. Null (and nothing changes) on a dry
## day with automatic tyres. Runs before the bots and assists plan, so their first plan is
## already for the wet.
static func attach(track: Track) -> Weather:
	var weather := current_kind()
	BestRecord.condition = "" if weather == &"dry" else BestRecord.WET
	if weather == &"dry" and Game.config.tyre == &"auto":
		return null
	var node := Weather.new()
	node.name = "Weather"
	node.kind = weather
	node._track = track
	if not Bootstrap.dev_run:
		node.period = randf_range(0.8, 1.4) * CHANGE_PERIOD
	track.add_child(node)
	return node

func _ready() -> void:
	_race = _track.get_node_or_null(^"Race") as RaceManager
	if _race != null:
		_race.race_restarted.connect(_on_race_restarted)
	wetness = wetness_at(kind, 0.0, period)
	_track.environment.wetness = _plan_wetness()
	if BestRecord.current_handling() == Car.HANDLING_SIMULATION:
		# What the cars will carry, known before they have their tyres: bots take the matching set.
		_track.environment.plan_compound = compound_for(wetness) \
				if Game.config.tyre == &"auto" or Game.config.bots > 0 else Game.config.tyre
	if kind == &"dry":
		return
	_track.environment.set_wet_road(_track, wetness)
	_track.environment.set_overcast(cloud_at(kind, wetness), _track.find_sky())
	_rain = Rain.new()
	_rain.name = "Rain"
	add_child(_rain)
	_rain.intensity = rain_at(kind, wetness)
	_spray = Spray.new()
	_spray.name = "Spray"
	add_child(_spray)

func _exit_tree() -> void:
	BestRecord.condition = ""

## The player's car and the bots (the race scene's, or whatever stands next to the track).
func cars() -> Array[Car]:
	var out: Array[Car] = []
	var scope := _track.get_parent()
	if scope == null:
		return out
	for child in scope.get_children():
		if child is Car:
			out.append(child)
		elif child is BotManager:
			out.append_array((child as BotManager).bots)
	return out

func _physics_process(delta: float) -> void:
	_clock = _race.race_time if _race != null else _clock + delta
	wetness = wetness_at(kind, _clock, period)
	var list := cars()
	for car in list:
		car.wetness = wetness
		if car.sim != null and not _tyres.has(car):
			_fit(car)
	if _spray != null:
		_spray.cars = list
		_spray.wetness = wetness
	if not _replan.is_empty():
		var plan: Variant = _replan.pop_back()
		if is_instance_valid(plan) and (plan as Autopilot).prepare():
			(plan as Autopilot)._setup()
	_next_look -= delta
	if _next_look > 0.0:
		return
	_next_look = LOOK_EVERY
	_update_plans(list)
	if kind == &"changeable":
		_track.environment.set_wet_road(_track, wetness)
		_track.environment.set_overcast(cloud_at(kind, wetness), _track.find_sky())
		_rain.intensity = rain_at(kind, wetness)

func _plan_wetness() -> float:
	return ceilf(wetness / PLAN_STEP - 0.001) * PLAN_STEP if kind == &"changeable" else wetness

## The player starts on the chosen compound, everyone else (and "auto") on what matches the
## road. A dry road with automatic tyres leaves the car as it is.
func _fit(car: Car) -> void:
	var compound := compound_for(wetness)
	var player := car.get_parent() == _track.get_parent()
	if player and Game.config.tyre != &"auto":
		compound = Game.config.tyre
	elif kind == &"dry":
		compound = &""
	_tyres[car] = compound
	if compound != &"":
		car.sim.condition.track_wetness = wetness
		car.sim.condition.set_compound(car.sim.state, car.sim.spec, compound)
		car.tyre_compound = compound

## A restart is a new race: back to the starting tyres, whatever was fitted since.
func _on_race_restarted() -> void:
	for car: Variant in _tyres:
		if is_instance_valid(car):
			car.wetness = wetness_at(kind, 0.0, period)
	wetness = wetness_at(kind, 0.0, period)
	_clock = 0.0
	for car: Variant in _tyres.keys():
		if is_instance_valid(car):
			_fit(car)
	_next_look = 0.0

## One plan grip serves everyone: it follows the bots' tyres (the player's without bots),
## also after a pit stop changed them. A change re-plans the autopilots that have a plan.
func _update_plans(list: Array[Car]) -> void:
	var env := _track.environment
	var compound := &""
	for car in list:
		if car.sim != null:
			compound = car.sim.state.compound
			if car.get_parent() != _track.get_parent():
				break   # a bot
	var w := _plan_wetness()
	if is_equal_approx(w, env.wetness) and compound == env.plan_compound:
		return
	var before := env.road_grip()
	env.wetness = w
	env.plan_compound = compound
	if not is_equal_approx(before, env.road_grip()):
		_replan = _planners(list)

func _planners(list: Array[Car]) -> Array:
	var out := []
	for car in list:
		if car.auto_brake != null:
			out.append(car.auto_brake.planner())
		for child in car.get_children():
			if child is BotDriver:
				out.append(child)
	if _track.get_parent() != null:
		for child in _track.get_parent().get_children():
			if child is Autopilot:
				out.append(child)
	# Only those already planning: the others plan with the new grip when they first need it.
	return out.filter(func(p: Autopilot) -> bool: return p._data != null)
