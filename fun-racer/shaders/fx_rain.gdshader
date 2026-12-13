shader_type spatial;
// Rain streaks for a MultiMesh of unit quads (scripts/fx/rain.gd). Each instance origin is a
// seed point in the box; the drop falls from there, wrapped into the box round `center`.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

uniform vec3 box = vec3(36.0, 18.0, 36.0);
uniform vec3 center;
uniform vec3 view_velocity;   // of the camera, m/s
uniform float fall_speed = 14.0;
uniform vec3 drop_color : source_color = vec3(0.78, 0.82, 0.88);
uniform float opacity = 0.32;

varying float v_dist;

void vertex() {
	vec3 fall = vec3(0.0, -fall_speed, 0.0);
	vec3 p = MODEL_MATRIX[3].xyz + fall * TIME;
	p = mod(p - center + box * 0.5, box) - box * 0.5 + center;
	// The streak lies along the drop's motion as the camera sees it.
	vec3 rel = fall - view_velocity;
	float speed = length(rel);
	vec3 along = rel / speed;
	vec3 side = normalize(cross(along, CAMERA_POSITION_WORLD - p));
	float len = clamp(speed * 0.02, 0.3, 1.4);
	vec3 world = p + side * VERTEX.x * 0.014 + along * VERTEX.y * len;
	v_dist = distance(world, CAMERA_POSITION_WORLD);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	ALBEDO = drop_color;
	// Soft ends, and nothing right against the lens.
	ALPHA = opacity * (1.0 - abs(UV.y - 0.5) * 2.0) * smoothstep(1.0, 3.0, v_dist);
}
