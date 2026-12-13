extends SceneTree
## Баланс: N партий ботов на карте игры, сводка по механикам.
## godot --headless --path . -s tests/balance.gd -- [N] [погода|""] [карта]

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Content := preload("res://core/content.gd")
const Game := preload("res://game/game.gd")
const Bots := preload("res://game/bots.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var n := int(args[0]) if args.size() > 0 else 500
	var weather_only: String = args[1] if args.size() > 1 else ""
	if args.size() > 2:                 # третий аргумент — только карта K из пула
		Game.build_match(1)
		Game.MAPS = [Game.MAPS[int(args[2])]]
	var st := {reasons = {}, seeker_wins = 0, task_wins = 0, victim_wins = 0, encounters = 0, caught = 0, torn = 0, stunned = 0, escaped = 0,
		by_hider = 0, spirit_lost = 0, searches = 0, search_hits = 0, snared = 0, sprints = 0, zero_enc = 0,
		turns = 0, seen_turns = 0, seeker_turns = 0, band = {"рядом": 0, "близко": 0, "далеко": 0}, tasks = 0, items_bought = 0, fires = 0, fires_ok = 0, capped = 0, lens = [], rolls = {}, rescues = 0, frozen = 0, fog = 0, fog_warn = 0, doused = 0, forks = 0, douse_wins = 0}
	var by_w := {}
	var choices := {}
	for sd in n:
		var m := _make(sd + 1, weather_only)
		var lit_seen := {}
		var cage_run := {}
		var long_cage := false
		var rng := RandomNumberGenerator.new()
		rng.seed = sd + 1
		while m.phase != Match.Phase.OVER:
			if m.phase == Match.Phase.ENCOUNTER:
				m.live.clear()
				m._run_encounters()
				continue
			for q in m.players.values():
				if q.caught and q.role == Match.Role.HIDER:
					Bots.soul(m, q.id)
					cage_run[q.id] = cage_run.get(q.id, 0) + 1
					st.cage_max = maxi(st.get("cage_max", 0), cage_run[q.id])
				else:
					if cage_run.get(q.id, 0) >= 8:
						long_cage = true
					cage_run[q.id] = 0
			for p in m.players.values():
				var role: int = p.role
				if not p.caught and not m.orders.has(p.id) and m.phase != Match.Phase.OVER:
					if role == Match.Role.SEEKER:
						var v := m.view_for(p.id)
						st.seeker_turns += 1
						st.band[v.band] += 1
						if v.others.any(func(o): return o.role == Match.Role.HIDER and not o.caught):
							st.seen_turns += 1
						var fire: Array = v.tasks.filter(func(t): return t.done)
						for t in fire:
							if not lit_seen.has(t.pos + Vector2i(m.turn - Match.HOLD + t.burn, 0) * 100):   # огонь только что загорелся (срок может быть короче — перекличка)
								lit_seen[t.pos + Vector2i(m.turn - Match.HOLD + t.burn, 0) * 100] = true
								st.fires += 1
								st.fires_ok += 1 if t.eta <= t.burn else 0
						# развилка: к каждому из двух огней успеть можно, к обоим — нет
						var sp: int = m.speed(m.players[p.id], true)
						var fork := false
						for a in fire:
							for b in fire:
								if a.pos < b.pos and a.eta <= a.burn and b.eta <= b.burn:
									var ab: int = a.eta + ceili(float(m.grid.travel(a.pos, b.pos)) / sp)
									var ba: int = b.eta + ceili(float(m.grid.travel(b.pos, a.pos)) / sp)
									if ab > b.burn and ba > a.burn:
										fork = true
						st.forks += 1 if fork else 0
					var o := Bots.hider_order(m, p.id, rng) if role == Match.Role.HIDER else Bots.seeker_order(m, p.id, rng)
					st.items_bought += 1 if o.has("buy") else 0
					st.sprints += 1 if o.get("sprint", false) else 0
					st.searches += 1 if o.has("search") else 0
					if m.submit(p.id, o) != "":
						m.submit(p.id, {})
		st.capped += 1 if m.turn >= Match.MAX_TURNS else 0
		st.lens.append(m.turn)
		st.long_cage = st.get("long_cage", 0) + (1 if long_cage or cage_run.values().any(func(x): return x >= 8) else 0)
		st.fog_final = st.get("fog_final", 0) + (1 if m.win_reason.begins_with("пойманы все") and m.events.slice(-8).any(func(e): return e.begins_with("туман забрал")) else 0)
		var rk: String = m.win_reason.split(",")[0].substr(0, 28)
		st.reasons[rk] = st.reasons.get(rk, 0) + 1
		if m.turn >= Match.MAX_TURNS:
			var hs: Array = m.players.values().filter(func(q): return q.role == Match.Role.HIDER).map(func(q): return "%s%s%s%s" % [q.id, q.pos, "*" if q.caught else "", "H" if q.hidden else ""])
			var ss: Array = m.players.values().filter(func(q): return q.role == Match.Role.SEEKER).map(func(q): return "%s%s sp%d st%d" % [q.id, q.pos, q.spirit, q.stunned])
			print("LONG seed %d score %s zone %s r%d cage %s | %s | %s | tail %s" % [sd + 1, m.score, m.zone_c(), m.zone_radius(), m.cage, hs, ss, m.events.slice(-6)])
		for r in m.rolls:
			var k: String = "%s/%s" % [r.act, r.tier]
			st.rolls[k] = st.rolls.get(k, 0) + 1
		st.rescues += m.events.filter(func(e): return e.contains(" выручил ")).size()
		for key in ["нашёл чашу", "нашёл оберег", "нашёл свечу", "заложил", "алтарь собран", "разорил алтарь", "растоптал", "не встала", "светит — заложить", "передал", "подобрал", "ничего не нащупал", "зажёг", "не занялся", "не принимает", "вырвался"]:
			st.get_or_add("alt", {})[key] = st.alt.get(key, 0) + m.events.filter(func(e): return e.contains(key)).size()
		st.frozen += m.events.filter(func(e): return e.ends_with("дрожит от холода")).size()
		st.turns += m.turn
		st.tasks += m.tasks_done
		st.search_hits += m.events.filter(func(e): return e.begins_with("обыск:") and not e.ends_with("пусто")).size()
		st.snared += m.events.filter(func(e): return e.ends_with("попал в силок")).size()
		st.spirit_lost += m.events.filter(func(e): return e.contains("теряет дух")).size()
		st.fog += m.events.filter(func(e): return e.begins_with("туман забрал")).size()
		st.fog_warn += m.events.filter(func(e): return e.ends_with("в тумане за кругом")).size()
		st.doused += m.doused
		st.douse_wins += 1 if m.win_reason.contains("потушено") else 0
		var w: Dictionary = by_w.get(m.weather, {n = 0, s = 0})
		w.n += 1
		if m.winner == Match.Role.SEEKER:
			st.seeker_wins += 1
			w.s += 1
		elif m.win_reason.contains("жертв"):
			st.victim_wins += 1
		else:
			st.task_wins += 1
		by_w[m.weather] = w
		if m.encounters.is_empty():
			st.zero_enc += 1
		for e in m.encounters:
			st.encounters += 1
			st[e.r.result] += 1
			st.by_hider += 1 if e.by_hider else 0
			var k: String = "%s/%s" % [e.r.s_choice, e.r.h_choice]
			choices[k] = choices.get(k, 0) + 1
	var pc := func(a, b) -> String: return "%d%%" % roundi(100.0 * a / maxf(1, b))
	print("ПАРТИЙ %d%s" % [n, (" · условие " + weather_only) if weather_only else ""])
	print("алтари за партию: %s" % ", ".join(st.get("alt", {}).keys().map(func(k): return "%s %.2f" % [k, st.alt[k] / float(n)])))
	print("влияние: в клети 8+ ходов подряд — %s партий · финал «пойманы все» туманом — %s" % [pc.call(st.get("long_cage", 0), n), pc.call(st.get("fog_final", 0), n)])
	print("победы: искатель %s · прятуны задачами %s · искатель стал жертвой %s" % [pc.call(st.seeker_wins, n), pc.call(st.task_wins, n), pc.call(st.victim_wins, n)])
	print("встреч за партию %.2f · партий без встреч %s · нападений прятунов %.2f · потерь духа %.2f" % [float(st.encounters) / n, pc.call(st.zero_enc, n), float(st.by_hider) / n, float(st.spirit_lost) / n])
	print("исходы встреч: пойман %s · вырвался %s · оглушён %s · сбежал %s" % [pc.call(st.caught, st.encounters), pc.call(st.torn, st.encounters), pc.call(st.stunned, st.encounters), pc.call(st.escaped, st.encounters)])
	print("обысков %.2f (находок %.2f) · силков сработало %.2f · рывков %.2f за партию" % [float(st.searches) / n, float(st.search_hits) / n, float(st.snared) / n, float(st.sprints) / n])
	print("искатель видит прятуна в %s ходов · круг: рядом %s · близко %s · далеко %s" % [pc.call(st.seen_turns, st.seeker_turns), pc.call(st.band["рядом"], st.seeker_turns), pc.call(st.band["близко"], st.seeker_turns), pc.call(st.band["далеко"], st.seeker_turns)])
	print("огней %.2f за партию · успеть можно к %d%% · потушено %.2f · развилок %.2f за партию" % [float(st.fires) / n, roundi(100.0 * st.fires_ok / maxi(1, st.fires)), float(st.doused) / n, float(st.forks) / n])
	print("выручили из клети %.2f · окоченевших ходов %.2f за партию" % [float(st.rescues) / n, float(st.frozen) / n])
	st.lens.sort()
	print("длина партии: медиана %d · 90%% до %d · самая долгая %d ходов" % [st.lens[n / 2], st.lens[n * 9 / 10], st.lens[-1]])
	print("причины: ", st.reasons)
	print("ранние (до 12-го хода): %d · 40+ ходов: %d" % [st.lens.filter(func(x): return x <= 12).size(), st.lens.filter(func(x): return x >= 40).size()])
	print("броски: ", st.rolls)
	print("туман: выходов за круг %.2f · забрал %.2f за партию" % [float(st.fog_warn) / n, float(st.fog) / n])
	print("задач за партию %.2f · покупок %.2f · средняя длина %.1f хода" % [float(st.tasks) / n, float(st.items_bought) / n, float(st.turns) / n])
	print("искатель побеждает по условиям: %s" % ", ".join(by_w.keys().map(func(k): return "%s %s" % [k, pc.call(by_w[k].s, by_w[k].n)])))
	print("выборы на встречах (искатель/прятун): %s" % JSON.stringify(choices))
	quit()


func _make(sd: int, weather := "") -> Match:
	var args := OS.get_cmdline_user_args()
	var hn := int(args[args.find("hiders") + 1]) if args.has("hiders") else 3
	return Game.build_match(sd, "dusk", "team", weather, {}, hn)
