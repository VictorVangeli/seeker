extends RefCounted
## Партия: фазы по ролям, раунды с сужением зоны, следы, ловушки, приманки, задачи, валюта и лавки,
## роли и перки, голоса навыков, души и предательство, день/ночь, встречи с боем d20.
## Чистая логика без графики — её же будет крутить сервер. Клиент получает только view_for().

const Grid := preload("res://core/grid.gd")
const Combat := preload("res://core/combat.gd")
const Content := preload("res://core/content.gd")

enum Role { SEEKER, HIDER }
enum Phase { HIDERS, SEEKERS, OVER }

const LAMP_RADIUS := 3      # круг фонаря в сумерки: внутри искатель видит всё
const SENSE_BASE := 3       # «чутьё» прятуна: на каком расстоянии он чувствует искателя
const TRACK_MAX_AGE := 3    # след живёт столько ходов
const TRACK_SIGHT := 2      # насколько за кругом ещё видны свежие следы (в сумерки)
const MAX_TURNS := 12
const ROUND_LEN := 3        # ходов в раунде; после раунда — сужение зоны и перки
const ZONE_RADII := [99, 5, 4, 3]   # радиус зоны (по Чебышёву) в раундах 1..4
const RELOCATE := 2         # доп. шаги прятуну в первый ход нового раунда
const TASKS_TO_WIN := 3     # столько задач — и прятуны побеждают
const BAND_NEAR := 2        # «рядом»
const BAND_CLOSE := 5       # «близко», дальше — «далеко»
const TIME := {             # время суток: круг, дальность следов, точность голосов
	"day": {lamp = 1, sight = 1, voice = 0.1},
	"dusk": {lamp = 0, sight = 0, voice = 0.0},
	"night": {lamp = -1, sight = -1, voice = -0.2},
}
const DIRS := {Vector2i(0, -1): "на севере", Vector2i(0, 1): "на юге", Vector2i(1, 0): "на востоке", Vector2i(-1, 0): "на западе"}

var grid: Grid
var rng := RandomNumberGenerator.new()
var seed_value := 1
var mode := "team"          # "team" — общая победа прятунов; "ffa" — каждый за себя, есть предательство
var time_of_day := "dusk"
var turn := 1
var phase := Phase.HIDERS
var winner := -1            # Role или -1
var winner_id := ""         # в режиме ffa — лучший выживший прятун
var players := {}           # id -> словарь игрока, см. add_player
var orders := {}            # id -> {move, trap?, buy?, use?, decoy?, betray?, on_found?}
var tracks: Array = []      # {pos, turn, owner, life}
var traps: Array = []       # {pos, owner}
var alarms: Array = []      # {pos, turn, owner, kind} — owner "*" значит «всем искателям»
var decoys: Array = []      # {pos, turn, owner} — ложный шум
var noises: Array = []      # {pos, turn} — примерное место выполненной задачи
var signals: Array = []     # {pos, turn, owner} — знаки душ для живых прятунов
var tasks: Array = []       # {pos, done}
var shops := {}             # Vector2i -> Role
var zone_center := Vector2i(6, 6)
var tasks_done := 0
var encounters: Array = []  # {turn, seeker, hider, tracked, ambushed, r} — для экрана встречи
var events: Array = []      # события, для журнала и проверки детерминизма


func _init(g: Grid, seed_v := 1, time := "dusk", game_mode := "team") -> void:
	grid = g
	seed_value = seed_v
	rng.seed = seed_v
	time_of_day = time
	mode = game_mode
	zone_center = Vector2i(rng.randi_range(4, g.w - 5), rng.randi_range(4, g.h - 5))


func add_player(id: String, role: int, pos: Vector2i, stats := {}) -> void:
	var r: Dictionary = Content.ROLES.get(stats.get("role", ""), {})
	players[id] = {
		id = id, role = role, pos = pos, role_id = stats.get("role", ""),
		strength = stats.get("strength", 10) + r.get("strength", 0),
		agility = stats.get("agility", 10), endurance = stats.get("endurance", 10),
		sense = stats.get("sense", 0), stunned = 0, caught = false,
		coins = stats.get("coins", 0), points = 0,
		items = {
			trap = (stats.get("traps", 2) + r.get("trap", 0)) if role == Role.SEEKER else 0,
			decoy = (1 + r.get("decoy", 0)) if role == Role.HIDER else 0,
			oil = 0, cloak = 0, herb = 0,
		},
		lamp_bonus = 0, oil_round = 0, sight_bonus = r.get("track_sight", 0), voice_bonus = 0.0,
		follow = r.get("track_follow", 1), trap_reach = r.get("trap_reach", 0),
		speed_bonus = r.get("speed", 0), track_life = TRACK_MAX_AGE + r.get("track_life", 0),
		decoy_reach = 3 + r.get("decoy_reach", 0), cloak_turns = 0, relocate = false,
		perk_choices = [],
	}


