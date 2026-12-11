extends Node2D
## Играбельное поле. Рисует только то, что отдаёт view_for() игрока-человека.
## Слои как в concept/genart/topdown.html: карта и мазковое кольцо фонаря → свет и туман (light.gdshader)
## → клетки хода, следы, предметы, фигуры → виньетка и зерно (frame.gdshader). Справа — панель с кнопками.
## Аргументы: `-- autoplay`, `-- shot <png>`, `seed <n>`, `as <id>`, `time day|dusk|night`, `mode team|ffa`,
## `skip <ход>` (боты играют за человека до хода), `rules` (показать правила на снимке), `size WxH`, `hover <клетка>`.

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Content := preload("res://core/content.gd")
const Bots := preload("res://game/bots.gd")

const C := 54            # клетка, px
const UNIT := C / 40.0   # px на единицу концепта (там клетка 40)
const MAPW := 16 * C
static var MAPS: Array = []        # пул раскладок assets/maps/layouts.json (genart genLayout); фон — assets/maps/map_N_<время>.webp
static var map_no := -1
static var MAP: Array = [   # раскладка партии; по умолчанию — карта 0, то же в concept/genart/topdown.html GAME_MAP. Районы: деревня (СЗ), ельник (СВ), река с двумя бродами и мостом, бурелом (ЮЗ), хутор (ЮВ)
	"..TT...:..~~.TTT",
	".####..:..~~.TTT",
	".####d.:..~~..TT",
	".####..:..ff..TT",
	"...:::::..~~....",
	"h..:TT..~~~.h...",
	"...:TT..~~..TT..",
	"::::::::bb::TT::",
	"TT...h..~~...###",
	"TT......~~..d###",
	"..rr...~~....###",
	"..rrr..~~.h.:TT.",
	".rrr..~~....:TT.",
	"TT..h.~~..T.:...",
	"TT....ff..T.:.TT",
	"......~~....:.TT",
]
const N := 16
const CELL_OF := {"#": Grid.Cell.WALL, "~": Grid.Cell.WALL, "d": Grid.Cell.WALL, "T": Grid.Cell.COVER, "r": Grid.Cell.RISKY, "h": Grid.Cell.HIDE, "f": Grid.Cell.FORD}
const IDS := ["S", "H1", "H2", "H3"]

# Палитра концепта (OCHRE, сумерки) и цвета ролей из DESIGN.md
const COL := {
	grass = Color("#45553a"), grass2 = Color("#4b5b3e"), water = Color("#2b3f45"), roof = Color("#6b4a32"),
	tree = Color("#1f3328"), tree_hi = Color("#30483a"), risky = Color("#5b6236"),
	lamp = Color("#d99a45"), ink = Color("#151613"), paper = Color("#e6dcc0"), muted = Color("#9a9078"),
	ochre = Color("#d9a64a"), rust = Color("#b2553f"), cold = Color("#8fb0d8"),
	seeker = Color("#8e2e22"), hider = Color("#4a6a9a"), soul = Color("#a6e0d8"), trap = Color("#c9a830"),
	shop = Color("#ad66a0"), task = Color("#f2ead6"),
}
const TIME_LIGHT := {   # из TIME концепта: затемнение, тень, туман, сила тумана, свет
	"day": {dark = 0.0, shade = Color("#000000"), fog = Color("#a9b4ad"), fog_a = 1.0, light = Color("#d99a45")},
	"dusk": {dark = 0.15, shade = Color("#0e100b"), fog = Color("#a9b4ad"), fog_a = 0.9, light = Color("#d99a45")},   # Q28: дневная палитра, чуть темнее
	"night": {dark = 0.74, shade = Color("#070a14"), fog = Color("#5c6478"), fog_a = 0.7, light = Color("#ffc46a")},
}
const CELL_TEXT := {
	Grid.Cell.OPEN: "Трава — открытое место.",
	Grid.Cell.COVER: "Деревья — укрытие: на этой клетке прятун не оставляет следов.",
	Grid.Cell.RISKY: "Бурелом — рискованное место: прятун, закончивший здесь фазу, получает +1 монету и +1 очко. Следы видны как обычно.",
	Grid.Cell.WALL: "Изба или болото — не пройти.",
	Grid.Cell.FORD: "Брод — 3 шага, но вода не держит ни следов, ни запаха.",
	Grid.Cell.HIDE: "Стог — прятун, приказавший «спрятаться», невидим даже в свете фонаря. Искатель может обыскать стог с соседней клетки.",
}

var m: Match
var rng := RandomNumberGenerator.new()
var human := {}
var viewer := "S"
var target := Vector2i(-1, -1)
var hover := Vector2i(-1, -1)
var aim := ""                     # "trap" | "decoy" — что ставим кликом
var order_extra := {}             # trap/decoy/buy/use/betray к текущему ходу
var on_found := "flee"
var log_lines: Array = []             # лента: {turn, icon, text, col}
var off_flags := {}
var action := "move"              # главное действие хода — одно
var timer_on := true
var phase_left := 0.0             # таймер фазы, с
var phase_key := ""               # ход+фаза, для которых заведён таймер и показан баннер
var disp := {}                    # id -> позиция фишки на экране (анимация хода)
var anim := {}                    # id -> оставшиеся точки пути
var zone_disp := -1.0
var flash_seen := 0
var crow_t := {}                  # клетка -> время взлёта ворон
var banner: Label
var flash_rect: ColorRect
const PHASE_TIME := {Match.Phase.ORDERS: 30.0, Match.Phase.ENCOUNTER: 12.0}   # приказы (все разом), встреча
const ACTS := {
	"move": {name = "Идти", key = "W", side = -1, text = "Просто перейти на выбранную клетку (или остаться). Кликните клетку в подсвеченной зоне."},
	"dig": {name = "Искать свечу", key = "G", side = 1, text = "Обшарить тайник на клетке, куда идёте (стог, бурелом, под кроной). Свеча нужна для обряда. «Чутьё» подскажет, где пахнет воском."},
	"ritual": {name = "Обряд", key = "E", side = 1, text = "Стоя у камня со свечой, зажечь его. Огонь горит %d хода — всё это время искатель видит его сквозь туман и может потушить. Догорел — камень освящён."},
	"hide": {name = "Спрятаться", key = "Z", side = 1, text = "Закончить ход в стогу и затаиться: невидимы даже в свете фонаря. Найдёт только обыск. Обряд в стогу не ведут."},
	"snare": {name = "Силок", key = "N", side = 1, text = "Поставить силок рядом с клеткой, куда идёте. Искатель его не видит; попав, стоит ход и уязвим."},
	"decoy": {name = "Приманка", key = "D", side = 1, text = "Бросить приманку: искатель увидит ложный свежий след и услышит шорох."},
	"attack": {name = "Напасть", key = "A", side = 1, text = "Хитрость: если искатель в силке или оглушён, подойти вплотную и напасть. Победа в драке отнимает у него 1 дух."},
	"douse": {name = "Потушить", key = "E", side = 0, text = "Дойти до горящего камня и затоптать огонь: камень гаснет, и %d хода его нельзя зажечь."},
	"search": {name = "Обыск", key = "F", side = 0, text = "Обыскать стог рядом с клеткой, куда идёте: спрятанный найден и застигнут врасплох; силок снят. Пустой обыск отмечается."},
	"trap": {name = "Капкан", key = "T", side = 0, text = "Поставить капкан рядом с клеткой, куда идёте: прошедший прятун поднимет тревогу на карте."},
}
var time_of_day := "dusk"
var game_mode := "team"
var soul_seen := 0
var stop_turn := 0
var enc_seen := 0
var facing := {}                  # id -> направление взгляда
var last_pos := {}
var rules_seen := false
var tex := {}
var font: Font

var board: Node2D                 # поле целиком: масштабируется под экран
var lamp: ColorRect
var paint: ColorRect
var light: ColorRect
var modal_scroll: ScrollContainer
var side := float(MAPW)          # сторона поля на экране
var top: Node2D
var frame: ColorRect
var ui := {}                      # элементы панели
var modal: PanelContainer
var modal_text: RichTextLabel
var modal_queue: Array[String] = []
var modal_choices: HFlowContainer
var modal_ok: Button
var tip: PanelContainer
var tip_text: Label
var hud: Control                  # слой HUD поверх карты
var fear: ColorRect               # края экрана цветом близости
var toast: PanelContainer
var cam := Vector2.ZERO           # центр камеры в координатах карты
var seen := {}                    # разведанные клетки — для миникарты
var peek := false                 # камера смотрит в точку с миникарты
var free_cam := false             # игрок двигал карту сам — не возвращать к герою до нового хода
var zoom := 1.0
var dragging := false
var safe := Rect2()               # часть экрана, не закрытая полосами HUD
var peek_until := 0
const ACT_ICON := {move = "→", ritual = "◆", dig = "✚", hide = "◐", snare = "∞", decoy = "✱", attack = "⚔", douse = "✕", search = "⌕", trap = "⊗"}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var arg := func(k: String, d: String) -> String: return args[args.find(k) + 1] if args.has(k) and args.find(k) + 1 < args.size() else d
	time_of_day = arg.call("time", "dusk")
	if not TIME_LIGHT.has(time_of_day):
		time_of_day = "dusk"
	game_mode = arg.call("mode", "team")
	for k in arg.call("off", "").split(",", false):     # off shop,perks,weather — выключить системы
		off_flags[k] = false
	stop_turn = int(arg.call("skip", "0"))
	RenderingServer.set_default_clear_color(COL.ink)
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Georgia", "PT Serif", "Noto Serif", "DejaVu Serif", "serif"])
	font = sys
	_load_assets()
	_build_layers()
	_build_ui()
	rules_seen = (args.has("shot") or args.has("autoplay")) and not args.has("rules")
	new_match(int(arg.call("seed", str(int(Time.get_unix_time_from_system())))), arg.call("as", ""))
	if args.has("autoplay"):
		human.clear()
		m.live.clear()
		_advance()
		if m.phase != Match.Phase.OVER:
			print("AUTOPLAY STUCK phase=%d pending=%s" % [m.phase, _pending()])
		print("AUTOPLAY OK turns=%d winner=%s tasks=%d events=%d" % [m.turn, Match.Role.keys()[m.winner], m.tasks_done, m.events.size()])
		get_tree().quit(0 if m.phase == Match.Phase.OVER else 1)
	elif args.has("shot"):
		if args.has("size"):
			var wh: PackedStringArray = arg.call("size", "1152x648").split("x")
			get_window().size = Vector2i(int(wh[0]), int(wh[1]))
			for i in 3:
				await get_tree().process_frame
			_layout()
		if args.has("hover"):
			hover = Vector2i(int(arg.call("hover", "0")) % N, int(arg.call("hover", "0")) / N)
			_redraw()
			_place_tip(board.to_global(_center(hover)))
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(args[args.find("shot") + 1])
		get_tree().quit()


# ---------- ассеты и слои ----------

## ponytail: PNG читаются напрямую с диска, без импорта Godot; для экспорта сборки — перевести на load() импортированных ресурсов.
func _load_assets() -> void:
	for name in ["map_day", "map_dusk", "seeker", "hider", "soul", "trap", "shop_seeker", "shop_hider", "task", "footprint", "decoy", "fire", "leaf", "smoke", "crow", "snare",
		"icon_move", "icon_ritual", "icon_dig", "icon_hide", "icon_snare", "icon_decoy", "icon_attack", "icon_douse", "icon_search", "icon_trap"]:
		var path := ProjectSettings.globalize_path("res://assets/%s.png" % name)
		if FileAccess.file_exists(path) and not tex.has(name):
			var img := Image.load_from_file(path)
			if img:
				tex[name] = ImageTexture.create_from_image(img)
	var map_name := "map_dusk" if time_of_day == "night" else "map_day"   # Q28: дневная палитра; «чуть темнее» даёт свет
	if tex.has(map_name):
		tex.map = tex[map_name]
	elif tex.has("map_dusk"):
		tex.map = tex.map_dusk


func _build_layers() -> void:
	board = Node2D.new()
	board.draw.connect(_draw_board)
	add_child(board)
	paint = _shader_rect("res://game/paint.gdshader")
	paint.visible = not tex.has("map")          # запечённый фон уже написан маслом
	_backbuffer()
	lamp = _shader_rect("res://game/lamp.gdshader")
	_backbuffer()
	light = _shader_rect("res://game/light.gdshader")
	top = Node2D.new()
	top.draw.connect(_draw_top)
	board.add_child(top)
	_ambient()
	_backbuffer()
	frame = _shader_rect("res://game/frame.gdshader")


## Анимации окружения: листья по ветру над всем полем, дым из труб изб. Текстуры — из genart.
func _ambient() -> void:
	if tex.has("leaf"):
		var lv := CPUParticles2D.new()
		lv.name = "leaves"
		lv.texture = tex.leaf
		lv.amount = 18
		lv.lifetime = 9.0
		lv.preprocess = 9.0
		lv.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		lv.emission_rect_extents = Vector2(MAPW, MAPW) / 2
		lv.position = Vector2(MAPW, MAPW) / 2
		lv.gravity = Vector2.ZERO
		lv.initial_velocity_min = 14.0
		lv.initial_velocity_max = 30.0
		lv.spread = 18.0
		lv.angular_velocity_min = -90.0
		lv.angular_velocity_max = 90.0
		lv.scale_amount_min = 0.06 * UNIT
		lv.scale_amount_max = 0.1 * UNIT
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 0))
		ramp.add_point(0.15, Color(1, 1, 1, 0.85))
		ramp.add_point(0.85, Color(1, 1, 1, 0.85))
		ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
		lv.color_ramp = ramp
		top.add_child(lv)


