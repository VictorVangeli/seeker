extends SceneTree
## Проверки ядра без окна:
##   godot --headless --path . -s tests/run_tests.gd -- <группа|all>
## Печатает "PASS <группа> <число проверок>" или "FAIL <группа>: ..." и выходит с кодом 0/1.

const Grid := preload("res://core/grid.gd")
const Combat := preload("res://core/combat.gd")
const Match := preload("res://core/match.gd")
const Game := preload("res://game/game.gd")
const Content := preload("res://core/content.gd")
const Bots := preload("res://game/bots.gd")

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
		voices = t_voices, souls = t_souls, betray = t_betray, daynight = t_daynight,
		stamina = t_stamina, hiding = t_hiding, hunt = t_hunt, clash = t_clash, live = t_live, wind = t_wind, weather = t_weather, proximity = t_proximity, review = t_review, stones = t_stones, terrain = t_terrain, analysis = t_analysis, survival = t_survival, dice = t_dice, stuck = t_stuck, echo = t_echo, world = t_world, pair = t_pair, altar = t_altar, cage = t_cage, __fail__ = t_fail,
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
	var m := Match.new(field(), seed_value, "dusk", "team", "ясно")
	m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	m.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
	m.players.H.relic = 99         # свечи — отдельной проверкой relics
	m.reveal_all = true            # скрытые камни — отдельной проверкой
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
	ok(m.phase == Match.Phase.ORDERS, "ход — фаза приказов")
	ok(m.submit("H", {move = Vector2i(10, 7)}) != "", "дальше скорости нельзя")
	m.add_player("H2", Match.Role.HIDER, Vector2i(8, 8))
	ok(m.submit("S", {move = Vector2i(1, 0)}) == "", "искатель отдаёт приказ в тот же ход")
	ok(m.submit("H", {move = Vector2i(10, 9)}) == "", "приказ прятуна принят")
	ok(m.phase == Match.Phase.ORDERS and m.players.H.pos == Vector2i(10, 10) and m.players.S.pos == Vector2i(0, 0), "ждём всех, позиции не меняются")
	ok(m.submit("H", {move = Vector2i(9, 10)}) == "" and m.orders.H.move == Vector2i(9, 10), "приказ можно переотдать, пока ход не разыгран")
	m.submit("H", {move = Vector2i(10, 9)})
	ok(m.submit("H2", {move = Vector2i(8, 7)}) == "" and m.turn == 2 and m.phase == Match.Phase.ORDERS, "последний приказ — ход разыгран")
	ok(m.players.H.pos == Vector2i(10, 9) and m.players.H2.pos == Vector2i(8, 7) and m.players.S.pos == Vector2i(1, 0), "все ходы разыграны одновременно")
	var x := new_match()
	x.players.S.pos = Vector2i(6, 8)
	x.players.H.pos = Vector2i(8, 10)
	x.submit("H", {move = Vector2i(7, 9)})
	x.submit("S", {move = Vector2i(8, 8)})
	ok(x.players.S.pos == Vector2i(7, 8) and x.encounters.size() == 1, "путь вплотную к прятуну — столкновение и встреча")
	var e := Match.new(field(), 1, "dusk", "team", "ясно")
	e.add_player("S", Match.Role.SEEKER, Vector2i(9, 9))
	e.add_player("H", Match.Role.HIDER, Vector2i(11, 11))
	e.zone_center = Vector2i(10, 10)       # оба в круге до самого конца — туман никого не трогает
	for i in 45:
		e.submit("H", {})
		e.submit("S", {})
	ok(e.phase != Match.Phase.OVER and e.turn == 46 and Match.MAX_TURNS >= 200, "лимита ходов нет: 45 ходов без очков — игра идёт (предохранитель только на %d-м)" % Match.MAX_TURNS)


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
	m.submit("S", {})
	ok(m.tracks.size() == 2 and m.tracks.all(func(t): return t.turn == 2), "следы на пройденных клетках, кроме старта (видны со следующего хода)")
	for i in Match.TRACK_MAX_AGE + 1:
		pass_turn(m)
	ok(m.tracks.is_empty(), "старые следы исчезают")
	var t := new_match()
	t.players.S.pos = Vector2i(9, 9)
	t.players.H.pos = Vector2i(10, 11)
	t.submit("H", {})
	ok(t.submit("S", {trap = Vector2i(9, 11)}) != "", "ловушка только рядом")
	ok(t.submit("S", {trap = Vector2i(9, 10)}) == "", "ловушка поставлена")
	ok(t.players.S.items.trap == 1, "снаряжение тратится")
	t.submit("H", {move = Vector2i(9, 10)})
	t.submit("S", {move = Vector2i(8, 8)})       # отходит — без встречи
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
	ok(m.current_round() == 1 and m.zone_radius() == 99, "первый акт — вся карта")
	for i in Match.ROUND_LEN:
		pass_turn(m)
	ok(m.players.H.relocate and m.speed(m.players.H) == 2 + Match.RELOCATE, "прятун получает перебежку в новом раунде")
	ok(m.players.H.perk_choices.size() == 3 and m.players.S.perk_choices.size() == 3, "всем предложено 3 перка")
	var z: Dictionary = m.view_for("H").zone
	ok(z.shrink_in == Match.ZONE_START - m.turn and z.next == m.zone_r0(), "сужение объявлено заранее: через %d хода круг %d" % [z.shrink_in, z.next])
	m.zone_center = Vector2i(6, 6)
	m.set_tasks([Vector2i(11, 0), Vector2i(6, 7)])
	m.tasks[0].done = true
	m.tasks[0].lit = m.turn
	while m.turn < Match.ZONE_START:
		pass_turn(m)
	ok(m.zone_radius() == m.zone_r0() + m.zone_grow() and m.events.has("туман сходится: круг %d" % (m.zone_r0() + m.zone_grow())) and m.in_zone(Vector2i(0, 0)) and m.in_zone(Vector2i(11, 11)), "туман сходится по плану (огонь раздвигает круг)")
	m.turn = Match.ZONE_END - 6               # круг сжат до ~4: углы за ним
	m.add_player("H9", Match.Role.HIDER, Vector2i(6, 6))     # не последний свободный — туман забирает
	var far := Vector2i(0, 11)
	m.players.H.pos = far
	m.players.S.pos = Vector2i(6, 6)
	var lamp_in: int = m.lamp_radius(m.players.S)
	m.players.S.pos = Vector2i(0, 0)
	ok(m.lamp_radius(m.players.S) == maxi(1, lamp_in - 2), "искатель за кругом почти без света")
	m.players.S.pos = Vector2i(6, 6)
	pass_turn(m)
	ok(m.view_for("S").alarms.has(far) and m.players.H.fog == 1, "прятун вне круга выдаёт себя искателю")
	ok(not m.view_for("S").others.any(func(o): return o.id == "H"), "…но не становится видимой фигурой")
	var sc: int = m.score[Match.Role.SEEKER]
	pass_turn(m)
	ok(m.players.H.caught and m.score[Match.Role.SEEKER] == sc + Match.PTS.fog, "второй ход за кругом — туман забрал, искателю +%d" % Match.PTS.fog)


