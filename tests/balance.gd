extends SceneTree
## Баланс: N партий ботов на карте игры, сводка по механикам.
## godot --headless --path . -s tests/balance.gd -- [N]

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Content := preload("res://core/content.gd")
const Game := preload("res://game/game.gd")
const Bots := preload("res://game/bots.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var n := int(args[0]) if args.size() > 0 else 500
	var st := {seeker_wins = 0, task_wins = 0, survive_wins = 0, encounters = 0, caught = 0, stunned = 0, escaped = 0,
		fled = 0, fought = 0, s_init = 0, turns = 0, seen_turns = 0, seeker_turns = 0, band = {"рядом": 0, "близко": 0, "далеко": 0},
		tasks = 0, alarms = 0, min_dist = 0.0, tracked = 0, ambushed = 0, zero_enc = 0, items_bought = 0}
	for sd in n:
		var m := _make(sd + 1)
		var rng := RandomNumberGenerator.new()
		rng.seed = sd + 1
		var dsum := 0.0
		while m.phase != Match.Phase.OVER:
			var role := Match.Role.HIDER if m.phase == Match.Phase.HIDERS else Match.Role.SEEKER
			for p in m.players.values():
				if p.role == role and not p.caught and not m.orders.has(p.id) and m.phase != Match.Phase.OVER:
					if role == Match.Role.SEEKER:
						var v := m.view_for(p.id)
						st.seeker_turns += 1
						st.band[v.band] += 1
						if v.others.any(func(o): return o.role == Match.Role.HIDER and not o.caught):
							st.seen_turns += 1
						var d := 99
						for h in m.players.values():
							if h.role == Match.Role.HIDER and not h.caught:
								d = mini(d, Grid.dist(h.pos, p.pos))
						dsum += d
					var o := Bots.hider_order(m, p.id, rng) if role == Match.Role.HIDER else Bots.seeker_order(m, p.id, rng)
					if o.has("buy"):
						st.items_bought += 1
					if m.submit(p.id, o) != "":
						m.submit(p.id, {})
		st.turns += m.turn
		st.min_dist += dsum / m.turn
		st.tasks += m.tasks_done
		st.alarms += m.alarms.filter(func(a): return a.get("kind", "") == "trap").size()
		if m.winner == Match.Role.SEEKER:
			st.seeker_wins += 1
		elif m.tasks_done >= Match.TASKS_TO_WIN:
			st.task_wins += 1
		else:
			st.survive_wins += 1
		if m.encounters.is_empty():
			st.zero_enc += 1
		for e in m.encounters:
			st.encounters += 1
			st[e.r.result] += 1
			if e.r.has("flee"):
				st.fled += 1
			if e.r.has("fight"):
				st.fought += 1
			if e.r.initiative[0] > e.r.initiative[1]:
				st.s_init += 1
			if e.tracked:
				st.tracked += 1
			if e.ambushed:
				st.ambushed += 1
	var pc := func(a, b) -> String: return "%d%%" % roundi(100.0 * a / maxf(1, b))
	print("ПАРТИЙ %d" % n)
	print("победы: искатель %s · прятуны по задачам %s · прятуны дожили %s" % [pc.call(st.seeker_wins, n), pc.call(st.task_wins, n), pc.call(st.survive_wins, n)])
	print("встреч за партию %.2f · партий без встреч %s" % [float(st.encounters) / n, pc.call(st.zero_enc, n)])
	print("исходы встреч: пойман %s · оглушён %s · сбежал %s" % [pc.call(st.caught, st.encounters), pc.call(st.stunned, st.encounters), pc.call(st.escaped, st.encounters)])
	print("инициатива у искателя %s · по следу (преимущество) %s · засада на прятуна %s · дошло до боя %s" % [pc.call(st.s_init, st.encounters), pc.call(st.tracked, st.encounters), pc.call(st.ambushed, st.encounters), pc.call(st.fought, st.encounters)])
	print("искатель видит прятуна в %s своих ходов · среднее расстояние до ближайшего %.1f кл." % [pc.call(st.seen_turns, st.seeker_turns), st.min_dist / n])
	print("круг: рядом %s · близко %s · далеко %s" % [pc.call(st.band["рядом"], st.seeker_turns), pc.call(st.band["близко"], st.seeker_turns), pc.call(st.band["далеко"], st.seeker_turns)])
	print("задач за партию %.2f · тревог капканов %.2f · покупок %.2f · средняя длина %.1f хода" % [float(st.tasks) / n, float(st.alarms) / n, float(st.items_bought) / n, float(st.turns) / n])
	quit()


func _make(sd: int) -> Match:
	var g := Grid.new(12, 12)
	for y in 12:
		for x in 12:
			var ch: String = Game.MAP[y][x]
			g.set_cell(Vector2i(x, y), {"#": Grid.Cell.WALL, "~": Grid.Cell.WALL, "T": Grid.Cell.COVER, "r": Grid.Cell.RISKY}.get(ch, Grid.Cell.OPEN))
	var m := Match.new(g, sd)
	var r := RandomNumberGenerator.new()
	r.seed = sd
	var sk: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.SEEKER)
	var hk: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.HIDER)
	m.add_player("S", Match.Role.SEEKER, Game.SPAWN.S, {role = sk[r.randi() % 3], strength = 12, agility = 11, endurance = 12})
	for i in 3:
		var id: String = Game.IDS[i + 1]
		m.add_player(id, Match.Role.HIDER, Game.SPAWN[id], {role = hk[i], agility = 12 + r.randi() % 3})
	m.set_tasks(Game.TASKS)
	for c in Game.SHOPS:
		m.set_shop(c, Game.SHOPS[c])
	return m
