extends SceneTree
## Проверки ядра без окна:
##   godot --headless --path . -s tests/run_tests.gd -- <группа|all>
## Печатает "PASS <группа> <число проверок>" или "FAIL <группа>: ..." и выходит с кодом 0/1.

const Grid := preload("res://core/grid.gd")
const Combat := preload("res://core/combat.gd")
const Match := preload("res://core/match.gd")
const Game := preload("res://game/game.gd")
const Content := preload("res://core/content.gd")

var _n := 0
var _fails: Array[String] = []


func ok(cond: bool, msg: String) -> void:
	_n += 1
	if not cond:
		_fails.append(msg)


func _initialize() -> void:
	var groups := {
		grid = t_grid, phases = t_phases, info = t_info, fog = t_fog,
		combat = t_combat, determinism = t_determinism, roles = t_roles,
		zone = t_zone, tasks = t_tasks, shop = t_shop, kits = t_kits, perks = t_perks,
		voices = t_voices, souls = t_souls, betray = t_betray, daynight = t_daynight, __fail__ = t_fail,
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
	ok(t.players.S.items.trap == 1, "снаряжение тратится")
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


## Пустой ход: все стоят на месте.
func pass_turn(m: Match) -> void:
	for p in m.players.values():
		if not p.caught and p.role == Match.Role.HIDER:
			m.submit(p.id, {})
	for p in m.players.values():
		if not p.caught and p.role == Match.Role.SEEKER:
			m.submit(p.id, {})


func t_zone() -> void:
	var m := new_match()
	ok(m.current_round() == 1 and m.zone_radius() == 99, "первый раунд — вся карта")
	for i in Match.ROUND_LEN:
		pass_turn(m)
	ok(m.current_round() == 2 and m.zone_radius() == Match.ZONE_RADII[1], "после раунда зона сужается")
	ok(m.players.H.relocate and m.speed(m.players.H) == 2 + Match.RELOCATE, "прятун получает перебежку в новом раунде")
	ok(m.players.H.perk_choices.size() == 3 and m.players.S.perk_choices.size() == 3, "всем предложено 3 перка")
	while m.current_round() < 4:
		pass_turn(m)
	var far := Vector2i(0, 11)   # центр зоны в 4..7, радиус 3 — угол всегда снаружи
	m.players.H.pos = far
	ok(not m.in_zone(far), "угол карты вне зоны в 4-м раунде")
	pass_turn(m)
	ok(m.view_for("S").alarms.has(far), "прятун вне зоны выдаёт себя искателю")
	ok(not m.view_for("S").others.any(func(o): return o.id == "H"), "…но не становится видимой фигурой")


func t_tasks() -> void:
	var m := new_match()
	m.set_tasks([Vector2i(10, 9), Vector2i(9, 10), Vector2i(11, 9)])
	ok(m.view_for("S").tasks.size() == 3, "задачи известны и искателю")
	m.submit("H", {move = Vector2i(10, 9)})
	ok(m.tasks_done == 1 and m.players.H.coins == 2 and m.players.H.points >= 3, "задача даёт монеты и очки")
	ok(m.view_for("S").noises.size() == 1, "выполнение задачи шумит — искатель знает примерное место")
	m.submit("S", {})
	m.submit("H", {move = Vector2i(11, 9)})
	m.submit("S", {})
	m.submit("H", {move = Vector2i(10, 10)})
	m.submit("S", {})
	ok(m.tasks_done == 2, "вторая задача")
	m.players.H.pos = Vector2i(9, 10)
	m.submit("H", {})
	m.submit("S", {})
	ok(m.phase == Match.Phase.OVER and m.winner == Match.Role.HIDER, "три задачи — победа прятунов")
	var cv := new_match()
	cv.grid.set_cell(Vector2i(10, 9), Grid.Cell.COVER)
	cv.submit("H", {move = Vector2i(10, 8)})
	ok(cv.tracks.size() == 1 and cv.tracks[0].pos == Vector2i(10, 8), "в укрытии следов нет, на траве есть")
	var r := new_match()
	r.grid.set_cell(Vector2i(10, 9), Grid.Cell.RISKY)
	r.submit("H", {move = Vector2i(10, 9)})
	ok(r.players.H.coins == 1, "конец фазы в рискованной зоне даёт монету")


func t_shop() -> void:
	var m := new_match()
	m.set_shop(Vector2i(10, 10), Match.Role.HIDER)
	m.set_shop(Vector2i(0, 0), Match.Role.SEEKER)
	ok(m.submit("H", {buy = "cloak"}) == "не хватает монет", "без монет не купить")
	m.players.H.coins = 3
	ok(m.submit("H", {buy = "trap"}) != "", "чужой товар не продают")
	ok(m.submit("H", {buy = "cloak", use = "cloak", move = Vector2i(10, 8)}) == "", "купил и сразу надел плащ")
	ok(m.players.H.coins == 0 and m.tracks.is_empty(), "в плаще следов нет")
	ok(m.view_for("S").shops == [Vector2i(0, 0)] and m.view_for("H").shops == [Vector2i(10, 10)], "каждый видит свои лавки")
	m.players.S.coins = 5
	ok(m.submit("S", {buy = "oil", use = "oil"}) == "" and m.lamp_radius(m.players.S) == Match.LAMP_RADIUS + 1, "масло расширяет круг")
	var d := new_match()
	d.players.H.pos = Vector2i(5, 8)
	ok(d.submit("H", {decoy = Vector2i(0, 8)}) != "", "приманка далеко не летит")
	ok(d.submit("H", {decoy = Vector2i(2, 8)}) == "", "приманка брошена")
	d.players.S.pos = Vector2i(2, 4)
	var v := d.view_for("S")
	ok(v.tracks.any(func(t): return t.pos == Vector2i(2, 8)), "искатель видит приманку как свежий след")
	ok(v.voices.any(func(x): return x.skill == "Слух" and not x.sure), "и слышит неуверенный ложный шорох")


func t_kits() -> void:
	var m := Match.new(field())
	m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0), {role = "warden"})
	m.add_player("B", Match.Role.SEEKER, Vector2i(0, 1), {role = "brute"})
	m.add_player("H", Match.Role.HIDER, Vector2i(9, 9), {role = "swift"})
	m.add_player("Q", Match.Role.HIDER, Vector2i(11, 11), {role = "quiet"})
	ok(m.players.S.items.trap == 3, "Сторож: +1 капкан")
	ok(m.players.B.strength == 12, "Силач: +2 к силе")
	ok(m.speed(m.players.H) == 3, "Быстрый: +1 к скорости")
	ok(m.players.Q.track_life == Match.TRACK_MAX_AGE - 1, "Тихий: следы гаснут раньше")
	m.players.S.pos = Vector2i(7, 9)
	m.submit("H", {})
	m.submit("Q", {})
	m.submit("S", {trap = Vector2i(7, 8)})
	m.submit("B", {})
	m.submit("H", {move = Vector2i(8, 7)})   # проходит рядом с капканом, не по нему
	m.submit("Q", {})
	ok(m.events.any(func(e): return e.begins_with("капкан S")), "капкан Сторожа ловит и соседнюю клетку")
	ok(Content.ROLES.keys().size() == 6, "по 3 роли на сторону")