func set_tasks(cells: Array) -> void:
	tasks = cells.map(func(c): return {pos = c, done = false})


func set_shop(pos: Vector2i, side: int) -> void:
	shops[pos] = side


func current_round() -> int:
	return (turn - 1) / ROUND_LEN + 1


func zone_radius(round_no := -1) -> int:
	var r := current_round() if round_no < 0 else round_no
	return ZONE_RADII[clampi(r - 1, 0, ZONE_RADII.size() - 1)]


func in_zone(c: Vector2i) -> bool:
	return maxi(absi(c.x - zone_center.x), absi(c.y - zone_center.y)) <= zone_radius()


func lamp_radius(p: Dictionary) -> int:
	return maxi(1, LAMP_RADIUS + TIME[time_of_day].lamp + p.lamp_bonus + (1 if p.oil_round == current_round() else 0))


func track_sight(p: Dictionary) -> int:
	return maxi(0, TRACK_SIGHT + TIME[time_of_day].sight + p.sight_bonus)


func speed(p: Dictionary) -> int:
	var s: int = 2 + (1 if p.endurance >= 12 else 0) + p.speed_bonus + (RELOCATE if p.relocate else 0)
	return maxi(1, s / 2) if p.stunned > 0 else s


func _active(role: int) -> Array:
	return players.values().filter(func(p): return p.role == role and not p.caught)


func _phase_role() -> int:
	return Role.HIDER if phase == Phase.HIDERS else Role.SEEKER


# ---------- приказы ----------

## Приказ на текущую фазу. Возвращает "" или текст ошибки. Когда все активные игроки фазы
## отдали приказы, фаза разыгрывается одновременно для всех.
func submit(id: String, order: Dictionary) -> String:
	if phase == Phase.OVER:
		return "партия окончена"
	var p: Dictionary = players.get(id, {})
	if p.is_empty():
		return "нет такого игрока"
	if p.caught:
		return "игрок пойман"
	if p.role != _phase_role():
		return "сейчас не ваша фаза"
	var err := _validate(p, order)
	if err != "":
		return err
	if not p.perk_choices.is_empty():
		choose_perk(id, 0)    # не выбрал — берём первый
	orders[id] = order
	if _active(_phase_role()).all(func(q): return orders.has(q.id)):
		_resolve_phase()
	return ""


func _validate(p: Dictionary, o: Dictionary) -> String:
	if o.has("buy"):
		var it: Dictionary = Content.ITEMS.get(o.buy, {})
		if it.is_empty() or it.side != p.role:
			return "такого не продают вашей стороне"
		if shops.get(p.pos, -1) != p.role:
			return "покупать можно только в своей лавке"
		if p.coins < it.price:
			return "не хватает монет"
	var bought: String = o.get("buy", "")
	var has := func(item: String) -> bool: return p.items[item] > 0 or bought == item
	var sp := speed(p)
	if o.get("use", "") == "herb" and has.call("herb") and p.stunned > 0:
		sp = 2 + (1 if p.endurance >= 12 else 0) + p.speed_bonus
	if grid.path(p.pos, o.get("move", p.pos), sp).is_empty():
		return "клетка недостижима"
	if o.has("trap"):
		if p.role != Role.SEEKER or not has.call("trap"):
			return "нет капканов"
		if Grid.dist(p.pos, o.trap) > 1 or not grid.passable(o.trap):
			return "капкан можно поставить только рядом"
	if o.has("use"):
		if not Content.ITEMS.has(o.use) or Content.ITEMS[o.use].side != p.role or not has.call(o.use):
			return "нечего использовать"
	if o.has("decoy"):
		if p.role != Role.HIDER or not has.call("decoy"):
			return "нет приманки"
		if Grid.dist(p.pos, o.decoy) > p.decoy_reach or not grid.passable(o.decoy):
			return "приманка не долетит"
	if o.has("betray"):
		if mode != "ffa":
			return "предательство только в режиме «каждый за себя»"
		var ally: Dictionary = players.get(o.betray, {})
		if ally.is_empty() or ally.role != Role.HIDER or ally.caught or ally.id == p.id:
			return "некого выдавать"
	return ""


