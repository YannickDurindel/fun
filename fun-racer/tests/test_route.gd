extends TestCase
## Point-to-point routes (track.json "closed": false), on the Shelsley Walsh hill climb.

const TRACK := "res://assets/tracks/shelsley_walsh/track.json"

func test_ends_are_not_joined() -> void:
	var d := TrackData.load_track(TRACK)
	assert_true(not d.closed and d.finish_s > d.start_s and d.finish_s < d.length, "an open route with its two lines")
	assert_true(d.wrap_s(-10.0) == 0.0 and d.wrap_s(d.length + 10.0) == d.length, "s is clamped, not wrapped")
	assert_true(d.delta_s(d.length - 1.0, 1.0) < 0.0, "the end is not next to the start")
	var last := d.points[d.points.size() - 1]
	assert_true(d.position_at(d.length).distance_to(last) < 0.01, "the last point is the end of the road")
	assert_true(d.closest_s(last) > d.length - 5.0 and d.closest_s(d.points[0]) < 5.0, "closest_s at both ends")
