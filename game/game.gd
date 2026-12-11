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
const MAPW := 12 * C
const MAP := [   # избы 4×3 и кроны деревьев крупнее клетки (блоки 2×2), как в концепте
	"........TT..",
	".####...TT..",
	".####.......",
	".####.~~~.h.",
	"......~~~.TT",
	"TTh...~~~.TT",
	"TT........h.",
	"......TT####",
	"..rr..TT####",
	"..rr....####",
	".T..TT..h...",
	"..h.TT......",
]
const TASKS := [Vector2i(11, 6), Vector2i(4, 0), Vector2i(7, 11), Vector2i(0, 7), Vector2i(3, 5)]   # камни; (3,5) — под прикрытием стога
const CELL_OF := {"#": Grid.Cell.WALL, "~": Grid.Cell.WALL, "T": Grid.Cell.COVER, "r": Grid.Cell.RISKY, "h": Grid.Cell.HIDE}
const SHOPS := {Vector2i(3, 8): Match.Role.HIDER, Vector2i(2, 9): Match.Role.SEEKER}
const SPAWN := {"S": Vector2i(6, 6), "H1": Vector2i(0, 0), "H2": Vector2i(10, 1), "H3": Vector2i(1, 10)}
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
var log_lines: Array[String] = []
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
var panel_bg: ColorRect
var scroll: ScrollContainer
var modal_scroll: ScrollContainer
var side := float(MAPW)          # сторона поля на экране
var top: Node2D
var frame: ColorRect
var ui := {}                      # элементы панели
var modal: PanelContainer
var modal_text: RichTextLabel
var modal_queue: Array[String] = []
var tip: PanelContainer
var tip_text: Label


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var arg := func(k: String, d: String) -> String: return args[args.find(k) + 1] if args.has(k) and args.find(k) + 1 < args.size() else d
	time_of_day = arg.call("time", "dusk")
	if not TIME_LIGHT.has(time_of_day):
		time_of_day = "dusk"
	game_mode = arg.call("mode", "team")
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
		_advance()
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
			hover = Vector2i(int(arg.call("hover", "0")) % 12, int(arg.call("hover", "0")) / 12)
			_redraw()
			_place_tip(board.to_global(_center(hover)))
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(args[args.find("shot") + 1])
		get_tree().quit()


# ---------- ассеты и слои ----------

