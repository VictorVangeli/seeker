// Свет и туман войны поверх карты (решение «Графика» в DESIGN.md):
// за кругом фонаря — лёгкая дымка (обесцвечивание + пелена), не темнота; внутри — тёплый свет;
// вне зоны — бурый налёт; ночью за кругом темнеет.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 map_size = vec2(648.0, 648.0);
uniform vec2 lamp_px = vec2(0.0);
uniform float lamp_r = 0.0;                 // 0 — у зрителя нет фонаря (прятун)
uniform vec4 zone_px = vec4(0.0, 0.0, 9999.0, 9999.0);
uniform float haze = 1.0;
uniform float night = 0.0;
uniform vec3 fog_col = vec3(0.66, 0.71, 0.68);
uniform vec3 lamp_col = vec3(0.85, 0.60, 0.27);

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec2 mp = UV * map_size;
	float d = distance(mp, lamp_px);
	float inside = lamp_r > 0.0 ? 1.0 - smoothstep(lamp_r - 14.0, lamp_r + 14.0, d) : 1.0;

	float g = dot(c, vec3(0.3, 0.59, 0.11));
	vec3 hazed = mix(mix(c, vec3(g), 0.4), fog_col, 0.16 * haze);
	c = mix(hazed, c, inside);
	if (lamp_r > 0.0) {
		c += lamp_col * 0.20 * (1.0 - smoothstep(0.0, lamp_r, d));
	}
	if (mp.x < zone_px.x || mp.y < zone_px.y || mp.x > zone_px.z || mp.y > zone_px.w) {
		c = mix(c, vec3(0.32, 0.12, 0.08), 0.30);
	}
	c *= mix(1.0 - night * 0.6, 1.0, inside);
	COLOR = vec4(c, 1.0);
}