func t_perks() -> void:
	var m := new_match()
	for i in Match.ROUND_LEN:
		pass_turn(m)
	var s: Dictionary = m.players.S
	var before: int = m.lamp_radius(s) + s.sight_bonus + s.strength + s.agility + s.endurance
	ok(m.choose_perk("S", 5) != "", "нет четвёртого перка")
	ok(m.choose_perk("S", 1) == "" and s.perk_choices.is_empty(), "перк выбран")
	var after: int = m.lamp_radius(s) + s.sight_bonus + s.strength + s.agility + s.endurance
	ok(after > before or s.voice_bonus > 0.0, "перк что-то улучшил")
	ok(m.players.H.perk_choices.all(func(k): return k.side != Match.Role.SEEKER), "прятуну не предлагают перки искателя")
	m.submit("H", {})
	ok(m.players.H.perk_choices.is_empty(), "не выбрал — взят первый при ходе")


func t_voices() -> void:
	var lies := 0
	var sure_n := 0
	var total := 0
	for sd in 400:
		var m := new_match(sd)
		m.players.H.pos = Vector2i(randi_range(0, 11), randi_range(6, 11))
		for t in 6:
			if m.phase == Match.Phase.OVER:
				break
			for x in m.voices_for("S"):
				if x.skill != "Выслеживание":
					continue
				total += 1
				var truth: String = Match.DIRS[Match.direction(m.players.S.pos, m.players.H.pos)]
				if x.sure:
					sure_n += 1
					if not x.text.contains(truth):
						lies += 1
			pass_turn(m)
	ok(total > 1000, "голосов достаточно для проверки: %d" % total)
	ok(lies == 0, "уверенный голос никогда не лжёт (ложь: %d)" % lies)
	ok(sure_n > total / 5 and sure_n < total, "уверенность бывает, но не всегда: %d из %d" % [sure_n, total])
	var m := new_match()
	ok(m.voices_for("S") == m.voices_for("S"), "голоса детерминированы в пределах хода")
	m.players.S.pos = Vector2i(9, 10)
	ok(m.voices_for("H").any(func(x): return x.skill == "Страх" and x.sure), "прятун слышит близкие шаги")


