shader_type spatial;
// Loose surface of rally and rally-raid stages (environment.json "surface"), laid over the
// generated road mesh. UV = (s along the lap in m, lateral m); UV2 = (racing line offset m,
// road half width m). Visual only: the car's grip does not change.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D aggregate : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.50, 0.40, 0.29);
uniform vec3 rut_color : source_color = vec3(0.37, 0.29, 0.21);
uniform vec3 loose_color : source_color = vec3(0.60, 0.51, 0.39);
uniform float roughness_value = 0.96;
uniform float track_length = 5000.0;

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float s = UV.x;
	float lat = UV.y;
	float hw = max(UV2.y, 2.0);
	float fine = texture(aggregate, world_xz / 2.3).r;
	float stones = texture(aggregate, world_xz / 0.9 + vec2(0.31, 0.17)).r;
	float patch_a = texture(aggregate, world_xz / 29.0).r;
	float patch_b = texture(aggregate, world_xz / 97.0 + vec2(0.6, 0.2)).r;
	float wander = (texture(aggregate, vec2(s / 160.0, 0.5)).r - 0.5) * 0.9;
	// Two wheel ruts either side of the line the cars take, with loose stuff swept between
	// them and banked at the edges.
	float off = abs(lat - UV2.x - wander);
	float rut = 1.0 - smoothstep(0.22, 0.62, abs(off - 0.85));
	float loose = smoothstep(hw - 1.6, hw - 0.2, abs(lat)) + (1.0 - smoothstep(0.1, 0.45, off)) * 0.7;
	vec3 col = base_color;
	col = mix(col, rut_color, rut * (0.55 + 0.6 * patch_a));
	col = mix(col, loose_color, clamp(loose, 0.0, 1.0) * 0.8);
	col *= 0.72 + 0.56 * fine;
	col *= 0.80 + 0.40 * patch_a;
	col *= 0.90 + 0.20 * patch_b;
	col = mix(col, col * 1.45, smoothstep(0.68, 0.85, stones) * (1.0 - rut));
	// Finish line, so the end of a stage can be seen.
	float sf = s > track_length * 0.5 ? s - track_length : s;
	if (track_length > 0.0 && abs(sf) < 0.6) {
		col = vec3(mod(floor(sf / 0.4) + floor(lat / 0.4), 2.0) * 0.8 + 0.05);
	}
	ALBEDO = col;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.2;
}