## Знак души пойманного прятуна: виден живым прятунам до конца хода. Можно в любую фазу.
func soul_signal(id: String, cell: Vector2i) -> String:
	var p: Dictionary = players.get(id, {})
	if p.is_empty() or p.role != Role.HIDER or not p.caught:
		return "знак подаёт только душа"
	if not grid.inside(cell):
		return "вне поля"
	signals = signals.filter(func(s): return s.owner != id)
	signals.append({pos = cell, turn = turn, owner = id})
	return ""


## Выбор перка из трёх, предложенных после раунда.
func choose_perk(id: String, idx: int) -> String:
	var p: Dictionary = players[id]
	if idx < 0 or idx >= p.perk_choices.size():
		return "нет такого перка"
	var perk: Dictionary = p.perk_choices[idx]
	match perk.id:
		"strength", "agility":
			p[perk.id] += 1
		"endurance":
			p.endurance += 2
		"sense":
			p.sense += 1
		"lamp":
			p.lamp_bonus += 1
		"tracker":
			p.sight_bonus += 1
		"voice":
			p.voice_bonus += 0.15
	p.perk_choices = []
	events.append("%s взял перк «%s»" % [id, perk.name])
	return ""


# ---------- разыгрывание ----------

func _resolve_phase() -> void:
	if phase == Phase.HIDERS:
		_resolve_hiders()
		phase = Phase.SEEKERS
	else:
		_resolve_seekers()
		_end_turn()
	orders.clear()


func _shop_and_items(p: Dictionary, o: Dictionary) -> void:
	if o.has("buy"):
		p.coins -= Content.ITEMS[o.buy].price
		p.items[o.buy] += 1
		events.append("%s купил «%s»" % [p.id, Content.ITEMS[o.buy].name])
	match o.get("use", ""):
		"herb":
			p.items.herb -= 1
			p.stunned = 0
		"cloak":
			p.items.cloak -= 1
			p.cloak_turns = 2
		"oil":
			p.items.oil -= 1
			p.oil_round = current_round()


func _resolve_hiders() -> void:
	for h in _active(Role.HIDER):
		var o: Dictionary = orders[h.id]
		h.on_found = o.get("on_found", "flee")
		_shop_and_items(h, o)
		if o.has("decoy"):
			h.items.decoy -= 1
			decoys.append({pos = o.decoy, turn = turn, owner = h.id})
		var route := grid.path(h.pos, o.get("move", h.pos), speed(h))
		h.relocate = false
		if h.cloak_turns > 0:
			h.cloak_turns -= 1
		else:
			for c in route.slice(1):    # следы на каждой клетке пути, кроме стартовой; в укрытии следов нет
				if grid.get_cell(c) != Grid.Cell.COVER:
					tracks.append({pos = c, turn = turn, owner = h.id, life = h.track_life})
		h.pos = route[-1]
		for t in traps.duplicate():
			var reach: int = players[t.owner].trap_reach if players.has(t.owner) else 0
			if route.any(func(c): return Grid.dist(c, t.pos) <= reach):
				traps.erase(t)
				alarms.append({pos = h.pos, turn = turn, owner = t.owner, kind = "trap"})
				if players.has(t.owner):
					players[t.owner].coins += 1
				events.append("капкан %s сработал на %s" % [t.owner, h.id])
		if h.stunned > 0:
			h.stunned -= 1
		# задачи и риск
		for t in tasks:
			if t.pos == h.pos and not t.done:
				t.done = true
				tasks_done += 1
				h.coins += 2
				h.points += 3
				noises.append({pos = h.pos + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1)), turn = turn})
				events.append("%s выполнил задачу (%d из %d)" % [h.id, tasks_done, TASKS_TO_WIN])
		if grid.get_cell(h.pos) == Grid.Cell.RISKY:
			h.coins += 1
			h.points += 1
		if o.has("betray"):
			var ally: Dictionary = players[o.betray]
			alarms.append({pos = ally.pos, turn = turn, owner = "*", kind = "betray"})
			h.points += 2
			events.append("%s выдал %s" % [h.id, ally.id])


# ponytail: искатели разыгрываются по очереди добавления, а не строго одновременно; хватает для 1 искателя, для нескольких — общий проход «движение всех → встречи»
func _resolve_seekers() -> void:
	for s in _active(Role.SEEKER):
		var o: Dictionary = orders[s.id]
		_shop_and_items(s, o)
		if o.has("trap"):
			traps.append({pos = o.trap, owner = s.id})
			s.items.trap -= 1
		# засада: прятуны, которые до хода не чуяли этого искателя
		for h in _active(Role.HIDER):
			h.ambushed = Grid.dist(h.pos, s.pos) > SENSE_BASE + h.sense
		var route := grid.path(s.pos, o.get("move", s.pos), speed(s))
		var follow: int = s.follow
		s.tracked = route.any(func(c): return tracks.any(
			func(t): return t.pos == c and turn - t.turn <= follow))
		s.pos = route[-1]
		if s.stunned > 0:
			s.stunned -= 1
		for h in _active(Role.HIDER):
			if Grid.dist(h.pos, s.pos) <= 1:
				_encounter(s, h)
				if s.stunned > 0:
					break


