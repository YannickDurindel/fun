extends TestCase
## The simulation autopilot's pace on the Red Bull Ring, from its plan (the driven flying lap
## is about 2 % over it: tools/lap_check.sh). The plan was 74.55 s after the balance retune and
## rolling resistance of commit 4f03283 had cost 1.7 s of it.

const SCENE := "res://scenes/race_red_bull_ring.tscn"

func test_sim_plan_keeps_its_pace() -> void:
	var env: CarEnvelope = await CarEnvelope.measure(self)
	CarEnvelope.adopt(env)
	Bootstrap.handling_override = Car.HANDLING_SIMULATION
	var scene := spawn(SCENE)
	var pilot := scene.get_node("Autodrive") as Autopilot
	await physics_frames(2)
	assert_true(pilot.prepare() and not pilot.envelope().provisional, "plans from the measured envelope")
	print("    Red Bull Ring, simulation: planned flying lap %.2f s" % pilot.predicted_lap_time)
	# Pole is 63.97 s: a plan under that would be a car faster than a real one.
	assert_between(pilot.predicted_lap_time, 64.0, 73.6, "planned flying lap (s)")
	Bootstrap.handling_override = &""