## Раскладка партии: фон из пула, маска света (свет ложится на траву, тропу и воду; избы и кроны — поверх своими мазками), дым из труб.
func _apply_map() -> void:
	var t := "dusk" if time_of_day == "night" else "day"
	var path := ProjectSettings.globalize_path("res://assets/maps/map_%d_%s.webp" % [map_no, t])
	var img := Image.load_from_file(path) if map_no >= 0 and FileAccess.file_exists(path) else null
	if img:
		tex.map = ImageTexture.create_from_image(img)
	elif tex.has("map_" + t):
		tex.map = tex["map_" + t]
	var mask := Image.create(N * 10, N * 10, false, Image.FORMAT_L8)  # 4 единицы концепта на пиксель
	var crowns := tree_crowns()
	for py in N * 10:
		for px in N * 10:
			var u := Vector2(px * 4 + 2, py * 4 + 2)
			var free: bool = not MAP[py / 10][px / 10] in ["#", "h"] and not crowns.any(func(c): return u.distance_to(c[0]) < c[1])
			mask.set_pixel(px, py, Color.WHITE if free else Color.BLACK)
	lamp.material.set_shader_parameter("mask", ImageTexture.create_from_image(mask))
	for n in get_tree().get_nodes_in_group("smoke"):
		n.free()
	if not tex.has("smoke"):
		return
	var seen := {}
	for y in N:
		for x in N:
			if MAP[y][x] != "#" or seen.has(Vector2i(x, y)):
				continue
			var x1 := x
			while x1 + 1 < N and MAP[y][x1 + 1] == "#":
				x1 += 1
			var y1 := y
			while y1 + 1 < N and MAP[y1 + 1][x] == "#":
				y1 += 1
			for yy in range(y, y1 + 1):
				for xx in range(x, x1 + 1):
					seen[Vector2i(xx, yy)] = true
			var sm := CPUParticles2D.new()   # труба — как в genart: X + 0.7·W + 6, Y + 15 (единицы концепта)
			sm.position = Vector2(x * 40 + (x1 - x + 1) * 40 * 0.7 + 6, y * 40 + 15) * UNIT
			sm.texture = tex.smoke
			sm.amount = 7
			sm.lifetime = 4.5
			sm.preprocess = 4.5
			sm.gravity = Vector2.ZERO
			sm.direction = Vector2(0, -1)
			sm.spread = 12.0
			sm.initial_velocity_min = 8.0
			sm.initial_velocity_max = 14.0
			sm.scale_amount_min = 0.08 * UNIT
			sm.scale_amount_max = 0.12 * UNIT
			var grow := Curve.new()
			grow.add_point(Vector2(0, 0.5))
			grow.add_point(Vector2(1, 1.6))
			sm.scale_amount_curve = grow
			var fade := Gradient.new()
			fade.set_color(0, Color(1, 1, 1, 0.55))
			fade.set_color(1, Color(1, 1, 1, 0))
			sm.color_ramp = fade
			sm.add_to_group("smoke")
			top.add_child(sm)


func _backbuffer() -> void:
	var bb := BackBufferCopy.new()
	bb.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT   # поле масштабируется — копируем весь экран
	board.add_child(bb)


func _shader_rect(path: String) -> ColorRect:
	var r := ColorRect.new()
	r.size = Vector2(MAPW, MAPW)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(path)
	r.material = mat
	board.add_child(r)
	return r


## Кроны деревьев в единицах концепта (клетка 40): блок 2×2 — большое дерево R = 42, одиночное — R = 26.
## Те же правила в concept/genart/topdown.html (sceneGrid). Укрытие — все клетки блока.
static func tree_crowns() -> Array:
	var out: Array = []
	var used := {}
	var t := func(x: int, y: int) -> bool: return x < N and y < N and MAP[y][x] == "T" and not used.has(Vector2i(x, y))
	for y in N:
		for x in N:
			if not t.call(x, y):
				continue
			var big: bool = t.call(x + 1, y) and t.call(x, y + 1) and t.call(x + 1, y + 1)
			var n := 2 if big else 1
			for dy in n:
				for dx in n:
					used[Vector2i(x + dx, y + dy)] = true
			out.append([Vector2(x + n / 2.0, y + n / 2.0) * 40.0, 42.0 if big else 26.0])
	return out


# ---------- панель: текст и кнопки ----------

func _box(bg: Color, border: Color, pad := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_content_margin_all(pad)
	s.set_corner_radius_all(2)
	return s


func _build_ui() -> void:
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 14
	theme.set_color("font_color", "Button", COL.paper)
	theme.set_color("font_disabled_color", "Button", Color(COL.muted, 0.6))
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_stylebox("normal", "Button", _box(Color("#2a2620"), Color(COL.ochre, 0.45), 6))
	theme.set_stylebox("hover", "Button", _box(Color("#3a3226"), COL.ochre, 6))
	theme.set_stylebox("pressed", "Button", _box(Color("#4a3a22"), COL.ochre, 6))
	theme.set_stylebox("disabled", "Button", _box(Color("#1d1b18"), Color(COL.muted, 0.2), 6))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("panel", "TooltipPanel", _box(Color("#221f1a"), COL.ochre, 8))
	theme.set_color("font_color", "TooltipLabel", COL.paper)
	theme.set_color("default_color", "RichTextLabel", COL.paper)

	fear = ColorRect.new()
	fear.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fs := Shader.new()
	fs.code = """shader_type canvas_item;
uniform vec4 col = vec4(0.56, 0.69, 0.85, 1.0);
uniform float k = 0.3;
uniform float aspect = 1.6;
void fragment() {
	vec2 d = min(UV, 1.0 - UV);
	float e = min(d.x * aspect, d.y);
	COLOR = vec4(col.rgb, k * smoothstep(0.2, 0.0, e));
}"""
	fear.material = ShaderMaterial.new()
	fear.material.shader = fs
	add_child(fear)

	hud = Control.new()
	hud.theme = theme
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.draw.connect(_draw_pointers)
	add_child(hud)
	var strip := func(top_side: bool) -> PanelContainer:
		var pc := PanelContainer.new()
		var st := _box(Color(0.07, 0.065, 0.05, 0.94), Color(COL.muted, 0.28), 0)
		st.set_border_width_all(0)
		if top_side:
			st.border_width_bottom = 1
		else:
			st.border_width_top = 1
		st.content_margin_left = 12
		st.content_margin_right = 12
		st.content_margin_top = 6
		st.content_margin_bottom = 6
		pc.add_theme_stylebox_override("panel", st)
		pc.mouse_filter = Control.MOUSE_FILTER_STOP
		hud.add_child(pc)
		return pc
	var rich := func(parent: Control, w := 0.0) -> RichTextLabel:
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if w > 0 else TextServer.AUTOWRAP_OFF
		r.custom_minimum_size.x = w
		r.mouse_filter = Control.MOUSE_FILTER_PASS
		parent.add_child(r)
		return r
	var card := func(bg := Color(0.07, 0.065, 0.05, 0.88), line := Color(COL.muted, 0.3)) -> PanelContainer:
		var pc := PanelContainer.new()
		var st := _box(bg, line, 8)
		st.set_corner_radius_all(8)
		pc.add_theme_stylebox_override("panel", st)
		return pc

	# ===== верхняя полоса: [правила, заново] · ход/таймер/приказы/цель/огни · ветер =====
	ui.top = strip.call(true)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	ui.top.add_child(tv)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 10)
	tv.add_child(th)
	ui.sys = HBoxContainer.new()
	ui.sys.add_theme_constant_override("separation", 4)
	th.add_child(ui.sys)
	ui.rules = _button(ui.sys, "?", func(): _show_rules(), "Правила вашей роли (H).")
	ui.again = _button(ui.sys, "↻", func(): new_match(int(Time.get_unix_time_from_system())), "Новая партия и случайная роль (R).")
	for b in [ui.rules, ui.again]:
		b.custom_minimum_size = Vector2(30, 28)
	ui.phase = rich.call(th)
	ui.phase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.phase.tooltip_text = "▲ огни: направление, ходов до освящения / ходов пути до него (синий — успеваете)."
	ui.wind = rich.call(th)
	ui.tbar = ProgressBar.new()
	ui.tbar.show_percentage = false
	ui.tbar.custom_minimum_size.y = 3
	ui.tbar.add_theme_stylebox_override("background", _box(Color(1, 1, 1, 0.06), Color(0, 0, 0, 0), 0))
	ui.tbar.add_theme_stylebox_override("fill", _box(COL.ochre, Color(0, 0, 0, 0), 0))
	tv.add_child(ui.tbar)

	# ===== справа под полосой: миникарта (M — скрыть) и короткая лента =====
	ui.right = VBoxContainer.new()
	ui.right.add_theme_constant_override("separation", 6)
	ui.right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.right)
	var mp: PanelContainer = card.call()
	ui.right.add_child(mp)
	ui.mini = Control.new()
	ui.mini.custom_minimum_size = Vector2(118, 118)
	ui.mini.draw.connect(_draw_mini)
	ui.mini.gui_input.connect(_mini_input)
	ui.mini.tooltip_text = "Миникарта: только разведанное, рамка — что на экране. Клик — посмотреть туда. M — скрыть."
	mp.add_child(ui.mini)
	var lp: PanelContainer = card.call()
	ui.right.add_child(lp)
	ui.log = rich.call(lp, 230.0)
	ui.log.add_theme_font_size_override("normal_font_size", 12)

	# ===== слева под полосой: голоса навыков =====
	ui.voices = VBoxContainer.new()
	ui.voices.add_theme_constant_override("separation", 4)
	ui.voices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.voices)

	# ===== над нижней полосой: перки и лавка =====
	ui.choices = HFlowContainer.new()
	ui.choices.add_theme_constant_override("h_separation", 6)
	ui.choices.alignment = FlowContainer.ALIGNMENT_CENTER
	hud.add_child(ui.choices)

	# ===== нижняя полоса: герой | подсказка + действия | рывок + ход =====
	ui.dock = strip.call(false)
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 14)
	ui.dock.add_child(dh)
	ui.left = VBoxContainer.new()
	ui.left.add_theme_constant_override("separation", 2)
	ui.left.custom_minimum_size.x = 230
	dh.add_child(ui.left)
	ui.head = rich.call(ui.left, 230.0)
	ui.dash = rich.call(ui.left, 230.0)
	dh.add_child(VSeparator.new())
	ui.mid = VBoxContainer.new()
	ui.mid.add_theme_constant_override("separation", 5)
	ui.mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dh.add_child(ui.mid)
	ui.bar = ui.mid
	ui.hint = rich.call(ui.mid, 200.0)
	ui.hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var acts := HFlowContainer.new()
	acts.add_theme_constant_override("h_separation", 5)
	acts.add_theme_constant_override("v_separation", 5)
	ui.mid.add_child(acts)
	ui.acts = {}
	for k in ACTS:
		var kk: String = k
		var b := _button(acts, "", func(): _select(kk), "")
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(0, 34)
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_stylebox_override("pressed", _box(Color("#5a4520"), COL.ochre, 6))
		if tex.has("icon_" + k):
			b.icon = tex["icon_" + k]
			b.add_theme_constant_override("icon_max_width", 20)
		ui.acts[k] = b
	dh.add_child(VSeparator.new())
	ui.go_box = VBoxContainer.new()
	ui.go_box.add_theme_constant_override("separation", 4)
	dh.add_child(ui.go_box)
	var mods := HBoxContainer.new()
	mods.add_theme_constant_override("separation", 4)
	ui.go_box.add_child(mods)
	ui.sprint = _button(mods, "Рывок (Q)", func(): _toggle("sprint"), "Ещё +%d клетка за ход ценой %d выносливости. Стоять — +2 выносливости, идти — +1. Кроны и бурелом стоят 2 шага, брод — 3." % [Match.SPRINT, Match.SPRINT_COST])
	ui.use = _button(mods, "Предмет (U)", func(): _cycle_use(m.players[viewer]); _redraw(), "")
	ui.betray = _button(mods, "Выдать (X)", func(): _cycle_betray(m.players[viewer]); _redraw(), "Только в режиме «каждый за себя»: искатель увидит, где стоит выбранный товарищ, а вы получите 2 очка.")
	for b in [ui.sprint, ui.use, ui.betray]:
		b.add_theme_font_size_override("font_size", 12)
	ui.go = _button(ui.go_box, "Сделать ход ⏎", _confirm, "Отдать приказ (Enter). Все отдают приказы тайно и одновременно; когда приказы есть у всех — ход разыгрывается разом.")
	ui.go.custom_minimum_size = Vector2(170, 44)
	ui.go.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ui.go.add_theme_color_override("font_color", COL.ink)
	ui.go.add_theme_color_override("font_hover_color", COL.ink)
	ui.go.add_theme_color_override("font_disabled_color", Color(COL.paper, 0.5))
	var gs := _box(COL.ochre, COL.ochre, 6)
	gs.set_corner_radius_all(8)
	ui.go.add_theme_stylebox_override("normal", gs)
	var gh := _box(Color("#e8b860"), COL.ochre, 6)
	gh.set_corner_radius_all(8)
	ui.go.add_theme_stylebox_override("hover", gh)
	var gd := _box(Color(1, 1, 1, 0.05), Color(COL.muted, 0.3), 6)
	gd.set_corner_radius_all(8)
	ui.go.add_theme_stylebox_override("disabled", gd)
	ui.go.add_theme_font_size_override("font_size", 15)
	var panel := func(bg: Color, line: Color, pad: int) -> PanelContainer:
		var pc: PanelContainer = card.call(bg, line)
		pc.get_theme_stylebox("panel").set_content_margin_all(pad)
		hud.add_child(pc)
		return pc

	# плашка тревоги
	toast = panel.call(Color(0.09, 0.06, 0.05, 0.94), Color("#e0603a"), 8)
	var tl := Label.new()
	tl.add_theme_color_override("font_color", Color("#ff9a7a"))
	tl.add_theme_font_size_override("font_size", 16)
	toast.add_child(tl)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.modulate.a = 0.0

	tip = PanelContainer.new()
	tip.add_theme_stylebox_override("panel", _box(Color(0.08, 0.075, 0.06, 0.92), Color(COL.ochre, 0.5), 8))
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.theme = theme
	tip_text = Label.new()
	tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_text.custom_minimum_size = Vector2(250, 0)
	tip_text.add_theme_font_size_override("font_size", 13)
	tip.add_child(tip_text)
	tip.visible = false
	add_child(tip)

	flash_rect = ColorRect.new()
	flash_rect.color = Color(0.92, 0.95, 1.0, 0.0)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash_rect)
	banner = Label.new()
	banner.theme = theme
	banner.add_theme_font_size_override("font_size", 22)
	banner.add_theme_color_override("font_color", COL.paper)
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	banner.add_theme_constant_override("outline_size", 8)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.modulate.a = 0.0
	add_child(banner)

	modal = PanelContainer.new()
	modal.theme = theme
	modal.add_theme_stylebox_override("panel", _box(Color(0.09, 0.085, 0.07, 0.96), COL.ochre, 22))
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 14)
	modal.add_child(mv)
	modal_scroll = ScrollContainer.new()
	modal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mv.add_child(modal_scroll)
	modal_text = RichTextLabel.new()
	modal_text.bbcode_enabled = true
	modal_text.fit_content = true
	modal_text.scroll_active = false
	modal_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_scroll.add_child(modal_text)
	modal_choices = HFlowContainer.new()
	modal_choices.add_theme_constant_override("h_separation", 8)
	modal_choices.add_theme_constant_override("v_separation", 8)
	mv.add_child(modal_choices)
	modal_ok = _button(mv, "Понятно ⏎", _close_modal, "")
	modal_ok.size_flags_horizontal = Control.SIZE_SHRINK_END
	modal.visible = false
	add_child(modal)
	get_viewport().size_changed.connect(_layout)
	_layout()


