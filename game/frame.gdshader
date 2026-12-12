// Последний слой карты, как в концепте: виньетка (.35H → .62W, .55) и зерно холста (overlay .09).
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 map_size = vec2(648.0, 648.0);
uniform float pad = 0.0;      // слой шире карты на pad с каждой стороны: туман и тьма продолжаются за краем

float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), u.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec2 mp = UV * (map_size + 2.0 * pad) - pad;
	float d = distance(mp, map_size * 0.5);
	c = mix(c, vec3(0.031, 0.039, 0.035), 0.55 * smoothstep(map_size.y * 0.35, map_size.x * 0.62, d));
	float n = h21(floor(mp)) * 0.5 + vnoise(mp / vec2(3.0, 1.2)) * 0.5;
	vec3 o = mix(2.0 * c * n, 1.0 - 2.0 * (1.0 - c) * (1.0 - n), step(0.5, c));   // overlay
	COLOR = vec4(mix(c, o, 0.09), 1.0);
}
