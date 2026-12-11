extends Node2D
## Играбельное поле. Рисует только то, что отдаёт view_for() игрока-человека.
## Слои: карта и фигуры (_draw) → «масло» (только без запечённого фона) → свет и туман войны
## → чёткий оверлей (клетки хода, прицел, круг, зона) и панель.
## Аргументы: `-- autoplay`, `-- shot <png>`, `seed <n>`, `as <id>`, `time day|dusk|night`, `mode team|ffa`, `skip <ход>`.

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Content := preload("res://core/content.gd")
const Bots := preload("res://game/bots.gd")

const C := 54            # клетка, px
const MAPW := 12 * C
const PANEL := 504
const MAP := [
	"............",
	"..##.....T..",
	"..##..T.....",
	"......~~~...",
	".T....~~~.T.",
	"......~~~...",
	"..T.........",
	"......T..##.",
	"..rr.....##.",
	"..rr..T.....",
	".T.......T..",
	"............",
]
const TASKS := [Vector2i(11, 6), Vector2i(4, 0), Vector2i(5, 11), Vector2i(0, 6)]
const SHOPS := {Vector2i(3, 8): Match.Role.HIDER, Vector2i(2, 9): Match.Role.SEEKER}
const SPAWN := {"S": Vector2i(6, 6), "H1": Vector2i(1, 1), "H2": Vector2i(10, 1), "H3": Vector2i(1, 10)}
const IDS := ["S", "H1", "H2", "H3"]

# Палитра «сумерки, охра» и цвета ролей из DESIGN.md
const COL := {
	grass = Color("#45553a"), grass2 = Color("#4b5b3e"), water = Color("#2b3f45"), roof = Color("#6b4a32"),
	tree = Color("#1f3328"), tree_hi = Color("#30483a"), risky = Color("#5b6236"),
	lamp = Color("#d99a45"), ink = Color("#1a1714"), paper = Color("#e6dcc0"), muted = Color("#9a9078"),
	ochre = Color("#d9a64a"), rust = Color("#b2553f"), cold = Color("#8fb0d8"),
	seeker = Color("#8e2e22"), hider = Color("#4a6a9a"), soul = Color("#a6e0d8"), trap = Color("#c9a830"),
	shop = Color("#ad66a0"), task = Color("#f2ead6"),
}

var m: Match
var rng := RandomNumberGenerator.new()
var human := {}
var viewer := "S"
var target := Vector2i(-1, -1)
var aim := ""                     # "trap" | "decoy" — что ставим кликом
var order_extra := {}             # trap/decoy/buy/use/betray к текущему ходу
var on_found := "flee"
var log_lines: Array[String] = []
var time_of_day := "dusk"
var game_mode := "team"
var paint: ColorRect
var light: ColorRect
var overlay: Node2D
var tex := {}                     # запечённые genart-ассеты, если есть
var font: Font
var soul_seen := 0               # ход, на котором душа-человек уже постояла
var stop_turn := 0                # `skip <n>`: боты играют и за человека до хода n — для снимков поздней партии


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var arg := func(k: String, d: String) -> String: return args[args.find(k) + 1] if args.has(k) and args.find(k) + 1 < args.size() else d
	time_of_day = arg.call("time", "dusk")
	game_mode = arg.call("mode", "team")
	_load_assets()
	_build_layers()
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Georgia", "PT Serif", "Noto Serif", "DejaVu Serif", "serif"])
	font = sys
	stop_turn = int(arg.call("skip", "0"))
	new_match(int(arg.call("seed", str(int(Time.get_unix_time_from_system())))), arg.call("as", ""))
	if args.has("autoplay"):
		human.clear()
		_advance()
		print("AUTOPLAY OK turns=%d winner=%s tasks=%d events=%d" % [m.turn, Match.Role.keys()[m.winner], m.tasks_done, m.events.size()])
		get_tree().quit(0 if m.phase == Match.Phase.OVER else 1)
	elif args.has("shot"):
		for i in 3:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(args[args.find("shot") + 1])
		get_tree().quit()