## Карта на весь экран, камера следует за героем; HUD — панелями по углам.
func _layout() -> void:
	var win := Vector2(get_window().size)
	var bw := clampf(win.x, 420.0, 720.0)
	var base := Vector2i(1152, 648) if win.x >= win.y * 1.2 else Vector2i(int(bw), int(bw * win.y / win.x))
	if get_window().content_scale_size != base:
		get_window().content_scale_size = base
		return                              # придёт новый size_changed
	var vs := get_viewport_rect().size
	side = minf(vs.x, vs.y)
	hud.size = vs
	fear.size = vs
	fear.material.set_shader_parameter("aspect", vs.x / vs.y)
	flash_rect.position = Vector2.ZERO
	flash_rect.size = vs
	_place_hud()
	_camera(true)
	_fit_modal()
	if m:
		_redraw()


## Масштаб: в свободную часть экрана входит ~10 рядов клеток; колесо мыши меняет zoom.
func _scale() -> float:
	var fit: float = minf(safe.size.x / (12.0 * C), safe.size.y / (9.5 * C))
	return fit * zoom


## Камера держит точку cam в центре свободной части экрана (между полосами HUD).
## Карту можно сдвинуть так, чтобы любой её край дошёл до края свободной части, — дальше нельзя.
func _camera(snap := false) -> void:
	var sc := _scale()
	board.scale = Vector2.ONE * sc
	var mapsz := Vector2(MAPW, MAPW) * sc
	var want := safe.get_center() - cam * sc
	for ax in 2:
		var lo: float = safe.end[ax] - mapsz[ax] - C * sc * 0.5
		var hi: float = safe.position[ax] + C * sc * 0.5
		want[ax] = clampf(want[ax], lo, hi) if lo <= hi else safe.get_center()[ax] - mapsz[ax] / 2
	board.position = want if snap else board.position.lerp(want, 0.2)


func _place_hud() -> void:
	var vs := get_viewport_rect().size
	var narrow := vs.x < 760.0
	var mg := 8.0
	ui.left.visible = not narrow or true
	ui.left.custom_minimum_size.x = 170.0 if narrow else 230.0
	for r in [ui.head, ui.dash]:
		r.custom_minimum_size.x = ui.left.custom_minimum_size.x
	ui.log.get_parent().visible = not narrow
	ui.mini.custom_minimum_size = Vector2(90, 90) if narrow else Vector2(118, 118)
	ui.go.custom_minimum_size.x = 120.0 if narrow else 170.0
	ui.top.position = Vector2.ZERO
	ui.top.size = Vector2(vs.x, 0)
	ui.top.reset_size()
	ui.top.size.x = vs.x
	ui.dock.reset_size()
	ui.dock.size.x = vs.x
	ui.hint.custom_minimum_size.x = maxf(160.0, vs.x - ui.left.custom_minimum_size.x - ui.go.custom_minimum_size.x - 80.0) if not narrow else vs.x - 40.0
	ui.dock.reset_size()
	ui.dock.size.x = vs.x
	ui.dock.position = Vector2(0, vs.y - ui.dock.size.y)
	var top_h: float = ui.top.size.y
	safe = Rect2(0, top_h, vs.x, ui.dock.position.y - top_h)
	ui.right.reset_size()
	ui.right.position = Vector2(vs.x - ui.right.size.x - mg, top_h + mg)
	ui.voices.reset_size()
	ui.voices.position = Vector2(mg, top_h + mg)
	ui.choices.reset_size()
	ui.choices.size.x = vs.x
	ui.choices.position = Vector2(0, ui.dock.position.y - ui.choices.size.y - 6)
	toast.reset_size()
	toast.position = Vector2((vs.x - toast.size.x) / 2, top_h + mg)
	banner.position = Vector2(0, top_h + 48)
	banner.size = Vector2(vs.x, 40)


func _fit_modal() -> void:
	var w := minf(side - 40, 640.0)
	modal_text.custom_minimum_size.x = w - 48
	modal_scroll.custom_minimum_size = Vector2(w - 44, minf(side - 130, modal_text.get_content_height() + 4))
	modal.reset_size()
	modal.size.x = w
	var vs := get_viewport_rect().size
	modal.position = Vector2((vs.x - w) / 2, maxf(16, (vs.y - modal.size.y) / 2))


func _button(parent: Control, text: String, cb: Callable, tooltip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ---------- партия ----------

static func pick_human(r: RandomNumberGenerator, forced := "") -> String:
	return forced if IDS.has(forced) else IDS[r.randi() % IDS.size()]


## Партия на карте игры — одна сборка для игры, баланса и проверок.
static func build_match(seed_value: int, time := "dusk", mode := "team", weather := "", flags := {}) -> Match:
	if MAPS.is_empty() and FileAccess.file_exists("res://assets/maps/layouts.json"):
		MAPS = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/layouts.json"))
	if not MAPS.is_empty():
		map_no = absi(seed_value) % MAPS.size()
		MAP = MAPS[map_no]
	var g := Grid.new(N, N)
	for y in N:
		for x in N:
			g.set_cell(Vector2i(x, y), CELL_OF.get(MAP[y][x], Grid.Cell.OPEN))
	var mm := Match.new(g, seed_value, time, mode, weather)
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var seeker_kits: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.SEEKER)
	var hider_kits: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.HIDER)
	for i in hider_kits.size():                 # перемешиваем своим rng — партия воспроизводима по зерну
		var j := r.randi() % hider_kits.size()
		var tmp = hider_kits[i]
		hider_kits[i] = hider_kits[j]
		hider_kits[j] = tmp
	var spawn := _spawns(r)
	mm.add_player("S", Match.Role.SEEKER, spawn.S, {role = seeker_kits[r.randi() % seeker_kits.size()], strength = 12, agility = 11, endurance = 12})
	for i in 3:
		var id: String = IDS[i + 1]
		mm.add_player(id, Match.Role.HIDER, spawn[id], {role = hider_kits[i], agility = 12 + r.randi() % 3})
	var stones := _stones(r, spawn.values())
	mm.set_tasks(stones)
	mm.set_kennels(_cells(["d"]))
	var spots: Array = []                       # тайники — в стогах, буреломе и под кронами
	for y in N:
		for x in N:
			if MAP[y][x] in ["h", "r", "T"]:
				spots.append(Vector2i(x, y))
	mm.set_relics(spots)
	var open: Array = _cells([".", ":"]).filter(func(c): return not stones.has(c) and not spawn.values().has(c))
	var near: Array = open.filter(func(c): return Grid.dist(c, spawn.S) >= 3 and Grid.dist(c, spawn.S) <= 5)
	var far: Array = open.filter(func(c): return Grid.dist(c, spawn.S) >= 7)
	mm.set_shop(near[r.randi() % near.size()], Match.Role.SEEKER)
	mm.set_shop(far[r.randi() % far.size()], Match.Role.HIDER)
	mm.set_flags(flags)
	mm.scout()
	return mm


## Клетки раскладки с данными символами.
static func _cells(chars: Array) -> Array:
	var out: Array = []
	for y in N:
		for x in N:
			if MAP[y][x] in chars:
				out.append(Vector2i(x, y))
	return out


static func _nearest(cells: Array, to: Vector2) -> Vector2i:
	var best: Vector2i = cells[0]
	for c in cells:
		if Vector2(c).distance_to(to) < Vector2(best).distance_to(to):
			best = c
	return best


## Старты: искатель у середины, прятуны — в трёх случайных углах.
static func _spawns(r: RandomNumberGenerator) -> Dictionary:
	var open := _cells([".", ":"])
	var mid: Array = open.filter(func(c): return Grid.dist(c, Vector2i(8, 7)) <= 2)
	var out := {S = mid[r.randi() % mid.size()] if not mid.is_empty() else _nearest(open, Vector2(8, 7))}
	var corners: Array = [Vector2(0, 0), Vector2(N - 1, 0), Vector2(0, N - 1), Vector2(N - 1, N - 1)]
	corners.remove_at(r.randi() % 4)
	for i in 3:
		out[IDS[i + 1]] = _nearest(open, corners[i])
	return out


## Камни: не ближе 6 клеток к искателю (иначе он сторожит их со старта), по одному в 3–6 клетках от каждого старта прятуна,
## остальные — случайно, не ближе 4 клеток друг к другу.
## Разные раскладки и расстановка дают разные развилки: к какому огню искатель успеет (счётчик в tests/balance.gd).
static func _stones(r: RandomNumberGenerator, starts: Array) -> Array:
	var pool: Array = _cells([".", ":"]).filter(func(c): return Grid.dist(c, starts[0]) >= 6 and starts.all(func(s): return Grid.dist(c, s) >= 3))
	var out: Array = []
	var fits := func(c: Vector2i) -> bool: return out.all(func(o): return Grid.dist(c, o) >= 4)
	for s in starts.slice(1):
		var near: Array = pool.filter(func(c): return Grid.dist(c, s) <= 6 and fits.call(c))
		if not near.is_empty():
			out.append(near[r.randi() % near.size()])
	var rest: Array = pool.filter(func(c): return fits.call(c))
	while out.size() < 8 and not rest.is_empty():
		out.append(rest[r.randi() % rest.size()])
		rest = rest.filter(func(c): return fits.call(c))
	return out


func new_match(seed_value: int, forced := "") -> void:
	m = build_match(seed_value, time_of_day, game_mode, "", off_flags)
	_apply_map()
	rng.seed = seed_value
	rng.randi()
	var me := pick_human(rng, forced)
	human = {me: true}
	m.live = {me: true}        # встреча ждёт решения человека
	viewer = me
	soul_seen = 0
	enc_seen = 0
	facing = {}
	last_pos = {}
	disp = {}
	anim = {}
	seen = {}
	peek = false
	crow_t = {}
	zone_disp = -1.0
	flash_seen = 0
	phase_key = ""
	modal_queue.clear()
	var kit: Dictionary = Content.ROLES[m.players[me].role_id]
	log_lines = []
	_feed("Вы — %s «%s»: %s." % ["искатель" if me == "S" else "прятун " + me, kit.name, kit.text], "★", COL.ochre)
	_feed("Ветер дует %s, на локации: %s." % [m.WIND_NAMES[m.wind], m.weather], "≈", COL.cold)
	paint.material.set_shader_parameter("seed", float(seed_value % 1000))
	light.material.set_shader_parameter("seed", float(seed_value % 97))
	if not rules_seen:
		rules_seen = true
		_show_rules()
	_advance()


## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
func _advance() -> void:
	var guard := 0
	while m.phase != Match.Phase.OVER and guard < 1000:
		guard += 1
		if m.phase == Match.Phase.ENCOUNTER:
			if not human.is_empty() and not m.pending_encounter(viewer).is_empty():
				_ask_encounter()
				break
			if human.is_empty():
				m.live.clear()         # автопрогон: решают по умолчанию
			m._run_encounters()
			if m.phase == Match.Phase.ENCOUNTER:
				break
			continue
		if m.players[viewer].caught and human.has(viewer) and m.phase == Match.Phase.ORDERS and soul_seen < m.turn and m.turn >= stop_turn:
			soul_seen = m.turn       # душа смотрит ход и может подать знак, «Дальше» — следующий
			break
		var pending := _pending()
		if pending.is_empty():
			break
		var id: String = pending[0]
		if human.get(id, false) and m.turn >= stop_turn:
			_reset_input()
			_digest()
			break
		var before := m.events.size()
		var o := Bots.hider_order(m, id, rng) if m.players[id].role == Match.Role.HIDER else Bots.seeker_order(m, id, rng)
		if m.submit(id, o) != "":
			m.submit(id, {})     # бот ошибся — стоит на месте
		_collect(before)
	_explain_encounters()
	if m.phase == Match.Phase.OVER and human.has(viewer):
		var who := "Победили искатели" if m.winner == Match.Role.SEEKER else "Победили прятуны"
		var mine: bool = m.winner == m.players[viewer].role and (m.winner_id == "" or m.winner_id == viewer)
		modal_queue.append("[font_size=22]%s[/font_size]\n[color=#9a9078]%s.[/color]\n\n%s\n\nСчёт %d : %d. Ходов сыграно: %d.\n\nНажмите «Новая партия» (R)." % [who + (" — лучший %s" % m.winner_id if m.winner_id != "" else ""), m.win_reason.capitalize() if false else m.win_reason,
			"[color=#d9a64a]Вы выиграли.[/color]" if mine else "[color=#b2553f]Вы проиграли.[/color]", m.score[Match.Role.SEEKER], m.score[Match.Role.HIDER], m.turn])
		_feed("Конец партии: %s — %s." % [who.to_lower(), m.win_reason], "★", COL.ochre)
		_next_modal()
	_redraw()


func _pending() -> Array:
	if m.phase != Match.Phase.ORDERS:
		return []
	var ids: Array = m.players.values().filter(func(p): return not p.caught and not m.orders.has(p.id)).map(func(p): return p.id)
	ids.sort_custom(func(a, b): return not human.get(a, false) and human.get(b, false))   # боты — первыми, человек — последним
	return ids


func _collect(before: int) -> void:
	for e in m.events.slice(before):
		var f := _humanize(e)
		if not f.is_empty():
			_feed(f.text, f.icon, f.col)
			if f.icon == "▲" or f.col == COL.rust:
				_toast(f.text)


func _toast(text: String) -> void:
	(toast.get_child(0) as Label).text = "▲  " + text
	_place_hud()
	var tw := create_tween()
	tw.tween_property(toast, "modulate:a", 1.0, 0.2)
	tw.tween_interval(3.0)
	tw.tween_property(toast, "modulate:a", 0.0, 0.6)


func _feed(text: String, icon: String, col: Color) -> void:
	log_lines.append({turn = m.turn, icon = icon, text = text, col = col})
	if log_lines.size() > 60:
		log_lines = log_lines.slice(-60)


## Сводка улик к ходу человека — из view_for(), то есть только то, что он вправе знать.
func _digest() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	if v.alarms.size() > 0:
		_feed("Тревога: %d отметк%s на карте — там только что был прятун." % [v.alarms.size(), "а" if v.alarms.size() == 1 else "и"], "▲", COL.rust)
	if v.noises.size() > 0:
		_feed("Слышен шум обряда %s." % Match.DIRS[Match.direction(me.pos, v.noises[0])], "◆", COL.paper)
	if v.crows.size() > 0:
		_feed("Вороны взлетели — кто-то под кроной (отмечено).", "✕", COL.muted)
	if v.signals.size() > 0:
		_feed("Душа подаёт знак (отмечено).", "●", COL.soul)