## ponytail: PNG читаются напрямую с диска, без импорта Godot; для экспорта сборки — перевести на load() импортированных ресурсов.
func _load_assets() -> void:
	for name in ["map_day", "map_dusk", "seeker", "hider", "soul", "trap", "shop_seeker", "shop_hider", "task", "footprint", "decoy"]:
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
	panel_bg = ColorRect.new()
	panel_bg.color = COL.ink
	panel_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel_bg)
	board = Node2D.new()
	board.draw.connect(_draw_board)
	add_child(board)
	paint = _shader_rect("res://game/paint.gdshader")
	paint.visible = not tex.has("map")          # запечённый фон уже написан маслом
	_backbuffer()
	lamp = _shader_rect("res://game/lamp.gdshader")
	# как в концепте: свет ложится на траву, тропу и воду; избы и кроны деревьев рисуются поверх своими мазками
	var mask := Image.create(120, 120, false, Image.FORMAT_L8)        # 4 единицы концепта на пиксель
	var crowns := tree_crowns()
	for py in 120:
		for px in 120:
			var u := Vector2(px * 4 + 2, py * 4 + 2)
			var free: bool = MAP[py / 10][px / 10] != "#" and not crowns.any(func(t): return u.distance_to(t[0]) < t[1])
			mask.set_pixel(px, py, Color.WHITE if free else Color.BLACK)
	lamp.material.set_shader_parameter("mask", ImageTexture.create_from_image(mask))
	_backbuffer()
	light = _shader_rect("res://game/light.gdshader")
	top = Node2D.new()
	top.draw.connect(_draw_top)
	board.add_child(top)
	_backbuffer()
	frame = _shader_rect("res://game/frame.gdshader")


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
	for y in 12:
		for x in 12:
			if MAP[y][x] != "T" or used.has(Vector2i(x, y)):
				continue
			var big: bool = x < 11 and y < 11 and MAP[y][x + 1] == "T" and MAP[y + 1][x] == "T" and MAP[y + 1][x + 1] == "T"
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

	scroll = ScrollContainer.new()
	scroll.theme = theme
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var root := MarginContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m_side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + m_side, 18 if m_side != "top" else 14)
	scroll.add_child(root)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	root.add_child(col)
	for key in ["head", "status", "hint"]:
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(r)
		ui[key] = r
	ui.hint.add_theme_stylebox_override("normal", _box(Color("#221e17"), Color(COL.ochre, 0.35), 8))
	ui.choices = HFlowContainer.new()
	ui.choices.add_theme_constant_override("h_separation", 6)
	ui.choices.add_theme_constant_override("v_separation", 6)
	col.add_child(ui.choices)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	col.add_child(actions)
	ui.go = _button(actions, "Сделать ход ⏎", _confirm, "Отдать приказ. Все игроки вашей стороны ходят одновременно; потом ходит другая сторона.")
	ui.go.add_theme_color_override("font_color", COL.ochre)
	ui.trap = _button(actions, "Капкан (T)", func(): _set_aim("trap"), "Поставить капкан на соседнюю клетку. Если прятун пройдёт по нему, вы увидите тревогу на его месте.")
	ui.decoy = _button(actions, "Приманка (D)", func(): _set_aim("decoy"), "Бросить приманку: у искателя на этой клетке появится ложный свежий след, а голос «Слух» скажет о шорохе.")
	ui.use = _button(actions, "Предмет (U)", func(): _cycle_use(m.players[viewer]); _redraw(), "")
	ui.found = _button(actions, "При встрече: побег (F)", func(): on_found = "fight" if on_found == "flee" else "flee"; _redraw(), "Что делать, если искатель окажется рядом и вы выиграете инициативу.\nПобег — бросок на ловкость: выиграл — отбегаешь на 2 клетки, проиграл — дерёшься с помехой.\nБой — бросок на силу: выиграл — искатель оглушён на 2 хода, проиграл — пойман.")
	ui.betray = _button(actions, "Выдать (X)", func(): _cycle_betray(m.players[viewer]); _redraw(), "Только в режиме «каждый за себя»: искатель увидит, где стоит выбранный товарищ, а вы получите 2 очка.")
	ui.rules = _button(actions, "Правила (H)", func(): _show_rules(), "Как играть за вашу роль.")
	ui.again = _button(actions, "Новая партия (R)", func(): new_match(int(Time.get_unix_time_from_system())), "Новая карта событий и случайная роль.")
	for key in ["voices", "log"]:
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		col.add_child(r)
		ui[key] = r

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
	var ok := _button(mv, "Понятно ⏎", _close_modal, "")
	ok.size_flags_horizontal = Control.SIZE_SHRINK_END
	modal.visible = false
	add_child(modal)
	get_viewport().size_changed.connect(_layout)
	_layout()


## Адаптивная раскладка: широкий экран — поле слева, панель справа; узкий/высокий — панель под полем.
## Поле всегда целиком на экране, панель прокручивается.
func _layout() -> void:
	# базовый размер холста под ориентацию: текст не мельчает на высоких экранах
	var win := Vector2(get_window().size)
	var bw := clampf(win.x, 420.0, 720.0)
	var base := Vector2i(1152, 648) if win.x >= win.y * 1.2 else Vector2i(int(bw), int(bw * win.y / win.x))
	if get_window().content_scale_size != base:
		get_window().content_scale_size = base
		return                              # придёт новый size_changed
	var vs := get_viewport_rect().size
	var panel_rect: Rect2
	if vs.x >= vs.y * 1.2:
		side = minf(vs.y, vs.x - clampf(vs.x * 0.34, 340.0, 560.0))
		board.position = Vector2(0, (vs.y - side) / 2)
		panel_rect = Rect2(side, 0, vs.x - side, vs.y)
	else:
		side = minf(vs.x, vs.y * 0.58)
		board.position = Vector2((vs.x - side) / 2, 0)
		panel_rect = Rect2(0, side, vs.x, vs.y - side)
	board.scale = Vector2.ONE * side / MAPW
	panel_bg.position = panel_rect.position
	panel_bg.size = panel_rect.size
	scroll.get_child(0).custom_minimum_size.x = panel_rect.size.x - 15   # сначала сузить содержимое, иначе оно держит старую ширину
	scroll.position = panel_rect.position + Vector2(3, 0)
	scroll.size = panel_rect.size - Vector2(3, 0)
	_fit_modal()
	if m:
		_redraw()


