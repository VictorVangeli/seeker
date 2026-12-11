extends SceneTree
## Проверки ядра без окна:
##   godot --headless --path . -s tests/run_tests.gd -- <группа|all>
## Печатает "PASS <группа> <число проверок>" или "FAIL <группа>: ..." и выходит с кодом 0/1.

const Grid := preload("res://core/grid.gd")
const Combat := preload("res://core/combat.gd")
const Match := preload("res://core/match.gd")
const Game := preload("res://game/game.gd")

var _n := 0
var _fails: Array[String] = []


func ok(cond: bool, msg: String) -> void:
	_n += 1
	if not cond:
		_fails.append(msg)


func _initialize() -> void:
	var groups := {
		grid = t_grid, phases = t_phases, info = t_info, fog = t_fog,
		combat = t_combat, determinism = t_determinism, roles = t_roles, __fail__ = t_fail,
	}
	var want: Array = OS.get_cmdline_user_args()
	if want.is_empty() or want[0] == "all":
		want = groups.keys().filter(func(k): return k != "__fail__")
	var code := 0
	for g in want:
		if not groups.has(g):
			print("FAIL %s: нет такой группы" % g)
			code = 1
			continue
		_n = 0
		_fails.clear()
		groups[g].call()
		if _fails.is_empty() and _n > 0:
			print("PASS %s %d" % [g, _n])
		else:
			print("FAIL %s: %s" % [g, "; ".join(_fails) if _fails else "нет проверок"])
			code = 1
	quit(code)


# Поле 12×12 со стеной x=4, y=0..5 — для проверок обхода.
func field() -> Grid:
	var g := Grid.new(12, 12)
	for y in 6:
		g.set_cell(Vector2i(4, y), Grid.Cell.WALL)
	return g


func new_match(seed_value := 7) -> Match:
	var m := Match.new(field(), seed_value)
	m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	m.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
	return m


func t_fail() -> void:
	ok(false, "заведомо ложная проверка (контроль, что раннер умеет падать)")


func t_grid() -> void:
	var g := field()
	ok(g.inside(Vector2i(11, 11)) and not g.inside(Vector2i(12, 0)) and not g.inside(Vector2i(0, -1)), "границы")
	ok(not g.passable(Vector2i(4, 2)) and g.passable(Vector2i(4, 6)), "стена непроходима")
	ok(Grid.dist(Vector2i(1, 2), Vector2i(4, 6)) == 7, "манхэттен")
	var r := g.reach(Vector2i(3, 2), 2)
	ok(r.has(Vector2i(3, 0)) and not r.has(Vector2i(5, 2)), "достижимость не сквозь стену")
	ok(g.path(Vector2i(3, 5), Vector2i(5, 5), 4).size() == 5, "обход стены снизу: 4 шага")
	ok(g.path(Vector2i(3, 5), Vector2i(5, 5), 3).is_empty(), "за 3 шага не обойти")
	ok(g.path(Vector2i(0, 0), Vector2i(0, 0), 2) == [Vector2i(0, 0)], "стоять на месте можно")


func t_phases() -> void:
	var m := new_match()
	ok(m.phase == Match.Phase.HIDERS, "ход начинается с прятунов")
	ok(m.submit("S", {move = Vector2i(1, 0)}) != "", "искатель не ходит в фазу прятунов")
	ok(m.submit("H", {move = Vector2i(10, 7)}) != "", "дальше скорости нельзя")
	m.add_player("H2", Match.Role.HIDER, Vector2i(8, 8))
	ok(m.submit("H", {move = Vector2i(10, 9)}) == "", "приказ прятуна принят")
	ok(m.phase == Match.Phase.HIDERS and m.players.H.pos == Vector2i(10, 10), "ждём всех прятунов, позиции не меняются")
	ok(m.submit("H2", {move = Vector2i(8, 7)}) == "", "второй прятун")
	ok(m.phase == Match.Phase.SEEKERS, "после всех прятунов — фаза искателей")
	ok(m.players.H.pos == Vector2i(10, 9) and m.players.H2.pos == Vector2i(8, 7), "ходы разыграны одновременно")
	ok(m.submit("H", {}) != "", "прятун не ходит в фазу искателей")
	ok(m.submit("S", {move = Vector2i(2, 0)}) == "" and m.turn == 2 and m.phase == Match.Phase.HIDERS, "ход завершён")
	var e := Match.new(field())
	e.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	e.add_player("H", Match.Role.HIDER, Vector2i(11, 11))
	for i in Match.MAX_TURNS:
		e.submit("H", {})
		e.submit("S", {})
	ok(e.phase == Match.Phase.OVER and e.winner == Match.Role.HIDER, "прятун дожил до конца — победа прятунов")


