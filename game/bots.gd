extends RefCounted
## Боты. Видят мир только через view_for() — те же правила тумана войны, что у людей.
## Прятун: задачи (единственный путь к победе), стога, рывок, силки, нападение на уязвимого.
## Искатель: стережёт задачи, идёт на тревоги/шум/ворон/запах/следы, обыскивает стога, когда круг «рядом».

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Content := preload("res://core/content.gd")


static func _pick_perk(m: Match, id: String, rng: RandomNumberGenerator) -> void:
	var p: Dictionary = m.players[id]
	if not p.perk_choices.is_empty():
		m.choose_perk(id, rng.randi() % p.perk_choices.size())


static func _shopping(v: Dictionary, order: Dictionary, wish: Array) -> void:
	if not v.shops.has(v.me.pos):
		return
	for item in wish:
		if v.me.coins >= Content.ITEMS[item].price:
			order.buy = item
			return


static func _zone_ok(v: Dictionary, c: Vector2i) -> bool:
	var z: Dictionary = v.zone
	var r: int = z.next if z.shrink_in > 0 and z.shrink_in <= Match.ZONE_WARN else z.radius
	return Vector2(c - z.center).length() <= r + 0.5


## Решение прятуна на встрече (M7).
static func hider_choice(m: Match, id: String, rng: RandomNumberGenerator) -> String:
	var me: Dictionary = m.players[id]
	var r := rng.randf()
	if me.items.decoy > 0 and r < 0.35:
		return "decoy"
	if me.stamina < Match.FLEE_COST:
		return "fight"
	return "flee" if r < 0.35 + 0.65 * (0.4 + 0.05 * (me.agility - me.strength)) else "fight"


static func seeker_choice(_m: Match, _id: String, rng: RandomNumberGenerator) -> String:
	return ["grab", "cutoff", "blind"][rng.randi() % 3]