## Событие ядра → строка ленты с учётом того, что игрок вправе знать. {} — не показывать.
func _humanize(e: String) -> Dictionary:
	var seeker: bool = m.players[viewer].role == Match.Role.SEEKER
	var mine := e.begins_with(viewer + " ")
	if e.begins_with("встреча") or e.begins_with("конец партии"):
		return {}                        # встречи — отдельным окном, конец — итогом
	if (e.contains("взял перк") or e.contains(" купил ")) and not mine:
		return {}                        # чужие перки и покупки не видны
	if e.contains("зажёг камень"):
		return {text = "Загорелся камень! %d хода до освящения — потушите его (E)." % Match.HOLD if seeker else e.get_slice(" ", 0) + " зажёг камень: держитесь %d хода, пока не освятится." % Match.HOLD, icon = "▲", col = COL.ochre}
	if e.contains("потушил камень"):
		return {text = ("Вы потушили камень." if mine else "Искатель потушил камень — %d хода его нельзя зажечь." % Match.SEAL), icon = "✕", col = COL.cold if seeker else COL.rust}
	if e == "камень освящён":
		return {text = "Камень освящён — его уже не потушить. %s" % ("Ваш фонарь тускнеет." if seeker else "Фонарь искателя тускнеет."), icon = "✦", col = COL.rust if seeker else COL.ochre}
	if e.contains("нашёл свечу"):
		return {} if seeker else {text = "Вы нашли свечу — теперь к камню!" if mine else e.get_slice(" ", 0) + " нашёл свечу.", icon = "🕯", col = COL.ochre}
	if e.contains("искал тайник"):
		return {text = "Тайник пуст — клетка отмечена.", icon = "·", col = COL.muted} if mine else {}
	if e.contains("начал обряд"):
		var prog := e.get_slice("(", 1).trim_suffix(")").replace(" из ", "/")
		return {text = "Начат обряд у камня (%s) — его видно сквозь туман. Скорее туда!" % prog, icon = "◆", col = COL.ochre} if seeker else {text = e.get_slice(" ", 0) + " ведёт обряд у камня (%s)." % prog, icon = "◆", col = COL.paper}
	if e.contains("завершил обряд"):
		var n := e.get_slice("(", 1).trim_suffix(")")
		return {text = ("Прятуны завершили обряд: камней %s." if seeker else e.get_slice(" ", 0) + " завершил обряд: камней %s.") % n.replace(" из ", "/"), icon = "◆", col = COL.ochre}
	if e.begins_with("капкан"):
		return {text = "Сработал капкан — на карте тревога." if seeker else "Кто-то из наших задел капкан — искатель знает место.", icon = "▲", col = COL.rust}
	if e.contains("попал в силок"):
		return {text = "Вы попали в силок: ход не двигаетесь и уязвимы." if seeker else "Искатель попал в силок — можно напасть!", icon = "✕", col = COL.ochre}
	if e.contains("теряет дух"):
		return {text = "Искатель теряет дух: осталось %s." % e.get_slice("(", 1).trim_suffix(")"), icon = "✦", col = COL.rust}
	if e.begins_with("обыск:"):
		if not seeker:
			return {text = "Искатель нашёл в стогу " + e.get_slice(" ", 1) + "!", icon = "⌕", col = COL.rust} if e.ends_with("найден") else {}
		return {text = {"пусто": "Обыск: пусто — клетка отмечена.", "найден силок": "Обыск: найден и снят силок."}.get(e.substr(7), "Обыск: в стогу кто-то есть!"), icon = "⌕", col = COL.paper}
	if e.contains("вышел из укрытия") or e.contains("хотел напасть"):
		return {} if seeker or not mine else {text = "Вы вышли из стога." if e.contains("укрытия") else "Напасть не на кого: искатель не уязвим.", icon = "·", col = COL.muted}
	if e.contains(" выдал "):
		return {text = "Предательство: искатель узнал место одного из прятунов.", icon = "▲", col = COL.rust}
	if e.begins_with("раунд"):
		return {text = e.capitalize() if false else "Р" + e.substr(1) + ".", icon = "◎", col = COL.rust}
	if e.begins_with("ветер"):
		return {text = "В" + e.substr(1) + ".", icon = "≈", col = COL.cold}
	return {text = e[0].to_upper() + e.substr(1) + ".", icon = "·", col = COL.paper}


func _explain_encounters() -> void:
	const RES := {caught = "прятун пойман", stunned = "искатель оглушён", escaped = "прятун ушёл"}
	while enc_seen < m.encounters.size():
		var e: Dictionary = m.encounters[enc_seen]
		enc_seen += 1
		var mine: bool = viewer == e.seeker or viewer == e.hider
		if human.has(viewer):
			_feed("Встреча %s и %s: %s." % [e.seeker, e.hider, RES[e.r.result]], "⚔", COL.rust if e.r.result == "caught" else COL.ochre)
		if mine and human.has(viewer):
			modal_queue.append(_encounter_text(e))
	_next_modal()


const CHOICE_NAMES := {grab = "схватить", cutoff = "отрезать путь", blind = "ослепить фонарём", flee = "бежать", fight = "драться", decoy = "бросить приманку"}


func _encounter_text(e: Dictionary) -> String:
	var r: Dictionary = e.r
	var me_seeker: bool = viewer == e.seeker
	var t := "[font_size=22]Встреча: %s и %s[/font_size]\n" % [e.seeker, e.hider]
	if e.by_hider:
		t += "[color=#d9a64a]Прятун напал сам%s.[/color]\n" % (" из стога" if e.from_hide else "")
	t += "Искатель выбрал [b]«%s»[/b], прятун — [b]«%s»[/b].\n\n" % [CHOICE_NAMES[r.s_choice], CHOICE_NAMES[r.h_choice]]
	if r.roll.is_empty():
		t += "Приманка увела искателя — броска не было.\n"
	else:
		var stat := "ловкость" if r.kind == "flee" else "сила"
		t += "[b]%s[/b]: d20 + %s — прятун [b]%d[/b], искатель [b]%d[/b].\n" % ["Погоня" if r.kind == "flee" else "Драка", stat, r.roll[0], r.roll[1]]
		var why: Array = []
		if e.tracked:
			why.append("искатель шёл по свежему следу — [color=#d9a64a]преимущество[/color] ему")
		if e.ambushed:
			why.append("прятун застигнут врасплох — [color=#b2553f]помеха[/color] ему")
		if e.by_hider:
			why.append("нападение — преимущество прятуну, помеха искателю в драке")
		if e.get("tired", false):
			why.append("у прятуна нет сил бежать — помеха")
		if r.h_choice == "decoy" and r.s_choice == "cutoff":
			why.append("путь отрезан — приманка не сработала, пришлось бежать")
		elif r.s_choice == "cutoff":
			why.append("отрезанный путь мешает бегу, но в драке мешает самому искателю")
		elif r.s_choice == "blind":
			why.append("фонарь слепит в драке, но в погоне помогает прятуну")
		if not why.is_empty():
			t += "[color=#9a9078]" + "; ".join(why) + ".[/color]\n"
	t += "\n[font_size=18]"
	match r.result:
		"caught":
			t += "Прятун пойман и становится душой." + (" Ваша сила +1, +3 монеты." if me_seeker else " Вы — душа: видите искателя и подаёте знаки своим.")
		"stunned":
			t += "Искатель оглушён на 2 хода: скорость вдвое ниже."
			if r.vulnerable:
				t += " [color=#b2553f]Он был уязвим — теряет 1 дух.[/color]"
		"escaped":
			t += "Прятун ушёл на 2 клетки."
	return t + "[/font_size]"


## Встреча ждёт решения: окно с тремя тайными выборами.
func _ask_encounter() -> void:
	var e := m.pending_encounter(viewer)
	var me: Dictionary = m.players[viewer]
	var seeker: bool = me.role == Match.Role.SEEKER
	var foe: String = e.hider if seeker else e.seeker
	var t := "[font_size=22]Встреча с %s[/font_size]\n" % ("прятуном " + foe if seeker else "искателем")
	if e.by_hider:
		t += "[color=#d9a64a]%s[/color]\n" % ("На вас напали!" if seeker else "Вы напали на искателя.")
	elif e.ambushed and not seeker:
		t += "[color=#b2553f]Вас застигли врасплох — бросок с помехой.[/color]\n"
	t += "Выберите тайно — соперник выбирает одновременно.\n\n"
	if seeker:
		t += "[b]Схватить[/b] — честная проверка без поправок.\n[b]Отрезать путь[/b] — против бега: помеха прятуну, приманка не сработает; против драки: помеха вам.\n[b]Ослепить фонарём[/b] — против драки: помеха прятуну; против бега: преимущество ему."
	else:
		t += "[b]Бежать[/b] — d20 + ловкость; выиграл — уходишь на 2 клетки, проиграл — пойман. Стоит %d выносливости (у вас %d)%s.\n" % [Match.FLEE_COST, me.stamina, ", без сил — с помехой" if me.stamina < Match.FLEE_COST else ""]
		t += "[b]Драться[/b] — d20 + сила; выиграл — искатель оглушён на 2 хода%s, проиграл — пойман.\n" % (" и [color=#b2553f]теряет дух[/color]" if Match.new(m.grid).vulnerable(m.players[e.seeker]) or e.from_hide else "")
		t += "[b]Приманка[/b] (×%d) — уходишь без броска, если искатель не отрезал путь." % me.items.decoy
	modal_queue.push_front(t)
	modal.visible = false
	_next_modal()
	for ch in modal_choices.get_children():
		ch.queue_free()
	var opts: Array = Match.SEEKER_CHOICES if seeker else Match.HIDER_CHOICES
	for i in opts.size():
		var c: String = opts[i]
		var b := _button(modal_choices, "%d · %s" % [i + 1, CHOICE_NAMES[c].left(1).to_upper() + CHOICE_NAMES[c].substr(1)], func(): _choose(c), "")
		b.disabled = c == "decoy" and me.items.decoy <= 0
	modal_ok.visible = false


func _choose(c: String) -> void:
	if m.choose(viewer, c) != "":
		return
	for ch in modal_choices.get_children():
		ch.queue_free()
	modal_ok.visible = true
	modal.visible = false
	var before := m.events.size()
	_collect(before)
	_advance()


func _rules_text() -> String:
	var me: Dictionary = m.players[viewer]
	var kit: Dictionary = Content.ROLES[me.role_id]
	var t := ""
	if me.role == Match.Role.SEEKER:
		t = "[font_size=22]Вы — искатель «%s»[/font_size]\n[color=#9a9078]%s[/color]\n\n" % [kit.name, kit.text]
		t += "[b]Цель:[/b] первым набрать %d очков. Вам: поймали прятуна — +%d, потушили огонь — +%d. Прятунам: освятили камень — +%d, отняли у вас дух — +%d. Таймера нет: зона сужается, встречи неизбежны. Поймали всех — победа сразу. Зажжённый камень горит %d хода, и его огонь виден всем: успейте дойти и потушить (E). Потушенный %d хода не зажечь. Каждый освящённый камень гасит ваш фонарь на клетку, каждый потушенный огонь возвращает свет. [color=#b2553f]Берегите дух:[/color] у вас %d; если прятун победит вас в драке, когда вы в силке, оглушены или он выскочил из стога, — минус 1. Дух 0 — вы стали жертвой.\n\n" % [Match.WIN_SCORE, Match.PTS.catch, Match.PTS.douse, Match.PTS.holy, Match.PTS.spirit, Match.HOLD, Match.SEAL, Match.SPIRIT]
		t += "[b]Ход:[/b] все отдают приказы тайно и одновременно, потом ход разыгрывается разом: прятуны не знают, куда пойдёте вы, вы — куда они. Кликните клетку в подсвеченной зоне, затем «Сделать ход». Рывок (Q) — дальше, но тратит выносливость.\n\n"
		t += "[b]Что вы видите:[/b] всё в свете фонаря, кроме спрятанных в стогах. [b]Круг близости[/b] вокруг вас: широкий синий — прятуны далеко, жёлтый — близко (3–5 клеток), тесный красный — рядом (1–2). Круг «рядом», а в свете никого — обыщите стог (F).\n\n"
		t += "[b]Улики:[/b] шум обряда (кольца), тревоги капканов, вороны, следы. «Выслеживание» читает только видимый след, «Нюх» — запах по ветру. Жёлтый голос уверен и не лжёт.\n\n"
		t += "[b]Встреча:[/b] закончите ход рядом с прятуном или пройдите вплотную — оба тайно выбираете действие, затем d20. Каждые 3 хода зона-круг сужается."
	else:
		t = "[font_size=22]Вы — прятун %s «%s»[/font_size]\n[color=#9a9078]%s[/color]\n\n" % [viewer, kit.name, kit.text]
		t += "[b]Цель:[/b] первыми набрать %d очков: освятить камень — +%d, отнять у искателя дух — +%d. Искатель получает +%d за пойманного и +%d за потушенный огонь. Таймера нет: зона сужается, отсидеться не выйдет.\n\n" % [Match.WIN_SCORE, Match.PTS.holy, Match.PTS.spirit, Match.PTS.catch, Match.PTS.douse]
		t += "[b]Свеча:[/b] без неё обряд не начать. Свечи спрятаны в тайниках — стогах, буреломе, под кронами. Встаньте туда и «Искать свечу» (G). «Чутьё» подсказывает, где пахнет воском; пустые тайники отмечаются. Пойманный роняет свечу.\n\n"
		t += "[b]Обряд:[/b] со свечой у камня — «Обряд» (E). Камень загорится и будет гореть %d хода: огонь виден искателю сквозь туман, и он может его потушить. Догорел — камень освящён навсегда. Отвлекайте искателя от горящих камней.\n\n" % Match.HOLD
		t += "[b]Ход:[/b] все отдают приказы тайно и одновременно, потом ход разыгрывается разом. Искатель не знает, куда вы пойдёте, — но и вы не знаете, куда он.\n\n"
		t += "[b]Прятаться:[/b] в стогу «Спрятаться» (Z) — невидимы даже в свете фонаря, но искатель может обыскать стог. В деревьях следов нет.\n\n"
		t += "[b]Страх[/b] — ваш круг близости: чем ближе искатель, тем теснее и краснее. «Дым» значит, что вы с подветренной стороны и он вас не учует.\n\n"
		t += "[b]Охота хитростью:[/b] силок (N) на соседнюю клетку — искатель его не видит. Попавший в силок или оглушённый уязвим: «Напасть» (A); победа в драке отнимает у него дух. Дух 0 — победа прятунов.\n\n"
		t += "[b]Встреча:[/b] тайно выберите — бежать, драться или приманка. Бег стоит %d выносливости. Зона-круг каждые 3 хода сужается — вне её вас выдаст." % Match.FLEE_COST
	return t


