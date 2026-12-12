extends Control
## The first-run question over the race options: how much help? BEGINNER / INTERMEDIATE /
## EXPERT, applied through Settings.apply_assist_preset(). Esc / B keeps the current settings.
## Either way it is not asked again (gameplay/assists_chosen).

signal closed

const CHOICES: Array = [
	["beginner", "BEGINNER", "The car brakes for you, a full racing line, light steering help, every driving aid on."],
	["intermediate", "INTERMEDIATE", "You do the braking. The line shows the braking points; driving aids stay on."],
	["expert", "EXPERT", "No line, no assists, no driving aids, manual gearbox."],
]

var buttons: Array[Button] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.03, 0.97)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 1100
	box.add_theme_constant_override(&"separation", 14)
	center.add_child(box)
	var title := Label.new()
	title.text = "HOW MUCH HELP DO YOU WANT?"
	title.theme_type_variation = &"HeaderLabel"
	title.add_theme_font_size_override(&"font_size", 54)
	box.add_child(title)
	for c: Array in CHOICES:
		var b := Button.new()
		b.text = c[1]
		b.custom_minimum_size = Vector2(0, 76)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override(&"font_size", 40)
		b.pressed.connect(choose.bind(c[0]))
		box.add_child(b)
		buttons.append(b)
		var text := Label.new()
		text.text = c[2]
		text.theme_type_variation = &"DimLabel"
		text.add_theme_font_size_override(&"font_size", 26)
		box.add_child(text)
	var hint := Label.new()
	hint.text = "You can change this any time in race options or in Options."
	hint.theme_type_variation = &"DimLabel"
	hint.add_theme_font_size_override(&"font_size", 22)
	box.add_child(hint)
	for i in buttons.size():
		var b := buttons[i]
		b.focus_neighbor_top = b.get_path_to(buttons[maxi(i - 1, 0)])
		b.focus_neighbor_bottom = b.get_path_to(buttons[mini(i + 1, buttons.size() - 1)])
		b.focus_neighbor_left = NodePath(".")
		b.focus_neighbor_right = NodePath(".")
		b.focus_previous = b.focus_neighbor_top
		b.focus_next = b.focus_neighbor_bottom
	grab_first.call_deferred()

func grab_first() -> void:
	if is_inside_tree() and not buttons.is_empty():
		buttons[0].grab_focus()

## Applies `level` ("" = keep what is set) and closes.
func choose(level: String) -> void:
	Settings.apply_assist_preset(level)
	Settings.set_value("gameplay", "assists_chosen", true)
	Settings.save()
	closed.emit()
	queue_free()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		choose("")