static func hider_order(m: Match, id: String, rng: RandomNumberGenerator, advise := false) -> Dictionary:
	if not advise:
		_pick_perk(m, id, rng)
	var me: Dictionary = m.players[id]
	var v := m.view_for(id)
	var seekers: Array = v.others.filter(func(o): return o.role == Match.Role.SEEKER and not o.caught)
	var threats: Array = seekers.map(func(o): return o.pos)
	var open_tasks: Array = v.tasks.filter(func(t): return not t.done and not t.holy and t.sealed == 0).map(func(t): return t.pos)
	if open_tasks.any(func(c): return _zone_ok(v, c)):        # камни в круге — в первую очередь: за кругом туман выдаёт и забирает
		open_tasks = open_tasks.filter(func(c): return _zone_ok(v, c))
	var lit: Array = v.tasks.filter(func(t): return t.done).map(func(t): return t.pos)
	var taken: Array = v.intents.map(func(x): return x.pos) + lit      # союзник уже идёт зажигать — свой камень подальше от его
	if me.relic > 0 and not v.intents.is_empty() and open_tasks.size() > 1:
		var free: Array = open_tasks.filter(func(c): return not v.intents.any(func(x): return x.pos == c))
		if not free.is_empty():
			open_tasks = free
	if me.relic > 0 and not taken.is_empty() and open_tasks.size() > 1:   # развилка: подальше от горящего и от камня союзника
		var apart: Array = open_tasks.filter(func(c): return taken.all(func(f): return Grid.dist(c, f) >= 5 and m.grid.travel(c, f) >= Match.ECHO_APART))
		if not apart.is_empty():
			open_tasks = apart
	if me.relic > 0 and open_tasks.is_empty():     # камней не знаем — разведка: ближайшие неразведанные клетки в круге
		open_tasks = _unexplored(m, me.pos, Match.Role.HIDER, v)
	if me.relic <= 0:          # без свечи цель — тайники: стога, бурелом, кроны, где ещё не искали
		open_tasks = []
		for y in m.grid.h:
			for x in m.grid.w:
				var c := Vector2i(x, y)
				var cl := m.grid.get_cell(c)
				if (cl == Grid.Cell.HIDE or cl == Grid.Cell.RISKY or cl == Grid.Cell.COVER) and not v.dug.has(c):
					open_tasks.append(c)
		for x in v.voices:     # «Чутьё» тянет к свече
			if x.skill == "Чутьё":
				for d in Match.DIRS:
					if x.text.contains(Match.DIRS[d]):
						open_tasks = open_tasks.filter(func(c): return Match.direction(me.pos, c) == d) + [me.pos + d]
				if x.text.contains("прямо здесь"):
					return {move = me.pos, dig = true, on_found = hider_choice(m, id, rng)}
		open_tasks = open_tasks.filter(func(c): return _zone_ok(v, c))     # тайники в тумане бесполезны
	var order := {on_found = hider_choice(m, id, rng)}
	for o in seekers:     # хитрость: искатель в силке или оглушён — напасть
		if o.vulnerable:
			for c in m.grid.reach(me.pos, m.speed(me)):
				if Grid.dist(c, o.pos) == 1:
					return {move = c, attack = true, on_found = "fight", why = "искатель уязвим — напасть и отнять дух (+%d)" % Match.PTS.spirit}
	var danger: bool = not threats.is_empty() and Grid.dist(threats[0], me.pos) <= 3
	var cold: bool = me.warmth <= 2
	var fires: Array = v.tasks.filter(func(t): return t.done).map(func(t): return t.pos)
	var caged: bool = not v.caged.is_empty() and Grid.dist(me.pos, v.cage) <= 8 and seekers.all(func(o): return Grid.dist(o.pos, v.cage) > 3)
	var sprint: bool = danger and me.warmth > 0 and me.stamina >= Match.SPRINT_COST + Match.FLEE_COST
	var best: Vector2i = me.pos
	var best_score := -INF
	for c in m.grid.reach(me.pos, m.speed(me, sprint)):
		var score := rng.randf() * 0.5
		var cell := m.grid.get_cell(c)
		for t in threats:
			score += minf(Grid.dist(c, t), 6) * 1.6
		if not danger:
			for t in open_tasks:
				score += 6.0 / (1 + Grid.dist(c, t))
			if open_tasks.has(c):
				score += 4.0
		if cell == Grid.Cell.HIDE and (v.band == "рядом" or danger or cold):
			score += 5.0
		if cold:                               # мёрзнет — к огню (греет, но виден всем) или в укрытие
			for f in fires:
				score += 8.0 / (1 + Grid.dist(c, f))
			if cell == Grid.Cell.COVER or cell == Grid.Cell.RISKY:
				score += 2.0
		if caged and not danger:               # товарищ в клети, а искатель далеко — выручить
			score += 9.0 / (1 + Grid.dist(c, v.cage))
		if cell == Grid.Cell.COVER:
			score += 1.0
		if not _zone_ok(v, c):                 # туман забирает — в круг, и чем дальше снаружи, тем сильнее
			score -= 10.0 + Vector2(c - v.zone.center).length() * 4.0
		if score > best_score:
			best_score = score
			best = c
	# у камня и угрозы рядом нет — вести обряд (весь ход стоя на месте)
	if me.relic <= 0 and open_tasks.has(me.pos) and not danger:
		return {move = me.pos, dig = true, mode = "rake" if v.band == "далеко" else "feel", on_found = order.on_found, why = "обшарить тайник — без свечи камень не зажечь"}
	if me.relic > 0 and open_tasks.has(me.pos) and not danger and m.tasks.any(func(t): return t.pos == me.pos and (t.by == "" or t.by == id)):
		order.move = me.pos
		order.ritual = true
		order.mode = "calm"     # искатель далеко — громко и наверняка; рядом — шёпотом, с риском
		order.why = "зажечь камень: %d хода продержится — +%d и круг раздвинется" % [Match.HOLD, Match.PTS.holy]
		return order
	order.move = best
	if me.relic > 0 and not open_tasks.is_empty() and v.tasks.any(func(t): return t.pos == open_tasks[0]):
		var aim: Vector2i = open_tasks[0]
		for c in open_tasks:
			if Grid.dist(c, best) < Grid.dist(aim, best):
				aim = c
		order.intent = aim                    # союзникам видно: «зажгу здесь»
	if danger:
		order.why = "искатель в %d клетках — уйти%s" % [Grid.dist(threats[0], me.pos), " и спрятаться в стог" if m.grid.get_cell(best) == Grid.Cell.HIDE else ""]
	elif caged:
		order.why = "товарищ в клети, искатель далеко — выручить (Y)"
	elif cold:
		order.why = "мёрзнете (тепло %d) — к огню или в стог" % me.warmth
	elif not _zone_ok(v, me.pos):
		order.why = "вы за кругом — туман заберёт, в круг!"
	elif me.relic <= 0:
		order.why = "искать свечу: стога, бурелом, кроны (G); «Чутьё» подскажет"
	elif not open_tasks.is_empty():
		order.why = "к камню — зажечь (E)"
	else:
		order.why = "разведать: камни ещё не найдены"
	if sprint and me.warmth > 0 and m.grid.path(me.pos, best, m.speed(me)).is_empty():
		order.sprint = true
	if m.grid.get_cell(best) == Grid.Cell.HIDE and (v.band != "далеко" or danger or cold):
		order.hide = true
	if me.items.snare > 0 and not threats.is_empty() and Grid.dist(threats[0], best) <= 4:
		var toward := best + Match.direction(best, threats[0])
		if m.grid.passable(toward) and toward != best:
			order.snare = toward
	if not v.caged.is_empty() and Grid.dist(order.move, v.cage) <= 1 and not order.get("hide", false):
		var sneak := Match.chance(m.roll_bonus(me, "agility"), Match.mode_info("rescue", "sneak").dc)
		order.rescue = "sneak" if sneak >= 0.55 else "break"
	if me.stunned > 0 and me.items.herb > 0:
		order.use = "herb"
	_shopping(v, order, ["snare", "cloak", "decoy", "herb"])
	if order.get("buy", "") == "cloak":
		order.use = "cloak"
	return order


