shader_type spatial;
// Roofs of scenery.glb (material "building_roof"), without textures. UV is the plan position
// in metres from the building's anchor, the vertex colour the roof's tint. A slope shows rows
// of tiles that run along the eave, a flat roof its membrane sheets with stains and gravel.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

varying vec3 v_world;
varying vec3 v_normal;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c = COLOR.rgb;
	float px = length(fwidth(v_world));
	if (v_normal.y < 0.97) {
		vec2 out_dir = normalize(v_normal.xz + vec2(1e-5));
		float along = dot(v_world.xz, vec2(-out_dir.y, out_dir.x));
		float row = v_world.y / 0.22;
		vec2 tile = vec2(along / 0.28 + 0.5 * mod(floor(row), 2.0), row);
		float fade = 1.0 - smoothstep(0.10, 0.28, px);
		float lap = smoothstep(0.0, 0.35, fract(tile.y));
		c *= mix(0.86, (0.68 + 0.32 * lap) * (0.84 + 0.30 * hash(floor(tile))), fade);
		c *= 0.88 + 0.24 * noise(v_world.xz * 0.7);
	} else {
		vec2 sheet = abs(fract(UV / vec2(4.0, 6.0)) - 0.5);
		float seam = 1.0 - smoothstep(0.47, 0.5, max(sheet.x, sheet.y));
		float fade = 1.0 - smoothstep(0.15, 0.6, px);
		c *= mix(1.0, 0.85 + 0.15 * seam, fade);
		c *= 0.80 + 0.28 * noise(UV * 0.35) + 0.12 * noise(UV * 2.3) * fade;
	}
	ALBEDO = c;
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
}