func _fit_modal() -> void:
	var w := minf(side - 40, 640.0)
	modal_text.custom_minimum_size.x = w - 48
	modal_scroll.custom_minimum_size = Vector2(w - 44, minf(side - 130, modal_text.get_content_height() + 4))
	modal.reset_size()
	modal.size.x = w
	modal.position = board.position + Vector2((side - w) / 2, maxf(16, (side - modal.size.y) / 2))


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


func new_match(seed_value: int, forced := "") -> void:
	var g := Grid.new(12, 12)
	for y in 12:
		for x in 12:
			var ch: String = MAP[y][x]
			g.set_cell(Vector2i(x, y), CELL_OF.get(ch, Grid.Cell.OPEN))
	m = Match.new(g, seed_value, time_of_day, game_mode)
	rng.seed = seed_value
	var seeker_kits: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.SEEKER)
	var hider_kits: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.HIDER)
	for i in hider_kits.size():                 # перемешиваем своим rng — партия воспроизводима по зерну
		var j := rng.randi() % hider_kits.size()
		var tmp = hider_kits[i]
		hider_kits[i] = hider_kits[j]
		hider_kits[j] = tmp
	m.add_player("S", Match.Role.SEEKER, SPAWN.S, {role = seeker_kits[rng.randi() % seeker_kits.size()], strength = 12, agility = 11, endurance = 12})
	for i in 3:
		var id: String = IDS[i + 1]
		m.add_player(id, Match.Role.HIDER, SPAWN[id], {role = hider_kits[i], agility = 12 + rng.randi() % 3})
	m.set_tasks(TASKS)
	for c in SHOPS:
		m.set_shop(c, SHOPS[c])
	var me := pick_human(rng, forced)
	human = {me: true}
	viewer = me
	soul_seen = 0
	enc_seen = 0
	facing = {}
	last_pos = {}
	modal_queue.clear()
	var kit: Dictionary = Content.ROLES[m.players[me].role_id]
	log_lines = ["Вы — %s «%s»: %s." % ["искатель" if me == "S" else "прятун " + me, kit.name, kit.text]]
	paint.material.set_shader_parameter("seed", float(seed_value % 1000))
	light.material.set_shader_parameter("seed", float(seed_value % 97))
	if not rules_seen:
		rules_seen = true
		_show_rules()
	_advance()


## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
func _advance() -> void:
	var guard := 0
	while m.phase != Match.Phase.OVER and guard < 1000:
		guard += 1
		if m.players[viewer].caught and human.has(viewer) and m.phase == Match.Phase.HIDERS and soul_seen < m.turn and m.turn >= stop_turn:
			soul_seen = m.turn       # душа смотрит ход и может подать знак, «Дальше» — следующий
			break
		var pending := _pending()
		if pending.is_empty():
			break
		var id: String = pending[0]
		if human.get(id, false) and m.turn >= stop_turn:
			_reset_input()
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
		modal_queue.append("[font_size=22]%s[/font_size]\n\n%s%s\n\nНажмите «Новая партия» (R)." % [who + (" — лучший %s" % m.winner_id if m.winner_id != "" else ""),
			"[color=#d9a64a]Вы выиграли.[/color]" if mine else "[color=#b2553f]Вы проиграли.[/color]",
			"\nЗадачи прятунов: %d из %d. Ходов сыграно: %d." % [m.tasks_done, Match.TASKS_TO_WIN, m.turn]])
		_next_modal()
	_redraw()


func _pending() -> Array:
	var role := Match.Role.HIDER if m.phase == Match.Phase.HIDERS else Match.Role.SEEKER
	return m.players.values().filter(func(p): return p.role == role and not p.caught and not m.orders.has(p.id)).map(func(p): return p.id)


func _collect(before: int) -> void:
	for e in m.events.slice(before):
		if e.begins_with("встреча") or (e.contains("взял перк") and not e.begins_with(viewer + " ")) or (e.contains(" купил ") and not e.begins_with(viewer + " ")):
			continue                 # встречи — отдельным окном; чужие перки и покупки игрок не видит
		log_lines.append(_humanize(e))