func t_tasks() -> void:
	var m := new_match()
	var cells := [Vector2i(10, 9), Vector2i(9, 10), Vector2i(11, 9), Vector2i(11, 10)]
	m.set_tasks(cells)
	ok(m.view_for("S").tasks.size() == 4, "камни известны и искателю")
	m.players.S.pos = Vector2i(8, 6)
	ok(m.submit("H", {move = Vector2i(10, 9), ritual = true}) != "", "обряд нельзя начать на ходу")
	m.submit("H", {move = Vector2i(10, 9)})
	m.submit("S", {})
	ok(m.tasks[0].work == 0 and not m.tasks[0].done, "просто встать на камень — не обряд")
	ok(m.submit("H", {ritual = true}) == "", "стоя у камня, начать обряд")
	m.submit("S", {})
	ok(m.tasks[0].done and not m.tasks[0].holy and m.tasks_done == 0, "обряд зажигает камень, но освящения ещё нет")
	ok(m.view_for("S").noises.size() == 1, "обряд шумит — искатель знает примерное место")
	m.players.S.pos = Vector2i(0, 0)
	var vt: Array = m.view_for("S").tasks
	ok(vt[0].done and vt[0].burn == Match.HOLD - 1 and not str(vt).contains("\"H\""), "огонь виден искателю сквозь туман, но не кто зажёг")
	ok(m.players.H.coins == 2 and m.players.H.points >= 3, "зажёг — монеты и очки")
	for c in cells.slice(1):
		while m.burning() >= Match.MAX_FIRES and m.phase == Match.Phase.ORDERS:     # третий огонь — когда один догорит
			pass_turn(m)
		m.players.H.pos = c
		for i in Match.TASK_WORK:
			m.submit("H", {ritual = true})
			m.submit("S", {})
	for i in Match.HOLD:
		if m.phase == Match.Phase.ORDERS:
			pass_turn(m)
	ok(m.phase == Match.Phase.OVER and m.winner == Match.Role.HIDER, "%d камня освящены — победа прятунов" % Match.TASKS_TO_WIN)
	var cv := new_match()
	cv.grid.set_cell(Vector2i(10, 9), Grid.Cell.COVER)
	ok(cv.submit("H", {move = Vector2i(10, 8)}) != "", "под кроной клетка стоит 2 шага")
	cv.submit("H", {move = Vector2i(10, 8), sprint = true})
	cv.submit("S", {})
	ok(cv.tracks.size() == 1 and cv.tracks[0].pos == Vector2i(10, 8), "в укрытии следов нет, на траве есть")
	var r := new_match()
	r.grid.set_cell(Vector2i(10, 9), Grid.Cell.RISKY)
	r.submit("H", {move = Vector2i(10, 9)})
	r.submit("S", {})
	ok(r.players.H.coins == 1, "конец фазы в рискованной зоне даёт монету")


func t_shop() -> void:
	var m := new_match()
	m.set_shop(Vector2i(10, 10), Match.Role.HIDER)
	m.set_shop(Vector2i(0, 0), Match.Role.SEEKER)
	ok(m.submit("H", {buy = "cloak"}) == "не хватает монет", "без монет не купить")
	m.players.H.coins = 3
	ok(m.submit("H", {buy = "trap"}) != "", "чужой товар не продают")
	ok(m.submit("H", {buy = "cloak", use = "cloak", move = Vector2i(10, 8)}) == "", "купил и сразу надел плащ")
	m.submit("S", {})
	ok(m.players.H.coins == 0 and m.tracks.is_empty(), "в плаще следов нет")
	ok(m.view_for("S").shops == [Vector2i(0, 0)] and m.view_for("H").shops == [Vector2i(10, 10)], "каждый видит свои лавки")
	m.players.S.coins = 5
	ok(m.submit("S", {buy = "oil", use = "oil"}) == "" and m.submit("H", {}) == "" and m.lamp_radius(m.players.S) == Match.LAMP_RADIUS + 1, "масло расширяет круг")
	var d := new_match()
	d.players.H.pos = Vector2i(5, 8)
	ok(d.submit("H", {decoy = Vector2i(0, 8)}) != "", "приманка далеко не летит")
	ok(d.submit("H", {decoy = Vector2i(2, 8)}) == "", "приманка брошена")
	d.submit("S", {})
	d.players.S.pos = Vector2i(2, 4)
	var v := d.view_for("S")
	ok(v.tracks.any(func(t): return t.pos == Vector2i(2, 8)), "искатель видит приманку как свежий след")
	ok(v.voices.any(func(x): return x.skill == "Слух" and not x.sure), "и слышит неуверенный ложный шорох")


func t_kits() -> void:
	var m := Match.new(field(), 1, "dusk", "team", "ясно")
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
	m.submit("S", {})
	m.submit("B", {})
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
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for sd in 400:
		var m := new_match(sd)
		m.players.S.pos = Vector2i(5, 8)
		m.players.H.pos = Vector2i(rng.randi_range(6, 11), rng.randi_range(6, 11))
		for t in 6:
			if m.phase != Match.Phase.ORDERS:
				break
			var to: Vector2i = m.grid.reach(m.players.H.pos, 2).keys()[rng.randi() % m.grid.reach(m.players.H.pos, 2).size()]
			m.submit("H", {move = to})
			for x in m.voices_for("S"):
				if x.skill != "Выслеживание":
					continue
				total += 1
				var truth: String = Match.DIRS[Match.direction(x.src, m.players.H.pos)]
				if x.sure:
					sure_n += 1
					if not x.text.contains(truth):
						lies += 1
			m.submit("S", {})
	ok(total > 300, "голосов по следу достаточно для проверки: %d" % total)
	ok(lies == 0, "уверенный голос никогда не лжёт (ложь: %d)" % lies)
	ok(sure_n > total / 10 and sure_n < total, "уверенность бывает, но не всегда: %d из %d" % [sure_n, total])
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
	var f := Match.new(field(), 5, "dusk", "ffa", "ясно")
	f.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	f.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
	f.add_player("H2", Match.Role.HIDER, Vector2i(11, 0))
	f.players.H.relic = 99
	ok(f.submit("H", {betray = "H2"}) == "", "в ffa можно выдать товарища")
	f.submit("H2", {})
	f.submit("S", {})
	ok(f.view_for("S").alarms.has(Vector2i(11, 0)), "искатель узнаёт, где выданный")
	ok(f.players.H.points >= 2, "предатель получает очки")
	var fc := [Vector2i(10, 9), Vector2i(10, 8), Vector2i(10, 7), Vector2i(11, 7)]
	f.set_tasks(fc)
	f.players.S.pos = Vector2i(0, 0)
	for c in fc:
		while f.burning() >= Match.MAX_FIRES and f.phase == Match.Phase.ORDERS:
			f.submit("H", {})
			f.submit("H2", {})
			f.submit("S", {})
		f.players.H.pos = c
		for i in Match.TASK_WORK:
			f.submit("H", {ritual = true})
			f.submit("H2", {})
			if f.phase == Match.Phase.ORDERS:
				f.submit("S", {})
	for i in Match.HOLD + 1:
		if f.phase == Match.Phase.OVER:
			break
		if f.phase == Match.Phase.ORDERS:
			f.submit("H", {})
			f.submit("H2", {})
		if f.phase == Match.Phase.ORDERS:
			f.submit("S", {})
	ok(f.phase == Match.Phase.OVER and f.winner == Match.Role.HIDER and f.winner_id != "", "в ffa есть личный победитель: %s" % f.winner_id)


func t_daynight() -> void:
	var lamps := []
	for t in ["day", "dusk", "night"]:
		var m := Match.new(field(), 1, t, "team", "ясно")
		m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
		lamps.append(m.lamp_radius(m.players.S) * 10 + m.track_sight(m.players.S))
	ok(lamps[0] > lamps[1] and lamps[1] > lamps[2], "днём видно дальше, ночью ближе: %s" % [lamps])


