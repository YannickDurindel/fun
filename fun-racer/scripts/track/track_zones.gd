class_name TrackZones
extends RefCounted
## Optional per-track zones, assets/tracks/<id>/zones.json, kept apart from track.json so the
## track pipeline can rebuild it. Distances are metres along the lap (TrackData s).
##
##   {"drs": [{"detect_s": 0, "start_s": 0, "end_s": 0}],
##    "pit": {"entry_s": 0, "exit_s": 0, "box_s": 0, "side": "right", "limit_kmh": 80}}

const FILE := "zones.json"

## The parsed file, or {} when the track has none.
static func load_for(track: Track) -> Dictionary:
	if track == null:
		return {}
	return load_file(track.file_path(FILE))

static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("TrackZones: %s is not a JSON object" % path)
		return {}
	return parsed

## True when s lies in [from, to] going forwards, across the finish line too.
static func contains(s: float, from: float, to: float, length: float) -> bool:
	if length <= 0.0:
		return false
	return fposmod(s - from, length) <= fposmod(to - from, length)
