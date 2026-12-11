extends RefCounted
## Простые боты. Видят мир только через view_for() — те же правила тумана войны, что у людей.

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")


static func hider_order(m: Match, id: String, rng: RandomNumberGenerator) -> Dictionary:
	var me: Dictionary = m.players[id]
	var v := m.view_for(id)
	var threats: Array = v.others.filter(func(o): return o.role == Match.Role.SEEKER).map(func(o): return o.pos)
	var best: Vector2i = me.pos
	var best_score := -INF
	for c in m.grid.reach(me.pos, m.speed(me)):
		var score := rng.randf()
		if m.grid.get_cell(c) == Grid.Cell.COVER:
			score += 2.0
		for t in threats:
			score += Grid.dist(c, t) * 1.5
		if c == me.pos and threats.is_empty():
			score += 1.5   # стоять тихо — не оставлять следов
		if score > best_score:
			best_score = score
			best = c
	return {move = best, on_found = "flee" if me.agility >= me.strength else "fight"}


static func seeker_order(m: Match, id: String, rng: RandomNumberGenerator) -> Dictionary:
	var me: Dictionary = m.players[id]
	var v := m.view_for(id)
	var goal = null
	var seen: Array = v.others.filter(func(o): return o.role == Match.Role.HIDER and not o.caught)
	if not seen.is_empty():
		goal = seen[0].pos
	elif not v.alarms.is_empty():
		goal = v.alarms[0]
	elif not v.tracks.is_empty():
		var strongest: Dictionary = v.tracks[0]
		for t in v.tracks:
			if t.strength > strongest.strength:
				strongest = t
		goal = strongest.pos
	var cells := m.grid.reach(me.pos, m.speed(me)).keys()
	var to: Vector2i = cells[rng.randi() % cells.size()]
	if goal != null:
		for c in cells:
			if Grid.dist(c, goal) < Grid.dist(to, goal):
				to = c
	var order := {move = to}
	if me.traps_left > 0 and rng.randf() < 0.25:
		for d in Grid.DIRS:
			if m.grid.passable(me.pos + d):
				order.trap = me.pos + d
				break
	return order