func t_info() -> void:
	var m := new_match()
	ok(m.band("S") == "далеко", "далеко")
	m.players.H.pos = Vector2i(3, 3)
	ok(m.band("S") == "далеко", "6 клеток — далеко")
	m.players.H.pos = Vector2i(3, 2)
	ok(m.band("S") == "близко", "5 клеток — близко")
	m.players.H.pos = Vector2i(1, 1)
	ok(m.band("S") == "рядом", "рядом")
	m.players.H.pos = Vector2i(10, 10)
	m.submit("H", {move = Vector2i(10, 8)})
	ok(m.tracks.size() == 2 and m.tracks.all(func(t): return t.turn == 1), "следы на пройденных клетках, кроме старта")
	m.submit("S", {move = Vector2i(0, 0)})
	for i in Match.TRACK_MAX_AGE:
		m.submit("H", {})
		m.submit("S", {})
	ok(m.tracks.is_empty(), "старые следы исчезают")
	var t := new_match()
	t.players.S.pos = Vector2i(9, 9)
	t.players.H.pos = Vector2i(10, 11)
	t.submit("H", {})
	ok(t.submit("S", {trap = Vector2i(9, 11)}) != "", "ловушка только рядом")
	ok(t.submit("S", {trap = Vector2i(9, 10)}) == "", "ловушка поставлена")
	ok(t.players.S.traps_left == 1, "снаряжение тратится")
	t.submit("H", {move = Vector2i(9, 10)})
	ok(t.traps.is_empty() and t.alarms.size() == 1 and t.alarms[0].pos == Vector2i(9, 10), "ловушка сработала")
	ok(t.view_for("S").alarms == [Vector2i(9, 10)], "искатель узнаёт клетку тревоги")


func t_fog() -> void:
	var m := new_match()
	var v := m.view_for("S")
	ok(v.others.is_empty(), "прятун вне круга не виден искателю")
	ok(not v.has("hidden") and not str(v).contains("10, 10"), "координат прятуна нет нигде в виде искателя")
	m.players.H.pos = Vector2i(2, 1)
	ok(m.view_for("S").others.size() == 1, "внутри круга виден")
	m.players.H.pos = Vector2i(8, 8)
	ok(m.view_for("H").others.is_empty(), "прятун не чует далёкого искателя")
	m.players.S.pos = Vector2i(8, 6)
	ok(m.view_for("H").others.size() == 1, "чует близкого")
	var f := new_match()
	f.players.S.pos = Vector2i(0, 11)
	f.players.H.pos = Vector2i(0, 4)
	f.submit("H", {move = Vector2i(2, 4)})   # следы (1,4),(2,4): за кругом на 3 и 4 клетки
	var near := f.track_strength(f.players.S, {pos = Vector2i(0, 8), turn = 1})   # на краю круга
	var edge := f.track_strength(f.players.S, {pos = Vector2i(0, 6), turn = 1})   # на 2 клетки за кругом
	var old := f.track_strength(f.players.S, {pos = Vector2i(0, 8), turn = -1})   # 2 хода назад
	ok(near == 1.0 and edge > 0.0 and edge < near, "след гаснет с расстоянием за кругом")
	ok(old > 0.0 and old < near, "след гаснет с возрастом")
	ok(f.track_strength(f.players.S, {pos = Vector2i(0, 4), turn = 1}) == 0.0, "дальше TRACK_SIGHT не виден")
	ok(f.view_for("S").tracks.all(func(t): return not t.has("owner")), "искатель не знает, чей след")


