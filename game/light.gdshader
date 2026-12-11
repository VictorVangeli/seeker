// Свет и туман поверх карты — порт render() из concept/genart/topdown.html, те же формулы:
// туман-лессировки по ветру → затемнение вне круга (pal.dark) → пелена за кругом у искателя (veil)
// → свечение фонаря → бурый налёт вне зоны. Радиусы заданы долями круга R (в концепте R = 150).
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 map_size = vec2(648.0, 648.0);
uniform float unit = 1.35;                  // px карты на единицу концепта (клетка 40)
uniform vec2 center_px = vec2(0.0);         // центр круга: искатель или прятун
uniform vec2 lantern_px = vec2(0.0);        // фонарь в руке
uniform float ring_r = 189.0;               // R
uniform float lantern = 1.0;                // 1 — у зрителя фонарь (искатель)
uniform float veil = 1.0;                   // пелена за кругом (вид искателя)
uniform float dark = 0.3;                   // сумерки .3, день 0, ночь .74
uniform vec3 shade = vec3(0.055, 0.063, 0.043);
uniform vec3 fog_col = vec3(0.475, 0.506, 0.478);
uniform float fog_a = 0.85;
uniform vec3 light_col = vec3(0.851, 0.604, 0.271);
uniform float wind = 0.39;                  // угол ветра × .25, как в концепте
uniform float seed = 0.0;
uniform vec4 zone_px = vec4(0.0, 0.0, 9999.0, 9999.0);

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.13) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), u.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec2 mp = UV * map_size;
	vec2 u = mp / unit;                                  // координаты концепта
	float R = ring_r;

	// туман: широкие прозрачные мазки 140–360 × 20–50 по ветру, медленно плывут
	vec2 q = mat2(vec2(cos(wind), -sin(wind)), vec2(sin(wind), cos(wind))) * u;
	q.x += TIME * 4.0;
	float f = smoothstep(0.52, 0.9, vnoise(q / vec2(220.0, 32.0)));
	f += smoothstep(0.6, 0.95, vnoise(q / vec2(140.0, 22.0) + 31.0)) * 0.7;
	c = mix(c, fog_col, clamp(f, 0.0, 1.0) * 0.11 * fog_a);

	// вне круга темнеет по времени суток: градиент 110 → 230
	float d = distance(mp, center_px);
	c = mix(c, shade, dark * smoothstep(R * 0.733, R * 1.533, d));

	// пелена: за кругом обесцвечено, мягче контраст, темнее, плюс туман .06; край 130 → 185
	if (veil > 0.5) {
		float g = dot(c, vec3(0.2126, 0.7152, 0.0722));
		vec3 v = mix(vec3(g), c, 0.72);
		v = (v - 0.5) * 0.88 + 0.5;
		v *= 0.8;
		v = mix(v, fog_col, 0.06);
		c = mix(v, c, 1.0 - smoothstep(R * 0.867, R * 1.233, d));
	}

	// фонарь: широкое тёплое свечение 170 и яркое ядро 22
	if (lantern > 0.5) {
		float boost = 1.0 + dark * 0.8;
		float dl = distance(mp, lantern_px);
		c = mix(c, light_col, 0.32 * boost * max(0.0, 1.0 - dl / (R * 1.133)));
		c = mix(c, vec3(1.0, 0.9, 0.63), 0.95 * max(0.0, 1.0 - dl / (22.0 * unit)));
	}

	if (mp.x < zone_px.x || mp.y < zone_px.y || mp.x > zone_px.z || mp.y > zone_px.w) {
		c = mix(c, vec3(0.32, 0.12, 0.08), 0.28);
	}
	COLOR = vec4(c, 1.0);
}