# ---------- ассеты и слои ----------

## ponytail: PNG читаются напрямую с диска, без импорта Godot; для экспорта сборки — перевести на load() импортированных ресурсов.
func _load_assets() -> void:
	for name in ["map_" + time_of_day, "map_dusk", "seeker", "hider", "soul", "trap", "shop_seeker", "shop_hider", "task", "footprint", "decoy"]:
		var path := ProjectSettings.globalize_path("res://assets/%s.png" % name)
		if FileAccess.file_exists(path) and not tex.has(name):
			var img := Image.load_from_file(path)
			if img:
				tex[name] = ImageTexture.create_from_image(img)
	if tex.has("map_" + time_of_day):
		tex.map = tex["map_" + time_of_day]
	elif tex.has("map_dusk"):
		tex.map = tex.map_dusk


func _build_layers() -> void:
	paint = _shader_rect("res://game/paint.gdshader")
	paint.visible = not tex.has("map")          # запечённый фон уже написан маслом
	light = _shader_rect("res://game/light.gdshader")
	overlay = Node2D.new()
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)


func _shader_rect(path: String) -> ColorRect:
	var r := ColorRect.new()
	r.size = Vector2(MAPW, MAPW)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(path)
	r.material = mat
	add_child(r)
	return r


# ---------- партия ----------

static func pick_human(r: RandomNumberGenerator, forced := "") -> String:
	return forced if IDS.has(forced) else IDS[r.randi() % IDS.size()]


func new_match(seed_value: int, forced := "") -> void:
	var g := Grid.new(12, 12)
	for y in 12:
		for x in 12:
			var ch: String = MAP[y][x]
			g.set_cell(Vector2i(x, y), {"#": Grid.Cell.WALL, "~": Grid.Cell.WALL, "T": Grid.Cell.COVER, "r": Grid.Cell.RISKY}.get(ch, Grid.Cell.OPEN))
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
	soul_seen = 0
	viewer = me
	var kit: Dictionary = Content.ROLES[m.players[me].role_id]
	log_lines = ["Вы — %s, %s «%s»: %s." % [me, "искатель" if me == "S" else "прятун", kit.name, kit.text]]
	if paint:
		paint.material.set_shader_parameter("seed", float(seed_value % 1000))
	_advance()


## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
func _advance() -> void:
	var guard := 0
	while m.phase != Match.Phase.OVER and guard < 1000:
		guard += 1
		if m.players[viewer].caught and human.has(viewer) and m.phase == Match.Phase.HIDERS and soul_seen < m.turn and m.turn >= stop_turn:
			soul_seen = m.turn       # душа смотрит ход и может подать знак, Enter — дальше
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
	_redraw()


func _pending() -> Array:
	var role := Match.Role.HIDER if m.phase == Match.Phase.HIDERS else Match.Role.SEEKER
	return m.players.values().filter(func(p): return p.role == role and not p.caught and not m.orders.has(p.id)).map(func(p): return p.id)


func _collect(before: int) -> void:
	const NAMES := {caught = "прятун пойман, стал душой", stunned = "искатель оглушён", escaped = "прятун сбежал"}
	for e in m.events.slice(before):
		var parts: PackedStringArray = e.split(" → ")
		log_lines.append(e if parts.size() < 2 else "%s: %s" % [parts[0], NAMES.get(parts[1].split(" ")[0], parts[1])])


func _reset_input() -> void:
	target = m.players[viewer].pos
	aim = ""
	order_extra = {}


func _redraw() -> void:
	queue_redraw()
	if overlay:
		overlay.queue_redraw()
	if light:
		_update_light()


