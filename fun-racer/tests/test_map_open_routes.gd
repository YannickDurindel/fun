extends TestCase
## The three maps (TrackMap, loading screen, minimap) on a point-to-point route: the road is not
## joined end to start, reaches the last point, and has its start and finish marks.

const LOADING_SCENE := "res://scenes/ui/loading.tscn"
const Loading := preload("res://scripts/ui/loading.gd")
## An open route whose point count no map's decimation stride divides.
const ROUTE := "ecce_homo"
const CIRCUIT := "red_bull_ring"

## Longest single segment of a drawn line, as a share of the line's larger side: a straight
## join from the end of a route back to its start stands out.
func _longest(line: PackedVector2Array) -> float:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var longest := 0.0
	for i in line.size():
		lo = lo.min(line[i])
		hi = hi.max(line[i])
		if i > 0:
			longest = maxf(longest, line[i - 1].distance_to(line[i]))
	return longest / maxf(hi.x - lo.x, hi.y - lo.y)

func test_track_map_leaves_a_route_open() -> void:
	var map := TrackMap.new()
	map.size = Vector2(500, 400)
	add_child(map)
	map.set_track(TrackCatalog.find(ROUTE))
	var data := map.data
	assert_true(not data.closed, "fixture is an open route")
	var strokes := map.sector_strokes()
	assert_true(strokes.size() == 3, "three sectors (%d)" % strokes.size())
	var drawn := PackedVector2Array()
	for stroke in strokes:
		drawn.append_array(stroke)
	for line: PackedVector2Array in [map.outline(), drawn]:
		assert_between(_longest(line), 0.0, 0.06, "no join across the map")
		assert_between(line[0].distance_to(map.map_position(0.0)), 0.0, 0.01, "starts at the route's start")
		assert_between(line[line.size() - 1].distance_to(map.map_position(data.length)), 0.0, 0.01, "reaches the route's end")
	var marks := TrackMap.mark_distances(data)
	assert_true(marks.size() == 2, "start and finish marks")
	assert_between(marks[0], data.start_s - 0.01, data.start_s + 0.01, "start mark")
	assert_between(marks[1], data.finish_s - 0.01, data.finish_s + 0.01, "finish mark")
	# A circuit still closes, with its one line.
	map.set_track(TrackCatalog.find(CIRCUIT))
	var lap := map.outline()
	assert_true(lap[0] == lap[lap.size() - 1], "circuit outline is closed")
	assert_true(TrackMap.mark_distances(map.data).size() == 1, "one start/finish line")
	map.queue_free()

func test_loading_map_leaves_a_route_open() -> void:
	var scr := spawn(LOADING_SCENE) as Loading
	var info := TrackCatalog.find(ROUTE)
	var data := TrackMap.load_data(info)
	var area := Vector2(850, 750)
	# Twice: the second setup reads the cache, which must keep the route open.
	for pass_nr in 2:
		scr.setup(info, 0)
		var strokes := scr.map_strokes(area, 1.0)
		var road: PackedVector2Array = strokes["road"]
		var lit: PackedVector2Array = strokes["lit"]
		var marks: Array[Transform2D] = strokes["marks"]
		assert_between(_longest(road), 0.0, 0.06, "road: no join across the map")
		assert_between(_longest(lit), 0.0, 0.06, "lit line: no join across the map")
		var end := data.points[data.points.size() - 1]
		var k := road[0].distance_to(road[road.size() - 1]) / Vector2(end.x - data.points[0].x, end.z - data.points[0].z).length()
		assert_true(k > 0.01, "road reaches the route's end, away from its start")
		assert_true(marks.size() == 2, "start and finish marks")
		assert_between(lit[0].distance_to(marks[0].origin), 0.0, 0.01, "lit line starts on the start line")
		assert_between(lit[lit.size() - 1].distance_to(marks[1].origin), 0.0, 0.01, "full progress is the finish line")
		assert_between(marks[1].origin.distance_to(road[road.size() - 1]) / k, 200.0, 300.0, "finish mark sits at finish_s, short of the end (m, chord)")
	assert_true((scr.map_strokes(area, 0.0)["lit"] as PackedVector2Array).is_empty(), "nothing lit before loading")
	scr.setup(TrackCatalog.find(CIRCUIT), 0)
	var lap: Dictionary = scr.map_strokes(area, 1.0)
	var ring: PackedVector2Array = lap["road"]
	var done: PackedVector2Array = lap["lit"]
	assert_true(ring[0] == ring[ring.size() - 1], "circuit outline is closed")
	assert_between(done[done.size() - 1].distance_to(ring[0]), 0.0, 0.01, "full progress closes the lap")
	assert_between(done.size(), ring.size() - 1, ring.size() + 1, "the whole lap is lit")
	scr.queue_free()

func test_minimap_leaves_a_route_open() -> void:
	var map := Minimap.new()
	add_child(map)
	var data := TrackMap.load_data(TrackCatalog.find(ROUTE))
	map._set_track(data)
	var line := map.outline()
	assert_between(_longest(line), 0.0, 0.06, "no join across the map")
	assert_between(line[line.size() - 1].distance_to(map.to_map(data.points[data.points.size() - 1])), 0.0, 0.01, "reaches the route's end")
	var lap := TrackMap.load_data(TrackCatalog.find(CIRCUIT))
	map._set_track(lap)
	line = map.outline()
	assert_true(line[0] == line[line.size() - 1], "circuit outline is closed")
	map.queue_free()