func _encounter(s: Dictionary, h: Dictionary) -> void:
	var r := Combat.resolve(rng, s, h)
	encounters.append({turn = turn, seeker = s.id, hider = h.id, tracked = s.get("tracked", false), ambushed = h.get("ambushed", false), r = r,
		s_stats = {agility = s.agility, strength = s.strength}, h_stats = {agility = h.agility, strength = h.strength}})
	events.append("встреча %s и %s → %s %s" % [s.id, h.id, r.result, r])
	match r.result:
		"caught":
			h.caught = true                 # становится душой
			s.strength += 1                 # трофей искателя
			s.coins += 3
		"stunned":
			s.stunned = 2
			h.points += 2
		"escaped":
			var best: Vector2i = h.pos
			for c in grid.reach(h.pos, 2):
				if Grid.dist(c, s.pos) > Grid.dist(best, s.pos):
					best = c
			h.pos = best


func _end_turn() -> void:
	tracks = tracks.filter(func(t): return turn - t.turn < t.life)
	for h in _active(Role.HIDER):
		h.points += 1                       # дожил до конца хода
		if not in_zone(h.pos):              # вне зоны — выдаёт себя
			alarms.append({pos = h.pos, turn = turn + 1, owner = "*", kind = "zone"})
	for s in _active(Role.SEEKER):
		s.coins += 1
	if _active(Role.HIDER).is_empty():
		_finish(Role.SEEKER)
	elif tasks_done >= TASKS_TO_WIN:
		_finish(Role.HIDER)
	elif turn >= MAX_TURNS:
		_finish(Role.HIDER)
	else:
		var was := current_round()
		turn += 1
		phase = Phase.HIDERS
		if current_round() != was:
			_new_round()


func _new_round() -> void:
	events.append("раунд %d: зона сужается до %d" % [current_round(), zone_radius()])
	for p in players.values():
		if p.caught:
			continue
		if p.role == Role.HIDER:
			p.relocate = true
		var pool: Array = Content.PERKS.filter(func(k): return k.side == -1 or k.side == p.role)
		var picks: Array = []
		for i in 3:
			picks.append(pool.pop_at(rng.randi() % pool.size()))
		p.perk_choices = picks


func _finish(side: int) -> void:
	winner = side
	phase = Phase.OVER
	if mode == "ffa" and side == Role.HIDER:
		var best := -1
		for h in _active(Role.HIDER):
			if h.points > best:
				best = h.points
				winner_id = h.id
	events.append("конец партии: победили %s%s" % ["искатели" if side == Role.SEEKER else "прятуны", (" (%s)" % winner_id) if winner_id != "" else ""])


# ---------- что видит игрок ----------

## Ступень круга-индикатора для искателя: "рядом" / "близко" / "далеко".
func band(seeker_id: String) -> String:
	var s: Dictionary = players[seeker_id]
	var d := 1 << 30
	for h in _active(Role.HIDER):
		d = mini(d, Grid.dist(h.pos, s.pos))
	if d <= BAND_NEAR:
		return "рядом"
	return "близко" if d <= BAND_CLOSE else "далеко"


## Сила видимости следа для искателя: 0..1, гаснет с возрастом и с расстоянием за кругом.
func track_strength(s: Dictionary, t: Dictionary) -> float:
	var life: int = t.get("life", TRACK_MAX_AGE)
	var age: int = turn - t.turn
	if age >= life:
		return 0.0
	var sight := track_sight(s)
	var beyond: int = maxi(0, Grid.dist(t.pos, s.pos) - lamp_radius(s))
	if beyond > sight:
		return 0.0
	return (1.0 - float(age) / life) * (1.0 - float(beyond) / (sight + 1))