func t_combat() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var sums := {-1: 0, 0: 0, 1: 0}
	var n := 40000
	var in_range := true
	for mode in sums:
		for i in n:
			var r := Combat.d20(rng, mode)
			in_range = in_range and r >= 1 and r <= 20
			sums[mode] += r
	ok(in_range, "d20 всегда в 1..20")
	var dis := float(sums[-1]) / n
	var nor := float(sums[0]) / n
	var adv := float(sums[1]) / n
	ok(absf(nor - 10.5) < 0.1, "среднее d20 ≈ 10.5 (было %.2f)" % nor)
	ok(absf(adv - 13.825) < 0.1, "преимущество ≈ 13.83 (было %.2f)" % adv)
	ok(absf(dis - 7.175) < 0.1, "помеха ≈ 7.18 (было %.2f)" % dis)
	ok(Combat.mode_of(true, true) == 0 and Combat.mode_of(true, false) == 1, "преимущество и помеха гасят друг друга")
	ok(Combat.mod(10) == 0 and Combat.mod(15) == 2 and Combat.mod(8) == -1, "модификатор как в 5e")
	# Исходы: сильный искатель с преимуществом против слабого прятуна в засаде ловит чаще
	var caught := 0
	var outcomes := {}
	for i in 2000:
		var s := {agility = 14, strength = 16, tracked = true}
		var h := {agility = 8, strength = 8, ambushed = true, on_found = "fight"}
		var r := Combat.resolve(rng, s, h)
		outcomes[r.result] = true
		caught += 1 if r.result == "caught" else 0
	ok(caught > 1700, "подготовка решает: поймал %d из 2000" % caught)
	var esc := {8: 0, 16: 0}
	for agi in esc:
		for i in 2000:
			var r := Combat.resolve(rng, {agility = 12, strength = 10}, {agility = agi, strength = 10, on_found = "flee"})
			outcomes[r.result] = true
			esc[agi] += 1 if r.result == "escaped" else 0
	ok(esc[16] > esc[8] * 2, "ловкий прятун уходит заметно чаще: %d против %d" % [esc[16], esc[8]])
	ok(outcomes.has("caught") and outcomes.has("stunned") and outcomes.has("escaped"), "все три исхода достижимы")
	# Встреча в партии применяет последствия
	var m := new_match(3)
	m.players.H.pos = Vector2i(2, 0)
	m.players.H.strength = 1
	m.players.H.agility = 1
	m.submit("H", {on_found = "fight"})
	m.submit("S", {move = Vector2i(1, 0)})
	ok(m.events.any(func(e): return e.begins_with("встреча")), "встреча произошла")
	ok(m.players.H.caught == (m.players.S.strength == 11), "поимка даёт искателю +1 к силе")


func play(seed_value: int) -> String:
	var m := new_match(seed_value)
	m.players.S.pos = Vector2i(6, 6)
	m.players.H.pos = Vector2i(9, 9)
	var mv := [Vector2i(9, 8), Vector2i(9, 7), Vector2i(10, 7), Vector2i(10, 6), Vector2i(11, 6)]
	for i in mv.size():
		if m.phase == Match.Phase.OVER or m.players.H.caught:
			break
		m.submit("H", {move = mv[i], on_found = "flee"})
		var s: Dictionary = m.players.S
		var to: Vector2i = s.pos      # искатель идёт к прятуну, насколько хватает шагов
		for c in m.grid.reach(s.pos, m.speed(s)):
			if Grid.dist(c, m.players.H.pos) < Grid.dist(to, m.players.H.pos):
				to = c
		m.submit("S", {move = to})
	return JSON.stringify([m.events, m.players.H.pos, m.players.H.caught, m.players.S.stunned])


func t_determinism() -> void:
	var a := play(11)
	ok(a == play(11), "одинаковое зерно — одинаковая партия")
	ok(a.contains("встреча"), "в партии была встреча (иначе проверка пуста)")
	var differs := false
	for s in range(12, 40):
		if play(s) != a:
			differs = true
			break
	ok(differs, "разные зёрна дают разные партии")


func t_roles() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 99
	var count := {}
	for i in 4000:
		var id := Game.pick_human(r)
		count[id] = count.get(id, 0) + 1
	ok(count.keys().size() == 4, "выпадают все 4 роли: %s" % count)
	ok(absf(count.get("S", 0) / 4000.0 - 0.25) < 0.03, "искатель примерно в 1 из 4 партий: %s" % count)
	ok(Game.pick_human(r, "H2") == "H2", "роль можно задать явно")
	ok(Game.IDS.has(Game.pick_human(r, "нет такой")), "неизвестная роль — случайная из списка")