## ponytail: журнал показывает события всех, включая имена прятунов; для сети — фильтровать по view_for.
func _humanize(e: String) -> String:
	if e.contains("выполнил задачу"):
		return "Выполнена задача (" + e.get_slice("(", 1)
	if e.begins_with("капкан"):
		return "Сработал капкан — на карте тревога."
	return e[0].to_upper() + e.substr(1) + "."


func _explain_encounters() -> void:
	while enc_seen < m.encounters.size():
		var e: Dictionary = m.encounters[enc_seen]
		enc_seen += 1
		if not human.has(viewer) or (viewer != e.seeker and viewer != e.hider):
			if human.has(viewer):
				log_lines.append("Встреча %s и %s: %s." % [e.seeker, e.hider, {caught = "прятун пойман", stunned = "искатель оглушён", escaped = "прятун сбежал"}[e.r.result]])
			continue
		modal_queue.append(_encounter_text(e))
	_next_modal()


func _encounter_text(e: Dictionary) -> String:
	var r: Dictionary = e.r
	var me_seeker: bool = viewer == e.seeker
	var t := "[font_size=22]Встреча: %s и %s[/font_size]\n" % [e.seeker, e.hider]
	t += "[color=#9a9078]Искатель оказался рядом (1 клетка) — бросаются кости d20.[/color]\n\n"
	t += "[b]1. Инициатива[/b] — d20 + ловкость. Кто выше, тот выбирает, что делать.\n"
	t += "Искатель %d, прятун %d." % r.initiative
	if e.tracked:
		t += " Искатель шёл по свежему следу — бросал [color=#d9a64a]с преимуществом[/color] (лучший из двух d20)."
	if e.ambushed:
		t += " Прятун не чуял искателя — бросал [color=#b2553f]с помехой[/color] (худший из двух d20)."
	t += "\n"
	var hider_first: bool = r.initiative[1] >= r.initiative[0]
	t += ("Прятун успел первым и выбрал «%s».\n\n" % ("побег" if r.choice == "flee" else "бой")) if hider_first else "Искатель успел первым — прятуну остаётся только драться.\n\n"
	if r.has("flee"):
		t += "[b]2. Побег[/b] — d20 + ловкость: прятун %d против искателя %d. " % r.flee
		t += "Прятун отбежал на 2 клетки.\n" if r.result == "escaped" else "Не убежал — дерётся уставшим, с помехой.\n"
	if r.has("fight"):
		t += "[b]%s. Бой[/b] — d20 + сила: искатель %d против прятуна %d.\n" % ["3" if r.has("flee") else "2", r.fight[0], r.fight[1]]
	t += "\n[font_size=18]"
	match r.result:
		"caught":
			t += "Прятун пойман и становится душой." + (" Ваша сила +1, +3 монеты." if me_seeker else " Вы — душа: видите искателя и подаёте знаки своим.")
		"stunned":
			t += "Искатель оглушён на 2 хода: скорость вдвое ниже." + (" Прятун +2 очка." if not me_seeker else "")
		"escaped":
			t += "Прятун сбежал."
	return t + "[/font_size]"


