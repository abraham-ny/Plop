shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_lambert, specular_schlick_ggx;
// Glass marble: screen-space refraction (with optional dispersion), fresnel, internal patterns.
// pattern_mode: 0 clear, 1 swirl, 2 galaxy, 3 iridescent, 4 chrome, 5 crystal

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform int pattern_mode = 0;
uniform vec4 base_color : source_color = vec4(0.56, 0.82, 0.65, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.2, 0.5, 0.9, 1.0);
uniform float pattern_scale = 2.0;
uniform float pattern_rotation = 0.0;
uniform float transparency = 0.9;
uniform float roughness = 0.03;
uniform float glow = 0.0;
uniform float refraction = 0.07;
uniform float dispersion = 0.0;
uniform float fresnel_power = 3.0;
uniform float tint_strength = 0.7;

varying vec3 opos;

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
	opos = VERTEX;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	float fres = pow(1.0 - ndv, fresnel_power);

	float c = cos(pattern_rotation);
	float s = sin(pattern_rotation);
	vec3 p = vec3(c * opos.x - s * opos.z, opos.y, s * opos.x + c * opos.z) * pattern_scale * 6.0;

	float inner_amt = 0.0;
	vec3 inner = base_color.rgb;
	vec3 star = vec3(0.0);
	float metal = 0.0;
	float disp = dispersion;
	float rough = roughness;

	if (pattern_mode == 0) { // clear / tinted glass: a faint body colour so the tint survives any backdrop
		inner_amt = 0.28 * tint_strength;
	} else if (pattern_mode == 1) { // swirl
		float ang = p.y * 0.55;
		vec3 q = vec3(cos(ang) * p.x - sin(ang) * p.z, p.y, sin(ang) * p.x + cos(ang) * p.z);
		float bands = sin(q.x * 0.9 + fbm(q * 0.35) * 5.0);
		inner_amt = smoothstep(-0.15, 0.35, bands) * 0.92;
		inner = mix(base_color.rgb, secondary_color.rgb, smoothstep(-0.6, 0.6, sin(q.z * 0.7 + fbm(q * 0.5) * 4.0)));
	} else if (pattern_mode == 2) { // galaxy
		float neb = fbm(p * 0.22);
		float neb2 = fbm(p * 0.5 + 7.3);
		inner_amt = 0.9;
		inner = mix(base_color.rgb * 0.25, secondary_color.rgb, smoothstep(0.35, 0.8, neb)) + vec3(0.6, 0.3, 0.7) * smoothstep(0.55, 0.9, neb2) * 0.35;
		float st = step(0.975, hash31(floor(p * 1.6)));
		star = vec3(st) * 1.5;
	} else if (pattern_mode == 3) { // iridescent
		float k = fres * 1.6 + fbm(p * 0.2) * 0.8;
		inner = 0.5 + 0.5 * cos(6.2831 * (k + vec3(0.0, 0.33, 0.67)));
		inner_amt = 0.55;
	} else if (pattern_mode == 4) { // chrome
		metal = 1.0;
		inner_amt = 1.0;
		rough = max(roughness, 0.02);
	} else if (pattern_mode == 5) { // crystal
		disp = max(dispersion, 0.35);
		inner_amt = smoothstep(0.7, 1.0, fbm(p * 0.8)) * 0.35;
	}

	// Screen-space refraction with optional chromatic dispersion
	vec2 off = n.xy * refraction * (0.4 + 0.6 * (1.0 - ndv));
	vec3 refr;
	refr.r = textureLod(screen_tex, SCREEN_UV + off * (1.0 - disp), 0.0).r;
	refr.g = textureLod(screen_tex, SCREEN_UV + off, 0.0).g;
	refr.b = textureLod(screen_tex, SCREEN_UV + off * (1.0 + disp), 0.0).b;
	vec3 tint = mix(vec3(1.0), base_color.rgb, tint_strength);
	refr *= tint;

	float body = clamp(inner_amt * (1.0 - 0.5 * transparency), 0.0, 1.0);
	ALBEDO = inner * body;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = 0.9;
	EMISSION = refr * (1.0 - body) * (1.0 - 0.55 * fres) * (1.0 - metal) + inner * glow * (0.4 + fres) + star;
	ALPHA = 1.0;
}
