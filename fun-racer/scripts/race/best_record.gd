extends RefCounted
## What a saved best is filed under and which driving assists it was set with. Use:
##   const BestRecord := preload("res://scripts/race/best_record.gd")
##
## Records and ghosts are kept per handling model. Arcade keeps the plain file names, so files
## saved before the split count as arcade; simulation adds ".sim" (best_<id>.sim.json,
## ghosts/<id>.sim.ghost). Wet races add ".wet" before that (see Weather).

## Driving assists as a bit mask. [bit, gameplay setting, label, simulation handling only].
## The bits are stored in the record files: add new assists with new bits, never renumber.
const ASSISTS: Array = [
	[1, "auto_brake", "AUTO BRAKE", false],
	[2, "aid_traction_control", "TC", true],
	[4, "aid_abs", "ABS", true],
	[8, "aid_auto_gearbox", "AUTO GEARS", true],
	[16, "aid_steering_help", "STEERING HELP", true],
	[32, "aid_stability", "STABILITY", true],
	[64, "steering_assist", "STEER ASSIST", false],
]
## A record saved without the mask (an old file).
const UNKNOWN_ASSISTS: int = -1

const WET := ".wet"
## WET while a wet race is on (set by Weather): its laps and ghosts never mix with dry ones.
static var condition: String = ""

## The handling model a race started now would use (as Car._ready decides it).
static func current_handling() -> StringName:
	if Bootstrap.handling_override != &"":
		return Bootstrap.handling_override
	return StringName(Settings.get_value("gameplay", "handling"))

## File name suffix of a handling model ("" = current_handling()).
static func suffix(handling: StringName = &"") -> String:
	var h := handling if handling != &"" else current_handling()
	return condition + (".sim" if h == Car.HANDLING_SIMULATION else "")

## "ARCADE" / "SIMULATION".
static func handling_label(handling: StringName) -> String:
	return "SIMULATION" if handling == Car.HANDLING_SIMULATION else "ARCADE"

static func path(id: String, handling: StringName = &"", dir: String = "user://") -> String:
	return dir.path_join("best_%s%s.json" % [id, suffix(handling)])

## The assists switched on right now for a car of this handling model.
static func active_assists(handling: StringName) -> int:
	var mask := 0
	for a: Array in ASSISTS:
		if a[3] and handling != Car.HANDLING_SIMULATION:
			continue
		if int(Settings.get_value("gameplay", a[1])) > 0:
			mask |= int(a[0])
	return mask

## "NONE", "AUTO BRAKE, ABS", or "-" when unknown.
static func assists_text(mask: int) -> String:
	if mask < 0:
		return "-"
	var names: PackedStringArray = []
	for a: Array in ASSISTS:
		if mask & int(a[0]):
			names.append(a[2])
	return "NONE" if names.is_empty() else ", ".join(names)
