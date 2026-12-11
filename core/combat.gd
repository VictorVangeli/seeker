extends RefCounted
## Бой на d20 с преимуществом/помехой (как в 5e). Всё статично, ГСЧ передаётся снаружи.

enum Mode { DISADVANTAGE = -1, NORMAL = 0, ADVANTAGE = 1 }


static func mode_of(adv: bool, dis: bool) -> int:
	if adv == dis:
		return Mode.NORMAL
	return Mode.ADVANTAGE if adv else Mode.DISADVANTAGE


static func d20(rng: RandomNumberGenerator, mode := Mode.NORMAL) -> int:
	var a := rng.randi_range(1, 20)
	if mode == Mode.NORMAL:
		return a
	var b := rng.randi_range(1, 20)
	return maxi(a, b) if mode == Mode.ADVANTAGE else mini(a, b)


static func mod(stat: int) -> int:
	return floori((stat - 10) / 2.0)


## Встреча искателя s и прятуна h (словари игроков из Match).
## s.tracked → преимущество искателю; h.ambushed → помеха прятуну.
## Инициатива: d20+ловкость, ничья в пользу прятуна. Победитель выбирает: бой или побег.
## Возвращает {initiative:[s,h], choice, flee?:[h,s], fight?:[s,h], result}.
## result: "caught" (прятун пойман), "stunned" (искатель оглушён), "escaped" (прятун ушёл).
static func resolve(rng: RandomNumberGenerator, s: Dictionary, h: Dictionary) -> Dictionary:
	var s_mode := mode_of(s.get("tracked", false), false)
	var h_mode := mode_of(false, h.get("ambushed", false))
	var out := {}
	var si := d20(rng, s_mode) + mod(s.agility)
	var hi := d20(rng, h_mode) + mod(h.agility)
	out.initiative = [si, hi]
	var hider_chooses := hi >= si
	out.choice = h.get("on_found", "flee") if hider_chooses else "fight"
	if out.choice == "flee":
		var sf := d20(rng, s_mode) + mod(s.agility)
		var hf := d20(rng, h_mode) + mod(h.agility)
		out.flee = [hf, sf]
		if hf > sf:
			out.result = "escaped"
			return out
		h_mode = Mode.DISADVANTAGE  # не убежал — дерётся уставшим
	var sp := d20(rng, s_mode) + mod(s.strength)
	var hp := d20(rng, h_mode) + mod(h.strength)
	out.fight = [sp, hp]
	out.result = "caught" if sp > hp else "stunned"
	return out