func _rules_text() -> String:
	var me: Dictionary = m.players[viewer]
	var kit: Dictionary = Content.ROLES[me.role_id]
	var t := ""
	if me.role == Match.Role.SEEKER:
		t = "[font_size=22]Вы — искатель «%s»[/font_size]\n[color=#9a9078]%s[/color]\n\n" % [kit.name, kit.text]
		t += "[b]Цель:[/b] поймать всех прятунов до конца 12-го хода. Если прятуны выполнят 3 задачи или доживут — победа за ними.\n\n"
		t += "[b]Ход:[/b] сначала прячутся прятуны, потом вы. Кликните клетку в подсвеченном ромбе, затем «Сделать ход».\n\n"
		t += "[b]Что вы видите:[/b] всё внутри круга фонаря. За кругом — только свежие следы. Надпись «Круг» говорит, как далеко ближайший прятун: [i]рядом[/i] ≤ 2 клеток, [i]близко[/i] ≤ 5, [i]далеко[/i].\n\n"
		t += "[b]Подсказки:[/b] голоса навыков (жёлтый — уверенный, никогда не лжёт; серый — догадка), тревоги капканов, шум от задач.\n\n"
		t += "[b]Встреча:[/b] закончите ход рядом с прятуном — будет бросок d20. Шли по свежему следу — бросаете с преимуществом.\n\n"
		t += "[b]Раунды:[/b] каждые 3 хода зона сужается (рыжая рамка), вы выбираете перк. Монеты: +1 за ход, +1 за тревогу, +3 за поимку — тратьте в своей лавке."
	else:
		t = "[font_size=22]Вы — прятун %s «%s»[/font_size]\n[color=#9a9078]%s[/color]\n\n" % [viewer, kit.name, kit.text]
		t += "[b]Цель:[/b] дожить до конца 12-го хода [i]или[/i] вместе выполнить 3 задачи (белые камни). Если поймают всех — победа искателя.\n\n"
		t += "[b]Ход:[/b] прятуны ходят одновременно, потом искатель. Кликните клетку, затем «Сделать ход».\n\n"
		t += "[b]Следы:[/b] каждый шаг оставляет след на 3 хода. В деревьях следов нет. Искатель видит свежие следы у своего круга.\n\n"
		t += "[b]Чутьё:[/b] вы видите искателя в радиусе %d клеток, голос «Страх» предупреждает о шагах.\n\n" % (Match.SENSE_BASE + me.sense)
		t += "[b]Встреча:[/b] если искатель рядом — бросок d20. Заранее выберите: побег или бой (кнопка «При встрече»).\n\n"
		t += "[b]Монеты:[/b] задача +2, бурелом +1. Лавка (синий навес) продаёт плащ, приманку, траву. [b]Зона:[/b] каждые 3 хода сужается — вне её вас выдаст."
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


func _set_aim(k: String) -> void:
	aim = k if aim != k else ""
	_redraw()


# ---------- обновление экрана ----------

func _redraw() -> void:
	for p in m.players.values():
		if last_pos.has(p.id) and last_pos[p.id] != p.pos:
			facing[p.id] = Match.direction(last_pos[p.id], p.pos)
		last_pos[p.id] = p.pos
	board.queue_redraw()
	top.queue_redraw()
	_update_light()
	_update_ui()


func _ang(id: String) -> float:
	return Vector2(facing.get(id, Vector2i(0, -1))).angle() + PI / 2


func _ring_r(v: Dictionary) -> float:
	return (v.lamp + 0.5) * C if v.lamp > 0 else (Match.SENSE_BASE + v.me.sense + 0.5) * C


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
	mat.set_shader_parameter("fog_a", tl.fog_a)
	mat.set_shader_parameter("light_col", Vector3(tl.light.r, tl.light.g, tl.light.b))
	var zr := _zone_rect(v.zone.center, mini(v.zone.radius, 20))
	mat.set_shader_parameter("zone_px", Vector4(zr.position.x, zr.position.y, zr.end.x, zr.end.y))
	frame.material.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	var lm: ShaderMaterial = lamp.material
	lm.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	lm.set_shader_parameter("unit", UNIT)
	lm.set_shader_parameter("lamp_px", center)
	lm.set_shader_parameter("ring_r", _ring_r(v))
	lm.set_shader_parameter("on", 1.0 if seeker else 0.0)
	lm.set_shader_parameter("light_col", Vector3(tl.light.r, tl.light.g, tl.light.b))


