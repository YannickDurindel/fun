extends Node
## Gamepad vibration for the player's car (added by race_setup.gd): kerbs and grass, locked
## and sliding wheels, traction control / ABS at work, hits and gear changes. Only while the
## gamepad is the device in use; strength is Settings `controls/rumble_strength`.
## The weak motor (high, buzzy) carries texture and slip, the strong one (low, heavy) lock-ups
## and hits.

## A change of velocity in one physics tick (m/s) that counts as a hit: braking and cornering
## give a few cm/s per tick.
const IMPACT_DV: float = 1.5
const IMPACT_TIME: float = 0.25
const SHIFT_TIME: float = 0.09
## Seconds each request to the pad lasts; renewed every frame while there is something to feel.
const PULSE: float = 0.15
const AID_THRESHOLD: float = 0.08

var car: Car
## What was last asked of the pad: x = weak motor, y = strong motor (tests read it).
var output: Vector2 = Vector2.ZERO

var _impact: float = 0.0
var _shift: float = 0.0
var _gear: int = 1
var _velocity: Vector3 = Vector3.ZERO
var _skip: int = 2
var _joy: int = -1

func _ready() -> void:
	if car != null:
		car.respawned.connect(func() -> void:
			_skip = 2
			_impact = 0.0)

func _physics_process(_delta: float) -> void:
	if car == null or not is_instance_valid(car):
		return
	var v := car.linear_velocity
	if _skip > 0:
		_skip -= 1
	elif car.simulate:
		var dv := (v - _velocity).length()
		if dv > IMPACT_DV:
			_impact = IMPACT_TIME
	_velocity = v

## The motors' strength (0..1 each) for the car as it is now.
static func mix(c: Car, impact: bool, shift: bool) -> Vector2:
	var weak := 0.0
	var strong := 0.0
	var speed := absf(c.forward_speed)
	var rolling := clampf(speed / 30.0, 0.0, 1.0)
	for i in c.wheels.size():
		var w := c.wheels[i]
		if not w.contact:
			continue
		match w.surface:
			&"kerb":
				weak = maxf(weak, 0.5 * rolling)
				strong = maxf(strong, 0.15 * rolling)
			&"grass", &"gravel":
				weak = maxf(weak, 0.3 * rolling)
				strong = maxf(strong, 0.35 * rolling)
		if w.locked and speed > 5.0:
			strong = maxf(strong, 0.6)
		if i >= 2 and speed > 8.0 and w.slip > 0.4:
			weak = maxf(weak, 0.45 * w.slip)
	if c.sim != null and c.sim.aids != null:
		if c.sim.aids.tc_cut > AID_THRESHOLD:
			weak = maxf(weak, 0.3)
		if c.sim.aids.abs_release > AID_THRESHOLD:
			strong = maxf(strong, 0.3)
	if shift:
		weak = maxf(weak, 0.45)
	if impact:
		weak = 1.0
		strong = 1.0
	return Vector2(weak, strong)

func _process(delta: float) -> void:
	if car == null or not is_instance_valid(car):
		return
	if car.gear != _gear:
		if car.gear > 0 and _gear > 0:
			_shift = SHIFT_TIME
		_gear = car.gear
	var source := Bootstrap.input_source
	var strength := float(Settings.get_value("controls", "rumble_strength"))
	var want := Vector2.ZERO
	if source.device == source.GAMEPAD and strength > 0.0 and not Bootstrap.autodrive and car.simulate:
		want = mix(car, _impact > 0.0, _shift > 0.0) * strength
	_impact = maxf(_impact - delta, 0.0)
	_shift = maxf(_shift - delta, 0.0)
	_send(source.joy_id, want)

func _send(joy: int, want: Vector2) -> void:
	if want == Vector2.ZERO:
		_stop()
		return
	_joy = joy
	output = want
	if joy >= 0:
		Input.start_joy_vibration(joy, want.x, want.y, PULSE)

func _stop() -> void:
	if output != Vector2.ZERO and _joy >= 0:
		Input.stop_joy_vibration(_joy)
	output = Vector2.ZERO

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_EXIT_TREE:
		_stop()
