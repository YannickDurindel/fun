# Realism and playability plan (2026-12-12)

Goal: real car physics, realistic on track, easy to play.
Decision: the **simulation** handling becomes the default, with beginner assists on. Arcade stays
selectable.

Baseline: sim bench 30 PASS / 13 WARN / 1 FAIL; autopilot flying lap of the Red Bull Ring
1:13.8 sim, 1:16.7 arcade (real pole 1:04.0).

## Level 0: broken (fix first)

- Rolling respawn leaves the sim car's wheels stopped, in 1st gear.
- The sim gearbox refuses upshifts when the engine is over-revved.
- Full analog steering (stick, phone) switches the aids off and throws the car away.
- A gamepad stick at full travel is treated as a keyboard key.
- Records and ghosts mix arcade and simulation laps and assisted and unassisted laps.
- Short standing laps can become the best lap; race total drops time.
- The kart does 0-100 km/h in 10.8 s.
- A car on its side or wedged is never recovered.
- Brake assist with ABS off locks the wheels.

## Level 1: easy to play

- Assist presets (Beginner / Intermediate / Expert), first-run choice, race-options row.
- Driving line with brake cue.
- Light steering assist for beginners and phones (off by default above Beginner).
- Gamepad rumble; gamepad camera button; pause on disconnect or focus loss.
- First-race controls overlay; brake-assist lamp; keyboard pedal and countersteer ramps.

## Level 2: real physics

- Constant 4.3 deg understeer.
- Centre of mass per car from its spec (height and front weight are ignored today).
- AWD for rally cars, FWD for touring cars (everything is rear-wheel drive today).
- Stability help uses the rear tyre's peak; rolling resistance; air damping; ERS kept on respawn.
- Braking slightly too strong, top speed slightly high.

## Level 3: realism on track

- Track limits with lap invalidation.
- Banking at Zandvoort and Jeddah; Spa's Raidillon gradient.
- Finishing order on the results screen; five-light start.
- Bots on rails: traffic, slipstream; simulation bots use DRS.

## Level 4: later (needs map imagery, new data or a design decision)

- DRS zones; pit lane, limiter and pit stops.
- Hand-made trackside for 9 circuits; measured road widths; real sectors and start lines.
- Weather, damage, race weekend, championship, full car-to-car contact.

## Status (2026-12-12)

Levels 0-3 are implemented, with these results and gaps:

- Sim bench 36 PASS / 7 WARN / 1 FAIL (was 30 / 13 / 1). Understeer +1.2 to +1.9 deg on the F1 car.
- Autopilot flying lap, Red Bull Ring, simulation: 1:15.9 (was 1:13.8). Not investigated.
- Jeddah, simulation: the autopilot finishes both laps but runs 0.77 m off the road at s=1164 m.
- Braking still slightly strong (313-81 km/h in 93 m, target 103-125): `test_sim_brakes` and the
  bench target disagree.
- Spa's gradient was left alone: the LiDAR survey agrees with the built 15.5 %.
- Bots: the new "pass on the roomier side" and distant-bot traffic logic were dropped, because
  they made bots ram a parked player.
- The F1 balance tuning is in `f1.tres`; other cars on the default values keep about 4.5 deg.
- Not checked by eye or hand: banked corners, start lights, finishing-order panel, rumble, the
  driving line on integrated graphics. The full test suite was not run.