func _update_ui() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var kit: Dictionary = Content.ROLES.get(me.role_id, {name = "", text = ""})
	var seeker: bool = me.role == Match.Role.SEEKER
	var my_turn: bool = _pending().has(viewer)
	var tod: String = {"day": "день", "dusk": "сумерки", "night": "ночь"}[v.time]
	var head := "[font_size=21][color=%s]%s «%s»[/color][/font_size]\n" % [("#c0503c" if seeker else ("#a6e0d8" if me.caught else "#8fb0d8")), "Искатель" if seeker else ("Душа " + viewer if me.caught else "Прятун " + viewer), kit.name]
	head += "[color=#9a9078]Цель: %s[/color]" % ("поймать всех прятунов до конца 12-го хода" if seeker else ("помогать своим знаками" if me.caught else "дожить до 12-го хода или вместе выполнить %d задачи" % v.tasks_to_win))
	ui.head.text = head
	var zone_txt := "вся карта" if v.zone.radius > 20 else "%d кл. от центра" % v.zone.radius
	var st := "[color=#9a9078]Ход [color=#e6dcc0]%d[/color] из %d · раунд %d · %s · зона: %s · задачи %d/%d[/color]\n" % [v.turn, Match.MAX_TURNS, v.round, tod, zone_txt, v.tasks_done, v.tasks_to_win]
	if seeker:
		var bands := {"рядом": "ближайший прятун в 1–2 клетках", "близко": "ближайший прятун в 3–5 клетках", "далеко": "все прятуны дальше 5 клеток"}
		st += "[font_size=26][color=#d9a64a]Круг: %s[/color][/font_size]  [color=#9a9078]— %s[/color]\n" % [v.band, bands[v.band]]
	var inv: Array = []
	for k in me.items:
		if me.items[k] > 0:
			inv.append("%s ×%d" % [Content.ITEMS[k].name, me.items[k]])
	st += "Монеты [b]%d[/b] · очки %d · сила %d · ловкость %d · скорость %d кл.\nСнаряжение: %s" % [me.coins, me.points, me.strength, me.agility, m.speed(m.players[viewer]), ", ".join(inv) if inv else "—"]
	if me.stunned > 0:
		st += "\n[color=#b2553f]Оглушён ещё %d хода: скорость вдвое ниже.[/color]" % me.stunned
	ui.status.text = st
	ui.hint.text = "[color=#d9a64a]Сейчас:[/color] " + _hint(v, my_turn)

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

	# кнопки действий
	var alive: bool = not me.caught
	ui.go.text = ("Дальше ⏎" if me.caught else "Сделать ход ⏎")
	ui.go.disabled = m.phase == Match.Phase.OVER or (alive and not my_turn)
	ui.trap.visible = seeker
	ui.trap.disabled = not my_turn or me.items.trap <= 0
	ui.trap.text = ("◉ " if aim == "trap" or order_extra.has("trap") else "") + "Капкан ×%d (T)" % me.items.trap
	ui.decoy.visible = not seeker and alive
	ui.decoy.disabled = not my_turn or me.items.decoy <= 0
	ui.decoy.text = ("◉ " if aim == "decoy" or order_extra.has("decoy") else "") + "Приманка ×%d (D)" % me.items.decoy
	var usable := _usable(me)
	ui.use.visible = alive
	ui.use.disabled = not my_turn or usable.is_empty()
	var u: String = order_extra.get("use", "")
	ui.use.text = ("◉ Использовать «%s» (U)" % Content.ITEMS[u].name) if u != "" else "Предмет (U)"
	ui.use.tooltip_text = "Использовать предмет в этом ходу (нажимайте, чтобы перебрать):\n" + "\n".join(["oil", "cloak", "herb"].filter(func(k): return Content.ITEMS[k].side == me.role).map(func(k): return "%s — %s" % [Content.ITEMS[k].name, Content.ITEMS[k].text]))
	ui.found.visible = not seeker and alive
	ui.found.text = "При встрече: %s (F)" % ("бой" if on_found == "fight" else "побег")
	ui.betray.visible = not seeker and alive and game_mode == "ffa"
	ui.betray.text = ("◉ Выдать %s (X)" % order_extra.betray) if order_extra.has("betray") else "Выдать (X)"

	# голоса и журнал
	var vt := "[color=#9a9078]ГОЛОСА НАВЫКОВ[/color]  [color=#6a6252][font_size=12]жёлтый — уверен и прав, серый — догадка[/font_size][/color]\n"
	for vo in v.voices:
		vt += "[color=%s][b]%s[/b] — %s[/color]\n" % ["#d9a64a" if vo.sure else "#a59c88", vo.skill.to_upper(), vo.text]
	if v.voices.is_empty():
		vt += "[color=#6a6252]Тишина.[/color]\n"
	ui.voices.text = vt
	var lt := "[color=#9a9078]ЧТО ПРОИЗОШЛО[/color]\n"
	for line in log_lines.slice(-6):
		lt += "[color=#cfc5aa]· %s[/color]\n" % line
	ui.log.text = lt


