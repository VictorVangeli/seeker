extends Node2D
## Играбельное поле за одним экраном. Рисует только то, что отдаёт view_for() текущего игрока.
## Управление: клик по клетке — куда идти; T — режим ловушки (клик рядом с собой);
## F — прятун: бой/побег при встрече; Enter/Пробел — подтвердить ход; R — новая партия.
## Аргументы: `-- autoplay` (боты за всех, без окна), `-- shot <файл.png>` (снимок и выход).

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Bots := preload("res://game/bots.gd")

const C := 48            # размер клетки, px
const PANEL := 320       # ширина панели справа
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

# Палитра «сумерки, охра» и цвета ролей из DESIGN.md
const COL := {
	grass = Color("#45553a"), grass2 = Color("#4b5b3e"), path = Color("#6b5a3e"), water = Color("#2b3f45"),
	roof = Color("#6b4a32"), tree = Color("#1f3328"), tree_hi = Color("#30483a"), risky = Color("#5b6236"),
	fog = Color("#a9b4ad"), lamp = Color("#d99a45"), panel = Color("#1b1f1c"), text = Color("#e6dcc0"),
	muted = Color("#9a9682"),
	seeker = Color("#8e2e22"), hider = Color("#4a6a9a"), soul = Color("#a6e0d8"), trap = Color("#c9a830"),
	shop = Color("#ad66a0"), task = Color("#f2ead6"),
}

var m: Match
var rng := RandomNumberGenerator.new()
const IDS := ["S", "H1", "H2", "H3"]
var human := {}                   # id -> true, если этим игроком управляет человек
var viewer := "S"                 # чьими глазами рисуем
var target := Vector2i(-1, -1)
var trap_mode := false
var trap_cell := Vector2i(-1, -1)
var on_found := "flee"
var handoff := false              # экран «передайте ход», если людей больше одного
var log_lines: Array[String] = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_add_paint_layer()
	var seed_value := int(args[args.find("seed") + 1]) if args.has("seed") else int(Time.get_unix_time_from_system())
	new_match(seed_value, args[args.find("as") + 1] if args.has("as") else "")
	if args.has("autoplay"):
		human.clear()
		_advance()
		print("AUTOPLAY OK turns=%d winner=%s events=%d" % [m.turn, Match.Role.keys()[m.winner], m.events.size()])
		get_tree().quit(0 if m.phase == Match.Phase.OVER else 1)
	elif args.has("shot"):
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(args[args.find("shot") + 1])
		get_tree().quit()


## Кем играет человек: случайная роль из IDS (1 из 4 — искатель), если не задана явно.
static func pick_human(r: RandomNumberGenerator, forced := "") -> String:
	return forced if IDS.has(forced) else IDS[r.randi() % IDS.size()]


func new_match(seed_value: int, forced := "") -> void:
	var g := Grid.new(12, 12)
	for y in 12:
		for x in 12:
			var ch: String = MAP[y][x]
			g.set_cell(Vector2i(x, y), {"#": Grid.Cell.WALL, "~": Grid.Cell.WALL, "T": Grid.Cell.COVER, "r": Grid.Cell.RISKY}.get(ch, Grid.Cell.OPEN))
	m = Match.new(g, seed_value)
	rng.seed = seed_value
	m.add_player("S", Match.Role.SEEKER, Vector2i(6, 6), {strength = 12, agility = 11, endurance = 12})
	m.add_player("H1", Match.Role.HIDER, Vector2i(1, 1), {agility = 14})
	m.add_player("H2", Match.Role.HIDER, Vector2i(10, 1), {strength = 13})
	m.add_player("H3", Match.Role.HIDER, Vector2i(1, 10), {sense = 1})
	var me := pick_human(rng, forced)
	human = {me: true}
	viewer = me
	log_lines = ["Партия началась. Вы — %s (%s)." % [me, "искатель" if me == "S" else "прятун"]]
	if paint:
		paint.material.set_shader_parameter("seed", float(seed_value % 1000))
	_advance()


## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
func _advance() -> void:
	var guard := 0
	while m.phase != Match.Phase.OVER and guard < 1000:
		guard += 1
		var pending := _pending()
		if pending.is_empty():
			break
		var id: String = pending[0]
		if human.get(id, false):
			if id != viewer and human.values().count(true) > 1:
				handoff = true
			viewer = id
			_reset_input()
			break
		var before := m.events.size()
		var o := Bots.hider_order(m, id, rng) if m.players[id].role == Match.Role.HIDER else Bots.seeker_order(m, id, rng)
		m.submit(id, o)
		_collect(before)
	if m.phase == Match.Phase.OVER:
		log_lines.append("Партия окончена: победили %s." % ("искатели" if m.winner == Match.Role.SEEKER else "прятуны"))
	queue_redraw()


func _pending() -> Array:
	var role := Match.Role.HIDER if m.phase == Match.Phase.HIDERS else Match.Role.SEEKER
	return m.players.values().filter(func(p): return p.role == role and not p.caught and not m.orders.has(p.id)).map(func(p): return p.id)


func _collect(before: int) -> void:
	const NAMES := {caught = "прятун пойман, стал душой", stunned = "искатель оглушён", escaped = "прятун сбежал"}
	for e in m.events.slice(before):
		var parts: PackedStringArray = e.split(" → ")
		log_lines.append(e if parts.size() < 2 else "%s: %s" % [parts[0], NAMES.get(parts[1].split(" ")[0], parts[1])])


var paint: ColorRect


## Живописный проход поверх поля (панель не задевает): game/paint.gdshader.
func _add_paint_layer() -> void:
	paint = ColorRect.new()
	paint.size = Vector2(12 * C, 12 * C)
	paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://game/paint.gdshader")
	paint.material = mat
	add_child(paint)


func _reset_input() -> void:
	target = m.players[viewer].pos
	trap_mode = false
	trap_cell = Vector2i(-1, -1)


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed:
		match ev.keycode:
			KEY_R:
				new_match(int(Time.get_unix_time_from_system()))
			KEY_P:
				paint.visible = not paint.visible
			KEY_T:
				trap_mode = not trap_mode
			KEY_F:
				on_found = "fight" if on_found == "flee" else "flee"
			KEY_ENTER, KEY_SPACE, KEY_KP_ENTER:
				if handoff:
					handoff = false
				else:
					_confirm()
		queue_redraw()
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and not handoff:
		var c := Vector2i(ev.position / C)
		if not m.grid.inside(c) or m.phase == Match.Phase.OVER:
			return
		if trap_mode:
			trap_cell = c
			trap_mode = false
		elif _reachable().has(c):
			target = c
		queue_redraw()


func _reachable() -> Dictionary:
	var p: Dictionary = m.players[viewer]
	return m.grid.reach(p.pos, m.speed(p)) if _pending().has(viewer) else {}


func _confirm() -> void:
	if m.phase == Match.Phase.OVER or not _pending().has(viewer):
		return
	var o := {move = target, on_found = on_found}
	if trap_cell.x >= 0:
		o.trap = trap_cell
	var before := m.events.size()
	var err := m.submit(viewer, o)
	if err != "":
		log_lines.append("Нельзя: " + err)
		trap_cell = Vector2i(-1, -1)
	else:
		_collect(before)
		if m.phase == Match.Phase.SEEKERS and m.players[viewer].role == Match.Role.HIDER:
			log_lines.append("Ход %d: прятуны сходили." % m.turn)
	_advance()


# ---------- отрисовка ----------

func _center(c: Vector2i) -> Vector2:
	return Vector2(c) * C + Vector2(C, C) / 2


