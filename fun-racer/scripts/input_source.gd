extends Node
## Which device the player is using, watched from the input events (child of Bootstrap, keeps
## listening while the tree is paused). Bootstrap asks it whether steering and pedals are
## all-or-nothing (keys) or analog (stick, triggers); the controls overlay and the rumble ask
## for the device in use.

signal device_changed

const KEYBOARD := &"keyboard"
const GAMEPAD := &"gamepad"
## A stick has to move this far to count as "the player picked up the pad" (drift).
const PICKUP := 0.5

var device: StringName = KEYBOARD
## Id of the gamepad last used (-1: none yet).
var joy_id: int = -1

var _axes: Dictionary = {}   # Vector2i(device, axis) -> last value

func _init() -> void:
	name = "InputSource"
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	Input.joy_connection_changed.connect(_on_joy_connection_changed)

func _input(event: InputEvent) -> void:
	note(event)

func note(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.is_pressed():
			_use(KEYBOARD, joy_id)
	elif event is InputEventJoypadButton:
		if event.is_pressed():
			_use(GAMEPAD, event.device)
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		_axes[Vector2i(m.device, int(m.axis))] = m.axis_value
		if absf(m.axis_value) >= PICKUP:
			_use(GAMEPAD, m.device)

func _use(d: StringName, id: int) -> void:
	joy_id = id
	if d != device:
		device = d
		device_changed.emit()

func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if connected:
		return
	for key: Vector2i in _axes.keys():
		if key.x == id:
			_axes.erase(key)

## True when a key bound to one of `actions` is held down.
func key_held(actions: Array[StringName]) -> bool:
	for action in actions:
		for ev in InputMap.action_get_events(action):
			var k := ev as InputEventKey
			if k != null and Input.is_physical_key_pressed(k.physical_keycode):
				return true
	return false

## True when a stick or trigger bound to one of `actions` is outside its dead zone.
func axis_held(actions: Array[StringName]) -> bool:
	for action in actions:
		var deadzone := InputMap.action_get_deadzone(action)
		for ev in InputMap.action_get_events(action):
			var m := ev as InputEventJoypadMotion
			if m == null:
				continue
			for key: Vector2i in _axes:
				if key.y == int(m.axis) and float(_axes[key]) * signf(m.axis_value) > deadzone:
					return true
	return false