func _show_rules() -> void:
	modal_queue.push_front(_rules_text())
	modal.visible = false
	_next_modal()


func _next_modal() -> void:
	if modal.visible or modal_queue.is_empty():
		return
	modal_text.text = modal_queue.pop_front()
	modal.visible = true
	modal.modulate.a = 0.0
	create_tween().tween_property(modal, "modulate:a", 1.0, 0.22)
	_fit_modal()
	await get_tree().process_frame          # высота текста известна после раскладки
	_fit_modal()


func _close_modal() -> void:
	modal.visible = false
	_next_modal()


func _reset_input() -> void:
	target = m.players[viewer].pos
	aim = ""
	order_extra = {}
	action = "move"


## Почему действие сейчас недоступно ("" — доступно).
func _act_reason(k: String, v: Dictionary) -> String:
	var me: Dictionary = v.me
	var a: Dictionary = ACTS[k]
	if a.side != -1 and a.side != me.role:
		return "не ваша роль"
	match k:
		"dig":
			if not (m.grid.get_cell(target) in [Grid.Cell.HIDE, Grid.Cell.RISKY, Grid.Cell.COVER]):
				return "тайники — в стогах, буреломе и под кронами: выберите такую клетку"
		"ritual":
			if me.relic <= 0:
				return "нужна свеча — сначала найдите её в тайнике (G)"
			var st: Array = v.tasks.filter(func(t): return t.pos == me.pos)
			if st.is_empty():
				return "встаньте на камень (белый ромб)"
			if st[0].done or st[0].holy:
				return "этот камень уже горит или освящён"
			if st[0].sealed > 0:
				return "камень потушен — ждать %d ход(а)" % st[0].sealed
		"hide":
			if m.grid.get_cell(target) != Grid.Cell.HIDE:
				return "выберите клетку со стогом"
		"douse":
			if not v.tasks.any(func(t): return t.done and not t.holy and _reachable().has(t.pos)):
				return "нет горящего камня в пределах шага"
		"snare":
			if me.items.snare <= 0:
				return "силков нет"
		"decoy":
			if me.items.decoy <= 0:
				return "приманок нет"
		"trap":
			if me.items.trap <= 0:
				return "капканов нет"
		"attack":
			if not v.others.any(func(o): return o.role == Match.Role.SEEKER and o.get("vulnerable", false)) and m.grid.get_cell(me.pos) != Grid.Cell.HIDE:
				return "искатель не уязвим (не в силке, не оглушён), а вы не в стогу"
	return ""


func _select(k: String) -> void:
	var v := m.view_for(viewer)
	if not _pending().has(viewer) or _act_reason(k, v) != "":
		_redraw()
		return
	for key in ACTS:
		order_extra.erase(key)
	action = k
	aim = k if k in ["snare", "decoy", "search", "trap"] else ""
	if k == "ritual":
		target = v.me.pos
	if k == "douse":
		var lit: Array = v.tasks.filter(func(t): return t.done and not t.holy and _reachable().has(t.pos))
		lit.sort_custom(func(a, b): return Grid.dist(a.pos, target) < Grid.dist(b.pos, target))
		target = lit[0].pos
	_redraw()


func _set_aim(k: String) -> void:
	aim = k if aim != k else ""
	_redraw()


func _toggle(k: String) -> void:
	if order_extra.get(k, false):
		order_extra.erase(k)
	else:
		order_extra[k] = true
		if k == "ritual":
			target = m.players[viewer].pos      # обряд — стоя на месте
		if k == "hide":
			order_extra.erase("ritual")
	if not _reachable().has(target):
		target = m.players[viewer].pos
	_redraw()


# ---------- обновление экрана ----------

func _redraw() -> void:
	for p in m.players.values():
		if last_pos.has(p.id) and last_pos[p.id] != p.pos:
			facing[p.id] = Match.direction(last_pos[p.id], p.pos)
			var route := m.grid.path(last_pos[p.id], p.pos, 40)
			if route.size() < 2:
				route = [last_pos[p.id], p.pos]
			if not disp.has(p.id):
				disp[p.id] = _center(last_pos[p.id])
			anim[p.id] = route.slice(1).map(func(c): return _center(c))
		elif not anim.has(p.id):
			disp[p.id] = _center(p.pos)
		last_pos[p.id] = p.pos
	var me: Dictionary = m.players[viewer]
	var sight: int = (m.lamp_radius(me) if me.role == Match.Role.SEEKER else m.sense_radius(me)) + 2
	for y in range(me.pos.y - sight, me.pos.y + sight + 1):
		for x in range(me.pos.x - sight, me.pos.x + sight + 1):
			if Grid.dist(Vector2i(x, y), me.pos) <= sight:
				seen[Vector2i(x, y)] = true
	board.queue_redraw()
	top.queue_redraw()
	_update_light()
	_update_ui()


func _ang(id: String) -> float:
	return Vector2(facing.get(id, Vector2i(0, -1))).angle() + PI / 2


## Круг близости (M2): тем теснее и горячее, чем ближе соперник.
const BAND_R := {"далеко": 5.5, "близко": 3.5, "рядом": 2.0}
const BAND_COL := {"далеко": Color("#8fb0d8"), "близко": Color("#d9a64a"), "рядом": Color("#e0603a")}


func _ring_r(v: Dictionary) -> float:
	return (v.lamp + 0.5) * C if v.lamp > 0 else (m.sense_radius(m.players[viewer]) + 0.5) * C


func _update_light() -> void:
	var v := m.view_for(viewer)
	var mat: ShaderMaterial = light.material
	var tl: Dictionary = TIME_LIGHT[time_of_day]
	var center := _center(v.me.pos)
	var seeker: bool = v.me.role == Match.Role.SEEKER and not v.me.caught
	mat.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	mat.set_shader_parameter("unit", UNIT)
	mat.set_shader_parameter("center_px", center)
	mat.set_shader_parameter("lantern_px", center + Vector2(10, -16).rotated(_ang(viewer)) * UNIT)
	mat.set_shader_parameter("ring_r", _ring_r(v))
	mat.set_shader_parameter("lantern", 1.0 if seeker else 0.0)
	mat.set_shader_parameter("veil", 1.0 if seeker else 0.0)
	mat.set_shader_parameter("dark", tl.dark if not v.me.caught else 0.0)
	mat.set_shader_parameter("shade", Vector3(tl.shade.r, tl.shade.g, tl.shade.b))
	mat.set_shader_parameter("fog_col", Vector3(tl.fog.r, tl.fog.g, tl.fog.b))
	mat.set_shader_parameter("light_col", Vector3(tl.light.r, tl.light.g, tl.light.b))
	mat.set_shader_parameter("zone_c", _center(v.zone.center))
	mat.set_shader_parameter("zone_r", (v.zone.radius + 0.5) * C if v.zone.radius < 20 else 99999.0)
	mat.set_shader_parameter("wind", Vector2(v.wind).angle())
	mat.set_shader_parameter("fog_a", tl.fog_a * (1.8 if v.weather == "туман" else 1.0))
	frame.material.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	var lm: ShaderMaterial = lamp.material
	lm.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	lm.set_shader_parameter("unit", UNIT)
	lm.set_shader_parameter("lamp_px", center)
	lm.set_shader_parameter("ring_r", _ring_r(v))
	lm.set_shader_parameter("on", 1.0 if seeker else 0.0)
	lm.set_shader_parameter("light_col", Vector3(tl.light.r, tl.light.g, tl.light.b))


func _pips(n: int, total: int, on: String, off := "#4a4438") -> String:
	return "[color=%s]%s[/color][color=%s]%s[/color]" % [on, "●".repeat(clampi(n, 0, total)), off, "○".repeat(maxi(0, total - n))]


func _chip(text: String, col: Color) -> String:
	return "[bgcolor=#%s][color=#%s] %s [/color][/bgcolor] " % [Color(col, 0.22).to_html(), col.to_html(false), text]


const WIND_ARROW := {Vector2i(0, 1): "↓", Vector2i(0, -1): "↑", Vector2i(1, 0): "→", Vector2i(-1, 0): "←"}
const WEATHER_TEXT := {"ясно": "ясно", "туман": "густой туман: фонарь и чутьё −1", "дождь": "дождь: следы живут 2 хода", "листва": "сухая листва: рывок слышно", "вороны": "вороны: под кронами выдают"}


func _update_ui() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var kit: Dictionary = Content.ROLES.get(me.role_id, {name = "", text = ""})
	var seeker: bool = me.role == Match.Role.SEEKER
	var my_turn: bool = _pending().has(viewer)
	var name_col := "#e07a62" if seeker else ("#a6e0d8" if me.caught else "#8fb0d8")
	ui.head.text = "[font_size=17][color=%s]%s «%s»[/color][/font_size]" % [name_col, "Искатель" if seeker else ("Душа " + viewer if me.caught else "Прятун " + viewer), kit.name]
	var inv: Array = []
	for k in me.items:
		if me.items[k] > 0:
			inv.append("%s ×%d" % [Content.ITEMS[k].name, me.items[k]])
	ui.head.tooltip_text = "%s\nЦель: %s\nсила %d · ловкость %d · шаг %d кл. · монеты %d · очки %d\nснаряжение: %s" % [kit.text,
		"ловите прятунов и тушите огни — первым до %d очков" % v.win_score if seeker else "найти свечи и освящать камни — первыми до %d очков" % v.win_score,
		me.strength, me.agility, m.speed(m.players[viewer], order_extra.get("sprint", false)), me.coins, me.points, ", ".join(inv) if inv else "—"]
	var d := ""
	if me.caught:
		d = "[color=#9a9078]Вы — душа. Кликните клетку — живые увидят знак.[/color]"
	else:
		var bc: Color = BAND_COL.get(v.band, COL.muted)
		if seeker:
			d += "[font_size=16]%s[/font_size] [color=#9a9078]дух[/color]   " % _pips(me.spirit, v.spirit_max, "#e0603a")
		else:
			var fear_n: int = {"далеко": 1, "близко": 2, "рядом": 3}[v.band]
			d += "[font_size=16]%s[/font_size] [color=#9a9078]страх[/color]   " % _pips(fear_n, 3, "#" + bc.to_html(false))
		d += "[font_size=14]%s[/font_size] [color=#9a9078]силы %d/%d[/color]" % [_pips(me.stamina, v.stamina_max, "#d9a64a"), me.stamina, v.stamina_max]
		if not seeker:
			d += "   [color=#f6d06a]%s[/color][color=#9a9078]%s[/color]" % ["свеча ×%d" % me.relic if me.relic > 0 else "", "" if me.relic > 0 else "свечи нет"]
		var who := "прятун" if seeker else "искатель"
		d += "\n[color=#%s]● %s %s[/color] [color=#6a6252]%s[/color]" % [bc.to_html(false), who, {"далеко": "далеко", "близко": "близко", "рядом": "РЯДОМ"}[v.band], {"далеко": "6+ кл.", "близко": "3–5 кл.", "рядом": "1–2 кл."}[v.band]]
		var fx := ""
		if me.stunned > 0:
			fx += _chip("оглушён · %d" % me.stunned, COL.rust)
		if me.snared > 0:
			fx += _chip("в силке · %d" % me.snared, COL.rust)
		if me.hidden:
			fx += _chip("спрятан", COL.cold)
		if me.cloak_turns > 0:
			fx += _chip("плащ · %d" % me.cloak_turns, COL.cold)
		if me.oil_round == v.round and seeker:
			fx += _chip("масло: фонарь +1", COL.ochre)
		if me.relocate:
			fx += _chip("перебежка +%d" % Match.RELOCATE, COL.cold)
		if not seeker and not m.in_zone(me.pos):
			fx += _chip("вне зоны!", COL.rust)
		for k in ["trap", "snare", "decoy"]:
			if me.items.get(k, 0) > 0:
				fx += _chip("%s ×%d" % [Content.ITEMS[k].name.to_lower(), me.items[k]], COL.muted)
		if fx != "":
			d += "\n" + fx
	ui.dash.text = d
	ui.hint.text = "[color=#d9a64a]Дальше:[/color] " + _hint(v, my_turn)

	# выбор: перки или лавка
	for ch in ui.choices.get_children():
		ch.queue_free()
	if my_turn and not me.perk_choices.is_empty():
		for i in me.perk_choices.size():
			var k: int = i
			_button(ui.choices, "%d · %s" % [i + 1, me.perk_choices[i].name], func(): m.choose_perk(viewer, k); _redraw(), "Перк навсегда до конца партии.")
	elif my_turn and v.shops.has(me.pos):
		for i in _wares(me).size():
			var id: String = _wares(me)[i]
			var it: Dictionary = Content.ITEMS[id]
			var b := _button(ui.choices, ("✓ " if order_extra.get("buy", "") == id else "") + "%d · %s — %d мон." % [i + 1, it.name, it.price], func(): _toggle_buy(id), it.text + ". Покупка случится вместе с ходом.")
			b.disabled = me.coins < it.price

	# верхняя строка: ход · таймер · приказы · цель · огни · ветер
	var ph := m.phase
	var lbl := func(t: String) -> String: return "[font_size=11][color=#9a9078]%s[/color][/font_size]" % t
	var line := "%s [font_size=20][b]%d[/b][/font_size]    " % [lbl.call("ХОД"), v.turn]
	if ph == Match.Phase.ENCOUNTER:
		line += "[color=#e0603a]ВСТРЕЧА[/color]    "
	elif my_turn and timer_on:
		line += "[font_size=18][color=#%s]%d с[/color][/font_size]    " % [(COL.rust if phase_left < 6 else COL.paper).to_html(false), ceili(phase_left)]
	var alive_n := m.players.values().filter(func(p): return not p.caught).size()
	line += "%s %d/%d    " % [lbl.call("ПРИКАЗЫ"), m.orders.size(), alive_n]
	line += "%s [font_size=18][color=#d9734a]%d[/color] : [color=#d9a64a]%d[/color][/font_size] [color=#6a6252]до %d[/color]    " % [lbl.call("СЧЁТ ИСКАТЕЛЬ : ПРЯТУНЫ"), v.score_s, v.score_h, v.win_score]
	line += "%s %d/%d    " % [lbl.call("КАМНИ"), v.tasks.size(), v.tasks_total]
	for t in v.tasks:
		if t.done:
			var where: String = Match.DIRS[Match.direction(me.pos, t.pos)] if t.pos != me.pos else "здесь"
			if seeker:
				var ok_t: bool = t.eta <= t.burn
				line += "[color=#f08a3a]▲ %s %d[/color][color=%s]/%d[/color]  " % [where, t.burn, "#8fb0d8" if ok_t else "#b2553f", t.eta]
			else:
				line += "[color=#f08a3a]▲ %s · держать %d[/color]  " % [where, t.burn]
	if v.zone.radius < 20:
		line += "  [color=#b2553f]зона %d[/color]" % v.zone.radius
	ui.phase.text = line
	ui.phase.tooltip_text = "Ход: все отдают приказы тайно и одновременно, потом ход разыгрывается разом.\nОгни: горящие камни, направление и сколько ходов до освящения.\n" + WEATHER_TEXT.get(v.weather, v.weather)
	ui.tbar.visible = my_turn and timer_on
	ui.tbar.max_value = PHASE_TIME.get(ph, 20.0)
	ui.tbar.value = phase_left

	# панель действия: одно главное действие хода
	var alive: bool = not me.caught
	ui.bar.visible = true
	ui.wind.text = "[color=#8fb0d8]%s %s[/color] [color=#9a9078]· %s[/color]" % [WIND_ARROW[v.wind], v.wind_name, v.weather]
	ui.wind.tooltip_text = WEATHER_TEXT.get(v.weather, v.weather)
	for k in ACTS:
		var b: Button = ui.acts[k]
		var reason := _act_reason(k, v)
		b.visible = ACTS[k].side == -1 or ACTS[k].side == me.role
		b.disabled = not my_turn or reason != ""
		b.button_pressed = action == k
		var cnt := ""
		if k in ["snare", "decoy", "trap"]:
			cnt = " ×%d" % me.items[k]
		b.text = ("%s%s  %s" % [ACTS[k].name, cnt, ACTS[k].key]) if b.icon else ("%s %s%s  %s" % [ACT_ICON.get(k, "·"), ACTS[k].name, cnt, ACTS[k].key])
		b.visible = b.visible and alive
		b.tooltip_text = (ACTS[k].text % (Match.TASK_WORK if k == "ritual" else Match.SEAL) if "%d" in ACTS[k].text else ACTS[k].text) + ("" if reason == "" else "\n\nСейчас нельзя: " + reason)
	ui.go.text = ("Дальше ⏎" if me.caught else ("Сделать ход ⏎" if my_turn else ("Ждём остальных…" if alive else "Сделать ход ⏎")))
	ui.go.disabled = m.phase == Match.Phase.OVER or (alive and not my_turn)
	ui.sprint.visible = alive
	ui.sprint.disabled = not my_turn or me.stamina < Match.SPRINT_COST or me.snared > 0
	ui.sprint.text = ("◉ " if order_extra.get("sprint", false) else "○ ") + "Рывок −%d · Q" % Match.SPRINT_COST
	var usable := _usable(me)
	ui.use.visible = alive and not usable.is_empty()
	ui.use.disabled = not my_turn
	var u: String = order_extra.get("use", "")
	ui.use.text = ("◉ «%s» (U)" % Content.ITEMS[u].name) if u != "" else "Предмет (U)"
	ui.use.tooltip_text = "Использовать предмет в этом ходу (нажимайте, чтобы перебрать):\n" + "\n".join(["oil", "cloak", "herb"].filter(func(k): return Content.ITEMS[k].side == me.role).map(func(k): return "%s — %s" % [Content.ITEMS[k].name, Content.ITEMS[k].text]))
	ui.betray.visible = not seeker and alive and game_mode == "ffa"
	ui.betray.text = ("◉ Выдать %s (X)" % order_extra.betray) if order_extra.has("betray") else "Выдать (X)"

	# лента: три последних события
	var lt := "[font_size=11][color=#9a9078]ЧТО СЛУЧИЛОСЬ[/color][/font_size]"
	var shown: Array = log_lines.slice(-3)
	for i in shown.size():
		var e: Dictionary = shown[i]
		var a := 1.0 if i == shown.size() - 1 else (0.8 if i == shown.size() - 2 else 0.55)
		lt += "\n[color=#%s]%s  %s[/color]" % [Color(e.col, a).to_html(), e.icon, e.text]
	ui.log.text = lt
	ui.log.tooltip_text = "\n".join(log_lines.slice(-12).map(func(e): return "ход %d · %s" % [e.turn, e.text]))
	# голоса: уверенный — яркая рамка, догадка — тусклая
	for ch in ui.voices.get_children():
		ch.queue_free()
	for vo in v.voices.slice(0, 3):
		var pc := PanelContainer.new()
		var st := _box(Color(0.07, 0.065, 0.05, 0.9), COL.ochre if vo.sure else Color(COL.muted, 0.45), 8)
		st.set_corner_radius_all(10)
		st.set_border_width_all(2 if vo.sure else 1)
		pc.add_theme_stylebox_override("panel", st)
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.custom_minimum_size.x = 250
		r.text = "[font_size=11][color=#%s]%s[/color][/font_size]  [color=%s]%s[/color]" % [("d9a64a" if vo.sure else "9a9078"), vo.skill.to_upper(), "#f3d9a0" if vo.sure else "#cfc5aa", vo.text]
		pc.add_child(r)
		ui.voices.add_child(pc)
	# страх: края экрана цветом близости
	var bcol: Color = BAND_COL.get(v.band, COL.muted)
	fear.material.set_shader_parameter("col", bcol)
	fear.visible = not me.caught and v.band != ""
	_place_hud.call_deferred()
	hud.queue_redraw()
	ui.mini.queue_redraw()