func t_stamina() -> void:
	var m := new_match()
	var h: Dictionary = m.players.H
	ok(h.stamina == Match.STAMINA, "старт с полной выносливостью")
	ok(m.submit("H", {move = Vector2i(10, 7)}) != "", "без рывка 3 клетки не пройти")
	ok(m.submit("H", {move = Vector2i(10, 7), sprint = true}) == "", "рывок: +1 клетка")
	m.submit("S", {})
	ok(h.pos == Vector2i(10, 7) and h.stamina == Match.STAMINA - Match.SPRINT_COST, "рывок стоит 2 выносливости")
	m.submit("S", {})
	m.submit("H", {})
	ok(h.stamina == Match.STAMINA, "стоял — восстановил 2")
	h.stamina = 1
	m.submit("S", {})
	ok(m.submit("H", {move = Vector2i(10, 4), sprint = true}) == "нет сил на рывок", "без сил рывка нет")


func t_hiding() -> void:
	var m := new_match()
	m.grid.set_cell(Vector2i(1, 1), Grid.Cell.HIDE)
	m.players.H.pos = Vector2i(1, 2)
	ok(m.submit("H", {move = Vector2i(2, 2), hide = true}) != "", "прятаться можно только в укрытии")
	m.submit("H", {move = Vector2i(1, 1), hide = true})
	m.submit("S", {})
	ok(m.players.H.hidden, "прятун спрятался в стогу")
	var v := m.view_for("S")
	ok(v.others.is_empty(), "спрятанного не видно даже в круге фонаря")
	ok(v.band == "рядом", "но круг близости говорит «рядом»")
	m.submit("S", {move = Vector2i(1, 0)})
	m.submit("H", {hide = true})
	ok(m.encounters.is_empty() and m.players.H.hidden, "мимо укрытия проходят, не заметив")
	ok(m.submit("S", {search = Vector2i(3, 3)}) != "", "обыск только рядом")
	m.submit("S", {search = Vector2i(1, 1), mode = "rough"})
	m.submit("H", {hide = true})
	ok(not m.players.H.hidden and m.encounters.size() == 1, "обыск нашёл — встреча")
	ok(m.encounters[0].ambushed, "найденный застигнут врасплох")
	var t := new_match()
	t.set_tasks([Vector2i(10, 9)])
	t.grid.set_cell(Vector2i(10, 9), Grid.Cell.HIDE)
	t.submit("H", {move = Vector2i(10, 9), hide = true})
	t.submit("S", {})
	ok(t.submit("H", {ritual = true, hide = true}) != "" and t.tasks_done == 0, "спрятавшись, обряд не ведут")


func t_hunt() -> void:
	var m := new_match()
	m.players.S.pos = Vector2i(5, 8)
	m.players.H.pos = Vector2i(8, 8)
	ok(m.players.H.items.snare == 1, "у прятуна на старте силок")
	ok(m.submit("H", {snare = Vector2i(7, 7)}) != "", "силок — только на соседнюю клетку")
	m.submit("H", {snare = Vector2i(7, 8)})
	m.submit("S", {move = Vector2i(7, 8)})      # силок ставится раньше, чем искатель дойдёт
	ok(m.view_for("S").get("snares", []).is_empty(), "искатель силка не видит")
	ok(m.players.S.pos == Vector2i(7, 8) and m.players.S.snared > 0, "искатель встал в силке")
	ok(m.encounters.size() == 1, "и встретился с прятуном рядом")
	var a := new_match(3)
	a.players.S.pos = Vector2i(6, 8)
	a.players.H.pos = Vector2i(9, 8)
	a.players.S.snared = 1
	a.players.H.strength = 30
	a.submit("H", {move = Vector2i(7, 8), attack = true, on_found = "fight"})
	a.submit("S", {})
	ok(a.encounters.size() == 1 and a.encounters[0].by_hider, "прятун напал на искателя в силке")
	ok(a.players.S.spirit == Match.SPIRIT - 1, "уязвимый искатель теряет дух")
	var b := new_match(4)
	b.players.S.pos = Vector2i(6, 8)
	b.players.H.pos = Vector2i(7, 8)
	b.submit("H", {attack = true, on_found = "fight"})
	b.submit("S", {})
	ok(not b.encounters.any(func(e): return e.by_hider), "на неуязвимого не напасть — только хитростью")
	var k := new_match(5)
	k.players.S.spirit = 1
	k.players.S.stunned = 1
	k.players.S.pos = Vector2i(6, 8)
	k.players.H.pos = Vector2i(7, 8)
	k.players.H.strength = 40
	k.submit("H", {attack = true, on_found = "fight"})
	k.submit("S", {})
	ok(k.phase != Match.Phase.OVER and k.players.S.pos == k.cage and k.players.S.stunned == Match.BROKEN and k.players.S.spirit == Match.SPIRIT and k.score[Match.Role.HIDER] >= Match.PTS.spirit + Match.PTS.broken, "дух 0 — не поражение: искатель сломлен, отступил к клети, прятунам бонус")


func t_clash() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var s := {agility = 10, strength = 10}
	var h := {agility = 10, strength = 10}
	var rate := func(sc: String, hc: String, ctx := {}) -> float:
		var n := 0
		for i in 3000:
			n += 1 if Combat.clash(rng, s, h, sc, hc, ctx).result != "caught" else 0
		return n / 3000.0
	ok(rate.call("grab", "decoy") == 1.0, "приманка уводит без броска")
	ok(rate.call("cutoff", "decoy") < 0.6, "отрезанный путь гасит приманку")
	ok(rate.call("cutoff", "flee") < rate.call("grab", "flee") - 0.15, "отрезать путь — против бега")
	ok(rate.call("blind", "flee") > rate.call("grab", "flee") + 0.15, "ослепить — против бега плохо")
	ok(rate.call("blind", "fight") < rate.call("grab", "fight") - 0.15, "ослепить — против драки")
	ok(rate.call("cutoff", "fight") > rate.call("grab", "fight") + 0.15, "отрезать — против драки плохо")
	ok(rate.call("grab", "flee", {tired = true}) < rate.call("grab", "flee") - 0.15, "без сил бежать хуже")


func t_live() -> void:
	var m := new_match()
	m.live = {"H": true}
	m.players.S.pos = Vector2i(9, 7)
	m.players.H.pos = Vector2i(9, 9)
	m.submit("H", {})
	m.submit("S", {move = Vector2i(9, 8), stance = "cutoff"})
	ok(m.phase == Match.Phase.ENCOUNTER, "встреча ждёт решения человека")
	ok(not m.view_for("H").encounter.is_empty() and m.view_for("S").encounter.is_empty(), "решение спрашивают у прятуна")
	ok(m.submit("H", {}) == "идёт встреча", "пока встреча — ходить нельзя")
	ok(m.choose("H", "teleport") != "", "только допустимые действия")
	ok(m.choose("H", "fight") == "", "выбор принят")
	ok(m.phase != Match.Phase.ENCOUNTER and m.encounters.size() == 1, "встреча разыграна")
	ok(m.encounters[0].r.s_choice == "cutoff" and m.encounters[0].r.h_choice == "fight", "выборы обеих сторон учтены")


