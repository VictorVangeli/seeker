// Круг фонаря — порт scene()+paintLayers() концепта для объекта id 9 (свет):
// заливка радиальным градиентом света (.7 → .3 на 0.6R → 0 на R), кольцо (ширина 4, .6),
// затем всё внутри круга переписано мазками кисти brush(): слои g=10/5.5/3 с длиной 28/15/8,
// шириной 13/6.5/3, мазок направлен от фонаря (dirFn id 9), из n параллельных линий с разбросом тона.
// Деревья и избы (маска 0) остаются как запечены — у них свои мазки.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D mask : filter_nearest;     // 12×12: 1 — земля, мазки света; 0 — дерево/изба/вода
uniform vec2 map_size = vec2(648.0, 648.0);
uniform float unit = 1.35;
uniform vec2 lamp_px = vec2(0.0);
uniform float ring_r = 189.0;
uniform float on = 1.0;
uniform vec3 light_col = vec3(0.851, 0.604, 0.271);
uniform float seed = 0.0;

float ih(vec2 p, float k) { return fract(sin(dot(p, vec2(127.1, 311.7)) + k * 74.7 + seed * 3.1) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
	return mix(mix(ih(i, 0.0), ih(i + vec2(1, 0), 0.0), u.x), mix(ih(i + vec2(0, 1), 0.0), ih(i + vec2(1, 1), 0.0), u.x), u.y);
}

bool watery(vec3 c) { return c.b > c.g * 0.97 && c.b > c.r * 1.05; }

bool ground(vec2 mp) {
	float k = texture(mask, mp / map_size).r;
	if (k > 0.75) return true;
	if (k < 0.25) return false;
	vec2 cell = map_size / 12.0;                     // дерево: крона — круг в клетке
	return distance(mp, (floor(mp / cell) + 0.5) * cell) > cell.x * 0.46;
}

// цвет сцены до живописи: карта + градиент света + кольцо (в px карты)
vec3 base(vec2 mp, vec2 suv_per_px, vec2 suv0, vec2 mp0) {
	vec3 c = textureLod(screen_tex, suv0 + (mp - mp0) * suv_per_px, 0.0).rgb;
	float d = distance(mp, lamp_px) / ring_r;
	float a = d < 0.6 ? mix(0.7, 0.3, d / 0.6) : mix(0.3, 0.0, clamp((d - 0.6) / 0.4, 0.0, 1.0));
	if (ground(mp)) c = mix(c, light_col, watery(c) ? a * 0.35 : a);
	if (!ground(mp)) return c;                   // избы и кроны рисуются поверх кольца, как в концепте
	float ring = 1.0 - smoothstep(1.5, 2.5, abs(distance(mp, lamp_px) - ring_r) / unit);
	return mix(c, light_col, 0.6 * ring);
}

void fragment() {
	vec2 mp = UV * map_size;
	// перевод px карты → экранные UV по производным (узел может быть масштабирован)
	vec2 dmx = dFdx(SCREEN_UV) / max(dFdx(mp.x), 1e-5);
	vec2 dmy = dFdy(SCREEN_UV) / max(dFdy(mp.y), 1e-5);
	vec2 spp = vec2(dmx.x, dmy.y);
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	float d = distance(mp, lamp_px);
	if (on < 0.5 || d > ring_r + 14.0 * unit) { COLOR = vec4(c, 1.0); }
	else {
		vec2 u = mp / unit;                      // единицы концепта
		c = base(mp, spp, SCREEN_UV, mp);        // подложка — сцена со светом и кольцом
		// слои: g, len, wid, a
		vec4 L[3] = {vec4(10.0, 28.0, 13.0, 0.9), vec4(5.5, 15.0, 6.5, 0.85), vec4(3.0, 8.0, 3.0, 0.9)};
		for (int li = 0; li < 3; li++) {
			float g = L[li].x, len = L[li].y, wid = L[li].z, a = L[li].w;
			vec2 cell = floor(u / g);
			float best = -1.0;
			vec4 hit = vec4(0.0);           // rgb, alpha
			for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
				vec2 ci = cell + vec2(float(i), float(j));
				float kk = float(li) * 1000.0;
				vec2 sc = (ci + vec2(ih(ci, kk + 900.0), ih(ci, kk + 901.0))) * g;      // центр мазка
				vec2 scp = sc * unit;
				if (distance(scp, lamp_px) > ring_r + 6.0 * unit || !ground(scp)) continue;
				if (watery(textureLod(screen_tex, SCREEN_UV + (scp - mp) * spp, 0.0).rgb)) continue;   // вода — своими мазками
				float order = ih(ci, kk + 77.0);
				if (order < best) continue;
				float ang = atan(scp.y - lamp_px.y, scp.x - lamp_px.x);
				vec2 dir = vec2(cos(ang), sin(ang)), nrm = vec2(-dir.y, dir.x);
				vec2 q = u - sc;
				float al = dot(q, dir), ac = dot(q, nrm);
				float bend = (ih(ci, kk) - 0.5) * 0.5;
				float t01 = clamp(al / len * 2.0, -1.0, 1.0);
				ac -= bend * len * (1.0 - t01 * t01) * 0.5;
				if (abs(ac) > wid * 0.5) continue;
				float n = clamp(round(wid * 1.1), 2.0, 9.0);
				float line = floor((ac / wid + 0.5) * n);
				float lf = 0.7 + ih(ci, kk + 20.0 + line) * 0.3;
				float sh = (ih(ci, kk + 40.0 + line) - 0.5) * 0.15;
				if (abs(al / len - sh) > 0.5 * lf) continue;
				// тон мазка — цвет сцены в его центре
				vec3 col = base(scp, spp, SCREEN_UV, mp);
				float tt = 0.86 + 0.28 * vnoise(sc / 40.0);
				float jj = (ih(ci, kk + line + 1.0) - 0.5) * 22.0 / 255.0;
				col = col * tt + vec3(jj, jj * 0.9, jj * 0.75);
				float la = a * (0.45 + ih(ci, kk + 60.0 + line) * 0.55);
				// края линий мягкие: линии шириной wid/n*1.7 перекрываются
				float lp = fract((ac / wid + 0.5) * n);
				la *= mix(0.75, 1.0, smoothstep(0.0, 0.35, min(lp, 1.0 - lp)));
				best = order;
				hit = vec4(col, la);
			}
			if (best >= 0.0) c = mix(c, hit.rgb, hit.a);
		}
		// мягкий переход к запечённой карте у кольца и у деревьев/изб
		vec3 raw = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
		float k = (1.0 - smoothstep(ring_r + 3.0 * unit, ring_r + 12.0 * unit, d)) * (ground(mp) ? 1.0 : 0.0);
		COLOR = vec4(mix(raw, c, k), 1.0);
	}
}
