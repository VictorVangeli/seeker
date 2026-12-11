// «Масло» поверх плоского поля: рваные края, фильтр Кувахары (мазки сливают мелочь
// в пятна), вытянутые по ветру мазки с разбросом тона, зерно и плетение холста.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int radius : hint_range(1, 6) = 3;          // размер мазка Кувахары, px
uniform float stroke_len = 16.0;                    // длина мазка, px
uniform float stroke_w = 5.0;                       // ширина мазка, px
uniform float wind = 0.35;                          // направление мазков, рад
uniform float stroke_jitter = 0.10;                 // разброс тона мазков
uniform float wobble = 3.0;                         // рваность краёв, px
uniform float grain = 0.05;                         // зерно холста
uniform float seed = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.13) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE;
	vec2 frag = SCREEN_UV / px;

	// рваные края: сдвиг выборки шумом
	vec2 disp = vec2(vnoise(frag * 0.07), vnoise(frag * 0.07 + 31.0)) - 0.5;
	vec2 uv = SCREEN_UV + disp * wobble * px;

	// Кувахара: из четырёх квадрантов берём самый ровный по цвету
	vec3 mean[4];
	vec3 sq[4];
	for (int k = 0; k < 4; k++) { mean[k] = vec3(0.0); sq[k] = vec3(0.0); }
	for (int j = -radius; j <= radius; j++) {
		for (int i = -radius; i <= radius; i++) {
			vec3 c = textureLod(screen_tex, uv + vec2(float(i), float(j)) * px, 0.0).rgb;
			vec3 c2 = c * c;
			if (i <= 0 && j <= 0) { mean[0] += c; sq[0] += c2; }
			if (i >= 0 && j <= 0) { mean[1] += c; sq[1] += c2; }
			if (i <= 0 && j >= 0) { mean[2] += c; sq[2] += c2; }
			if (i >= 0 && j >= 0) { mean[3] += c; sq[3] += c2; }
		}
	}
	float n = float((radius + 1) * (radius + 1));
	vec3 col = mean[0] / n;
	float best = 1e9;
	for (int k = 0; k < 4; k++) {
		vec3 m = mean[k] / n;
		vec3 v = abs(sq[k] / n - m * m);
		float s = v.r + v.g + v.b;
		if (s < best) { best = s; col = m; }
	}

	// мазки: ячейки, вытянутые по ветру, у каждой свой оттенок
	mat2 rot = mat2(vec2(cos(wind), -sin(wind)), vec2(sin(wind), cos(wind)));
	vec2 sp = rot * frag;
	vec2 sid = floor(vec2(sp.x / stroke_len + vnoise(sp * 0.04) * 0.9, sp.y / stroke_w));
	float h = hash(sid);
	col *= 1.0 - stroke_jitter * 0.5 + stroke_jitter * h;
	col.rg += (hash(sid + 7.0) - 0.5) * stroke_jitter * 0.25;
	// край мазка чуть темнее — читается направление
	float along = fract(sp.y / stroke_w);
	col *= 0.96 + 0.04 * smoothstep(0.0, 0.3, along) * smoothstep(1.0, 0.7, along);

	// холст: зерно + плетение
	col += (hash(frag) - 0.5) * grain;
	col *= 0.985 + 0.015 * sin(frag.x * 1.6) * sin(frag.y * 1.6);

	COLOR = vec4(col, 1.0);
}