func t_wind() -> void:
	var m := new_match()
	m.wind = Vector2i(0, 1)              # дует на юг
	m.players.S.pos = Vector2i(5, 8)
	m.players.H.pos = Vector2i(5, 5)     # к северу от искателя — запах несёт к нему
	ok(m.downwind(Vector2i(5, 5), Vector2i(5, 8)), "искатель по ветру от прятуна")
	ok(m.voices_for("S").any(func(x): return x.skill == "Нюх" and x.sure and x.text.contains("на севере")), "искатель чует прятуна, направление верное")
	m.wind = Vector2i(0, -1)
	ok(not m.voices_for("S").any(func(x): return x.skill == "Нюх"), "против ветра не чует")
	ok(m.voices_for("H").any(func(x): return x.skill == "Дым"), "прятун чует дым фонаря")
	var turned := false
	for sd in 30:
		var r := new_match(sd)
		var w0: Vector2i = r.wind
		for i in Match.ROUND_LEN:
			pass_turn(r)
		turned = turned or r.wind != w0
	ok(turned, "в новом раунде ветер иногда меняется")


func t_weather() -> void:
	var mk := func(w: String) -> Match:
		var m := Match.new(field(), 1, "dusk", "team", w)
		m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
		m.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
		return m
	var clear: Match = mk.call("ясно")
	var fog: Match = mk.call("дымка")
	ok(fog.lamp_radius(fog.players.S) == clear.lamp_radius(clear.players.S) - 1, "туман: фонарь −1")
	ok(fog.sense_radius(fog.players.H) == clear.sense_radius(clear.players.H) - 1, "туман: чутьё −1")
	var rain: Match = mk.call("дождь")
	rain.submit("H", {move = Vector2i(10, 8)})
	rain.submit("S", {})
	ok(rain.tracks.all(func(t): return t.life == 2), "дождь: следы живут 2 хода")
	var leaves: Match = mk.call("листва")
	leaves.players.S.pos = Vector2i(8, 4)
	leaves.submit("H", {move = Vector2i(10, 8)})
	leaves.submit("S", {})
	ok(leaves.voices_for("S").any(func(x): return x.text.contains("листва") and x.text.contains("на юге")), "листва: шаг на 2 клетки слышен, направление верное")
	var crows: Match = mk.call("вороны")
	crows.grid.set_cell(Vector2i(10, 9), Grid.Cell.COVER)
	crows.submit("H", {move = Vector2i(10, 9)})
	crows.submit("S", {})
	ok(crows.view_for("S").crows == [Vector2i(10, 9)], "вороны: место под кроной видят все")
	var all_w := {}
	for sd in 60:
		all_w[Match.new(field(), sd).weather] = true
	ok(all_w.size() == Match.WEATHERS.size(), "выпадают все условия")


func t_proximity() -> void:
	var m := new_match()
	ok(m.view_for("H").band == "далеко", "у прятуна тоже есть круг близости")
	m.players.S.pos = Vector2i(9, 8)
	ok(m.view_for("H").band == "близко" and m.view_for("S").band == "близко", "круг близости у обеих сторон")
	m.zone_center = Vector2i(6, 6)
	m.turn = Match.ZONE_END - 10
	ok(m.in_zone(Vector2i(6, 10)) and not m.in_zone(Vector2i(11, 11)), "зона — круг, а не квадрат (угол квадрата вне зоны)")


func t_review() -> void:
	var tie := new_match()
	tie.score = {Match.Role.SEEKER: Match.WIN_SCORE, Match.Role.HIDER: Match.WIN_SCORE}
	pass_turn(tie)
	ok(tie.phase != Match.Phase.OVER, "12:12 на финише — играют дальше до перевеса")
	tie.score[Match.Role.HIDER] += 1
	pass_turn(tie)
	ok(tie.phase == Match.Phase.OVER and tie.winner == Match.Role.HIDER, "…и побеждает тот, кто вышел вперёд")
	var sn := new_match()
	sn.players.S.pos = Vector2i(2, 8)
	sn.players.H.pos = Vector2i(3, 7)
	sn.snares.append({pos = Vector2i(4, 8), owner = "H"})
	sn.submit("H", {move = Vector2i(3, 7)})
	sn.submit("S", {move = Vector2i(4, 8)})
	ok(sn.players.S.snared == 0 and sn.snares.size() == 1, "столкнулся до силка — в силок не попал, силок цел")
	var sn2 := new_match()
	sn2.players.S.pos = Vector2i(2, 8)
	sn2.snares.append({pos = Vector2i(4, 8), owner = "H"})
	sn2.submit("H", {})
	sn2.submit("S", {move = Vector2i(4, 8)})
	ok(sn2.players.S.snared > 0, "…а без встречи на пути силок срабатывает (контроль)")
	var ford := new_match()
	ford.grid.set_cell(Vector2i(1, 0), Grid.Cell.FORD)
	ford.grid.set_cell(Vector2i(2, 0), Grid.Cell.FORD)
	for y in range(1, ford.grid.h):
		ford.grid.set_cell(Vector2i(1, y), Grid.Cell.WALL)
	ford.players.S.stamina = Match.SPRINT_COST
	ok(ford.eta(ford.players.S, Vector2i(3, 0)) == 4, "два брода подряд: сил на один рывок — прогноз не обещает 2 хода (%d)" % ford.eta(ford.players.S, Vector2i(3, 0)))
	var m := new_match()
	m.turn = Match.ZONE_END
	ok(m.zone_radius() == Match.ZONE_MIN and Match.ZONE_MIN == 2, "круг тумана сходится до 2: без таймера встречи неизбежны")
	var steps_ok := true
	for t in range(Match.ZONE_START, Match.ZONE_END):
		m.turn = t
		var r0 := m.zone_radius()
		m.turn = t + 1
		steps_ok = steps_ok and r0 - m.zone_radius() <= 1
	ok(steps_ok, "круг сужается постепенно: не больше чем на клетку за ход")
	# одна потеря духа за ход
	var d := new_match(8)
	d.add_player("H2", Match.Role.HIDER, Vector2i(5, 7))
	d.players.S.pos = Vector2i(6, 8)
	d.players.S.snared = 2
	d.players.H.pos = Vector2i(7, 8)
	for id in ["H", "H2"]:
		d.players[id].strength = 60
	d.submit("H", {attack = true, on_found = "fight"})
	d.submit("H2", {move = Vector2i(6, 7), attack = true, on_found = "fight"})
	d.submit("S", {})
	ok(d.encounters.size() == 2 and d.players.S.spirit == Match.SPIRIT - 1, "два нападения за ход — минус один дух")
	# выслеживание только по видимому следу
	var t := new_match()
	ok(not t.voices_for("S").any(func(x): return x.skill == "Выслеживание"), "без следа выслеживание молчит")
	t.players.S.pos = Vector2i(7, 7)
	t.submit("H", {move = Vector2i(10, 8)})
	t.submit("S", {})
	var vs: Array = t.voices_for("S").filter(func(x): return x.skill == "Выслеживание")
	ok(vs.size() == 1 and vs[0].text.contains("свежий"), "след виден — голос называет возраст: %s" % str(vs))
	ok(vs.all(func(x): return not x.sure or x.text.contains(Match.DIRS[Match.direction(x.src, t.players.H.pos)])), "уверенный голос не лжёт")
	# пустой обыск отмечается
	t.submit("S", {search = Vector2i(7, 8)})
	t.submit("H", {})
	ok(t.view_for("S").searched == [{pos = Vector2i(7, 8), turn = 2}], "пустой обыск оставляет отметку с ходом")
	# флаги систем
	var f := new_match()
	f.set_flags({shop = false, perks = false, weather = false})
	f.set_shop(Vector2i(10, 10), Match.Role.HIDER)
	f.players.H.coins = 9
	ok(f.submit("H", {buy = "herb"}) == "лавки закрыты" and f.view_for("H").shops.is_empty(), "лавка выключается")
	f.submit("H", {})
	for i in Match.ROUND_LEN:
		pass_turn(f)
	ok(f.players.H.perk_choices.is_empty() and f.weather == "ясно", "перки и погода выключаются")


