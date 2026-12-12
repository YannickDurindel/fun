extends TestCase
## The autopilot on a point-to-point route: nothing joins the two ends, so neither its line nor
## its speed profile may run from the finish back to the start.

const RACE := "res://scenes/race.tscn"
const ID := "shelsley_walsh"   # the shortest open route (1.3 km)

func test_open_route_does_not_wrap() -> void:
	var scene := (load(RACE) as PackedScene).instantiate()
	scene.set(&"track_id", ID)
	add_child(scene)
	await physics_frames(2)
	var data := (scene.get_node("Track") as Track).data
	var pilot := scene.get_node("Autodrive") as Autopilot
	assert_true(not data.closed, "%s is a point-to-point route" % ID)
	assert_true(pilot.prepare(), "the autopilot plans the route")
	# At the very end the line still points along the road, not back at the start.
	for s: float in [data.length - data.step * 0.5, data.length, data.length + 50.0]:
		var ahead := pilot.line_direction_at(s).dot(data.sample(s).basis * Vector3.FORWARD)
		assert_true(ahead > 0.9, "line direction at s=%.0f points along the road (dot %.2f)" % [s, ahead])
		var rate := pilot.line_s_rate_at(s)
		assert_between(rate, 0.8, 1.25, "centreline metres per line metre at s=%.0f" % s)
	# The plan pulls up before the end of the road and is at speed well before that.
	assert_true(pilot.target_speed_at(data.length) < 0.1, "stopped at the end of the road (%.1f m/s)" % pilot.target_speed_at(data.length))
	assert_true(pilot.target_speed_at(data.finish_s - 50.0) > 15.0, "still at speed towards the finish (%.1f m/s)" % pilot.target_speed_at(data.finish_s - 50.0))
	assert_true(pilot.predicted_lap_time > 10.0 and pilot.predicted_lap_time < 200.0, "planned time %.1f s" % pilot.predicted_lap_time)
	# No line curvature invented by joining the two ends.
	assert_true(absf(pilot.line_curvature_at(data.length)) < 0.05, "curvature at the end %.3f" % pilot.line_curvature_at(data.length))
	assert_true(absf(pilot.line_curvature_at(0.0)) < 0.05, "curvature at the start %.3f" % pilot.line_curvature_at(0.0))