func t_souls() -> void:
	var m := new_match()
	m.add_player("H2", Match.Role.HIDER, Vector2i(11, 0))
	ok(m.soul_signal("H", Vector2i(3, 3)) != "", "живой не подаёт знаков")
	m.players.H.caught = true
	ok(m.soul_signal("H", Vector2i(3, 3)) == "", "душа подаёт знак")
	var v := m.view_for("H2")
	ok(v.signals == [Vector2i(3, 3)], "живой прятун видит знак")
	ok(v.voices.any(func(x): return x.skill == "Душа"), "и слышит голос души")
	ok(not m.view_for("S").has("signals") or m.view_for("S").signals.is_empty(), "искатель знаков не видит")
	ok(m.view_for("H").others.any(func(o): return o.role == Match.Role.SEEKER), "душа видит искателя всегда")
	ok(m.submit("H", {}) == "игрок пойман", "душа не ходит")


func t_betray() -> void:
	var m := new_match()
	m.add_player("H2", Match.Role.HIDER, Vector2i(11, 0))
	ok(m.submit("H", {betray = "H2"}) != "", "в командном режиме предательства нет")
	var f := Match.new(field(), 5, "dusk", "ffa")
	f.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	f.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
	f.add_player("H2", Match.Role.HIDER, Vector2i(11, 0))
	ok(f.submit("H", {betray = "H2"}) == "", "в ffa можно выдать товарища")
	f.submit("H2", {})
	ok(f.view_for("S").alarms.has(Vector2i(11, 0)), "искатель узнаёт, где выданный")
	ok(f.players.H.points >= 2, "предатель получает очки")
	for i in Match.MAX_TURNS:
		pass_turn(f)
	ok(f.phase == Match.Phase.OVER and f.winner_id != "", "в ffa есть личный победитель: %s" % f.winner_id)


func t_daynight() -> void:
	var lamps := []
	for t in ["day", "dusk", "night"]:
		var m := Match.new(field(), 1, t)
		m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
		lamps.append(m.lamp_radius(m.players.S) * 10 + m.track_sight(m.players.S))
	ok(lamps[0] > lamps[1] and lamps[1] > lamps[2], "днём видно дальше, ночью ближе: %s" % [lamps])