func _update_light() -> void:
	var v := m.view_for(viewer)
	var mat: ShaderMaterial = light.material
	var lamp: int = v.lamp
	mat.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	mat.set_shader_parameter("lamp_px", Vector2(v.me.pos) * C + Vector2(C, C) / 2)
	mat.set_shader_parameter("lamp_r", (lamp + 0.5) * C if lamp > 0 else 0.0)
	var z: Dictionary = v.zone
	var zr := _zone_rect(z.center, mini(z.radius, 20))
	mat.set_shader_parameter("zone_px", Vector4(zr.position.x, zr.position.y, zr.end.x, zr.end.y))
	mat.set_shader_parameter("night", 1.0 if time_of_day == "night" else 0.0)


# ---------- ввод ----------

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed:
		var me: Dictionary = m.players[viewer]
		var v := m.view_for(viewer)
		match ev.keycode:
			KEY_R:
				new_match(int(Time.get_unix_time_from_system()))
			KEY_P:
				paint.visible = not paint.visible
			KEY_T:
				aim = "trap" if aim != "trap" else ""
			KEY_D:
				aim = "decoy" if aim != "decoy" else ""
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
				elif v.shops.has(me.pos):
					var wares := _wares(me)
					if i < wares.size():
						if order_extra.get("buy", "") == wares[i]:
							order_extra.erase("buy")
						else:
							order_extra.buy = wares[i]
			KEY_ENTER, KEY_SPACE, KEY_KP_ENTER:
				_confirm()
		_redraw()
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var c := Vector2i(ev.position / C)
		if not m.grid.inside(c) or m.phase == Match.Phase.OVER:
			return
		if m.players[viewer].caught:
			var err := m.soul_signal(viewer, c)
			log_lines.append("Знак подан." if err == "" else "Нельзя: " + err)
		elif aim == "trap" or aim == "decoy":
			order_extra[aim] = c
			aim = ""
		elif _reachable().has(c):
			target = c
		_redraw()


func _wares(me: Dictionary) -> Array:
	return Content.ITEMS.keys().filter(func(k): return Content.ITEMS[k].side == me.role)


func _cycle_use(me: Dictionary) -> void:
	var usable: Array = ["oil", "cloak", "herb"].filter(func(k): return Content.ITEMS[k].side == me.role and (me.items[k] > 0 or order_extra.get("buy", "") == k))
	usable.append("")
	var cur: String = order_extra.get("use", "")
	var nxt: String = usable[(usable.find(cur) + 1) % usable.size()]
	if nxt == "":
		order_extra.erase("use")
	else:
		order_extra.use = nxt


func _cycle_betray(me: Dictionary) -> void:
	if game_mode != "ffa" or me.role != Match.Role.HIDER:
		log_lines.append("Предательство — только в режиме «каждый за себя» (mode ffa).")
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
	if m.players[viewer].caught:
		_advance()
		return
	if m.phase == Match.Phase.OVER or not _pending().has(viewer):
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


# ---------- отрисовка: карта и фигуры (под шейдерами) ----------

func _center(c: Vector2i) -> Vector2:
	return Vector2(c) * C + Vector2(C, C) / 2


func _draw() -> void:
	var v := m.view_for(viewer)
	if tex.has("map"):
		draw_texture_rect(tex.map, Rect2(0, 0, MAPW, MAPW), false)
	else:
		_draw_flat_map()
	for t in v.tracks:
		_sprite("footprint", t.pos, 0.0, Color(1, 1, 1, 0.3 + 0.7 * t.strength), 0.7)
	for t in v.tasks:
		_sprite("task", t.pos, 0.0, Color(1, 1, 1, 0.35 if t.done else 1.0), 0.8)
	for s in v.shops:
		_sprite("shop_seeker" if v.me.role == Match.Role.SEEKER else "shop_hider", s, 0.0, Color.WHITE, 0.9)
	for p in v.traps:
		_sprite("trap", p, 0.0, Color.WHITE, 0.75)
	for p in v.decoys:
		_sprite("decoy", p, 0.0, Color.WHITE, 0.7)
	for o in v.others:
		_figure(o.pos, o.role, o.caught, v.me.pos)
	_figure(v.me.pos, v.me.role, v.me.caught, v.me.pos + Vector2i(0, -1))
	_panel(v)


