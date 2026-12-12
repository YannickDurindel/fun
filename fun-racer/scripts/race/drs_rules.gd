class_name DrsRules
extends Node
## Where and when DRS may open (node `DrsRules` of the race scene, group "drs_rules"). Drives
## Car.drs_allowed of the player and the bots from the "drs" zones of the track's zones.json.
##
##   * A track without zones keeps DRS free: this node then never touches a car.
##   * Race (a lap target and other cars): from lap 3 on, inside a zone, and only for a car that
##     crossed the zone's detection point less than GAP seconds behind another one (lapped cars
##     count, as in real timing). The lap counts where the car is: on a zone across the finish
##     line, detected on lap 2, DRS opens up at the line.
##   * Time attack, practice, or alone on the track: free inside the zones.
##
## A zone may name a turn and the apex it had when it was placed ("ref", "ref_s"): should the
## track be rebuilt with another s origin, the zone moves with that turn.

const GAP: float = 1.0              ## s to the car ahead at the detection point
const ENABLED_AFTER_LAPS: int = 2   ## completed laps: DRS from lap 3
const THINK_EVERY: int = 4          ## physics ticks between updates (60 Hz, as the standings)

## Each {"detect_s", "start_s", "end_s"}, metres along the lap.
var zones: Array[Dictionary] = []

var _length: float = 0.0
var _race: RaceManager
var _progress: Dictionary = {}           # car id -> progress at the last update
var _eligible: Dictionary = {}           # car id -> {zone index: true} from the detection points
var _passed: Array[Dictionary] = []      # per zone: car id -> race time it last passed detection
var _tick: int = 0

func _ready() -> void:
	add_to_group(&"drs_rules")
	var track := get_tree().get_first_node_in_group(&"track") as Track
	if track != null and track.data != null:
		setup(track.data, TrackZones.load_for(track))
		_race = track.get_node_or_null(^"Race") as RaceManager
	if zones.is_empty() or _race == null:
		set_physics_process(false)
		return
	_race.race_restarted.connect(reset)

## Reads the zones of `file` (a parsed zones.json) for the track `data`.
func setup(data: TrackData, file: Dictionary) -> void:
	zones.clear()
	_length = data.length
	for z: Dictionary in file.get("drs", []):
		var shift := 0.0
		for t: Dictionary in data.turns:
			if t.get("id", "") == z.get("ref", "-"):
				shift = float(t["s_apex"]) - float(z.get("ref_s", t["s_apex"]))
		var zone := {}
		for key: String in ["detect_s", "start_s", "end_s"]:
			zone[key] = fposmod(float(z[key]) + shift, _length)
		zones.append(zone)
	reset()

## Forgets every detection (a new race).
func reset() -> void:
	_progress.clear()
	_eligible.clear()
	_passed.clear()
	for i in zones.size():
		_passed.append({})

## True while `car` has a DRS on a track with zones and may open it.
func is_available(car: Car) -> bool:
	return not zones.is_empty() and car.sim != null and car.sim.spec.drs_drag_factor < 1.0 \
			and car.drs_allowed

func _physics_process(_delta: float) -> void:
	_tick += 1
	if _race.car == null or _tick % THINK_EVERY != 0:
		return
	var rows: Array[Dictionary] = []
	var bots := get_tree().get_first_node_in_group(&"bot_manager") as BotManager
	if bots != null:
		rows = bots.get_standings()
	if rows.is_empty():
		rows = [{"car": _race.car, "progress": _race.s, "laps": _race.laps_completed}]
	var racing_rules := _race.target_laps > 0 and rows.size() > 1
	update(rows, racing_rules, _race.race_time)

## One step: `rows` as BotManager.get_standings() (car, progress, laps), `now` the race clock.
func update(rows: Array[Dictionary], racing_rules: bool, now: float) -> void:
	for i in zones.size():
		_detect(i, rows, now)
	for row in rows:
		var car: Car = row["car"]
		var id := car.get_instance_id()
		var progress: float = row["progress"]
		_progress[id] = progress
		var allowed := false
		for i in zones.size():
			if not TrackZones.contains(fposmod(progress, _length), zones[i]["start_s"], zones[i]["end_s"], _length):
				continue
			if not racing_rules or (int(row["laps"]) >= ENABLED_AFTER_LAPS and _eligible.get(id, {}).has(i)):
				allowed = true
		car.drs_allowed = allowed
		# A press outside must not latch the sim's DRS toggle and open the flap by itself on
		# reaching a zone: the driver presses inside it.
		if not allowed and car.sim != null:
			car.sim.aids._drs_on = false

## Cars that crossed zone i's detection point since the last update, first across first.
func _detect(i: int, rows: Array[Dictionary], now: float) -> void:
	var line: float = zones[i]["detect_s"]
	var crossed: Array[Array] = []   # [metres past the line, car id]
	for row in rows:
		var id := (row["car"] as Car).get_instance_id()
		var progress: float = row["progress"]
		if _progress.has(id) and floorf((progress - line) / _length) > floorf((float(_progress[id]) - line) / _length):
			crossed.append([fposmod(progress - line, _length), id])
	crossed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for c in crossed:
		var id: int = c[1]
		var mine: Dictionary = _eligible.get_or_add(id, {})
		mine.erase(i)
		for other: int in _passed[i]:
			if other != id and now - float(_passed[i][other]) <= GAP:
				mine[i] = true
		_passed[i][id] = now