func _hint(v: Dictionary, my_turn: bool) -> String:
	var me: Dictionary = v.me
	if m.phase == Match.Phase.OVER:
		return "партия окончена. «Новая партия» — сыграть ещё."
	if m.phase == Match.Phase.ENCOUNTER:
		return "встреча! Выберите действие в окне."
	if me.caught:
		return "вы — душа. Кликните клетку — живые прятуны увидят знак и услышат голос «Душа». «Дальше» — следующий ход."
	if not my_turn:
		return "ходят другие игроки…"
	if not me.perk_choices.is_empty():
		return "новый раунд — выберите перк кнопкой ниже (или он выберется сам при ходе)."
	match aim:
		"trap": return "кликните [b]соседнюю[/b] клетку — туда встанет капкан."
		"snare": return "кликните [b]соседнюю[/b] с целью клетку — туда встанет силок."
		"search": return "кликните клетку рядом с местом, куда идёте (или его самого) — её обыщете."
		"decoy": return "кликните клетку не дальше %d от себя — туда полетит приманка." % me.decoy_reach
	var plan: Array = []
	if target != me.pos:
		plan.append("идёте на %d кл." % Grid.dist(target, me.pos))
	var names := {sprint = "рывок", ritual = "ведёте обряд", hide = "прячетесь в стогу", attack = "нападаете при случае", trap = "ставите капкан", snare = "ставите силок", search = "обыскиваете клетку", decoy = "бросаете приманку"}
	for k in order_extra:
		if names.has(k):
			plan.append(names[k])
		elif k == "buy" or k == "use":
			plan.append(("покупаете «%s»" if k == "buy" else "используете «%s»") % Content.ITEMS[order_extra[k]].name)
		elif k == "betray":
			plan.append("выдаёте %s" % order_extra[k])
	var t := ""
	if me.role == Match.Role.SEEKER:
		var lead := ""
		var fires: Array = v.tasks.filter(func(x): return x.done)
		fires.sort_custom(func(a, b): return a.eta < b.eta)
		if not fires.is_empty():
			var f: Dictionary = fires[0]
			lead = ("[color=#e0603a]Огонь %s: освятится через %d, путь %d — успеваете, «Потушить» (E).[/color] " if f.eta <= f.burn else "[color=#b2553f]Огонь %s: освятится через %d, путь %d — не успеть.[/color] ") % [Match.DIRS[Match.direction(me.pos, f.pos)] if f.pos != me.pos else "здесь", f.burn, f.eta]
			if fires.size() > 1:
				lead += "Огней %d — выберите один. " % fires.size()
		elif v.band == "рядом" and not v.others.any(func(o): return o.role == Match.Role.HIDER and not o.caught):
			lead = "Круг «рядом», а в свете никого — обыщите стог (F). "
		t = lead + "кликните клетку в подсвеченной зоне. Улики: шум, тревоги ▲, вороны, следы."
	else:
		var stone: bool = v.tasks.any(func(x): return x.pos == me.pos and not x.done and not x.holy)
		var wax: Array = v.voices.filter(func(x): return x.skill == "Чутьё")
		if me.relic <= 0:
			t = ("[color=#f6d06a]%s[/color] " % wax[0].text if not wax.is_empty() else "") + "свечи нет — ищите тайник: стог, бурелом или крона, затем «Искать свечу» (G). Пустые тайники отмечаются крестом."
		elif stone:
			t = "вы у камня — «Обряд» (E), чтобы вести его этот ход (стоя на месте). Искатель увидит светящийся камень."
		elif m.grid.get_cell(me.pos) == Grid.Cell.HIDE or m.grid.get_cell(target) == Grid.Cell.HIDE:
			t = "стог — «Спрятаться» (Z): станете невидимы даже в свете фонаря."
		else:
			t = ("идите к найденному камню (белый ромб) и зажгите его. " if not v.tasks.filter(func(x): return not x.done and not x.holy).is_empty() else "камни ещё не найдены — разведывайте: найденные отмечаются на карте и миникарте. ") + "Огонь горит %d хода — уводите искателя от него." % Match.HOLD
		for o in v.others:
			if o.role == Match.Role.SEEKER and o.get("vulnerable", false):
				t = "[color=#d9a64a]Искатель уязвим — подойдите вплотную и «Напасть» (A)![/color] " + t
	if v.shops.has(me.pos):
		t = "вы в своей лавке — купите что-нибудь кнопкой ниже. " + t
	if not plan.is_empty():
		t += "\n[color=#e6dcc0]План: %s.[/color]" % ", ".join(plan)
	return t


func _toggle_buy(id: String) -> void:
	if order_extra.get("buy", "") == id:
		order_extra.erase("buy")
	else:
		order_extra.buy = id
	_redraw()


# ---------- ввод ----------

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed:
		if modal.visible and modal_choices.get_child_count() > 0:
			if ev.keycode >= KEY_1 and ev.keycode <= KEY_3:
				var opts: Array = Match.SEEKER_CHOICES if m.players[viewer].role == Match.Role.SEEKER else Match.HIDER_CHOICES
				_choose(opts[ev.keycode - KEY_1])
			return
		if modal.visible and ev.keycode in [KEY_ENTER, KEY_SPACE, KEY_KP_ENTER, KEY_ESCAPE]:
			_close_modal()
			return
		var me: Dictionary = m.players[viewer]
		var v := m.view_for(viewer)
		match ev.keycode:
			KEY_R:
				new_match(int(Time.get_unix_time_from_system()))
			KEY_P:
				paint.visible = not paint.visible
			KEY_C:
				free_cam = false
				zoom = 1.0
			KEY_M:
				ui.right.visible = not ui.right.visible
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				free_cam = true
				cam += Vector2({KEY_LEFT: Vector2i(-1, 0), KEY_RIGHT: Vector2i(1, 0), KEY_UP: Vector2i(0, -1), KEY_DOWN: Vector2i(0, 1)}[ev.keycode]) * C * 2
			KEY_H:
				_show_rules()
			KEY_W:
				_select("move")
			KEY_T:
				_select("trap")
			KEY_D:
				_select("decoy")
			KEY_F:
				_select("search")
			KEY_N:
				_select("snare")
			KEY_E:
				_select("douse" if me.role == Match.Role.SEEKER else "ritual")
			KEY_Z:
				_select("hide")
			KEY_G:
				_select("dig")
			KEY_A:
				_select("attack")
			KEY_Q:
				if ui.sprint.visible and not ui.sprint.disabled:
					_toggle("sprint")
			KEY_U:
				_cycle_use(me)
			KEY_X:
				_cycle_betray(me)
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				var i: int = ev.keycode - KEY_1
				if not me.perk_choices.is_empty():
					m.choose_perk(viewer, i)
				elif v.shops.has(me.pos) and i < _wares(me).size():
					_toggle_buy(_wares(me)[i])
			KEY_ENTER, KEY_SPACE, KEY_KP_ENTER:
				_confirm()
		_redraw()
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var before := board.to_local(ev.position)
		zoom = clampf(zoom * (1.12 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1 / 1.12), 0.6, 2.2)
		free_cam = true
		cam = before + (safe.get_center() - ev.position) / _scale()
		_camera(true)
	elif ev is InputEventMouseButton and ev.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		dragging = ev.pressed
	elif ev is InputEventMouseMotion and dragging:
		free_cam = true
		cam -= ev.relative / board.scale.x
		_camera(true)
	elif ev is InputEventMouseMotion:
		var lp := board.to_local(ev.position)
		var c := Vector2i(lp / C)
		var h := c if lp.x >= 0 and lp.y >= 0 and m.grid.inside(c) else Vector2i(-1, -1)
		if h != hover:
			hover = h
			top.queue_redraw()
		_place_tip(ev.position)
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		if modal.visible:
			return
		var lp := board.to_local(ev.position)
		var c := Vector2i(lp / C)
		if lp.x < 0 or lp.y < 0 or not m.grid.inside(c) or m.phase == Match.Phase.OVER:
			return
		if m.players[viewer].caught:
			var err := m.soul_signal(viewer, c)
			_feed("Вы подали знак." if err == "" else "Нельзя: " + err, "●", COL.soul)
		elif aim in ["trap", "snare", "search"]:
			var from: Vector2i = target       # ставят и обыскивают с клетки, куда придут
			var near: bool = Grid.dist(c, from) <= (0 if aim != "search" else 1) + (1 if aim != "search" else 0) and m.grid.passable(c)
			if aim == "snare" and c == from:
				near = false
			if near:
				order_extra[aim] = c
				aim = ""
			else:
				_feed("%s — только на соседнюю с местом хода клетку." % {"trap": "Капкан", "snare": "Силок", "search": "Обыск"}[aim], "·", COL.muted)
		elif aim == "decoy":
			if Grid.dist(c, m.players[viewer].pos) <= m.players[viewer].decoy_reach and m.grid.passable(c):
				order_extra.decoy = c
				aim = ""
			else:
				_feed("Приманка так далеко не долетит.", "·", COL.muted)
		elif _reachable().has(c):
			target = c
			if action == "ritual" or (action == "dig" and not (m.grid.get_cell(c) in [Grid.Cell.HIDE, Grid.Cell.RISKY, Grid.Cell.COVER])) or (action == "hide" and m.grid.get_cell(c) != Grid.Cell.HIDE) or (action == "douse" and not m.tasks.any(func(t): return t.done and t.pos == c)):
				action = "move"
		else:
			_feed("Туда за один ход не дойти: ваш шаг %d кл. (рывок Q — дальше)." % m.speed(m.players[viewer], order_extra.get("sprint", false)), "·", COL.muted)
		_redraw()