func t_stones() -> void:
	var m := new_match()
	m.set_tasks([Vector2i(10, 9), Vector2i(9, 10), Vector2i(11, 9)])
	m.players.S.pos = Vector2i(0, 0)
	m.players.H.pos = Vector2i(10, 9)
	for i in Match.TASK_WORK:
		m.submit("H", {ritual = true})
		m.submit("S", {})
	ok(m.tasks[0].done and m.players.H.relic == 98, "обряд зажигает камень и тратит свечу")
	ok(m.view_for("S").tasks[0].done, "горящий камень виден искателю")
	ok(m.submit("H", {ritual = true}) != "", "горящий камень не зажигают снова")
	m.submit("H", {move = Vector2i(11, 10)})
	m.players.S.pos = Vector2i(10, 8)
	ok(m.submit("S", {move = Vector2i(10, 7), douse = true}) != "", "тушат только на камне")
	ok(m.submit("S", {move = Vector2i(10, 9), douse = true}) == "" and not m.tasks[0].done and m.tasks_done == 0, "искатель дошёл и потушил камень")
	m.players.H.pos = Vector2i(10, 9)
	m.players.S.pos = Vector2i(0, 0)
	ok(m.submit("H", {ritual = true}).begins_with("алтарь потушен"), "потушенный камень %d хода нельзя зажечь" % Match.SEAL)
	ok(m.view_for("H").tasks[0].sealed > 0, "прятун видит, сколько ждать")
	# огонь прогорает HOLD ходов и освящает камень; освящённый не потушить
	var b := new_match()
	b.set_tasks([Vector2i(10, 10)])
	b.tasks[0].done = true
	b.tasks[0].lit = 1
	for i in Match.HOLD:
		pass_turn(b)
	ok(b.tasks[0].holy and not b.tasks[0].done and b.tasks_done == 1, "через %d хода горения камень освящён" % Match.HOLD)
	b.players.S.pos = Vector2i(10, 9)
	ok(b.submit("H", {}) == "" and b.submit("S", {move = Vector2i(10, 10), douse = true}) != "", "освящённый камень не потушить")
	# победа — освятить TASKS_TO_WIN камней
	var w := new_match()
	var cells := [Vector2i(10, 9), Vector2i(9, 10), Vector2i(11, 9), Vector2i(11, 8)]
	w.set_tasks(cells)
	w.score[Match.Role.HIDER] = Match.WIN_SCORE - Match.PTS.holy
	w.players.H.pos = Vector2i(11, 8)
	w.players.S.pos = Vector2i(0, 0)
	for i in Match.TASK_WORK:
		w.submit("H", {ritual = true})
		w.submit("S", {})
	ok(w.phase != Match.Phase.OVER and w.tasks[3].done, "зажжённый камень ещё не победа — у искателя есть время")
	for i in Match.HOLD:
		if w.phase != Match.Phase.OVER:
			pass_turn(w)
	ok(w.phase == Match.Phase.OVER and w.winner == Match.Role.HIDER, "освящённый камень добирает очки до победы прятунов")
	# без свечи обряд не начать; свечу находят в тайнике
	var r := new_match()
	r.players.H.relic = 0
	r.set_tasks([Vector2i(10, 10)])
	ok(r.submit("H", {ritual = true}).contains("свеча"), "без свечи обряд не начать")
	r.grid.set_cell(Vector2i(10, 9), Grid.Cell.HIDE)
	r.grid.set_cell(Vector2i(10, 8), Grid.Cell.HIDE)
	r.relics = [{pos = Vector2i(10, 9), kind = "candle"}]
	ok(r.voices_for("H").any(func(x): return x.skill == "Чутьё" and x.sure and x.text.contains(Match.DIRS[Vector2i(0, -1)])), "чутьё ведёт к тайнику")
	r.submit("H", {move = Vector2i(10, 8), dig = true, mode = "rake"})
	r.submit("S", {})
	ok(r.players.H.relic == 0 and r.view_for("H").dug == [Vector2i(10, 8)], "пустой поиск отмечается у прятунов")
	ok(r.view_for("S").dug.is_empty(), "искатель не видит поисков")
	r.submit("H", {move = Vector2i(10, 9), dig = true, mode = "rake"})
	r.submit("S", {})
	ok(r.players.H.relic == 1 and r.relics.is_empty(), "свеча найдена в тайнике")
	var rr := new_match()
	rr.set_relics([Vector2i(1, 1), Vector2i(2, 2), Vector2i(3, 3)])
	ok(rr.relics.filter(func(x): return x.kind == "candle").size() == 3 and not str(rr.view_for("S")).contains("relics"), "тайники скрыты от игроков")


func t_analysis() -> void:
	# камни и лавки скрыты, пока команда их не увидит
	var m := Match.new(field(), 1, "dusk", "team", "ясно")
	m.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	m.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
	m.set_tasks([Vector2i(11, 10), Vector2i(1, 1), Vector2i(6, 6)])
	m.set_shop(Vector2i(0, 1), Match.Role.SEEKER)
	ok(m.view_for("S").tasks.is_empty() and m.view_for("S").shops.is_empty(), "до разведки камней и лавок не видно")
	m.scout()
	ok(m.view_for("S").tasks.map(func(t): return t.pos) == [Vector2i(1, 1)] and m.view_for("S").shops == [Vector2i(0, 1)], "искатель увидел камень и лавку в свете фонаря")
	ok(m.view_for("H").tasks.map(func(t): return t.pos) == [Vector2i(11, 10)], "прятуны знают только свой найденный камень")
	m.tasks[0].done = true
	m.tasks[0].lit = 1
	ok(m.view_for("S").tasks.any(func(t): return t.pos == Vector2i(11, 10) and t.done), "горящий камень видят все")
	# время пути до огня
	var e: Dictionary = m.view_for("S").tasks.filter(func(t): return t.done)[0]
	var tr: float = m.grid.travel(Vector2i(0, 0), Vector2i(11, 10))
	ok(e.eta >= ceili(tr / m.speed(m.players.S, true)) and e.eta <= ceili(tr / m.speed(m.players.S)), "у огня видно, за сколько ходов дойти с учётом сил: %d" % e.eta)
	# победа тушением
	var d := new_match()
	d.set_tasks([Vector2i(10, 9), Vector2i(9, 10), Vector2i(11, 9)])
	d.score[Match.Role.SEEKER] = Match.WIN_SCORE - Match.PTS.douse
	d.tasks[0].done = true
	d.tasks[0].lit = 1
	d.players.S.pos = Vector2i(10, 9)          # стоит у огня с начала хода — затаптывает наверняка
	d.players.H.pos = Vector2i(11, 11)
	d.submit("H", {})
	d.submit("S", {move = Vector2i(10, 9), douse = true})
	ok(d.phase == Match.Phase.OVER and d.winner == Match.Role.SEEKER and d.score[Match.Role.SEEKER] == Match.WIN_SCORE, "потушенный огонь добирает очки до победы искателя")
	# освящённый камень приглушает фонарь, потушенный огонь возвращает свет
	var l := new_match()
	var r0: int = l.lamp_radius(l.players.S)
	l.tasks_done = 1
	ok(l.lamp_radius(l.players.S) == r0 - 1, "освящённый камень гасит фонарь на клетку")
	l.doused = 1
	ok(l.lamp_radius(l.players.S) == r0, "потушенный огонь возвращает свет")
	# свеча у старта каждого прятуна
	var r := Match.new(field(), 4, "dusk", "team", "ясно")
	r.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	r.add_player("H", Match.Role.HIDER, Vector2i(10, 10))
	r.add_player("H2", Match.Role.HIDER, Vector2i(2, 10))
	var spots: Array = []
	for y in 12:
		for x in 12:
			spots.append(Vector2i(x, y))
	r.set_relics(spots)
	ok(["H", "H2"].all(func(id): return r.relics.any(func(x): return Grid.dist(x.pos, r.players[id].pos) <= 4)), "у каждого старта прятуна свеча в ближайших тайниках")
	ok(r.voices_for("H").any(func(x): return x.skill == "Чутьё"), "чутьё ведёт к свече с первого хода")
	ok(r.voices_for("S").any(func(x): return x.skill == "Чутьё охотника"), "у искателя первая улика в начале партии")


