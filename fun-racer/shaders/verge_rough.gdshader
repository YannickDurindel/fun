shader_type spatial;
// Verges of gravel rally stages (environment.json "roadside": "stage"): wild ground in place
// of the mown lawn of road_grass.gdshader - tufty grass, dry patches, bare earth and stones.
// UV = (s along the lap in m, lateral m).
render_mode cull_back, diffuse_burley;

uniform sampler2D mottle : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 grass_color : source_color = vec3(0.26, 0.30, 0.12);
uniform vec3 dry_color : source_color = vec3(0.45, 0.39, 0.20);
uniform vec3 earth_color : source_color = vec3(0.40, 0.30, 0.20);

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float fine = texture(mottle, world_xz / 1.6).r;
	float grain = texture(mottle, world_xz / 0.45 + vec2(0.7, 0.3)).r;
	float mid = texture(mottle, world_xz / 7.0 + vec2(0.21, 0.83)).r;
	float coarse = texture(mottle, world_xz / 38.0 + vec2(0.13, 0.57)).r;
	vec3 col = mix(grass_color, dry_color, smoothstep(0.38, 0.68, coarse + (mid - 0.5) * 0.5));
	col *= 0.55 + 0.9 * fine;
	float bare = smoothstep(0.50, 0.64, mid + (fine - 0.5) * 0.45);
	col = mix(col, earth_color * (0.65 + 0.7 * grain), bare);
	col = mix(col, earth_color * 1.7, smoothstep(0.72, 0.86, grain) * bare);
	ALBEDO = col;
	ROUGHNESS = 0.97;
	SPECULAR = 0.15;
}