func _hint(v: Dictionary, my_turn: bool) -> String:
	var me: Dictionary = v.me
	if m.phase == Match.Phase.OVER:
		return "партия окончена. «Новая партия» — сыграть ещё."
	if me.caught:
		return "вы — душа. Кликните клетку — живые прятуны увидят знак и услышат голос «Душа». «Дальше» — следующий ход."
	if not my_turn:
		return "ходят другие игроки…"
	if not me.perk_choices.is_empty():
		return "новый раунд — выберите перк кнопкой ниже (или он выберется сам при ходе)."
	if aim == "trap":
		return "кликните [b]соседнюю[/b] клетку — туда встанет капкан."
	if aim == "decoy":
		return "кликните клетку не дальше %d от себя — туда полетит приманка." % me.decoy_reach
	var plan: Array = []
	if target != me.pos:
		plan.append("идёте на %d кл." % Grid.dist(target, me.pos))
	for k in order_extra:
		plan.append({"trap": "ставите капкан", "decoy": "бросаете приманку", "buy": "покупаете «%s»" % Content.ITEMS.get(str(order_extra[k]), {name = ""}).name, "use": "используете «%s»" % Content.ITEMS.get(str(order_extra[k]), {name = ""}).name, "betray": "выдаёте %s" % order_extra[k]}[k])
	var t := ""
	if me.role == Match.Role.SEEKER:
		t = "кликните клетку в светлом ромбе — туда пойдёте. Ищите следы, тревоги ◯ и шум от задач."
	else:
		t = "кликните клетку, куда спрятаться. Деревья скрывают следы, белые камни — задачи."
	if v.shops.has(me.pos):
		t = "вы в своей лавке — купите что-нибудь кнопкой ниже. " + t
	if not plan.is_empty():
		t += "\n[color=#e6dcc0]План: %s.[/color] Затем «Сделать ход»." % ", ".join(plan)
	else:
		t += " Затем «Сделать ход» (можно и стоять на месте)."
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
			KEY_H:
				_show_rules()
			KEY_T:
				if not ui.trap.disabled and ui.trap.visible:
					_set_aim("trap")
			KEY_D:
				if not ui.decoy.disabled and ui.decoy.visible:
					_set_aim("decoy")
			KEY_F:
				on_found = "fight" if on_found == "flee" else "flee"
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
			log_lines.append("Вы подали знак." if err == "" else "Нельзя: " + err)
		elif aim == "trap":
			if Grid.dist(c, m.players[viewer].pos) == 1 and m.grid.passable(c):
				order_extra.trap = c
				aim = ""
			else:
				log_lines.append("Капкан — только на соседнюю проходимую клетку.")
		elif aim == "decoy":
			if Grid.dist(c, m.players[viewer].pos) <= m.players[viewer].decoy_reach and m.grid.passable(c):
				order_extra.decoy = c
				aim = ""
			else:
				log_lines.append("Приманка так далеко не долетит.")
		elif _reachable().has(c):
			target = c
		else:
			log_lines.append("Туда за один ход не дойти: ваша скорость %d кл." % m.speed(m.players[viewer]))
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
			out.append("Задача выполнена." if t.done else "Задача: прятун, вставший сюда, получает 2 монеты и 3 очка, но шум выдаёт место искателю. %d задачи — победа прятунов." % v.tasks_to_win)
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
		out.append("Шум: где-то рядом выполнили задачу.")
	if v.signals.has(c):
		out.append("Знак души.")
	if v.decoys.has(c):
		out.append("Ваша приманка.")
	var zr: int = v.zone.radius
	if zr < 20 and maxi(absi(c.x - v.zone.center.x), absi(c.y - v.zone.center.y)) > zr:
		out.append("Вне зоны: прятун, закончивший ход здесь, выдаёт себя.")
	if not me.caught and _pending().has(viewer) and m.grid.passable(c) and c != me.pos:
		var r := _reachable()
		out.append("Дойдёте за этот ход." if r.has(c) else "За один ход не дойти (скорость %d)." % m.speed(m.players[viewer]))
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
	return m.grid.reach(p.pos, m.speed(p)) if _pending().has(viewer) else {}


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
	var o := {move = target, on_found = on_found}
	o.merge(order_extra)
	var before := m.events.size()
	var err := m.submit(viewer, o)
	if err != "":
		log_lines.append("Нельзя: " + err)
		order_extra = {}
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
	for y in 12:
		for x in 12:
			var c := Vector2i(x, y)
			var r := Rect2(Vector2(c) * C, Vector2(C, C))
			match MAP[y][x]:
				"#": board.draw_rect(r.grow(-1), COL.roof)
				"~": board.draw_rect(r, COL.water)
				"r": board.draw_rect(r, Color(COL.risky, 0.8))
				"T":
					board.draw_circle(_center(c), C * 0.45, COL.tree)
					board.draw_circle(_center(c) - Vector2(5, 5), C * 0.25, COL.tree_hi)