func t_terrain() -> void:
	var m := new_match()
	m.grid.set_cell(Vector2i(10, 9), Grid.Cell.FORD)
	ok(m.submit("H", {move = Vector2i(10, 8)}) != "", "брод стоит 3 шага — с ходу не перейти")
	m.submit("H", {move = Vector2i(10, 9)})
	m.submit("S", {})
	ok(m.tracks.is_empty(), "в броде следов нет")
	m.players.S.pos = Vector2i(10, 12)
	m.wind = Vector2i(0, 1)
	ok(not m.downwind(Vector2i(10, 9), Vector2i(10, 12)), "вода смывает запах")
	var d := new_match()
	d.set_kennels([Vector2i(8, 8)])
	d.submit("H", {move = Vector2i(9, 9)})
	d.submit("S", {})
	ok(d.view_for("S").barks == [Vector2i(8, 8)] and d.voices_for("S").any(func(x): return x.text.contains("Собака")), "собака лает на прятуна — искатель слышит")
	ok(d.view_for("H").barks.is_empty(), "прятун не слышит лай на себя как улику")
	d.players.S.pos = Vector2i(7, 7)
	d.submit("S", {})
	d.submit("H", {})
	ok(d.view_for("H").barks == [Vector2i(8, 8)], "собака лает и на искателя — прятуны слышат")
	var g := Match.new(field(), 3, "dusk", "team", "гроза")
	g.add_player("S", Match.Role.SEEKER, Vector2i(0, 0))
	g.add_player("H", Match.Role.HIDER, Vector2i(11, 11))
	var lit := false
	for i in 10:
		if g.phase == Match.Phase.OVER:
			break
		pass_turn(g)
		if g.flash == g.turn:
			lit = g.view_for("S").others.size() == 1 and g.view_for("H").others.size() == 1
			break
	ok(lit, "гроза: молния на ход показывает всех всем")


func t_survival() -> void:
	# озноб: в чистом поле тепло уходит, у огня возвращается
	var m := new_match()
	m.players.H.pos = Vector2i(10, 10)
	m.grid.set_cell(Vector2i(10, 10), Grid.Cell.OPEN)
	m.players.H.warmth = 1
	m.weather = "дождь"                 # в сырость мёрзнут раз в 2 хода
	for i in 2:
		if m.players.H.warmth > 0:
			pass_turn(m)
	ok(m.players.H.warmth == 0 and m.events.any(func(e): return e.contains("дрожит")), "в поле тепло уходит; окоченевший дрожит — слышно")
	ok(m.speed(m.players.H) == m.base_speed(m.players.H) - 1, "окоченевший медленнее")
	ok(m._validate(m.players.H, {move = m.players.H.pos, sprint = true}) != "", "окоченевшему не до рывка")
	m.set_tasks([Vector2i(11, 10)])
	m.tasks[0].done = true
	m.tasks[0].lit = m.turn
	pass_turn(m)
	ok(m.players.H.warmth == 2, "у огня согрелся (+2)")
	# рана: ушёл от искателя — кровь оставляет след и в укрытии
	var w := new_match()
	w.players.H.wound = 2
	w.grid.set_cell(Vector2i(10, 10), Grid.Cell.COVER)
	w.players.H.pos = Vector2i(10, 10)
	var before: int = w.tracks.size()
	pass_turn(w)
	ok(w.tracks.size() > before, "раненый оставляет след даже стоя в укрытии")
	# выручалочка
	var r := new_match()
	r.add_player("H2", Match.Role.HIDER, Vector2i(9, 9))
	r.players.H.caught = true
	r.players.H.caught_turn = r.turn
	r.players.S.pos = Vector2i(11, 0)
	r.players.H2.pos = r.cage + Vector2i(1, 0)
	var hs: int = r.score[Match.Role.HIDER]
	r.submit("H2", {move = r.players.H2.pos, rescue = "sneak"})
	r.submit("S", {})
	ok(not r.players.H.caught and r.score[Match.Role.HIDER] == hs + Match.PTS.rescue, "товарищ у клети выручил пойманного (+%d)" % Match.PTS.rescue)
	var q := new_match()
	q.add_player("H2", Match.Role.HIDER, Vector2i(9, 9))
	q.players.H.caught = true
	q.players.H.caught_turn = q.turn
	q.submit("H2", {})
	q.submit("S", {})
	ok(q.players.H.caught, "…а без товарища у клети остаётся пойманным (контроль)")
	# разворошённый стог
	var g := new_match()
	g.grid.set_cell(Vector2i(1, 0), Grid.Cell.HIDE)
	g.submit("H", {})
	g.submit("S", {move = Vector2i(0, 0), search = Vector2i(1, 0), mode = "rough"})
	ok(g.grid.get_cell(Vector2i(1, 0)) == Grid.Cell.OPEN and g.ruined.has(Vector2i(1, 0)), "пустой стог после обыска разворошён — больше не укрытие")


func t_dice() -> void:
	ok(Match.chance(0, 11) == 0.5 and Match.chance(5, 30) == 0.05, "шанс успеха: d20 + бонус ≥ сложности")
	# аккуратный обыск может не заметить; разворошить — находит всегда
	var miss := 0
	var found_rough := 0
	for sd in 40:
		for mode in ["careful", "rough"]:
			var m := new_match(sd)
			m.grid.set_cell(Vector2i(1, 0), Grid.Cell.HIDE)
			m.players.H.pos = Vector2i(1, 0)
			m.players.H.hidden = true
			m.submit("H", {move = Vector2i(1, 0), hide = true})
			m.submit("S", {move = Vector2i(0, 0), search = Vector2i(1, 0), mode = mode})
			var hit: bool = not m.players.H.hidden or m.players.H.caught
			if mode == "careful" and not hit:
				miss += 1
			if mode == "rough" and hit:
				found_rough += 1
	ok(miss > 0 and miss < 40, "аккуратный обыск иногда не замечает спрятанного (%d из 40)" % miss)
	ok(found_rough == 40, "разворошить — находит всегда (%d из 40)" % found_rough)
	# тушение: стоя у огня — наверняка
	var d := new_match()
	d.set_tasks([Vector2i(0, 0)])
	d.tasks[0].done = true
	d.tasks[0].lit = 1
	d.submit("H", {})
	d.submit("S", {move = Vector2i(0, 0), douse = true})
	ok(not d.tasks[0].done and d.rolls[-1].tier == "sure", "затоптать стоя у огня — без броска, наверняка")
	ok(d.tasks[0].sealed == d.turn - 1 + Match.SEAL + 2, "…и камень не зажечь дольше")
	# огни раздвигают круг к себе
	var z := new_match()
	z.zone_center = Vector2i(5, 5)
	z.set_tasks([Vector2i(11, 5)])
	z.turn = Match.ZONE_END
	var r0: int = z.zone_radius()
	z.tasks[0].holy = true
	ok(z.zone_radius() == r0 + 1 and z.zone_c().x > 5, "освящённый камень расширяет круг и тянет его к себе")
	# выручка рядом с искателем — бросок; без приказа «выручить» — нет
	var q := new_match()
	q.add_player("H2", Match.Role.HIDER, Vector2i(9, 9))
	q.players.H.caught = true
	q.players.H.caught_turn = q.turn
	q.players.H2.pos = q.cage + Vector2i(1, 0)
	q.players.S.pos = q.cage + Vector2i(0, 3)
	q.submit("H2", {move = q.players.H2.pos})
	q.submit("S", {})
	ok(q.players.H.caught, "стоять у клети мало — нужно выручать (приказ)")
	q.players.S.pos = q.cage + Vector2i(0, 3)
	q.submit("H2", {move = q.players.H2.pos, rescue = "break"})
	q.submit("S", {move = q.players.S.pos})
	ok(q.rolls.any(func(x): return x.act == "rescue"), "искатель рядом с клетью — выручка решается броском")