func _draw_flat_map() -> void:
	draw_rect(Rect2(0, 0, MAPW, MAPW), COL.grass)
	for y in 12:
		for x in 12:
			var c := Vector2i(x, y)
			var r := Rect2(Vector2(c) * C, Vector2(C, C))
			if (x + y) % 2:
				draw_rect(r, COL.grass2)
			match MAP[y][x]:
				"#": draw_rect(r.grow(-1), COL.roof)
				"~": draw_rect(r, COL.water)
				"r": draw_rect(r, Color(COL.risky, 0.8))
				"T":
					draw_circle(_center(c), C * 0.45, COL.tree)
					draw_circle(_center(c) - Vector2(5, 5), C * 0.25, COL.tree_hi)


## Спрайт genart, если запечён; иначе простая форма.
func _sprite(name: String, cell: Vector2i, angle: float, mod: Color, scale := 1.0) -> void:
	var c := _center(cell)
	if tex.has(name):
		var s := C * 1.1 * scale
		draw_set_transform(c, angle)
		draw_texture_rect(tex[name], Rect2(-s / 2, -s / 2, s, s), false, mod)
		draw_set_transform(Vector2.ZERO)
		return
	match name:
		"footprint":
			draw_circle(c + Vector2(-6, 4), 4, Color(0.07, 0.09, 0.06, mod.a * 0.85))
			draw_circle(c + Vector2(6, -4), 4, Color(0.07, 0.09, 0.06, mod.a * 0.85))
		"task":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(12, 0), c + Vector2(0, 14), c + Vector2(-12, 0)]), Color(COL.task, mod.a))
		"shop_seeker", "shop_hider":
			draw_rect(Rect2(c - Vector2(15, 11), Vector2(30, 22)), COL.shop)
			draw_rect(Rect2(c - Vector2(17, 15), Vector2(34, 6)), COL.seeker if name == "shop_seeker" else COL.hider)
		"trap":
			draw_arc(c, C * 0.28, 0, TAU, 12, COL.trap, 3.0)
		"decoy":
			draw_circle(c, 7, COL.hider.lightened(0.4))


func _figure(pos: Vector2i, role: int, caught: bool, facing: Vector2i) -> void:
	var name := "soul" if caught else ("seeker" if role == Match.Role.SEEKER else "hider")
	var ang := Vector2(facing - pos).angle() + PI / 2 if facing != pos else 0.0
	if tex.has(name):
		_sprite(name, pos, ang, Color(1, 1, 1, 0.75 if caught else 1.0), 1.0)
		return
	var col: Color = COL.soul if caught else (COL.seeker if role == Match.Role.SEEKER else COL.hider)
	var c := _center(pos)
	draw_circle(c + Vector2(4, 4), C * 0.32, Color(0, 0, 0, 0.3))
	draw_set_transform(c, ang, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, C * 0.34, col)
	draw_set_transform(Vector2.ZERO)
	draw_circle(c, C * 0.15, col.darkened(0.35))
	if role == Match.Role.SEEKER and not caught:
		draw_circle(c + Vector2(C * 0.38, -2), 5, COL.lamp)


# ---------- оверлей: чёткие подсказки хода поверх света ----------

