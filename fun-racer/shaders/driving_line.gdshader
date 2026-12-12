// The driving line (scripts/race/driving_line.gd). UV = (across, distance round the lap),
// UV2 = (planned speed in m/s, braking zone). Only the stretch ahead of the car is drawn.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float car_s = 0.0;
uniform float car_speed = 0.0;
uniform float lap_length = 0.0; // 0 = a point-to-point route
uniform bool full = true;       // false: braking zones only

const float AHEAD = 220.0;      // m drawn ahead of the car
const float DASH = 4.0;         // m from one dash to the next

void fragment() {
	float d = UV.y - car_s;
	if (lap_length > 0.0) {
		d = mod(d, lap_length);
	}
	if (d < 3.0 || d > AHEAD || (!full && UV2.y < 0.5) || fract(UV.y / DASH) > 0.65) {
		discard;
	}
	float excess = car_speed - UV2.x;
	vec3 col = mix(vec3(0.05, 0.85, 0.2), vec3(1.0, 0.75, 0.0), smoothstep(0.0, 3.0, excess));
	col = mix(col, vec3(1.0, 0.08, 0.04), smoothstep(6.0, 11.0, excess));
	ALBEDO = col;
	ALPHA = 0.75 * smoothstep(3.0, 12.0, d) * (1.0 - smoothstep(AHEAD * 0.7, AHEAD, d));
}