## Зерно 189 стояло 160 ходов: между искателем и прятуном брод (3 шага при скорости 2), бот не брал рывок.
func t_stuck() -> void:
	var m := new_match()
	m.players.S.pos = Vector2i(5, 5)
	m.players.H.pos = Vector2i(7, 5)
	m.grid.set_cell(Vector2i(6, 5), Grid.Cell.FORD)
	for c in [Vector2i(5, 4), Vector2i(5, 6), Vector2i(6, 4), Vector2i(6, 6), Vector2i(4, 5)]:
		m.grid.set_cell(c, Grid.Cell.WALL)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var o := Bots.seeker_order(m, "S", rng)
	ok(o.move == Vector2i(6, 5) and o.get("sprint", false), "пешком к прятуну не подойти — бот берёт рывок через брод (%s)" % str(o))
	m.players.S.stamina = 0
	var o2 := Bots.seeker_order(m, "S", rng)
	ok(o2.move == Vector2i(5, 5) and not o2.get("sprint", false), "…а без сил стоит и отдыхает (контроль)")
	# зерно 9: прятуны за избой — по прямой не приблизиться, бот идёт в обход
	var w := new_match()
	w.players.S.pos = Vector2i(5, 5)
	w.players.H.pos = Vector2i(5, 3)
	w.players.S.stamina = 0
	for x in range(2, 7):
		w.grid.set_cell(Vector2i(x, 4), Grid.Cell.WALL)
	var o3 := Bots.seeker_order(w, "S", rng)
	var before := w.grid.path(Vector2i(5, 5), Vector2i(5, 3), 999).size()
	ok(o3.move != Vector2i(5, 5) and w.grid.path(o3.move, Vector2i(5, 3), 999).size() < before, "цель за стеной — бот идёт в обход (%s)" % str(o3))


## Развилка: камень, зажжённый, пока вдали горит другой, освящается на ECHO ходов быстрее; рядом — нет.
func t_echo() -> void:
	for apart in [true, false]:
		var m := new_match()
		var far := Vector2i(10, 10) if apart else Vector2i(6, 7)
		m.set_tasks([Vector2i(5, 5), far])
		m.tasks[0].done = true
		m.tasks[0].lit = m.turn
		m.players.S.pos = Vector2i(0, 11)
		m.players.H.pos = far
		m.players.H.relic = 1
		var lit_turn := m.turn
		m.submit("S", {move = m.players.S.pos})
		m.submit("H", {move = far, ritual = true})
		ok(m.tasks[1].done and m.tasks[1].lit == lit_turn - (Match.ECHO if apart else 0), "%s: второй огонь %s (lit %d, ход %d)" % ["вдали" if apart else "рядом", "горит короче" if apart else "горит полный срок", m.tasks[1].lit, lit_turn])


## Прогноз пути честный в силке; мир меняется посреди партии и объявляется заранее.
func t_world() -> void:
	var m := new_match()
	m.players.S.pos = Vector2i(2, 2)
	var free_eta := m.eta(m.players.S, Vector2i(6, 2))
	m.players.S.snared = 1
	ok(m.eta(m.players.S, Vector2i(6, 2)) == free_eta + 1, "в силке прогноз — на ход дольше, а не 60 (%d → %d)" % [free_eta, m.eta(m.players.S, Vector2i(6, 2))])
	var w := new_match()
	w.time_of_day = "dusk"
	w.shifts = [{turn = w.turn + 2, kind = "night", value = "night"}]
	ok(w.view_for("H").shift.size() == 1 and w.view_for("H").shift[0].in_turns == 2, "смена объявлена за 2 хода")
	pass_turn(w)
	pass_turn(w)
	ok(w.time_of_day == "night" and w.events.any(func(e): return e.begins_with("стемнело")), "стемнело в назначенный ход")


## Развилка глазами искателя: оба порядка тушения сравнены; шанс — с частичным успехом; метка союзника снимается, если свернул.
func t_pair() -> void:
	ok(is_equal_approx(Match.works_chance(0, 10), 0.75) and is_equal_approx(Match.chance(0, 10), 0.55), "тушение на бегу: погаснет 75%, чисто 55%")
	var c := Vector2i(15, 15)                     # третий огонь, заведомо недостижимый, не должен прятать выбор
	for wide in [true, false]:
		var m := new_match()
		var a := Vector2i(3, 5)
		var b := Vector2i(10, 5)
		m.set_tasks([a, b, c])
		m.players.S.pos = Vector2i(6, 5)          # между огнями: до каждого успеть можно
		var t_a := m.eta(m.players.S, a)
		var t_b := m.eta(m.players.S, b)
		for i in 3:
			m.tasks[i].done = true
		m.tasks[0].lit = m.turn - Match.HOLD + (Match.HOLD - 1 if wide else t_a)
		m.tasks[1].lit = m.turn - Match.HOLD + (Match.HOLD if wide else t_b)
		m.tasks[2].lit = m.turn - Match.HOLD + 1
		var vt: Array = m.view_for("S").tasks
		var pa: String = vt.filter(func(t): return t.pos == a)[0].get("plan", "")
		ok(pa == ("first" if wide else "one"), "%s: план у ближнего огня «%s» (до А %d, до Б %d)" % ["успевает к обоим" if wide else "развилка", pa, t_a, t_b])
	# стоит на первом камне, затоптать — тоже ход: если второй догорает к моменту прихода, к обоим не успеть
	var q := new_match()
	var qa := Vector2i(3, 5)
	var qb := Vector2i(7, 5)
	q.set_tasks([qa, qb])
	q.players.S.pos = qa
	var gap := q.eta(q.players.S, qb)
	for i in 2:
		q.tasks[i].done = true
	q.tasks[0].lit = q.turn - Match.HOLD + 1
	q.tasks[1].lit = q.turn - Match.HOLD + gap
	var qp: String = q.view_for("S").tasks.filter(func(t): return t.pos == qa)[0].get("plan", "")
	ok(qp != "first", "на камне: затоптать — ход, к обоим не успеть (план «%s», путь %d)" % [qp, gap])
	var k := new_match()
	k.set_tasks([Vector2i(8, 8)])
	k.players.H.relic = 1
	k.submit("S", {})
	k.submit("H", {move = k.players.H.pos, intent = Vector2i(8, 8)})
	ok(k.intents.has("H"), "метка «зажгу здесь» поставлена")
	k.submit("S", {})
	k.submit("H", {move = k.players.H.pos})
	ok(not k.intents.has("H"), "свернул — метка снята")
	var f := new_match()                          # третий огонь не берётся, пока горят два
	f.set_tasks([Vector2i(2, 2), Vector2i(12, 12), Vector2i(8, 3)])
	for i in 2:
		f.tasks[i].done = true
		f.tasks[i].lit = f.turn
	f.players.H.pos = Vector2i(8, 3)
	f.players.H.relic = 1
	for i in Match.TASK_WORK:
		f.submit("S", {move = f.players.S.pos})
		f.submit("H", {move = Vector2i(8, 3), ritual = true})
	ok(not f.tasks[2].done and f.players.H.relic == 1, "горят два — третий камень не берётся")