func _draw_overlay() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var line := Color(0.95, 0.86, 0.66, 0.9)
	for c in _reachable():
		var d := Grid.dist(c, me.pos)
		if d > 0:
			overlay.draw_rect(Rect2(Vector2(c) * C + Vector2(4, 4), Vector2(C - 8, C - 8)), Color(line, 0.55 if d == 1 else 0.3), false, 1.5)
	if _pending().has(viewer) and target != me.pos:
		overlay.draw_rect(Rect2(Vector2(target) * C + Vector2(4, 4), Vector2(C - 8, C - 8)), Color(line, 0.22))
	if v.lamp > 0:
		overlay.draw_arc(_center(me.pos), (v.lamp + 0.5) * C, 0, TAU, 128, Color(COL.lamp, 0.75), 2.0)
	var z: Dictionary = v.zone
	if z.radius < 20:
		overlay.draw_rect(_zone_rect(z.center, z.radius), Color(COL.rust, 0.8), false, 2.5)
	if z.next < z.radius and v.turn % Match.ROUND_LEN == 0:   # последний ход раунда — показываем, куда сожмётся
		overlay.draw_rect(_zone_rect(z.center, z.next), Color(COL.rust, 0.45), false, 1.5)
	for p in v.alarms:
		overlay.draw_arc(_center(p), C * 0.48, 0, TAU, 32, Color.ORANGE_RED, 3.0)
	for p in v.noises:
		for k in 3:
			overlay.draw_arc(_center(p), C * (0.6 + k * 0.35), 0, TAU, 32, Color(COL.paper, 0.45 - k * 0.12), 1.5)
	for p in v.signals:
		overlay.draw_arc(_center(p), C * 0.4, 0, TAU, 24, COL.soul, 2.5)
	for k in ["trap", "decoy"]:
		if order_extra.has(k):
			overlay.draw_arc(_center(order_extra[k]), C * 0.3, 0, TAU, 16, Color(COL.trap if k == "trap" else COL.cold, 0.9), 2.0)
	if m.phase == Match.Phase.OVER:
		overlay.draw_rect(Rect2(0, MAPW / 2 - 40, MAPW, 80), Color(COL.ink, 0.85))
		var who := "Победили искатели" if m.winner == Match.Role.SEEKER else "Победили прятуны"
		if m.winner_id != "":
			who += " — лучший %s" % m.winner_id
		overlay.draw_string(font, Vector2(24, MAPW / 2 + 10), who + ". R — новая партия", HORIZONTAL_ALIGNMENT_LEFT, MAPW - 48, 24, COL.paper)


func _zone_rect(center: Vector2i, r: int) -> Rect2:
	var a := Vector2(center - Vector2i(r, r)).clamp(Vector2.ZERO, Vector2(12, 12)) * C
	var b := Vector2(center + Vector2i(r + 1, r + 1)).clamp(Vector2.ZERO, Vector2(12, 12)) * C
	return Rect2(a, b - a)


# ---------- панель в духе Disco Elysium ----------

func _t(at: Vector2, s: String, size := 15, col: Color = COL.paper) -> float:
	var w := PANEL - 48
	draw_multiline_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, w, size, -1, col)
	return at.y + font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, w, size).y + 6