func _place_tip(at: Vector2) -> void:
	if hover.x < 0 or modal.visible:
		tip.visible = false
		return
	tip_text.text = _cell_info(hover)
	tip.reset_size()
	var p := at + Vector2(18, 18)
	var vs := get_viewport_rect().size
	if p.x + tip.size.x > vs.x:
		p.x = at.x - tip.size.x - 12
	if p.y + tip.size.y > vs.y:
		p.y = at.y - tip.size.y - 12
	tip.position = p
	tip.visible = true


## Что игрок знает о клетке — только из view_for().
func _cell_info(c: Vector2i) -> String:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var out: Array[String] = []
	for o in v.others:
		if o.pos == c:
			out.append(("Душа " if o.caught else "") + ("Искатель" if o.role == Match.Role.SEEKER else "Прятун ") + ("" if o.role == Match.Role.SEEKER else o.id) + ".")
	if c == me.pos:
		out.append("Это вы.")
	out.append(CELL_TEXT[m.grid.get_cell(c)])
	for t in v.tasks:
		if t.pos == c:
			if t.done:
				out.append("Камень: обряд завершён.")
			elif t.work > 0:
				out.append("Камень: идёт обряд (%d/%d) — его видят все." % [t.work, v.task_work])
			else:
				out.append("Камень: прятун ведёт здесь обряд %d хода подряд, стоя на месте. Каждый ход обряда виден искателю. Освящённый — +%d очка прятунам." % [v.task_work, Match.PTS.holy])
	if v.shops.has(c):
		out.append("Ваша лавка: встаньте сюда, чтобы купить снаряжение.")
	for t in v.tracks:
		if t.pos == c:
			out.append("След, свежесть %d%%. Чей — неизвестно; может оказаться приманкой." % roundi(t.strength * 100))
	if v.traps.has(c):
		out.append("Ваш капкан: если прятун пройдёт здесь, вы увидите тревогу.")
	if v.alarms.has(c):
		out.append("Тревога! Здесь только что был прятун.")
	if v.noises.has(c):
		out.append("Шум обряда где-то рядом.")
	if v.snares.has(c):
		out.append("Силок прятунов: искатель его не видит.")
	if v.crows.has(c):
		out.append("Вороны взлетели: под этой кроной кто-то есть.")
	for x in v.searched:
		if x.pos == c:
			out.append("Обыскано на ходу %d — было пусто." % x.turn)
	if v.signals.has(c):
		out.append("Знак души.")
	if v.decoys.has(c):
		out.append("Ваша приманка.")
	if v.zone.radius < 20 and not m.in_zone(c):
		out.append("Вне зоны: прятун, закончивший ход здесь, выдаёт себя.")
	if not me.caught and _pending().has(viewer) and m.grid.passable(c) and c != me.pos:
		var sp := m.speed(m.players[viewer], order_extra.get("sprint", false))
		var route := m.grid.path(me.pos, c, 99)
		var cost := 0
		for i in range(1, route.size()):
			cost += m.grid.cost(route[i])
		var head := "%d шаг%s · " % [cost, "" if cost == 1 else ("а" if cost < 5 else "ов")]
		if _reachable().has(c):
			var does := "клик — идти сюда"
			if m.tasks.any(func(t): return t.pos == c and t.done) and m.players[viewer].role == Match.Role.SEEKER:
				does = "клик — дойти и потушить (E)"
			elif m.grid.get_cell(c) == Grid.Cell.HIDE and m.players[viewer].role == Match.Role.HIDER:
				does = "клик — идти; «Спрятаться» (Z) или «Искать свечу» (G)"
			out.push_front(head + "дойдёте за ход · " + does)
		else:
			out.push_front(head + "за ход не дойти: ваш шаг %d%s" % [sp, "" if order_extra.get("sprint", false) else ", с рывком %d" % (sp + Match.SPRINT)])
	return "\n".join(out)


func _wares(me: Dictionary) -> Array:
	return Content.ITEMS.keys().filter(func(k): return Content.ITEMS[k].side == me.role)


func _usable(me: Dictionary) -> Array:
	return ["oil", "cloak", "herb"].filter(func(k): return Content.ITEMS[k].side == me.role and (me.items[k] > 0 or order_extra.get("buy", "") == k))


func _cycle_use(me: Dictionary) -> void:
	var usable := _usable(me)
	usable.append("")
	var cur: String = order_extra.get("use", "")
	var nxt: String = usable[(usable.find(cur) + 1) % usable.size()]
	if nxt == "":
		order_extra.erase("use")
	else:
		order_extra.use = nxt


func _cycle_betray(me: Dictionary) -> void:
	if game_mode != "ffa" or me.role != Match.Role.HIDER:
		return
	var allies: Array = m.view_for(viewer).others.filter(func(o): return o.role == Match.Role.HIDER and not o.caught).map(func(o): return o.id)
	allies.append("")
	var cur: String = order_extra.get("betray", "")
	var nxt: String = allies[(allies.find(cur) + 1) % allies.size()]
	if nxt == "":
		order_extra.erase("betray")
	else:
		order_extra.betray = nxt


func _reachable() -> Dictionary:
	var p: Dictionary = m.players[viewer]
	return m.grid.reach(p.pos, m.speed(p, order_extra.get("sprint", false))) if _pending().has(viewer) else {}


func _confirm() -> void:
	if modal.visible:
		_close_modal()
		return
	if m.phase == Match.Phase.OVER:
		return
	if m.players[viewer].caught:
		_advance()
		return
	if not _pending().has(viewer):
		return
	var o := {move = target}
	o.merge(order_extra)
	if action in ["ritual", "hide", "attack", "douse", "dig"]:
		o[action] = true
	elif action in ["snare", "decoy", "search", "trap"] and not order_extra.has(action):
		_feed("Сначала кликните клетку для «%s»." % ACTS[action].name, "·", COL.rust)
		_redraw()
		return
	var before := m.events.size()
	var err := m.submit(viewer, o)
	if err != "":
		_feed("Нельзя: " + err, "·", COL.rust)
		order_extra = {}
		action = "move"
	else:
		_collect(before)
	_advance()


# ---------- отрисовка: карта и кольцо фонаря (под светом) ----------

func _center(c: Vector2i) -> Vector2:
	return Vector2(c) * C + Vector2(C, C) / 2


func _h(a: int, b: int) -> float:
	return float(hash([a, b, m.seed_value]) % 10000) / 10000.0


func _draw_board() -> void:
	if tex.has("map"):
		board.draw_texture_rect(tex.map, Rect2(0, 0, MAPW, MAPW), false)
	else:
		_draw_flat_map()


func _draw_flat_map() -> void:
	board.draw_rect(Rect2(0, 0, MAPW, MAPW), COL.grass)
	for y in N:
		for x in N:
			var c := Vector2i(x, y)
			var r := Rect2(Vector2(c) * C, Vector2(C, C))
			match MAP[y][x]:
				"#": board.draw_rect(r.grow(-1), COL.roof)
				"~": board.draw_rect(r, COL.water)
				"r": board.draw_rect(r, Color(COL.risky, 0.8))
				"h":
					board.draw_circle(_center(c), C * 0.38, Color("#b08a4a"))
					board.draw_circle(_center(c) - Vector2(4, 4), C * 0.2, Color("#d2b06a"))
				"T":
					board.draw_circle(_center(c), C * 0.45, COL.tree)
					board.draw_circle(_center(c) - Vector2(5, 5), C * 0.25, COL.tree_hi)


# ---------- отрисовка: поверх света ----------

func _sprite(cv: CanvasItem, name: String, cell: Vector2i, angle: float, mod: Color, scale := 1.0, at := Vector2.INF) -> void:
	var c := _center(cell) if at == Vector2.INF else at
	if tex.has(name):
		var s := 56.0 * UNIT * scale       # спрайт запечён на 56 единиц концепта
		cv.draw_set_transform(c, angle)
		cv.draw_texture_rect(tex[name], Rect2(-s / 2, -s / 2, s, s), false, mod)
		cv.draw_set_transform(Vector2.ZERO)
		return
	match name:
		"footprint":
			cv.draw_circle(c + Vector2(-6, 4), 4, Color(0.07, 0.09, 0.06, mod.a * 0.85))
			cv.draw_circle(c + Vector2(6, -4), 4, Color(0.07, 0.09, 0.06, mod.a * 0.85))
		"task":
			cv.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(12, 0), c + Vector2(0, 14), c + Vector2(-12, 0)]), Color(COL.task, mod.a))
		"trap":
			cv.draw_arc(c, C * 0.28, 0, TAU, 12, COL.trap, 3.0)
		_:
			cv.draw_circle(c, C * 0.3, {seeker = COL.seeker, hider = COL.hider, soul = COL.soul}.get(name, COL.shop))


func _zone_rect(center: Vector2i, r: int) -> Rect2:
	var a := Vector2(center - Vector2i(r, r)).clamp(Vector2.ZERO, Vector2(N, N)) * C
	var b := Vector2(center + Vector2i(r + 1, r + 1)).clamp(Vector2.ZERO, Vector2(N, N)) * C
	return Rect2(a, b - a)


func _process(dt: float) -> void:
	if not m or not top:
		return
	var v := m.view_for(viewer)
	var busy := false
	# таймер фазы: истёк — отдаём текущий план (или выбор по умолчанию во встрече)
	var key := "%d:%d" % [m.turn, m.phase]
	if key != phase_key:
		phase_key = key
		phase_left = PHASE_TIME.get(m.phase, 20.0)
		free_cam = false
		_banner()
	if timer_on and not (modal.visible and modal_choices.get_child_count() == 0):
		if _pending().has(viewer) or not m.pending_encounter(viewer).is_empty():
			phase_left -= dt
			if phase_left <= 0.0:
				phase_left = 0.0
				if not m.pending_encounter(viewer).is_empty():
					_choose(Match.SEEKER_CHOICES[0] if m.players[viewer].role == Match.Role.SEEKER else Match.HIDER_CHOICES[0])
				else:
					_feed("Время вышло — ход отдан по текущему плану.", "⌛", COL.rust)
					_confirm()
			if Engine.get_process_frames() % 10 == 0:
				_update_ui()
	# фишки идут по клеткам пути
	for id in anim.keys():
		var pts: Array = anim[id]
		var to: Vector2 = pts[0]
		var p: Vector2 = disp.get(id, to)
		var step := dt * C * 7.0
		if p.distance_to(to) <= step:
			disp[id] = to
			pts.pop_front()
			if pts.is_empty():
				anim.erase(id)
		else:
			disp[id] = p.move_toward(to, step)
			facing[id] = Vector2i((to - p).sign()) if absf((to - p).x) > absf((to - p).y) * 2 or absf((to - p).y) > absf((to - p).x) * 2 else facing.get(id, Vector2i(0, -1))
		busy = true
	if not peek and not free_cam:
		cam = disp.get(viewer, _center(m.players[viewer].pos))
	_camera()
	if peek and Time.get_ticks_msec() > peek_until:
		peek = false
	var bn: float = 0.32 if v.band == "далеко" else (0.42 if v.band == "близко" else 0.5 + 0.2 * sin(Time.get_ticks_msec() / 160.0))
	fear.material.set_shader_parameter("k", bn)
	hud.queue_redraw()
	# зона сжимается плавно
	var zr: float = (v.zone.radius + 0.5) * C if v.zone.radius < 20 else 30.0 * C
	if zone_disp < 0:
		zone_disp = zr
	if absf(zone_disp - zr) > 0.5:
		zone_disp = lerpf(zone_disp, zr, minf(1.0, dt * 2.5))
		busy = true
	# молния
	if v.flash and flash_seen != m.turn:
		flash_seen = m.turn
		var tw := create_tween()
		tw.tween_property(flash_rect, "color:a", 0.75, 0.05)
		tw.tween_property(flash_rect, "color:a", 0.1, 0.12)
		tw.tween_property(flash_rect, "color:a", 0.55, 0.05)
		tw.tween_property(flash_rect, "color:a", 0.0, 0.6)
	for c in v.crows:
		if not crow_t.has(c):
			crow_t[c] = Time.get_ticks_msec()
	# дым гнётся по ветру
	for sm in get_tree().get_nodes_in_group("smoke"):
		sm.direction = Vector2(Vector2(v.wind) * 0.6 + Vector2(0, -1)).normalized()
	var lv := top.get_node_or_null("leaves")
	if lv:
		lv.direction = Vector2(v.wind)
	if busy or v.band == "рядом" or not crow_t.is_empty() or m.tasks.any(func(t): return t.done or t.holy or (t.work > 0 and not t.done)):
		top.queue_redraw()                       # анимации на поле


const MINI_COL := {".": Color("#3c4a33"), ":": Color("#6b5a3c"), "b": Color("#6b5a3c"), "T": Color("#1f3328"), "#": Color("#5a3e2a"), "d": Color("#5a3e2a"), "~": Color("#25383e"), "f": Color("#3b5258"), "r": Color("#4a4a2c"), "h": Color("#8a7a4a")}


