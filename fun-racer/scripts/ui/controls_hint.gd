extends Control
## The controls, shown over the first race for the device in use. Goes away after the player
## has driven for a while (or SHOW_MAX seconds) and is not shown again
## (gameplay/controls_hint_seen).

const BOLD_FONT := preload("res://assets/ui/fonts/BarlowCondensed-BoldItalic.ttf")
## Seconds of driving (above DRIVING_KMH), or seconds in all, before it fades.
const SHOW_DRIVING: float = 6.0
const SHOW_MAX: float = 25.0
const DRIVING_KMH: float = 20.0
const FADE: float = 0.6
const REF_HEIGHT: float = 1080.0
const PANEL_W: float = 460.0

var car: Car

var _grid: GridContainer
var _panel: PanelContainer
var _time: float = 0.0
var _driving: float = 0.0
var _leaving: float = -1.0

static func wanted() -> bool:
	return (not Bootstrap.dev_run and not bool(Settings.get_value("gameplay", "controls_hint_seen"))) \
			or OS.get_cmdline_user_args().has("--first-run")

## [name, input] rows for `device` ("keyboard" / "gamepad"), from the current bindings.
static func rows_for(device: StringName) -> Array:
	var slot := InputBindings.SLOT_PAD if device == &"gamepad" else InputBindings.SLOT_KEY_1
	var label := func(action: String) -> String: return InputBindings.slot_label(action, slot)
	var out: Array = [
		["ACCELERATE", label.call("accelerate")],
		["BRAKE / REVERSE", label.call("brake")],
		["STEER", "%s   %s" % [label.call("steer_left"), label.call("steer_right")]],
	]
	if not bool(Settings.get_value("gameplay", "aid_auto_gearbox")) and str(Settings.get_value("gameplay", "handling")) == "simulation":
		out.append(["SHIFT DOWN / UP", "%s   %s" % [label.call("shift_down"), label.call("shift_up")]])
	out.append_array([
		["DRS", label.call("drs")],
		["BACK ON TRACK", label.call("respawn")],
		["CAMERA", label.call("camera_cycle")],
		["PAUSE", label.call("pause")],
	])
	return out

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0.03, 0.035, 0.05, 0.82)
	plate.border_color = UIScreen.COL_ACCENT
	plate.border_width_left = 4
	plate.set_content_margin_all(18)
	_panel.add_theme_stylebox_override(&"panel", plate)
	add_child(_panel)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override(&"h_separation", 30)
	_panel.add_child(_grid)
	_fill()
	Bootstrap.input_source.device_changed.connect(_fill)
	get_viewport().size_changed.connect(_layout)

func _fill() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	for r: Array in rows_for(Bootstrap.input_source.device):
		for i in 2:
			var l := Label.new()
			l.text = r[i]
			l.add_theme_font_override(&"font", BOLD_FONT)
			l.add_theme_font_size_override(&"font_size", 28)
			l.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.65) if i == 0 else Color.WHITE)
			if i == 0:
				l.custom_minimum_size.x = 230
			_grid.add_child(l)
	_layout.call_deferred()

## Left edge, vertically centred, clear of the HUD in the corners.
func _layout() -> void:
	if not is_inside_tree():
		return
	var view := get_viewport_rect().size
	var k := view.y / REF_HEIGHT
	_panel.reset_size()
	_panel.scale = Vector2(k, k)
	_panel.position = Vector2(44.0 * k, (view.y - _panel.size.y * k) * 0.5)

func _process(delta: float) -> void:
	_time += delta
	if car != null and is_instance_valid(car) and car.speed_kmh > DRIVING_KMH:
		_driving += delta
	if _leaving < 0.0 and (_driving >= SHOW_DRIVING or _time >= SHOW_MAX):
		_leaving = FADE
		Settings.set_value("gameplay", "controls_hint_seen", true)
		Settings.save()
	if _leaving >= 0.0:
		_leaving -= delta
		modulate.a = clampf(_leaving / FADE, 0.0, 1.0)
		if _leaving < 0.0:
			queue_free()