func _panel(v: Dictionary) -> void:
	var x := float(MAPW)
	var me: Dictionary = v.me
	draw_rect(Rect2(x, 0, PANEL, MAPW), COL.ink)
	draw_rect(Rect2(x, 0, 4, MAPW), Color(COL.ochre, 0.5))
	var L := x + 24
	var kit: Dictionary = Content.ROLES.get(me.role_id, {name = "", text = ""})
	var seeker: bool = me.role == Match.Role.SEEKER
	var y := 34.0
	y = _t(Vector2(L, y), "%s · %s «%s»" % [viewer, "ИСКАТЕЛЬ" if seeker else ("ДУША" if me.caught else "ПРЯТУН"), kit.name], 20, COL.rust if seeker else COL.cold)
	var tod: String = {"day": "день", "dusk": "сумерки", "night": "ночь"}[v.time]
	y = _t(Vector2(L, y), "Ход %d/%d · раунд %d · %s · %s" % [v.turn, Match.MAX_TURNS, v.round, tod, "команда" if v.mode == "team" else "каждый за себя"], 13, COL.muted)
	var phase_name: String = {Match.Phase.HIDERS: "прячутся прятуны", Match.Phase.SEEKERS: "ищет искатель", Match.Phase.OVER: "партия окончена"}[v.phase]
	y = _t(Vector2(L, y), "Фаза: %s · зона %s → %s · задачи %d/%d" % [phase_name, "вся" if v.zone.radius > 20 else str(v.zone.radius), "вся" if v.zone.next > 20 else str(v.zone.next), v.tasks_done, v.tasks_to_win], 13, COL.muted)
	y += 6
	if seeker:
		y = _t(Vector2(L, y), "Круг: " + v.band, 26, COL.ochre)
	y = _t(Vector2(L, y), "Монеты %d · очки %d · сила %d ловк %d вын %d%s" % [me.coins, me.points, me.strength, me.agility, me.endurance, (" · чутьё %d" % me.sense) if not seeker else ""], 13, COL.paper)
	var inv: Array = []
	for k in me.items:
		if me.items[k] > 0:
			inv.append("%s ×%d" % [Content.ITEMS[k].name, me.items[k]])
	y = _t(Vector2(L, y), "Снаряжение: " + (", ".join(inv) if inv else "—"), 13, COL.paper)
	if me.stunned > 0:
		y = _t(Vector2(L, y), "Оглушён: скорость снижена", 14, COL.rust)
	var plan: Array = []
	for k in order_extra:
		var val := str(order_extra[k])
		var item_name: String = Content.ITEMS.get(val, {name = val}).name
		plan.append({"trap": "капкан", "decoy": "приманка", "buy": "купить «%s»" % item_name, "use": "использовать «%s»" % item_name, "betray": "выдать %s" % val}[k])
	if not seeker and not me.caught:
		plan.append("при встрече: " + ("бой" if on_found == "fight" else "побег"))
	if aim != "":
		plan.append("кликните, куда — %s" % {"trap": "капкан", "decoy": "приманку"}[aim])
	if not plan.is_empty():
		y = _t(Vector2(L, y), "В этом ходу: " + ", ".join(plan), 13, COL.ochre)
	y += 4
	if not me.perk_choices.is_empty():
		y = _t(Vector2(L, y), "НОВЫЙ РАУНД — выберите перк:", 14, COL.ochre)
		for i in me.perk_choices.size():
			y = _t(Vector2(L + 10, y), "%d — %s" % [i + 1, me.perk_choices[i].name], 14, COL.paper)
	elif v.shops.has(me.pos):
		y = _t(Vector2(L, y), "ЛАВКА — купить:", 14, COL.shop.lightened(0.3))
		var wares := _wares(me)
		for i in wares.size():
			var it: Dictionary = Content.ITEMS[wares[i]]
			y = _t(Vector2(L + 10, y), "%d — %s (%d) — %s" % [i + 1, it.name, it.price, it.text], 13, COL.paper if me.coins >= it.price else COL.muted)
	y += 6
	y = _t(Vector2(L, y), "ГОЛОСА", 13, COL.muted)
	for vo in v.voices:
		y = _t(Vector2(L, y), "%s — %s" % [vo.skill.to_upper(), vo.text], 15, COL.ochre if vo.sure else Color(COL.paper, 0.7))
	if v.voices.is_empty():
		y = _t(Vector2(L, y), "Тишина.", 15, Color(COL.paper, 0.5))
	y += 6
	y = _t(Vector2(L, y), "ЖУРНАЛ", 13, COL.muted)
	for line in log_lines.slice(-5):
		y = _t(Vector2(L, y), line, 13, Color(COL.paper, 0.85))
	var keys := "Клик — шаг · Enter — ход · T капкан · D приманка · U предмет · F бой/побег · 1–5 перк/лавка · X выдать (ffa) · R заново · P масло" if not me.caught else "Вы — душа: клик — знак своим · Enter — дальше · R заново"
	draw_multiline_string(font, Vector2(L, MAPW - 44), keys, HORIZONTAL_ALIGNMENT_LEFT, PANEL - 48, 12, -1, COL.muted)
