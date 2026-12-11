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


## Встреча-решение (DESIGN M7): обе стороны выбрали действие тайно.
## sc — искатель: "grab" | "cutoff" | "blind"; hc — прятун: "flee" | "fight" | "decoy".
## ctx: {tracked, ambushed (прятун застигнут), by_hider (напал прятун), tired (выносливость < 2)}.
## Возвращает {s_choice, h_choice, kind: "flee"|"fight"|"decoy", roll: [прятун, искатель], result}.
static func clash(rng: RandomNumberGenerator, s: Dictionary, h: Dictionary, sc: String, hc: String, ctx := {}) -> Dictionary:
	var out := {s_choice = sc, h_choice = hc, kind = hc}
	if hc == "decoy" and sc != "cutoff":
		out.result = "escaped"
		out.roll = []
		return out
	if hc == "decoy":
		out.kind = "flee"                          # путь отрезан — приманка не сработала, остаётся бежать
	var s_adv: bool = ctx.get("tracked", false)
	var s_dis := false
	var h_adv: bool = ctx.get("by_hider", false)
	var h_dis: bool = ctx.get("ambushed", false)
	if out.kind == "flee":
		h_dis = h_dis or sc == "cutoff" or ctx.get("tired", false)
		h_adv = h_adv or sc == "blind"
		var hf := d20(rng, mode_of(h_adv, h_dis)) + mod(h.agility)
		var sf := d20(rng, mode_of(s_adv, s_dis)) + mod(s.agility)
		out.roll = [hf, sf]
		out.result = "escaped" if hf > sf else "caught"
	else:
		s_dis = s_dis or sc == "cutoff" or ctx.get("by_hider", false)
		h_dis = h_dis or sc == "blind"
		var hp := d20(rng, mode_of(h_adv, h_dis)) + mod(h.strength)
		var sp := d20(rng, mode_of(s_adv, s_dis)) + mod(s.strength)
		out.roll = [hp, sp]
		out.result = "caught" if sp > hp else "stunned"
	return out