func _draw() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var is_seeker: bool = me.role == Match.Role.SEEKER
	draw_rect(Rect2(0, 0, 12 * C, 12 * C), COL.grass)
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
	# туман войны искателя: лёгкая дымка за кругом (не темнота — день остаётся днём)
	if is_seeker:
		for y in 12:
			for x in 12:
				if Grid.dist(Vector2i(x, y), me.pos) > Match.LAMP_RADIUS:
					draw_rect(Rect2(Vector2(x, y) * C, Vector2(C, C)), Color(0.12, 0.14, 0.12, 0.16))
		draw_circle(_center(me.pos), (Match.LAMP_RADIUS + 0.5) * C, Color(COL.lamp, 0.10))
		draw_arc(_center(me.pos), (Match.LAMP_RADIUS + 0.5) * C, 0, TAU, 96, Color(COL.lamp, 0.7), 2.0)
	for c in _reachable():
		draw_rect(Rect2(Vector2(c) * C + Vector2(3, 3), Vector2(C - 6, C - 6)), Color(0.94, 0.84, 0.63, 0.35), false, 1.0)
	if _pending().has(viewer):
		draw_rect(Rect2(Vector2(target) * C + Vector2(3, 3), Vector2(C - 6, C - 6)), Color(0.94, 0.84, 0.63, 0.25))
	for t in v.tracks:
		draw_circle(_center(t.pos) + Vector2(-6, 4), 4, Color(0.07, 0.09, 0.06, 0.25 + 0.6 * t.strength))
		draw_circle(_center(t.pos) + Vector2(6, -4), 4, Color(0.07, 0.09, 0.06, 0.25 + 0.6 * t.strength))
	for p in v.traps:
		draw_arc(_center(p), C * 0.3, 0, TAU, 12, COL.trap, 3.0)
	if trap_cell.x >= 0:
		draw_arc(_center(trap_cell), C * 0.3, 0, TAU, 12, Color(COL.trap, 0.6), 2.0)
	for p in v.alarms:
		draw_arc(_center(p), C * 0.45, 0, TAU, 24, Color.ORANGE_RED, 3.0)
	for o in v.others:
		_figure(o.pos, o.role, o.caught)
	_figure(me.pos, me.role, me.caught)
	_panel(v)
	if handoff:
		draw_rect(Rect2(0, 0, 12 * C + PANEL, 12 * C), Color(0.05, 0.06, 0.05, 0.96))
		_text(Vector2(40, 280), "Передайте ход игроку %s и нажмите Enter" % viewer, 22)


func _figure(pos: Vector2i, role: int, caught: bool) -> void:
	var col: Color = COL.soul if caught else (COL.seeker if role == Match.Role.SEEKER else COL.hider)
	var c := _center(pos)
	draw_circle(c + Vector2(4, 4), C * 0.32, Color(0, 0, 0, 0.3))       # тень
	draw_set_transform(c, 0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, C * 0.34, col)                              # плечи
	draw_set_transform(Vector2.ZERO)
	draw_circle(c, C * 0.15, col.darkened(0.35))                         # голова
	if role == Match.Role.SEEKER and not caught:
		draw_circle(c + Vector2(C * 0.38, -2), 5, COL.lamp)               # фонарь


func _text(at: Vector2, s: String, size := 15, col: Color = COL.text) -> void:
	draw_string(ThemeDB.fallback_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, PANEL - 30, size, col)


func _panel(v: Dictionary) -> void:
	var x := 12 * C
	draw_rect(Rect2(x, 0, PANEL, 12 * C), COL.panel)
	var me: Dictionary = v.me
	var y := 34.0
	_text(Vector2(x + 16, y), "SEEKER · ход %d из %d" % [m.turn, Match.MAX_TURNS], 18)
	y += 30
	var role_name := "искатель" if me.role == Match.Role.SEEKER else "прятун"
	_text(Vector2(x + 16, y), "%s — %s" % [viewer, role_name], 16, COL.seeker.lightened(0.4) if me.role == Match.Role.SEEKER else COL.hider.lightened(0.4))
	y += 26
	var phase_name: String = {Match.Phase.HIDERS: "прячутся прятуны", Match.Phase.SEEKERS: "ищет искатель", Match.Phase.OVER: "партия окончена"}[m.phase]
	_text(Vector2(x + 16, y), "Фаза: " + phase_name, 15, COL.muted)
	y += 30
	if v.has("band"):
		_text(Vector2(x + 16, y), "Круг: " + v.band, 22, COL.lamp)
		y += 30
		_text(Vector2(x + 16, y), "Ловушек: %d" % me.traps_left, 15, COL.muted)
		y += 24
	else:
		_text(Vector2(x + 16, y), "При встрече: " + ("бой" if on_found == "fight" else "побег") + " (F)", 15, COL.muted)
		y += 24
	if me.stunned > 0:
		_text(Vector2(x + 16, y), "Оглушён: скорость снижена", 15, Color.ORANGE_RED)
		y += 24
	y += 10
	for s in ["Клик — куда идти", "T — поставить ловушку рядом", "Enter — сделать ход", "R — новая партия, новая роль", "P — живопись вкл/выкл"]:
		_text(Vector2(x + 16, y), s, 13, COL.muted)
		y += 20
	y += 14
	for line in log_lines.slice(-8):
		_text(Vector2(x + 16, y), line, 13)
		y += 20