func _draw_mini() -> void:
	if not m:
		return
	var v := m.view_for(viewer)
	var c: Control = ui.mini
	var k: float = minf(c.size.x, c.size.y) / N
	c.draw_set_transform(Vector2((c.size.x - k * N) / 2, 0))
	for y in N:
		for x in N:
			var known: bool = seen.has(Vector2i(x, y))
			c.draw_rect(Rect2(Vector2(x, y) * k, Vector2(k, k)), MINI_COL.get(MAP[y][x], COL.grass) if known else Color("#141410"))
	var dot := func(p: Vector2i, col: Color, r: float) -> void: c.draw_circle((Vector2(p) + Vector2(0.5, 0.5)) * k, r, col)
	for t in v.tasks:
		dot.call(t.pos, Color("#f2ead6") if t.holy else (Color("#f08a3a") if t.done else Color("#8a8270")), k * (0.5 if t.done or t.holy else 0.38))
	for s in v.shops:
		c.draw_rect(Rect2(Vector2(s) * k + Vector2(1, 1), Vector2(k - 2, k - 2)), COL.shop)
	for p in v.alarms:
		dot.call(p, Color("#e0603a"), k * 0.5)
		c.draw_arc((Vector2(p) + Vector2(0.5, 0.5)) * k, k * 0.95, 0, TAU, 16, Color("#e0603a"), 1.5)
	for p in v.noises:
		c.draw_arc((Vector2(p) + Vector2(0.5, 0.5)) * k, k * 0.8, 0, TAU, 16, COL.paper, 1.2)
	for p in v.crows + v.barks:
		dot.call(p, COL.muted, k * 0.35)
	for o in v.others:
		dot.call(o.pos, COL.seeker if o.role == Match.Role.SEEKER else (COL.soul if o.caught else COL.hider), k * 0.42)
	dot.call(v.me.pos, Color.WHITE, k * 0.5)
	dot.call(v.me.pos, COL.seeker if v.me.role == Match.Role.SEEKER else COL.hider, k * 0.32)
	var vs := get_viewport_rect().size
	var a := -board.position / board.scale.x / C
	c.draw_rect(Rect2(a * k, vs / board.scale.x / C * k).intersection(Rect2(Vector2.ZERO, Vector2(k, k) * N)), Color(COL.paper, 0.8), false, 1.5)
	c.draw_set_transform(Vector2.ZERO)


func _mini_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var k: float = minf(ui.mini.size.x, ui.mini.size.y) / N
		cam = (ev.position - Vector2((ui.mini.size.x - k * N) / 2, 0)) / k * C
		peek = true
		peek_until = Time.get_ticks_msec() + 2500


## Указатели к важному за краем экрана: тревоги, шум обряда, огни, вороны, лай, знаки душ.
func _draw_pointers() -> void:
	if not m:
		return
	var v := m.view_for(viewer)
	var vs := get_viewport_rect().size
	var me: Vector2i = v.me.pos
	var pts: Array = []
	for p in v.alarms:
		pts.append([p, Color("#e0603a"), "Тревога"])
	for t in v.tasks:
		if t.done:
			pts.append([t.pos, Color("#f08a3a"), ("Огонь · освятится через %d · путь %d" % [t.burn, t.eta]) if t.eta > 0 else "Огонь · %d" % t.burn])
	for p in v.noises:
		pts.append([p, COL.paper, "Шум обряда"])
	for p in v.crows:
		pts.append([p, COL.muted, "Вороны"])
	for p in v.barks:
		pts.append([p, COL.ochre, "Лай"])
	for p in v.signals:
		pts.append([p, COL.soul, "Знак души"])
	var inset := safe.grow_individual(-70, -30, -70 - ui.right.size.x * 0.0, -30)
	for it in pts:
		var sp: Vector2 = board.position + _center(it[0]) * board.scale.x
		if inset.grow(40).has_point(sp):
			continue
		var c := vs / 2
		var dir := (sp - c).normalized()
		var tt := INF                                  # луч из центра до рамки inset
		if dir.x != 0:
			tt = minf(tt, ((inset.end.x if dir.x > 0 else inset.position.x) - c.x) / dir.x)
		if dir.y != 0:
			tt = minf(tt, ((inset.end.y if dir.y > 0 else inset.position.y) - c.y) / dir.y)
		var at := c + dir * tt
		var col: Color = it[1]
		var text := "%s · %d кл." % [it[2], Grid.dist(it[0], me)]
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 34
		var r := Rect2(at - Vector2(w / 2, 13), Vector2(w, 26))
		r.position = r.position.clamp(Vector2(4, 4), vs - r.size - Vector2(4, 4))
		var st := _box(Color(0.07, 0.06, 0.05, 0.9), col, 0)
		st.set_corner_radius_all(13)
		hud.draw_style_box(st, r)
		var ac := r.position + Vector2(14, 13)
		hud.draw_colored_polygon(PackedVector2Array([ac + dir * 7, ac + dir.rotated(2.4) * 6, ac + dir.rotated(-2.4) * 6]), col)
		hud.draw_string(font, r.position + Vector2(26, 18), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col.lightened(0.2))


## Баннер смены фазы поверх поля.
func _banner() -> void:
	if not banner or m.phase == Match.Phase.OVER:
		return
	var txt: String = {Match.Phase.ORDERS: "Ход %d" % m.turn, Match.Phase.ENCOUNTER: "Встреча!"}.get(m.phase, "")
	var mine: bool = _pending().has(viewer) or not m.pending_encounter(viewer).is_empty()
	banner.text = txt + ("  —  ваш ход" if mine else "")
	banner.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.25)
	tw.tween_interval(0.9)
	tw.tween_property(banner, "modulate:a", 0.0, 0.5)


func _draw_top() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var t := top
	# зона хода: как в концепте — заливка .10/.05 и контур .6/.3, ближние ярче
	var reach := _reachable()
	for c in reach:
		var d := Grid.dist(c, me.pos)
		if d == 0:
			continue
		var near := 1.0 if d == 1 else 0.5
		var r := Rect2(Vector2(c) * C + Vector2(3, 3) * UNIT, Vector2(C, C) - Vector2(6, 6) * UNIT)
		t.draw_rect(r, Color8(240, 200, 130, int(255 * 0.10 * near)))
		t.draw_rect(r, Color8(240, 215, 160, int(255 * 0.6 * near)), false, 1.5 * UNIT)
	if not reach.is_empty() and target != me.pos:
		var r := Rect2(Vector2(target) * C + Vector2(3, 3) * UNIT, Vector2(C, C) - Vector2(6, 6) * UNIT)
		t.draw_rect(r, Color8(240, 200, 130, 70))
		t.draw_rect(r, Color("#f0d7a0"), false, 2.5)
	for tr in v.tracks:
		_sprite(t, "footprint", tr.pos, 0.0, Color(1, 1, 1, 0.25 + 0.75 * tr.strength), 0.75)
	for tk in v.tasks:
		if tk.work > 0 and not tk.done:      # обряд: сияние видно всем сквозь туман, дуга прогресса
			var pc := _center(tk.pos)
			var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 220.0)
			t.draw_circle(pc, C * 0.62, Color(COL.ochre, 0.18 * pulse))
			t.draw_arc(pc, C * 0.55, -PI / 2, -PI / 2 + TAU * float(tk.work) / v.task_work, 32, Color(COL.ochre, 0.95), 3.5, true)
			t.draw_arc(pc, C * 0.55, 0, TAU, 32, Color(COL.ochre, 0.25), 1.5, true)
		_sprite(t, "task", tk.pos, 0.0, Color(1, 1, 1, 0.45 if tk.sealed > 0 else 1.0), 0.85)
		if tk.done:                           # огонь: мерцает, видно всем
			var ms := Time.get_ticks_msec() / 1000.0
			var fl := 0.92 + 0.08 * sin(ms * 11.0 + tk.pos.x) + 0.05 * sin(ms * 23.0 + tk.pos.y)
			t.draw_circle(_center(tk.pos), C * 0.7, Color(1.0, 0.55, 0.2, 0.16 * fl))
			_sprite(t, "fire", tk.pos, 0.06 * sin(ms * 7.0 + tk.pos.x), Color(1, 1, 1, 0.95), 0.75 * fl, _center(tk.pos) - Vector2(0, C * 0.12))
			t.draw_string(font, _center(tk.pos) + Vector2(C * 0.28, C * 0.46), "%d" % tk.burn, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL.paper, 0.8))
		elif tk.holy:                         # освящён: ровный белый огонь
			var ms := Time.get_ticks_msec() / 1000.0
			t.draw_circle(_center(tk.pos), C * 0.6, Color(1.0, 0.95, 0.8, 0.14 + 0.04 * sin(ms * 2.0)))
			_sprite(t, "fire", tk.pos, 0.0, Color(1.0, 1.0, 0.9, 0.9), 0.5, _center(tk.pos) - Vector2(0, C * 0.1))
			t.draw_string(font, _center(tk.pos) + Vector2(C * 0.26, C * 0.46), "✦", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL.paper)
		elif tk.sealed > 0:
			t.draw_arc(_center(tk.pos), C * 0.42, 0, TAU, 24, Color(COL.muted, 0.6), 1.5, true)
			t.draw_string(font, _center(tk.pos) + Vector2(C * 0.28, C * 0.46), "✕%d" % tk.sealed, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL.muted, 0.9))
	for p in v.dug:                         # пустые тайники (видят прятуны)
		t.draw_line(_center(p) + Vector2(-7, -7), _center(p) + Vector2(7, 7), Color(COL.muted, 0.7), 2.0, true)
		t.draw_line(_center(p) + Vector2(7, -7), _center(p) + Vector2(-7, 7), Color(COL.muted, 0.7), 2.0, true)
	for s in v.shops:
		_sprite(t, "shop_seeker" if me.role == Match.Role.SEEKER else "shop_hider", s, 0.0, Color.WHITE, 0.9)
	for p in v.traps:
		_sprite(t, "trap", p, 0.0, Color.WHITE, 0.8)
	for p in v.decoys:
		_sprite(t, "decoy", p, 0.0, Color.WHITE, 0.7)
	for p in v.snares:                     # силок из genart
		_sprite(t, "snare", p, 0.0, Color.WHITE, 0.7)
	for x in v.searched:                   # пустой обыск: пунктир и номер хода
		var r := Rect2(Vector2(x.pos) * C + Vector2(5, 5), Vector2(C - 10, C - 10))
		t.draw_rect(r, Color(COL.paper, 0.35), false, 1.0)
		t.draw_string(font, r.position + Vector2(3, 12), "ход %d" % x.turn, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(COL.paper, 0.6))
	for p in crow_t.keys():                # вороны взлетают и улетают по ветру, хлопая крыльями
		var age: float = (Time.get_ticks_msec() - crow_t[p]) / 1000.0
		if age > 3.0 and not v.crows.has(p):
			crow_t.erase(p)
			continue
		for k in 3:
			var off := Vector2(-14 + k * 14, -6 * k) + (Vector2(v.wind) * 0.6 + Vector2(0, -1)) * C * minf(age, 2.5) * (0.7 + 0.2 * k)
			var flap := 0.7 + 0.3 * absf(sin(age * 14.0 + k))
			_sprite(t, "crow", p, Vector2(v.wind).angle() + PI / 2, Color(1, 1, 1, clampf(2.8 - age, 0.3, 1.0)), 0.42 * flap, _center(p) + off)
	for p in v.barks:                      # лай: дуги от будки
		var ms := Time.get_ticks_msec() / 1000.0
		for k in 3:
			var rr := C * (0.5 + fmod(ms * 0.8 + k * 0.33, 1.0) * 0.9)
			t.draw_arc(_center(p), rr, -0.9, 0.9, 12, Color(COL.ochre, 0.7 * (1.0 - fmod(ms * 0.8 + k * 0.33, 1.0))), 2.0, true)
			t.draw_arc(_center(p), rr, PI - 0.9, PI + 0.9, 12, Color(COL.ochre, 0.7 * (1.0 - fmod(ms * 0.8 + k * 0.33, 1.0))), 2.0, true)
	for o in v.others:
		_sprite(t, "soul" if o.caught else ("seeker" if o.role == Match.Role.SEEKER else "hider"), o.pos, _ang(o.id), Color(1, 1, 1, 0.8 if o.caught else 1.0), 1.0, disp.get(o.id, _center(o.pos)))
	_sprite(t, "soul" if me.caught else ("seeker" if me.role == Match.Role.SEEKER else "hider"), me.pos, _ang(viewer), Color.WHITE, 1.0, disp.get(viewer, _center(me.pos)))
	# метки событий
	for p in v.alarms:
		t.draw_arc(_center(p), C * 0.5, 0, TAU, 32, Color("#e0603a"), 3.0, true)
		t.draw_arc(_center(p), C * 0.62, 0, TAU, 32, Color(Color("#e0603a"), 0.4), 2.0, true)
	for p in v.noises:
		for k in 3:
			t.draw_arc(_center(p), C * (0.6 + k * 0.35), 0, TAU, 32, Color(COL.paper, 0.5 - k * 0.13), 1.5, true)
	for p in v.signals:
		t.draw_arc(_center(p), C * 0.4, 0, TAU, 24, COL.soul, 2.5, true)
	for k in ["trap", "decoy", "snare", "search"]:
		if order_extra.has(k):
			t.draw_arc(_center(order_extra[k]), C * 0.32, 0, TAU, 20, Color(COL.trap if k != "decoy" else COL.cold, 0.95), 2.5, true)
	if aim != "" and not order_extra.has(aim):  # куда можно применить: от клетки, куда идёте
		var from: Vector2i = me.pos if aim == "decoy" else target
		var reach_aim: int = me.decoy_reach if aim == "decoy" else 1
		var pulse := 0.45 + 0.25 * sin(Time.get_ticks_msec() / 200.0)
		for y in N:
			for x in N:
				var c := Vector2i(x, y)
				var d := Grid.dist(c, from)
				if d <= reach_aim and m.grid.passable(c) and not (aim in ["snare", "trap"] and d == 0):
					t.draw_rect(Rect2(Vector2(c) * C + Vector2(6, 6), Vector2(C - 12, C - 12)), Color(COL.trap if aim != "decoy" else COL.cold, pulse), false, 2.0)
	var z: Dictionary = v.zone
	if z.radius < 20 or zone_disp < 20 * C:
		t.draw_arc(_center(z.center), zone_disp, 0, TAU, 96, Color(COL.rust, 0.85), 2.5, true)
	if z.next < z.radius and v.turn % Match.ROUND_LEN == 0:   # последний ход раунда — куда сожмётся
		t.draw_arc(_center(z.center), (z.next + 0.5) * C, 0, TAU, 96, Color(COL.rust, 0.5), 1.5, true)
	if not me.caught and v.band != "":          # круг близости: теснее и горячее, когда соперник ближе
		var bc: Color = BAND_COL[v.band]
		var pulse := 1.0 if v.band != "рядом" else 0.65 + 0.35 * sin(Time.get_ticks_msec() / 160.0)
		var br: float = BAND_R[v.band] * C * (1.0 + 0.03 * sin(Time.get_ticks_msec() / 400.0))
		for k in 24:                            # пунктир
			var a0 := TAU * k / 24.0
			t.draw_arc(_center(me.pos), br, a0, a0 + TAU / 48.0, 6, Color(bc, 0.75 * pulse), 2.5 if v.band == "рядом" else 1.8, true)
	if hover.x >= 0:
		t.draw_rect(Rect2(Vector2(hover) * C + Vector2(1, 1), Vector2(C - 2, C - 2)), Color(1, 0.95, 0.85, 0.35), false, 1.0)
