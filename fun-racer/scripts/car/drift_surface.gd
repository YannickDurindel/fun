class_name DriftSurface
extends RefCounted
## How loose a road feels to the arcade drift: 0 = dry tarmac, 1 = snow. The drift code scales
## its entry, angle, yaw response, speed kept and recovery by it; the friction itself is the
## Car's surface grip, which this does not replace. Kept apart so the road types are in one place.

## Per Car.surface_kind().
const LOOSENESS := {
	&"tarmac": 0.0,
	&"grass": 0.6,
	&"gravel": 0.7,
	&"red_gravel": 0.7,
	&"gravel_trap": 0.8,
	&"sand": 0.85,
	&"snow": 1.0,
}
## Share of the remaining looseness that standing water adds (wet tarmac: 0.4).
const WET_SHARE: float = 0.4

static func looseness(kind: StringName, wetness: float) -> float:
	var dry: float = LOOSENESS.get(kind, 0.0)
	return dry + (1.0 - dry) * WET_SHARE * clampf(wetness, 0.0, 1.0)