func t_altar() -> void:
	var m := new_match()
	m.players.H.relic = 0
	m.players.H.pos = Vector2i(8, 8)
	m.players.H.bowl = 1
	ok(m.altar_site(Vector2i(8, 8)) == "" and m.altar_site(Vector2i(5, 2)).contains("изб"), "святая земля: поле — можно, у избы — нет")
	m.submit("H", {move = Vector2i(8, 8), ritual = true, mode = "loud"})
	m.submit("S", {})
	ok(m.tasks.size() == 1 and m.tasks[0].bowl and not m.tasks[0].sign and m.players.H.bowl == 0, "чаша заложена — алтарь начат")
	ok(m.altar_site(Vector2i(8, 10)).contains("близко"), "второй алтарь не ближе %d клеток" % Match.ALTAR_APART)
	ok(m.submit("H", {move = Vector2i(8, 8), ritual = true}).contains("оберег"), "недособранный алтарь просит недостающее")
	m.players.H.sign = 1
	m.submit("H", {move = Vector2i(8, 8), ritual = true, mode = "loud"})
	m.submit("S", {})
	ok(Match.complete(m.tasks[0]) and m.submit("H", {move = Vector2i(8, 8), ritual = true}).contains("свеча"), "алтарь собран — дальше свеча")
	m.players.H.relic = 1
	m.submit("H", {move = Vector2i(8, 8), ritual = true, mode = "loud"})
	m.submit("S", {})
	ok(m.tasks[0].done and m.players.H.relic == 0, "собранный алтарь зажигается свечой")
	# искатель разоряет недособранный алтарь
	var k := new_match()
	k.tasks = [k._altar(Vector2i(2, 10))]
	k.tasks[0].bowl = true
	k.players.S.pos = Vector2i(2, 10)
	k.submit("H", {})
	k.submit("S", {move = Vector2i(2, 10), douse = true})
	ok(k.tasks.is_empty() and k.score[Match.Role.SEEKER] == Match.PTS.scatter, "искатель разорил алтарь: +%d" % Match.PTS.scatter)
	# чаша у избы: выломать наверняка; руки не больше CARRY
	var d := new_match()
	d.players.H.relic = 0
	d.players.H.pos = Vector2i(5, 2)
	d.relics = [{pos = Vector2i(5, 1), kind = "bowl"}]
	ok(d.loot_kind_at(Vector2i(5, 1)) == "bowl" and d.loot_kind_at(Vector2i(8, 8)) == "", "у избы — тайник с чашей, в поле тайника нет")
	d.submit("H", {move = Vector2i(5, 1), dig = true, mode = "smash"})
	d.submit("S", {})
	ok(d.players.H.bowl == 1 and d.alarms.any(func(a): return a.kind == "dig"), "выломал — чаша в руках, но грохот слышен")
	d.players.H.relic = 2
	ok(d.submit("H", {move = Vector2i(5, 2), dig = true}).contains("руки"), "больше %d деталей не унести" % Match.CARRY)
	# передать союзнику; пойманный роняет — искатель топчет
	var g := new_match()
	g.add_player("H2", Match.Role.HIDER, Vector2i(10, 11))
	g.players.H.relic = 1
	g.submit("H", {move = Vector2i(10, 10), give = "H2"})
	g.submit("H2", {move = Vector2i(10, 11)})
	g.submit("S", {})
	ok(g.players.H2.relic == 1 and g.players.H.relic == 0, "свеча передана союзнику рядом")
	g._drop(g.players.H2)
	ok(g.relics.any(func(x): return x.get("loose", false) and x.pos == Vector2i(10, 11)) and g.view_for("S").loose.size() == 1, "выроненное лежит на месте — видно всем")
	g.relics.append({pos = Vector2i(1, 0), kind = "bowl", loose = true})
	g.submit("H", {move = Vector2i(10, 10)})
	g.submit("H2", {move = Vector2i(10, 11)})
	g.submit("S", {move = Vector2i(2, 0)})
	ok(not g.relics.any(func(x): return x.pos == Vector2i(1, 0)), "искатель растоптал выроненную чашу по пути")
	# одна деталь за ход: в одиночку — два хода, вдвоём — один
	var j := new_match()
	j.players.H.relic = 0
	j.players.H.pos = Vector2i(8, 8)
	j.players.H.bowl = 1
	j.players.H.sign = 1
	j.submit("H", {move = Vector2i(8, 8), ritual = true, mode = "loud"})
	j.submit("S", {})
	ok(j.tasks.size() == 1 and not Match.complete(j.tasks[0]) and j.players.H.sign == 1, "в одиночку — одна деталь за ход")
	ok(j.view_for("S").tasks.size() == 1 and j.view_for("S").tasks[0].eta > 0, "громкую стройку искатель слышит и знает, где алтарь")
	var two := new_match()
	two.add_player("H2", Match.Role.HIDER, Vector2i(8, 8))
	two.players.H.relic = 0
	two.players.H.pos = Vector2i(8, 8)
	two.players.H.bowl = 1
	two.players.H2.sign = 1
	two.submit("H", {move = Vector2i(8, 8), ritual = true, mode = "loud"})
	two.submit("H2", {move = Vector2i(8, 8), ritual = true, mode = "loud"})
	two.submit("S", {})
	ok(two.tasks.size() == 1 and Match.complete(two.tasks[0]) and two.score[Match.Role.HIDER] == Match.PTS.build, "вдвоём алтарь собран за ход: +%d" % Match.PTS.build)


func t_cage() -> void:
	# последнего свободного туман не забирает
	var m := new_match()
	m.add_player("H2", Match.Role.HIDER, Vector2i(10, 11))
	m.players.H2.caught = true
	m.players.H.fog = 1
	m.zone_center = Vector2i(0, 0)
	m.turn = Match.ZONE_END
	ok(m.zone_active() and not m.in_zone(m.players.H.pos), "прятун за кругом тумана")
	m.submit("H", {})
	m.submit("S", {})
	ok(not m.players.H.caught and m.phase != Match.Phase.OVER and m.players.H.stamina == 0, "последнего прятуна туман не забирает — только выматывает")
	# морок души: шум для искателя, не чаще раза в MIRAGE_EVERY
	var k := new_match()
	k.add_player("H2", Match.Role.HIDER, Vector2i(10, 11))
	k.players.H2.caught = true
	var n0: int = k.noises.size()
	k.soul_signal("H2", Vector2i(3, 3))
	k.soul_signal("H2", Vector2i(5, 5))
	ok(k.noises.size() == n0 + 1 and k.noises[-1].pos == Vector2i(3, 3), "морок — один ложный шум за %d хода" % Match.MIRAGE_EVERY)