static func direction(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	if absi(d.x) >= absi(d.y):
		return Vector2i(signi(d.x), 0) if d.x != 0 else Vector2i(0, -1)
	return Vector2i(0, signi(d.y))


## Голоса навыков. Правило честности: голос с sure=true всегда говорит правду;
## неуверенный может ошибаться. Детерминированы по (зерно, ход, игрок) — view_for() чистая.
func voices_for(id: String) -> Array:
	var me: Dictionary = players[id]
	var vr := RandomNumberGenerator.new()
	vr.seed = hash([seed_value, turn, phase, id])
	var out: Array = []
	var acc: float = 0.55 + TIME[time_of_day].voice + me.voice_bonus + 0.1 * me.sight_bonus
	if me.role == Role.SEEKER and not me.caught:
		var target: Dictionary = {}
		for h in _active(Role.HIDER):
			if target.is_empty() or Grid.dist(h.pos, me.pos) < Grid.dist(target.pos, me.pos):
				target = h
		if not target.is_empty():
			var truth := direction(me.pos, target.pos)
			var right := vr.randf() < acc
			var dir := truth
			if not right:
				var wrong: Array = DIRS.keys().filter(func(k): return k != truth)
				dir = wrong[vr.randi() % wrong.size()]
			var sure := right and vr.randf() < acc
			out.append({skill = "Выслеживание", sure = sure,
				text = ("Он %s. Уверен." if sure else "Кажется, кто-то %s…") % DIRS[dir]})
		for d in decoys.filter(func(x): return x.turn == turn):
			out.append({skill = "Слух", sure = false, text = "Шорох %s… или показалось?" % DIRS[direction(me.pos, d.pos)]})
	elif me.role == Role.HIDER and not me.caught:
		var r: int = SENSE_BASE + me.sense
		for s in _active(Role.SEEKER):
			var d: int = Grid.dist(s.pos, me.pos)
			if d <= r:
				out.append({skill = "Страх", sure = true, text = "Шаги %s. Близко. Не дыши." % DIRS[direction(me.pos, s.pos)]})
			elif d <= r + 2:
				out.append({skill = "Страх", sure = false, text = "Будто бы фонарь %s…" % DIRS[direction(me.pos, s.pos)]})
		if me.sense > 0:
			for h in _active(Role.HIDER):
				if h.id != id and Grid.dist(h.pos, me.pos) <= r:
					out.append({skill = "Чутьё", sure = true, text = "Свой %s, рядом." % DIRS[direction(me.pos, h.pos)]})
		for sg in signals.filter(func(x): return x.turn == turn):
			out.append({skill = "Душа", sure = true, text = "Душа %s подаёт знак." % sg.owner})
	return out


## Туман войны: только то, что этот игрок вправе знать. Сервер шлёт клиенту это и ничего больше.
func view_for(id: String) -> Dictionary:
	var me: Dictionary = players[id]
	var v := {
		turn = turn, phase = phase, round = current_round(), time = time_of_day, mode = mode,
		zone = {center = zone_center, radius = zone_radius(), next = zone_radius(current_round() + 1)},
		me = me.duplicate(true), others = [], tracks = [], traps = [], alarms = [], noises = [],
		signals = [], decoys = [], voices = voices_for(id), tasks = tasks.duplicate(true),
		tasks_done = tasks_done, tasks_to_win = TASKS_TO_WIN,
		shops = shops.keys().filter(func(k): return shops[k] == me.role),
		lamp = lamp_radius(me) if me.role == Role.SEEKER else 0,
		winner = winner, winner_id = winner_id,
	}
	if me.role == Role.SEEKER:
		v.band = band(id)
		var lr := lamp_radius(me)
		for p in players.values():
			if p.id != id and (p.role == Role.SEEKER or Grid.dist(p.pos, me.pos) <= lr):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught})
		for t in tracks:
			var k := track_strength(me, t)
			if k > 0.0:
				v.tracks.append({pos = t.pos, strength = k})   # без owner: чей след — не знает
		for d in decoys.filter(func(x): return x.turn == turn and Grid.dist(x.pos, me.pos) <= lr + track_sight(me)):
			v.tracks.append({pos = d.pos, strength = 0.9})     # приманка выглядит как свежий след
		v.traps = traps.filter(func(t): return t.owner == id).map(func(t): return t.pos)
		v.alarms = alarms.filter(func(a): return (a.owner == id or a.owner == "*") and a.turn == turn).map(func(a): return a.pos)
		v.noises = noises.filter(func(n): return n.turn == turn).map(func(n): return n.pos)
	else:
		var r: int = SENSE_BASE + me.sense
		for p in players.values():
			if p.id == id:
				continue
			var near: bool = Grid.dist(p.pos, me.pos) <= r
			if (p.role == Role.SEEKER and (near or me.caught)) or (p.role == Role.HIDER and (me.sense > 0 and near or p.caught)):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught})
		v.signals = signals.filter(func(s): return s.turn == turn).map(func(s): return s.pos)
		v.decoys = decoys.filter(func(d): return d.owner == id and d.turn == turn).map(func(d): return d.pos)
	return v
