shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Procedural wood: flat-sawn grain lines running along the board X axis, evaluated in model
// space so walls and board share one continuous grain. All wood types are parameter sets.

uniform vec4 color_light : source_color = vec4(0.74, 0.55, 0.34, 1.0);
uniform vec4 color_dark : source_color = vec4(0.46, 0.29, 0.15, 1.0);
uniform float ring_scale = 9.0;
uniform float ring_distortion = 0.9;
uniform float grain_stretch = 0.12;
uniform float fine_grain = 0.45;
uniform float pore_strength = 0.25;
uniform float base_roughness = 0.58;
uniform float roughness_variation = 0.18;
uniform float clearcoat_amount = 0.0;
uniform float clearcoat_roughness = 0.15;
uniform vec3 seed_offset = vec3(0.0);

varying vec3 mp;

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x),
			mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x),
			mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return s;
}

void vertex() {
	mp = VERTEX + seed_offset;
}

void fragment() {
	vec3 q = mp;
	float warp = fbm(vec3(q.x * grain_stretch * 3.0, q.y * 2.0, q.z * 2.0));
	float d = q.z * ring_scale + q.y * ring_scale * 0.7 + warp * ring_distortion * 6.0 + sin(q.x * 0.7) * 0.6;
	float ring = fract(d);
	float t = smoothstep(0.0, 0.85, ring) * (1.0 - smoothstep(0.85, 1.0, ring));
	float streak = fbm(vec3(q.x * grain_stretch * 25.0, q.y * 60.0, q.z * 60.0));
	float pores = step(0.82, vnoise(vec3(q.x * 40.0, q.y * 160.0, q.z * 160.0)));
	float shade = clamp(t * 0.75 + (streak - 0.5) * fine_grain, 0.0, 1.0);
	vec3 col = mix(color_light.rgb, color_dark.rgb, shade);
	col *= 1.0 - pores * pore_strength;
	ALBEDO = col;
	ROUGHNESS = clamp(base_roughness + (streak - 0.5) * roughness_variation * 2.0 + pores * 0.1, 0.05, 1.0);
	SPECULAR = 0.45;
	CLEARCOAT = clearcoat_amount;
	CLEARCOAT_ROUGHNESS = clearcoat_roughness;
}
