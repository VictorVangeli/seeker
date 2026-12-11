extends RefCounted
## Простые боты. Видят мир только через view_for() — те же правила тумана войны, что у людей.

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


static func hider_order(m: Match, id: String, rng: RandomNumberGenerator) -> Dictionary:
	_pick_perk(m, id, rng)
	var me: Dictionary = m.players[id]
	var v := m.view_for(id)
	var threats: Array = v.others.filter(func(o): return o.role == Match.Role.SEEKER).map(func(o): return o.pos)
	var open_tasks: Array = v.tasks.filter(func(t): return not t.done).map(func(t): return t.pos)
	var z: Dictionary = v.zone
	var best: Vector2i = me.pos
	var best_score := -INF
	for c in m.grid.reach(me.pos, m.speed(me)):
		var score := rng.randf()
		if m.grid.get_cell(c) == Grid.Cell.COVER:
			score += 2.0
		if m.grid.get_cell(c) == Grid.Cell.RISKY and threats.is_empty():
			score += 1.0
		for t in threats:
			score += Grid.dist(c, t) * 1.5
		if threats.is_empty():
			for t in open_tasks:
				score += 3.0 / (1 + Grid.dist(c, t))
			if c == me.pos:
				score += 0.8
		var zr: int = z.next if v.turn % Match.ROUND_LEN == 0 else z.radius
		if maxi(absi(c.x - z.center.x), absi(c.y - z.center.y)) > zr:
			score -= 4.0
		if score > best_score:
			best_score = score
			best = c
	var order := {move = best, on_found = "flee" if me.agility >= me.strength else "fight"}
	if not threats.is_empty() and me.items.decoy > 0:
		var away: Vector2i = me.pos + (me.pos - threats[0]).sign() * 2
		for c in m.grid.reach(me.pos, me.decoy_reach):
			if Grid.dist(c, threats[0]) > Grid.dist(me.pos, threats[0]) or c == away:
				order.decoy = c
				break
	if me.stunned > 0 and me.items.herb > 0:
		order.use = "herb"
	_shopping(v, order, ["cloak", "decoy", "herb"])
	return order


static func seeker_order(m: Match, id: String, rng: RandomNumberGenerator) -> Dictionary:
	_pick_perk(m, id, rng)
	var me: Dictionary = m.players[id]
	var v := m.view_for(id)
	var goal = null
	var seen: Array = v.others.filter(func(o): return o.role == Match.Role.HIDER and not o.caught)
	if not seen.is_empty():
		goal = seen[0].pos
	elif not v.alarms.is_empty():
		goal = v.alarms[0]
	elif not v.noises.is_empty():
		goal = v.noises[0]
	elif not v.tracks.is_empty():
		var strongest: Dictionary = v.tracks[0]
		for t in v.tracks:
			if t.strength > strongest.strength:
				strongest = t
		goal = strongest.pos
	else:
		var open_tasks: Array = v.tasks.filter(func(t): return not t.done)
		if not open_tasks.is_empty() and rng.randf() < 0.5:
			goal = open_tasks[rng.randi() % open_tasks.size()].pos
	var cells := m.grid.reach(me.pos, m.speed(me)).keys()
	var to: Vector2i = cells[rng.randi() % cells.size()]
	if goal != null:
		for c in cells:
			if Grid.dist(c, goal) < Grid.dist(to, goal):
				to = c
	var order := {move = to}
	if me.items.trap > 0 and rng.randf() < 0.3:
		for d in Grid.DIRS:
			if m.grid.passable(me.pos + d):
				order.trap = me.pos + d
				break
	_shopping(v, order, ["trap", "oil"])
	if order.get("buy", "") == "oil" or (me.items.oil > 0 and goal == null):
		order.use = "oil"
	return order