# ---------- отрисовка: поверх света ----------

func _sprite(cv: CanvasItem, name: String, cell: Vector2i, angle: float, mod: Color, scale := 1.0) -> void:
	var c := _center(cell)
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
	var a := Vector2(center - Vector2i(r, r)).clamp(Vector2.ZERO, Vector2(12, 12)) * C
	var b := Vector2(center + Vector2i(r + 1, r + 1)).clamp(Vector2.ZERO, Vector2(12, 12)) * C
	return Rect2(a, b - a)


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
		_sprite(t, "task", tk.pos, 0.0, Color(1, 1, 1, 0.35 if tk.done else 1.0), 0.85)
	for s in v.shops:
		_sprite(t, "shop_seeker" if me.role == Match.Role.SEEKER else "shop_hider", s, 0.0, Color.WHITE, 0.9)
	for p in v.traps:
		_sprite(t, "trap", p, 0.0, Color.WHITE, 0.8)
	for p in v.decoys:
		_sprite(t, "decoy", p, 0.0, Color.WHITE, 0.7)
	for o in v.others:
		_sprite(t, "soul" if o.caught else ("seeker" if o.role == Match.Role.SEEKER else "hider"), o.pos, _ang(o.id), Color(1, 1, 1, 0.8 if o.caught else 1.0))
	_sprite(t, "soul" if me.caught else ("seeker" if me.role == Match.Role.SEEKER else "hider"), me.pos, _ang(viewer), Color.WHITE)
	# метки событий
	for p in v.alarms:
		t.draw_arc(_center(p), C * 0.5, 0, TAU, 32, Color("#e0603a"), 3.0, true)
		t.draw_arc(_center(p), C * 0.62, 0, TAU, 32, Color(Color("#e0603a"), 0.4), 2.0, true)
	for p in v.noises:
		for k in 3:
			t.draw_arc(_center(p), C * (0.6 + k * 0.35), 0, TAU, 32, Color(COL.paper, 0.5 - k * 0.13), 1.5, true)
	for p in v.signals:
		t.draw_arc(_center(p), C * 0.4, 0, TAU, 24, COL.soul, 2.5, true)
	for k in ["trap", "decoy"]:
		if order_extra.has(k):
			t.draw_arc(_center(order_extra[k]), C * 0.32, 0, TAU, 20, Color(COL.trap if k == "trap" else COL.cold, 0.95), 2.5, true)
	if aim != "":
		var reach_aim: int = 1 if aim == "trap" else me.decoy_reach
		for c in m.grid.reach(me.pos, 99):
			var d := Grid.dist(c, me.pos)
			if d > 0 and d <= reach_aim:
				t.draw_rect(Rect2(Vector2(c) * C + Vector2(6, 6), Vector2(C - 12, C - 12)), Color(COL.trap if aim == "trap" else COL.cold, 0.5), false, 1.5)
	var z: Dictionary = v.zone
	if z.radius < 20:
		t.draw_rect(_zone_rect(z.center, z.radius), Color(COL.rust, 0.85), false, 2.5)
	if z.next < z.radius and v.turn % Match.ROUND_LEN == 0:   # последний ход раунда — куда сожмётся
		t.draw_rect(_zone_rect(z.center, z.next), Color(COL.rust, 0.5), false, 1.5)
	if hover.x >= 0:
		t.draw_rect(Rect2(Vector2(hover) * C + Vector2(1, 1), Vector2(C - 2, C - 2)), Color(1, 0.95, 0.85, 0.35), false, 1.0)
