// Туман и свет поверх живописи — порт render() концепта:
// 1) туман: широкие прозрачные мазки brush() по ветру (длина 140–360, ширина 20–50, α .035–.075 × fogA);
// 2) вне круга темнеет по времени суток (градиент 110 → 230, α pal.dark);
// 3) пелена у искателя: за кругом saturate .72, contrast .88, brightness .8 и туман .06 (край 130 → 185);
// 4) свечение фонаря 'lighter': 170 с α .32·boost и ядро 22. Радиусы — доли R (в концепте R = 150).
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 map_size = vec2(648.0, 648.0);
uniform float pad = 0.0;      // слой шире карты на pad с каждой стороны: туман и тьма продолжаются за краем
uniform float unit = 1.35;
uniform vec2 center_px = vec2(0.0);
uniform vec2 lantern_px = vec2(0.0);
uniform float ring_r = 189.0;
uniform float lantern = 1.0;
uniform float veil = 1.0;
uniform float dark = 0.0;
uniform vec3 shade = vec3(0.055, 0.063, 0.043);
uniform vec3 fog_col = vec3(0.663, 0.706, 0.678);
uniform float fog_a = 1.0;
uniform vec3 light_col = vec3(0.851, 0.604, 0.271);
uniform float wind = 0.39;
uniform float seed = 0.0;
uniform vec2 zone_c = vec2(0.0);
uniform float zone_r = 99999.0;   // зона — круг (M3)

float ih(vec2 p, float k) { return fract(sin(dot(p, vec2(127.1, 311.7)) + k * 74.7 + seed * 5.3) * 43758.5453); }

// туманные мазки: решётка 150×60 в осях ветра, в ячейке по мазку (~ плотность «стелющегося» тумана концепта)
float fog(vec2 u) {
	vec2 dir = vec2(cos(wind), sin(wind)), nrm = vec2(-dir.y, dir.x);
	vec2 w = vec2(dot(u, dir) - TIME * 4.0, dot(u, nrm));
	vec2 cs = vec2(150.0, 60.0);
	vec2 cell = floor(w / cs);
	float acc = 0.0;
	for (int j = -1; j <= 1; j++) for (int i = -2; i <= 2; i++) {
		vec2 ci = cell + vec2(float(i), float(j));
		if (ih(ci, 1.0) > 0.55) continue;
		vec2 c = (ci + vec2(ih(ci, 2.0), ih(ci, 3.0))) * cs;
		float len = 140.0 + ih(ci, 4.0) * 220.0, wid = 20.0 + ih(ci, 5.0) * 30.0;
		float ang = (ih(ci, 6.0) - 0.5) * 0.15;
		vec2 d2 = vec2(cos(ang), sin(ang)), n2 = vec2(-d2.y, d2.x);
		vec2 q = w - c;
		float al = dot(q, d2), ac = dot(q, n2);
		float bend = (ih(ci, 7.0) - 0.5) * 0.5;
		float t = clamp(al / len * 2.0, -1.0, 1.0);
		ac -= bend * len * (1.0 - t * t) * 0.5;
		if (abs(ac) > wid * 0.5) continue;
		float n = 9.0, line = floor((ac / wid + 0.5) * n);
		float lf = 0.7 + ih(ci, 20.0 + line) * 0.3, sh = (ih(ci, 40.0 + line) - 0.5) * 0.15;
		float e = abs(al / len - sh) / (0.5 * lf);
		if (e > 1.0) continue;
		// линии шириной wid/n·1.7 перекрываются — α в стыках ~ вдвое
		float a = (0.035 + ih(ci, 8.0) * 0.04) * (0.45 + ih(ci, 60.0 + line) * 0.55) * 1.7;
		acc += a * (1.0 - smoothstep(0.85, 1.0, e));
	}
	return acc * fog_a;
}

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec2 mp = UV * (map_size + 2.0 * pad) - pad;
	float R = ring_r;

	c = mix(c, fog_col, clamp(fog(mp / unit), 0.0, 1.0));

	float d = distance(mp, center_px);
	c = mix(c, shade, dark * smoothstep(R * (lantern > 0.5 ? 0.733 : 0.95), R * 1.533, d));
	if (lantern < 0.5) {     // прятун: глаза привыкли к темноте — свой круг чутья светлее и чётче, а не «за краем карты»
		float k = 1.0 - smoothstep(R * 0.7, R * 1.15, d);
		c = mix(c, c * 1.28 + vec3(0.03, 0.035, 0.045), k * (0.5 + 0.5 * dark));
	}

	if (veil > 0.5) {
		float g = dot(c, vec3(0.2126, 0.7152, 0.0722));
		vec3 v = mix(vec3(g), c, 0.72);
		v = (v - 0.5) * 0.88 + 0.5;
		v *= 0.8;
		v = mix(v, fog_col, 0.06);
		c = mix(v, c, 1.0 - smoothstep(R * 0.867, R * 1.233, d));
	}

	if (lantern > 0.5) {
		float boost = 1.0 + dark * 0.8;
		float dl = distance(mp, lantern_px);
		c += light_col * 0.32 * boost * max(0.0, 1.0 - dl / (R * 1.133));
		c += vec3(1.0, 0.902, 0.627) * 0.95 * max(0.0, 1.0 - dl / (22.0 * unit));
	}

	// вне зоны — густой ржавый туман, плавная граница
	float out_z = smoothstep(zone_r - 6.0 * unit, zone_r + 10.0 * unit, distance(mp, zone_c));
	c = mix(c, mix(fog_col, vec3(0.32, 0.12, 0.08), 0.45), 0.42 * out_z);
	COLOR = vec4(min(c, vec3(1.0)), 1.0);
}
