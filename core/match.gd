extends RefCounted
## Партия: фазы ходов по ролям, следы, ловушки, круг-индикатор, туман войны, встречи.
## Чистая логика без графики — её же будет крутить сервер. Клиент получает только view_for().

const Grid := preload("res://core/grid.gd")
const Combat := preload("res://core/combat.gd")

enum Role { SEEKER, HIDER }
enum Phase { HIDERS, SEEKERS, OVER }

const LAMP_RADIUS := 3      # круг фонаря: внутри искатель видит всё
const SENSE_BASE := 3       # «чутьё» прятуна: на каком расстоянии он чувствует искателя
const TRACK_MAX_AGE := 3    # след живёт столько ходов
const TRACK_SIGHT := 2      # насколько за кругом ещё видны свежие следы
const MAX_TURNS := 12
const BAND_NEAR := 2        # «рядом»
const BAND_CLOSE := 5       # «близко», дальше — «далеко»

var grid: Grid
var rng := RandomNumberGenerator.new()
var turn := 1
var phase := Phase.HIDERS
var winner := -1            # Role или -1
var players := {}           # id -> {id, role, pos, str, agi, end, sense, stunned, caught, ...}
var orders := {}            # id -> {move: Vector2i, trap?: Vector2i, on_found?: "fight"|"flee"}
var tracks: Array = []      # {pos, turn, owner}
var traps: Array = []       # {pos, owner}
var alarms: Array = []      # {pos, turn, owner} — сработавшие ловушки, видны хозяину
var events: Array = []         # события хода, для отладки и проверки детерминизма


func _init(g: Grid, seed_value := 1) -> void:
	grid = g
	rng.seed = seed_value


func add_player(id: String, role: int, pos: Vector2i, stats := {}) -> void:
	players[id] = {
		id = id, role = role, pos = pos,
		strength = stats.get("strength", 10), agility = stats.get("agility", 10), endurance = stats.get("endurance", 10),
		sense = stats.get("sense", 0), stunned = 0, caught = false,
		traps_left = stats.get("traps", 2) if role == Role.SEEKER else 0,
	}


func speed(p: Dictionary) -> int:
	var s := 2 + (1 if p.endurance >= 12 else 0)
	return maxi(1, s / 2) if p.stunned > 0 else s


func _active(role: int) -> Array:
	return players.values().filter(func(p): return p.role == role and not p.caught)


func _phase_role() -> int:
	return Role.HIDER if phase == Phase.HIDERS else Role.SEEKER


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
	var to: Vector2i = order.get("move", p.pos)
	if grid.path(p.pos, to, speed(p)).is_empty():
		return "клетка недостижима"
	if order.has("trap"):
		if p.role != Role.SEEKER or p.traps_left <= 0:
			return "нет ловушек"
		if Grid.dist(p.pos, order.trap) > 1 or not grid.passable(order.trap):
			return "ловушку можно поставить только рядом"
	orders[id] = order
	if _active(_phase_role()).all(func(q): return orders.has(q.id)):
		_resolve_phase()
	return ""


func _resolve_phase() -> void:
	if phase == Phase.HIDERS:
		_resolve_hiders()
		phase = Phase.SEEKERS
	else:
		_resolve_seekers()
		_end_turn()
	orders.clear()


func _resolve_hiders() -> void:
	for h in _active(Role.HIDER):
		var o: Dictionary = orders[h.id]
		h.on_found = o.get("on_found", "flee")
		var route := grid.path(h.pos, o.get("move", h.pos), speed(h))
		for c in route.slice(1):    # следы на каждой клетке пути, кроме стартовой
			tracks.append({pos = c, turn = turn, owner = h.id})
		h.pos = route[-1]
		for t in traps.duplicate():
			if route.has(t.pos):
				traps.erase(t)
				alarms.append({pos = t.pos, turn = turn, owner = t.owner})
				events.append("ловушка %s сработала на %s" % [t.owner, h.id])
		if h.stunned > 0:
			h.stunned -= 1


# ponytail: искатели разыгрываются по очереди добавления, а не строго одновременно; хватает для 1 искателя, для нескольких — общий проход «движение всех → встречи»
func _resolve_seekers() -> void:
	for s in _active(Role.SEEKER):
		var o: Dictionary = orders[s.id]
		if o.has("trap"):
			traps.append({pos = o.trap, owner = s.id})
			s.traps_left -= 1
		# засада: прятуны, которые до хода не чуяли этого искателя
		for h in _active(Role.HIDER):
			h.ambushed = Grid.dist(h.pos, s.pos) > SENSE_BASE + h.sense
		var route := grid.path(s.pos, o.get("move", s.pos), speed(s))
		s.tracked = route.any(func(c): return tracks.any(
			func(t): return t.pos == c and turn - t.turn <= 1))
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
	events.append("встреча %s и %s → %s %s" % [s.id, h.id, r.result, r])
	match r.result:
		"caught":
			h.caught = true                 # становится душой
			s.strength += 1                      # трофей искателя
		"stunned":
			s.stunned = 2
		"escaped":
			var best: Vector2i = h.pos
			for c in grid.reach(h.pos, 2):
				if Grid.dist(c, s.pos) > Grid.dist(best, s.pos):
					best = c
			h.pos = best


func _end_turn() -> void:
	tracks = tracks.filter(func(t): return turn - t.turn < TRACK_MAX_AGE)
	if _active(Role.HIDER).is_empty():
		winner = Role.SEEKER
		phase = Phase.OVER
	elif turn >= MAX_TURNS:
		winner = Role.HIDER
		phase = Phase.OVER
	else:
		turn += 1
		phase = Phase.HIDERS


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
	var age: int = turn - t.turn
	if age >= TRACK_MAX_AGE:
		return 0.0
	var beyond: int = maxi(0, Grid.dist(t.pos, s.pos) - LAMP_RADIUS)
	if beyond > TRACK_SIGHT:
		return 0.0
	return (1.0 - float(age) / TRACK_MAX_AGE) * (1.0 - float(beyond) / (TRACK_SIGHT + 1))


## Туман войны: только то, что этот игрок вправе знать. Сервер шлёт клиенту это и ничего больше.
func view_for(id: String) -> Dictionary:
	var me: Dictionary = players[id]
	var v := {turn = turn, phase = phase, me = me.duplicate(), others = [], tracks = [], traps = [], alarms = []}
	if me.role == Role.SEEKER:
		v.band = band(id)
		for p in players.values():
			if p.id != id and (p.role == Role.SEEKER or Grid.dist(p.pos, me.pos) <= LAMP_RADIUS):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught})
		for t in tracks:
			var k := track_strength(me, t)
			if k > 0.0:
				v.tracks.append({pos = t.pos, strength = k})   # без owner: чей след — не знает
		v.traps = traps.filter(func(t): return t.owner == id).map(func(t): return t.pos)
		v.alarms = alarms.filter(func(a): return a.owner == id and a.turn == turn).map(func(a): return a.pos)
	else:
		var r: int = SENSE_BASE + me.sense
		for p in players.values():
			if p.id == id:
				continue
			var near: bool = Grid.dist(p.pos, me.pos) <= r
			if (p.role == Role.SEEKER and near) or (p.role == Role.HIDER and me.sense > 0 and near):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught})
	return v