## Несколько ближайших проходимых неразведанных командой клеток.
static func _unexplored(m: Match, from: Vector2i, role: int, v := {}) -> Array:
	var ex: Dictionary = m.explored.get(role, {})
	var out: Array = []
	for y in m.grid.h:
		for x in m.grid.w:
			var c := Vector2i(x, y)
			if m.grid.passable(c) and not ex.has(c) and (v.is_empty() or _zone_ok(v, c)):
				out.append(c)
	out.sort_custom(func(a, b): return Grid.dist(a, from) < Grid.dist(b, from))
	return out.slice(0, 4)


## advise — только совет игроку: перк не выбирается, в приказ добавлено why — почему так.
static func seeker_order(m: Match, id: String, rng: RandomNumberGenerator, advise := false) -> Dictionary:
	if not advise:
		_pick_perk(m, id, rng)
	var me: Dictionary = m.players[id]
	var v := m.view_for(id)
	var order := {stance = seeker_choice(m, id, rng)}
	var goal = null
	var seen: Array = v.others.filter(func(o): return o.role == Match.Role.HIDER and not o.caught)
	var rituals: Array = v.tasks.filter(func(t): return t.work > 0 and not t.done)
	var burning: Array = v.tasks.filter(func(t): return t.done and not t.holy)
	# стоит у горящего камня и прятуна не видно — тушить
	if seen.is_empty() and burning.any(func(t): return t.pos == me.pos):
		return {stance = order.stance, douse = true, move = me.pos, why = "вы у огня — тушите: +%d" % Match.PTS.douse}
	burning = burning.filter(func(t): return t.eta <= t.burn)     # только огни, к которым успеть
	burning.sort_custom(func(a, b): return a.eta < b.eta)
	if not burning.is_empty() and not me.snared:                # огонь в шаге — дойти и потушить с ходу
		var can_sprint: bool = me.stamina >= Match.SPRINT_COST
		for sp in ([false, true] if can_sprint else [false]):
			if m.grid.reach(me.pos, m.speed(me, sp)).has(burning[0].pos):
				var o := {stance = order.stance, move = burning[0].pos, douse = true, why = "огонь в шаге — дойти и потушить этим ходом"}
				if sp:
					o.sprint = true
				return o
	var why := ""
	if not burning.is_empty() and seen.all(func(o): return Grid.dist(o.pos, me.pos) > 2):
		goal = burning[0].pos                # успеть к огню важнее погони за дальним прятуном
		why = "к огню: дойдёте за %d, а освятится через %d" % [burning[0].eta, burning[0].burn]
	elif not seen.is_empty():
		goal = seen[0].pos
		why = "прятун на виду — догнать"
	elif not rituals.is_empty():           # обряд виден сквозь туман — сорвать
		goal = rituals[0].pos
		why = "у камня обряд — сорвать"
	elif not burning.is_empty():
		goal = burning[0].pos               # горящий камень — потушить, пока не освятился
		why = "к огню"
	elif not v.barks.is_empty():
		goal = v.barks[0]
		why = "собака лаяла — там кто-то есть"
	elif not v.alarms.is_empty():
		goal = v.alarms[0]
		why = "тревога — прятун выдал себя"
	elif not v.crows.is_empty():
		goal = v.crows[0]
		why = "вороны взлетели — там кто-то прошёл"
	elif not v.noises.is_empty():
		goal = v.noises[0]
		why = "шум — проверить"
	else:
		for x in v.voices:
			if x.skill in ["Нюх", "Слух"] or (x.skill == "Выслеживание" and x.sure):
				for d in Match.DIRS:
					if x.text.contains(Match.DIRS[d]):
						goal = me.pos + d * 4
						why = "%s: на %s" % [x.skill.to_lower(), Match.DIRS[d]]
						break
			if goal != null:
				break
	if v.zone.radius < 20 and not _zone_ok(v, me.pos) and (goal == null or not _zone_ok(v, goal)):
		goal = v.zone.center             # в тумане фонарь слабеет, а прятуны всё равно в круге
		why = "в круг: за туманом фонарь слабеет, а прятуны — внутри"
	if goal == null and not v.tracks.is_empty():
		var strongest: Dictionary = v.tracks[0]
		for t in v.tracks:
			if t.strength > strongest.strength:
				strongest = t
		goal = strongest.pos
		why = "по самому свежему следу"
	if goal == null:
		var open_tasks: Array = v.tasks.filter(func(t): return not t.done and not t.holy).map(func(t): return t.pos)
		if open_tasks.is_empty():
			open_tasks = _unexplored(m, me.pos, Match.Role.SEEKER, v)
		if not open_tasks.is_empty():
			goal = open_tasks[rng.randi() % open_tasks.size()]     # прятунам туда всё равно идти; не знаем камней — разведка
			why = "стеречь камень — прятунам туда идти" if v.tasks.any(func(t): return t.pos == goal) else "разведать: камни ещё не найдены"
	var sprint: bool = goal != null and Grid.dist(goal, me.pos) > m.speed(me) and me.stamina >= Match.SPRINT_COST + 2
	var cells: Array = m.grid.reach(me.pos, m.speed(me, sprint)).keys()
	if cells.is_empty():
		cells = [me.pos]
	var to: Vector2i = cells[rng.randi() % cells.size()]
	if goal != null:
		for c in cells:
			if Grid.dist(c, goal) < Grid.dist(to, goal):
				to = c
		var route: Array = m.grid.path(me.pos, goal, 999)   # в обход избы или болота: по пути, а не по прямой
		for c in route:
			if c in cells and c != me.pos:
				to = c
		# пешком не приблизиться (брод, бурелом стоят дороже шага) — рывок, если силы есть
		if not sprint and (to == me.pos or Grid.dist(to, goal) >= Grid.dist(me.pos, goal) and route.is_empty()) and me.stamina >= Match.SPRINT_COST and me.snared <= 0:
			var far: Dictionary = m.grid.reach(me.pos, m.speed(me, true))
			for c in route:
				if far.has(c) and c != me.pos:
					to = c
					sprint = true
			if not sprint:
				for c in far:
					if Grid.dist(c, goal) < Grid.dist(to, goal):
						to = c
						sprint = true
	order.move = to
	order.why = why if why != "" else "осмотреться"
	if v.zone.radius < 20 and Vector2(to - v.zone.center).length() > v.zone.radius + 0.5:
		order.why += " (осторожно: туман)"
	if sprint and m.grid.path(me.pos, to, m.speed(me)).is_empty():
		order.sprint = true
	if v.band == "рядом" and seen.is_empty():     # круг «рядом», а никого не видно — обыскать стог
		var spots: Array = []
		for c in m.grid.reach(me.pos, m.speed(me)):
			for d in Grid.DIRS + [Vector2i.ZERO]:
				var s: Vector2i = c + d
				if m.grid.inside(s) and m.grid.get_cell(s) == Grid.Cell.HIDE:
					spots.append([c, s])
		if not spots.is_empty():
			var pick: Array = spots[rng.randi() % spots.size()]
			order.move = pick[0]
			order.search = pick[1]
			# рядом точно кто-то есть — разворошить наверняка; иначе тихо, чтобы не спугнуть
			order.mode = "rough" if v.band == "рядом" or Match.chance(m.roll_bonus(me, "agility"), 9) < 0.6 else "careful"
			order.why = "прятун рядом, но не виден — обыскать стог"
			order.erase("sprint")
	if not order.has("search") and me.items.trap > 0 and rng.randf() < 0.3:
		for d in Grid.DIRS:
			if m.grid.passable(order.move + d):
				order.trap = order.move + d
				break
	if me.stunned > 0 or me.snared > 0:
		order.erase("sprint")
	_shopping(v, order, ["trap", "oil"])
	if order.get("buy", "") == "oil" or (me.items.oil > 0 and goal == null):
		order.use = "oil"
	return order
