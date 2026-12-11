extends SceneTree
## Отбор пула карт по балансу: на каждой раскладке из assets/maps/candidates.json — N партий ботов,
## в пул берутся 30 раскладок, где победы искателя ближе всего к 50 %. Печатает PICK=… для concept/genart/bake.sh.
## godot --headless --path . -s tests/pick_maps.gd -- [N]

const Match := preload("res://core/match.gd")
const Game := preload("res://game/game.gd")
const Bots := preload("res://game/bots.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var n := int(args[0]) if args.size() > 0 else 60
	var cands: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/candidates.json"))
	var rows: Array = []
	for k in cands.size():
		Game.MAPS = [cands[k]]
		var sw := 0
		for sd in n:
			var m := Game.build_match(sd + 1)
			var rng := RandomNumberGenerator.new()
			rng.seed = sd
			while m.phase != Match.Phase.OVER:
				if m.phase == Match.Phase.ENCOUNTER:
					m.live.clear()
					m._run_encounters()
					continue
				for p in m.players.values():
					if not p.caught and not m.orders.has(p.id):
						if m.submit(p.id, Bots.hider_order(m, p.id, rng) if p.role == Match.Role.HIDER else Bots.seeker_order(m, p.id, rng)) != "":
							m.submit(p.id, {})
			sw += 1 if m.winner == Match.Role.SEEKER else 0
		rows.append([k, 100.0 * sw / n])
		print("карта %d: искатель %d%%" % [k, roundi(100.0 * sw / n)])
	rows.sort_custom(func(a, b): return absf(a[1] - 50) < absf(b[1] - 50))
	var best: Array = rows.slice(0, 30)
	var avg := 0.0
	for r in best:
		avg += r[1] / best.size()
	best.sort_custom(func(a, b): return a[0] < b[0])
	print("в пуле искатель в среднем %d%%" % roundi(avg))
	print("PICK=" + ",".join(best.map(func(r): return str(r[0]))))
	quit()
