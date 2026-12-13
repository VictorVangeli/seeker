extends RefCounted
## Партия по DESIGN.md (Q-решения и «Механики v2»): фазы по ролям, раунды с сужающейся зоной-кругом,
## следы, капканы и силки, укрытия и обыск, выносливость и рывок, встреча-решение, дух искателя,
## задачи, лавки, роли и перки, голоса навыков, ветер и запах, условия локации, души, предательство.
## Чистая логика без графики — её же будет крутить сервер. Клиент получает только view_for().

const Grid := preload("res://core/grid.gd")
const Combat := preload("res://core/combat.gd")
const Content := preload("res://core/content.gd")

enum Role { SEEKER, HIDER }
enum Phase { ORDERS, OVER, ENCOUNTER }   # ход: все тайно отдают приказы → разыгрываются разом

const LAMP_RADIUS := 3      # круг фонаря в сумерки: внутри искатель видит всё
const SENSE_BASE := 3       # «чутьё» прятуна: на каком расстоянии он видит искателя
const TRACK_MAX_AGE := 3
const TRACK_SIGHT := 2
const MAX_TURNS := 200     # только предохранитель от вечной партии: играют до победы (счёт, все пойманы, дух)
const ENDGAME := 38        # с этого хода туман дожимает круг на 1 каждые ENDGAME_STEP хода — до одной клетки, огни не спасают
const ENDGAME_STEP := 3
const ZONE_GROW := 3       # каждый горящий и освящённый алтарь расширяет круг на 1 и тянет его к себе — не больше чем на столько
const WIN_SCORE := 15      # гонка очков: первый набравший побеждает; 15 — три освящения сами решают партию
const PTS := {catch = 3, douse = 4, holy = 6, spirit = 1, fog = 1, rescue = 1, broken = 2, scatter = 2, tear = 0, build = 3}
## Алтарь собирают: чаша (у изб — вскрыть или выломать) и оберег (на деревьях и в буреломе — снять или сорвать)
## закладывают на святой земле, потом зажигают свечой (стога). В руках — не больше CARRY деталей; союзнику рядом можно передать.
const CARRY := 3
const MIRAGE_EVERY := 4     # душа в клети раз в столько ходов наводит морок — ложный шум для искателя
const ALTAR_APART := 6      # алтари не ближе 6 клеток друг к другу
const ALTAR_PARTS := ["bowl", "sign"]
const PART_NAME := {candle = "свеча", bowl = "чаша", sign = "оберег"}
const PART_ACC := {candle = "свечу", bowl = "чашу", sign = "оберег"}
const PARTS_EACH := 10      # чаш и оберегов на карте — по столько
const FIELD := {candle = "relic", bowl = "bowl", sign = "sign"}
const LOOT_ACT := {candle = "dig", bowl = "pry", sign = "take"}
const STONE_SENSE := 3     # прятун узнаёт алтарь, только подойдя на 3 клетки: место обряда надо найти («Чутьё» ведёт)
const MAX_FIRES := 2       # одновременно горят не больше двух огней: развилка — да, тройной залп — нет
const DAWN := 60           # рассвет: финальный круг уже давно сжат — побеждает тот, кто впереди по очкам
const BROKEN := 3          # сломленный искатель столько ходов оглушён у клети   # поймал / потушил огонь — искателю; освятил / отнял дух — прятунам
const ROUND_LEN := 3
## Круг тумана: до ZONE_START — тумана нет (разведка); потом круг во всю карту и сужается равномерно,
## не больше клетки за ход, до ZONE_MIN к ходу ZONE_END. Никого не отрезает разом — есть время отойти.
const ZONE_START := 6
const ZONE_END := 34
const ZONE_MIN := 2
const WARMTH := 8          # тепло прятуна: в чистом поле −1 раз в 2 хода в дождь, грозу, туман (в сухую — раз в 3 хода), в стогу +1, у огня +2
const COLD_EVERY := 3      # в сухую погоду поле студит раз в столько ходов
const FIRE_WARM := 2       # огонь греет в этом радиусе — и виден всем: тепло стоит риска
const WOUND := 3           # ушёл от искателя — ранен столько ходов: кровь оставляет след везде, даже в стогу
## Рискованные действия решает d20 + модификатор параметра против сложности. Способ выбирает игрок (o.mode).
## Ступени: 20 — блестяще, ≥ сложности — успех, до 4 ниже — с ценой, ниже — провал, 1 — беда.
const MODES := {
	search = [
		{id = "careful", name = "Аккуратно", stat = "agility", dc = 9, text = "тихо, стог цел; провал — можно не заметить спрятанного"},
		{id = "rough", name = "Разворошить", stat = "", dc = 0, text = "найдёте наверняка, но шумно: прятуны слышат, стог разрушен"},
	],
	douse = [
		{id = "run", name = "Сбить на бегу", stat = "agility", dc = 10, text = "дошли этим ходом: провал — огонь горит, обожглись"},
		{id = "stomp", name = "Затоптать", stat = "", dc = 0, text = "стоите у огня с начала хода: наверняка, алтарь не зажечь дольше"},
	],
	ritual = [
		{id = "calm", name = "Шёпотом", stat = "agility", dc = 6, text = "тихо; провал — не вышло, попробуйте ещё раз"},
		{id = "loud", name = "Во весь голос", stat = "", dc = 0, text = "наверняка, но искатель услышит, где вы"},
	],
	dig = [
		{id = "feel", name = "Ощупью", stat = "agility", dc = 6, text = "тихо; провал — можно пропустить свечу"},
		{id = "rake", name = "Перерыть", stat = "", dc = 0, text = "найдёте наверняка, но шумно — искатель слышит"},
	],
	pry = [
		{id = "pick", name = "Вскрыть", stat = "agility", dc = 9, text = "тихо; провал — замок не поддался"},
		{id = "smash", name = "Выломать", stat = "strength", dc = 5, text = "почти наверняка, но грохот слышен искателю"},
	],
	take = [
		{id = "untie", name = "Снять осторожно", stat = "agility", dc = 7, text = "тихо; провал — оберег не отвязался"},
		{id = "tear", name = "Сорвать", stat = "", dc = 0, text = "наверняка, но треск веток слышен искателю"},
	],
	spot = [{id = "spot", name = "Заметить силок", stat = "agility", dc = 15, text = "успех — силок замечен и снят"}],
	dodge = [{id = "dodge", name = "Увернуться от капкана", stat = "agility", dc = 11, text = "успех — капкан не захлопнулся"}],
	rescue = [
		{id = "sneak", name = "Тихо отпереть", stat = "agility", dc = 11, text = "искатель не узнает; провал — клеть не поддалась"},
		{id = "break", name = "Выломать", stat = "strength", dc = 7, text = "почти наверняка, но искатель слышит, где вы"},
	],
}
const RESCUE_SAFE := 4     # искатель дальше от клети — выручают без броска
const ZONE_WARN := 3       # сужение объявляют за столько ходов: на карте виден будущий круг
const RELOCATE := 1
const TASKS_TO_WIN := 3     # столько алтарей нужно освятить
const SEAL := 2            # потушенный алтарь столько ходов нельзя зажечь
const ECHO := 2             # развилка: алтарь, зажжённый, пока горит другой (не ближе ECHO_APART), освятится на столько ходов быстрее
const ECHO_APART := 9       # шагов пути (брод — 3, кроны и бурелом — 2, обход изб и реки считается): ~3 хода искателя
const HOLD := 6            # зажжённый алтарь должен прогореть столько ходов, чтобы освятиться; пока горит — искатель может потушить
const RELICS := 9          # свечей-реликвий в тайниках; без свечи обряд не начать
const BARK := 2            # собака лает, если кто-то закончил фазу в стольких шагах от будки
const TASK_WORK := 1      # обряд — столько ходов подряд стоять у алтаря с приказом ritual; каждый ход слышно
const BAND_NEAR := 2
const BAND_CLOSE := 5
const STAMINA := 6          # M6
const SPRINT := 1           # +клеток за рывок
const SPRINT_COST := 2      # цена рывка в выносливости
const FLEE_COST := 2
const SPIRIT := 3           # M8: дух искателя
const SMELL := 6            # M9: дальность запаха
const TIME := {
	"day": {lamp = 1, sight = 1, voice = 0.1},
	"dusk": {lamp = 0, sight = 0, voice = 0.0},
	"night": {lamp = -1, sight = -1, voice = -0.2},
}
const WEATHERS := ["ясно", "дымка", "дождь", "листва", "вороны", "гроза"]
const DIRS := {Vector2i(0, -1): "на севере", Vector2i(0, 1): "на юге", Vector2i(1, 0): "на востоке", Vector2i(-1, 0): "на западе"}
const WIND_NAMES := {Vector2i(0, 1): "с севера", Vector2i(0, -1): "с юга", Vector2i(-1, 0): "с востока", Vector2i(1, 0): "с запада"}

var grid: Grid
var rng := RandomNumberGenerator.new()
var seed_value := 1
var mode := "team"
var flags := {shop = true, perks = true, weather = true}   # системы партии: на тестах включать по одной
var time_of_day := "dusk"
var weather := "ясно"
var wind := Vector2i(0, 1)  # куда дует (воздух движется по этому вектору)
var turn := 1
var phase := Phase.ORDERS
var winner := -1
var winner_id := ""
var win_reason := ""
var players := {}
var orders := {}
var tracks: Array = []      # {pos, turn, owner, life}
var traps: Array = []       # капканы искателя {pos, owner}
var snares: Array = []      # силки прятунов {pos, owner}
var alarms: Array = []      # {pos, turn, owner, kind}; owner "*" — всем искателям
var decoys: Array = []      # метки событий {turn} — ход, в который их видят (следующий за розыгрышем)
var noises: Array = []
var signals: Array = []
var rustles: Array = []     # шорох листвы {pos, turn}
var crows: Array = []       # вороны {pos, turn} — видят все
var searched: Array = []    # пустые обыски {pos, turn, owner}
var tasks: Array = []
var shops := {}
var zone_center := Vector2i(6, 6)
var tasks_done := 0         # сколько алтарей освящено
var doused := 0             # сколько огней потушил искатель
var score := {Role.SEEKER: 0, Role.HIDER: 0}
var reveal_all := false     # проверки: алтари и лавки известны сразу
var known := {}             # роль -> {клетка: true} — найденные алтари и лавки команды
var explored := {}          # роль -> {клетка: true} — разведанные клетки команды
var relics: Array = []      # тайники со свечами {pos}
var dug: Array = []         # пустые поиски прятунов {pos, turn}
var kennels: Array = []     # будки с собаками
## Мир меняется посреди партии — объявляется за SHIFT_WARN хода: погода сменится, в сумерках опустится ночь (фонарь и следы хуже).
## Планы, верные в начале, к середине устаревают.
var shifts: Array = []
const SHIFT_WARN := 2
var intents := {}            # id прятуна -> {pos, turn}: «зажгу здесь» — видят только союзники, искатель нет
var cage := Vector2i(-1, -1) # клеть у старта искателя: туда уводят пойманных, товарищ рядом — выручил
var rolls: Array = []       # броски хода {turn, id, act, mode, die, bonus, dc, total, tier, pos} — для анимации и журнала
var ruined: Array = []      # разворошённые искателем стога — спрятаться в них больше нельзя
var barks: Array = []       # {pos, turn, role} — кто разбудил собаку
var flash := 0              # ход, в который молния осветила всё
var live := {}              # id игроков-людей: встреча ждёт их выбора (Phase.ENCOUNTER)
var enc_queue: Array = []   # встречи к разыгрыванию {seeker, hider, by_hider, from_hide, ambushed, choices}
var encounters: Array = []  # разыгранные — для экрана встречи
var events: Array = []


func _init(g: Grid, seed_v := 1, time := "dusk", game_mode := "team", weather_v := "") -> void:
	grid = g
	seed_value = seed_v
	rng.seed = seed_v
	time_of_day = time
	mode = game_mode
	zone_center = Vector2i(rng.randi_range(4, g.w - 5), rng.randi_range(4, g.h - 5))
	wind = WIND_NAMES.keys()[rng.randi() % 4]
	weather = weather_v if weather_v in WEATHERS else WEATHERS[rng.randi() % WEATHERS.size()]
	var sr := RandomNumberGenerator.new()      # своё зерно: смены мира не сдвигают остальной случай партии
	sr.seed = seed_v * 7919 + 13
	shifts = [{turn = sr.randi_range(12, 18), kind = "weather", value = WEATHERS[sr.randi() % WEATHERS.size()]}]
	if time == "dusk":
		shifts.append({turn = sr.randi_range(20, 26), kind = "night", value = "night"})


## Включить/выключить системы (shop, perks, weather) до первого хода.
func set_flags(f: Dictionary) -> void:
	flags.merge(f, true)
	if not flags.weather:
		weather = "ясно"
	if not flags.perks:
		for p in players.values():
			p.perk_choices = []


func add_player(id: String, role: int, pos: Vector2i, stats := {}) -> void:
	var r: Dictionary = Content.ROLES.get(stats.get("role", ""), {})
	players[id] = {
		id = id, role = role, pos = pos, role_id = stats.get("role", ""),
		strength = stats.get("strength", 10) + r.get("strength", 0),
		agility = stats.get("agility", 10), endurance = stats.get("endurance", 10),
		sense = stats.get("sense", 0), stunned = 0, caught = false,
		coins = stats.get("coins", 0), points = 0,
		stamina = STAMINA, hidden = false, relic = 0, bowl = 0, sign = 0, snared = 0, spirit = SPIRIT if role == Role.SEEKER else 0,
		items = {
			trap = (stats.get("traps", 2) + r.get("trap", 0)) if role == Role.SEEKER else 0,
			decoy = (1 + r.get("decoy", 0)) if role == Role.HIDER else 0,
			snare = 1 if role == Role.HIDER else 0,
			oil = 0, cloak = 0, herb = 0,
		},
		lamp_bonus = 0, oil_round = 0, sight_bonus = r.get("track_sight", 0), voice_bonus = 0.0,
		follow = r.get("track_follow", 1), trap_reach = r.get("trap_reach", 0),
		speed_bonus = r.get("speed", 0), track_life = TRACK_MAX_AGE + r.get("track_life", 0),
		decoy_reach = 3 + r.get("decoy_reach", 0), cloak_turns = 0, relocate = false,
		perk_choices = [], rescue_mode = "",
		warmth = WARMTH, wound = 0, fog = 0, caught_turn = 0,
	}
	if role == Role.SEEKER and cage.x < 0:
		cage = pos


func set_tasks(cells: Array) -> void:
	tasks = cells.map(func(c): return _altar(c, true))


## Алтарь на клетке: built — сразу собран (чаша и оберег на месте), иначе пустое основание.
func _altar(c: Vector2i, built := false) -> Dictionary:
	return {pos = c, done = false, holy = false, work = 0, by = "", sealed = 0, lit = 0, bowl = built, sign = built}


static func complete(t: Dictionary) -> bool:
	return t.get("bowl", true) and t.get("sign", true)


static func carried(p: Dictionary) -> int:
	return p.relic + p.get("bowl", 0) + p.get("sign", 0)


## Что лежит в тайнике такого места: стог — свеча, кроны и бурелом — оберег, у избы — чаша.
func loot_kind_at(c: Vector2i) -> String:
	if not grid.inside(c):
		return ""
	match grid.get_cell(c):
		Grid.Cell.HIDE:
			return "candle"
		Grid.Cell.COVER, Grid.Cell.RISKY:
			return "sign"
		Grid.Cell.OPEN:
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if grid.inside(c + d) and grid.get_cell(c + d) == Grid.Cell.WALL:
					return "bowl"
	return ""


## Святая земля: открытая клетка, не у изб, в круге, не ближе ALTAR_APART к другому алтарю. "" — можно, иначе причина.
func altar_site(c: Vector2i) -> String:
	if not grid.inside(c) or grid.get_cell(c) != Grid.Cell.OPEN:
		return "алтарь ставят только на открытой земле — не в воде, не в стогу и не под деревьями"
	if loot_kind_at(c) == "bowl":
		return "у изб земля не святая"
	if zone_active() and not in_zone(c):
		return "за кругом тумана алтарь не поставить"
	for t in tasks:
		if t.pos != c and Grid.dist(t.pos, c) < ALTAR_APART:
			return "слишком близко к другому алтарю (нужно %d+ клеток)" % ALTAR_APART
	return ""


## Заложить детали в алтарь (или начать новый на святой земле). Под фонарём искателя не выйдет; громко — он слышит.
func _place(h: Dictionary, t: Dictionary, o: Dictionary) -> void:
	if _active(Role.SEEKER).any(func(s): return Grid.dist(s.pos, h.pos) <= lamp_radius(s)):
		events.append("%s: искатель светит — заложить не вышло" % h.id)
		return
	if t.is_empty() and altar_site(h.pos) != "":
		events.append("%s: здесь алтарь не встанет" % h.id)
		return
	var rmode: String = o.get("mode", "calm") if o.get("mode", "") in ["calm", "loud"] else "calm"
	var rt := _roll(h, "ritual", rmode, h.pos)
	var heard: bool = rmode == "loud" or rt in ["partial", "fumble"]
	if heard:
		alarms.append({pos = h.pos, turn = turn + 1, owner = "*", kind = "altar"})
	if rt in ["fail", "fumble"]:
		events.append("%s: деталь не встала" % h.id)
		return
	if t.is_empty():
		t = _altar(h.pos)
		tasks.append(t)
		known.get_or_add(Role.HIDER, {})[h.pos] = true
	if heard:                                      # услышал стройку — знает, где алтарь: можно успеть разорить
		known.get_or_add(Role.SEEKER, {})[h.pos] = true
	var put: Array = []
	for k in ALTAR_PARTS:
		if put.is_empty() and not t[k] and h[k] > 0:        # одна деталь за ход: в одиночку — два хода, вдвоём — один
			t[k] = true
			h[k] -= 1
			put.append(PART_ACC[k])
	if put.is_empty():
		events.append("%s: эту деталь уже заложили" % h.id)
		return
	h.points += 1
	if complete(t):
		score[Role.HIDER] += PTS.build
	events.append("%s заложил %s%s" % [h.id, " и ".join(put), " — алтарь собран (+%d)" % PTS.build if complete(t) else ""])


## Пойманный роняет всё, что нёс: детали лежат на месте — союзник подберёт, искатель растопчет.
func _drop(h: Dictionary) -> void:
	for k in ["candle", "bowl", "sign"]:
		var f: String = "relic" if k == "candle" else k
		for i in h[f]:
			relics.append({pos = h.pos, kind = k, loose = true})
		h[f] = 0
	for role in [Role.SEEKER, Role.HIDER]:
		known.get_or_add(role, {})[h.pos] = true


## Разведка: всё в радиусе фонаря (искатель) или чутья (прятун) — команда знает клетку, алтарь и лавку на ней.
func scout() -> void:
	rev += 1
	for p in players.values():
		if p.caught:
			continue
		var r: int = lamp_radius(p) if p.role == Role.SEEKER else sense_radius(p) + 1
		var ex: Dictionary = explored.get_or_add(p.role, {})
		var kn: Dictionary = known.get_or_add(p.role, {})
		for y in range(p.pos.y - r, p.pos.y + r + 1):
			for x in range(p.pos.x - r, p.pos.x + r + 1):
				var c := Vector2i(x, y)
				if Grid.dist(c, p.pos) <= r and grid.inside(c):
					ex[c] = true
					if shops.has(c) or tasks.any(func(t): return t.pos == c) and (p.role == Role.SEEKER or Grid.dist(c, p.pos) <= STONE_SENSE):
						kn[c] = true


func is_known(role: int, c: Vector2i) -> bool:
	return reveal_all or known.get(role, {}).has(c)


## Сколько ходов p идти до клетки: ход за ходом по пути, с рывком пока хватает сил (броды дороже шага).
func eta(p: Dictionary, to: Vector2i) -> int:
	if p.pos == to:
		return 0
	var route := grid.path(p.pos, to, 999)
	if route.is_empty():
		return 1 << 20
	var st: int = p.stamina
	var i := 1
	var turns := 0
	var free := p.duplicate()               # силок и оглушение проходят: дальше — обычный шаг
	free.snared = 0
	free.stunned = 0
	var dazed := p.duplicate()
	dazed.snared = 0
	while i < route.size() and turns < 60:
		turns += 1
		var sprint := st >= SPRINT_COST
		var budget := 0 if turns <= p.snared else (speed(dazed, sprint) if turns <= p.snared + p.stunned else speed(free, sprint))
		var steps := 0
		while i < route.size() and grid.cost(route[i]) <= budget:
			budget -= grid.cost(route[i])
			i += 1
			steps += 1
		if steps == 0:
			sprint = false
		st = st - SPRINT_COST if sprint else mini(STAMINA, st + (2 if steps == 0 else 1))
	return turns


## Тайники: RELICS клеток из кандидатов (стога, бурелом, кроны) — по зерну партии.
func set_relics(cells: Array) -> void:
	var pool := cells.duplicate()
	relics = []
	for h in players.values().filter(func(q): return q.role == Role.HIDER):   # у каждого старта — свеча в одном из 3 ближайших тайников
		var near: Array = pool.filter(func(c): return Grid.dist(c, h.pos) >= 2)
		near.sort_custom(func(a, b): return Grid.dist(a, h.pos) < Grid.dist(b, h.pos))
		near = near.slice(0, 3)
		if not near.is_empty():
			var c: Vector2i = near[rng.randi() % near.size()]
			relics.append({pos = c})
			pool.erase(c)
	for i in mini(RELICS - relics.size(), pool.size()):
		relics.append({pos = pool.pop_at(rng.randi() % pool.size())})
	for x in relics:
		x.kind = "candle"
	for kind in ["bowl", "sign"]:          # детали алтаря — у изб и на деревьях
		var spots: Array = []
		for y in grid.h:
			for xx in grid.w:
				var c := Vector2i(xx, y)
				if loot_kind_at(c) == kind and not relics.any(func(r): return r.pos == c):
					spots.append(c)
		for h in players.values().filter(func(q): return q.role == Role.HIDER):     # у каждого старта — по детали неподалёку
			var near: Array = spots.filter(func(c): return Grid.dist(c, h.pos) <= 5)
			if not near.is_empty():
				var c: Vector2i = near[rng.randi() % near.size()]
				relics.append({pos = c, kind = kind})
				spots.erase(c)
		for i in mini(PARTS_EACH - players.values().filter(func(q): return q.role == Role.HIDER).size(), spots.size()):
			relics.append({pos = spots.pop_at(rng.randi() % spots.size()), kind = kind})


func set_kennels(cells: Array) -> void:
	kennels = cells


func set_shop(pos: Vector2i, side: int) -> void:
	rev += 1
	shops[pos] = side


func current_round() -> int:
	return (turn - 1) / ROUND_LEN + 1


## Радиус круга тумана на ходу at (по умолчанию — сейчас).
func zone_radius(at := -1) -> int:
	var t := turn if at < 0 else at
	if t < ZONE_START:
		return 99
	var k := clampf(float(t - ZONE_START) / (ZONE_END - ZONE_START), 0.0, 1.0)
	var r := roundi(lerpf(zone_r0(), ZONE_MIN, k))
	r += zone_grow()
	if t >= ENDGAME:
		r = maxi(1, r - 1 - (t - ENDGAME) / ENDGAME_STEP)
	return r


## Радиус, с которого туман начинает: круг накрывает всю карту до дальнего угла.
func zone_r0() -> int:
	var far := 0.0
	for c in [Vector2i(0, 0), Vector2i(grid.w - 1, 0), Vector2i(0, grid.h - 1), Vector2i(grid.w - 1, grid.h - 1)]:
		far = maxf(far, Vector2(c - zone_center).length())
	return ceili(far)


## Следующее сужение: {turn, radius} или {}.
func zone_next() -> Dictionary:
	for t in range(turn + 1, turn + 12):
		if zone_radius(t) < zone_radius():
			return {turn = t, radius = zone_radius(t)}
	return {}


func zone_active() -> bool:
	return zone_radius() < 50


## Зона — круг (M3).
func in_zone(c: Vector2i, at := -1) -> bool:
	return Vector2(c - zone_c()).length() <= zone_radius(at) + 0.5


## Огни раздвигают туман: сколько алтарей горит или освящено (не больше ZONE_GROW).
func zone_grow() -> int:
	return mini(ZONE_GROW, tasks.filter(func(t): return t.done or t.holy).size())


## Центр круга с учётом огней: смещён к ним на zone_grow клеток.
func zone_c() -> Vector2i:
	var lit: Array = tasks.filter(func(t): return t.done or t.holy)
	if lit.is_empty():
		return zone_center
	var mean := Vector2.ZERO
	for t in lit:
		mean += Vector2(t.pos)
	mean /= lit.size()
	var d := mean - Vector2(zone_center)
	var step := minf(d.length(), float(zone_grow()))
	var c := Vector2(zone_center) + (d.normalized() * step if d.length() > 0.01 else Vector2.ZERO)
	return Vector2i(roundi(c.x), roundi(c.y))


## Центр круга: такой, чтобы в последнем круге был алтарь, а в среднем — несколько: туман сводит всех к алтарям.
func place_zone() -> void:
	var best := -1.0
	for y in range(3, grid.h - 3):
		for x in range(3, grid.w - 3):
			var c := Vector2i(x, y)
			var score := rng.randf()
			for k in [[2, 1, 10.0], [4, 3, 3.0], [6, 5, 1.0]]:
				var n: int = tasks.filter(func(t): return Vector2(t.pos - c).length() <= k[0] + 0.5).size()
				score += mini(n, k[1]) * k[2]
			if score > best:
				best = score
				zone_center = c


func lamp_radius(p: Dictionary) -> int:
	var fog := -1 if weather == "дымка" else 0
	var outside := 2 if zone_active() and not in_zone(p.pos) else 0      # в тумане за кругом фонарь почти не светит
	return maxi(1, LAMP_RADIUS + TIME[time_of_day].lamp + fog + p.lamp_bonus + (1 if p.oil_round == current_round() else 0) - dim() - outside)


## Обряды гасят фонарь искателя: каждый освящённый алтарь −1 клетка света, каждый потушенный огонь возвращает 1.
func dim() -> int:
	return clampi(tasks_done - doused, 0, 2)


func sense_radius(p: Dictionary) -> int:
	return maxi(1, SENSE_BASE + p.sense - (1 if weather == "дымка" else 0))


func track_sight(p: Dictionary) -> int:
	return maxi(0, TRACK_SIGHT + TIME[time_of_day].sight + p.sight_bonus)


func base_speed(p: Dictionary) -> int:
	return 2 + p.speed_bonus + (RELOCATE if p.relocate else 0)


func speed(p: Dictionary, sprint := false) -> int:
	if p.snared > 0:
		return 0
	var s := base_speed(p) + (SPRINT if sprint else 0) - (1 if p.role == Role.HIDER and p.warmth <= 0 else 0)
	return maxi(1, s / 2) if p.stunned > 0 else maxi(1, s)


func vulnerable(s: Dictionary) -> bool:
	return s.snared > 0 or s.stunned > 0


func _active(role: int) -> Array:
	return players.values().filter(func(p): return p.role == role and not p.caught)


# ---------- приказы ----------

## Приказ на ход. "" или текст ошибки. Все отдают приказы тайно и одновременно; когда приказы есть
## у всех, ход разыгрывается: движение прятунов, движение искателя, встречи, итоги. Встреча с участием человека (live) ставит Phase.ENCOUNTER.
func submit(id: String, order: Dictionary) -> String:
	rev += 1
	if phase == Phase.OVER:
		return "партия окончена"
	if phase == Phase.ENCOUNTER:
		return "идёт встреча"
	var p: Dictionary = players.get(id, {})
	if p.is_empty():
		return "нет такого игрока"
	if p.caught:
		return "игрок пойман"
	var err := _validate(p, order)
	if err != "":
		return err
	if not p.perk_choices.is_empty():
		choose_perk(id, 0)
	orders[id] = order
	if players.values().all(func(q): return q.caught or orders.has(q.id)):
		_resolve_turn()
	return ""


## Проверка приказа без отправки — для ботов и подсказок.
func submit_check(id: String, o: Dictionary) -> String:
	return _validate(players[id], o)


func _validate(p: Dictionary, o: Dictionary) -> String:
	if o.has("buy"):
		if not flags.shop:
			return "лавки закрыты"
		var it: Dictionary = Content.ITEMS.get(o.buy, {})
		if it.is_empty() or it.side != p.role:
			return "такого не продают вашей стороне"
		if shops.get(p.pos, -1) != p.role:
			return "покупать можно только в своей лавке"
		if p.coins < it.price:
			return "не хватает монет"
	var bought: String = o.get("buy", "")
	var has := func(item: String) -> bool: return p.items[item] > 0 or bought == item
	var sprint: bool = o.get("sprint", false)
	if sprint and p.stamina < SPRINT_COST:
		return "нет сил на рывок"
	if sprint and p.role == Role.HIDER and p.warmth <= 0:
		return "окоченели — не до рывка: согрейтесь у огня или в стогу"
	var sp := speed(p, sprint)
	if o.get("use", "") == "herb" and has.call("herb") and p.stunned > 0:
		sp = base_speed(p) + (SPRINT if sprint else 0)
	var to: Vector2i = o.get("move", p.pos)
	if to != p.pos and grid.path(p.pos, to, sp).is_empty():
		return "в силке — не сдвинуться" if p.snared > 0 else "клетка недостижима"
	var actions := ["trap", "search", "snare"].filter(func(k): return o.has(k))
	if actions.size() > 1:
		return "за ход — одно действие: капкан, обыск или силок"
	if o.has("trap"):
		if p.role != Role.SEEKER or not has.call("trap"):
			return "нет капканов"
		if Grid.dist(to, o.trap) > 1 or not grid.passable(o.trap):
			return "капкан можно поставить только рядом"
	if o.has("search"):
		if p.role != Role.SEEKER:
			return "обыскивает только искатель"
		if Grid.dist(to, o.search) > 1 or not grid.passable(o.search):
			return "обыскать можно только соседнюю клетку"
	if o.has("rescue"):
		if p.role != Role.HIDER or Grid.dist(to, cage) > 1 or not players.values().any(func(q): return q.role == Role.HIDER and q.caught):
			return "выручают, встав рядом с клетью, где сидит пойманный"
	if o.has("snare"):
		if p.role != Role.HIDER or not has.call("snare"):
			return "нет силков"
		if Grid.dist(to, o.snare) > 1 or not grid.passable(o.snare) or o.snare == to:
			return "силок ставится на соседнюю клетку"
	if o.get("ritual", false):
		if p.role != Role.HIDER or to != p.pos or o.get("hide", false):
			return "у алтаря стоят весь ход"
		var at: Array = tasks.filter(func(t): return t.pos == p.pos)
		if at.is_empty():
			if p.bowl + p.sign <= 0:
				return "заложить алтарь — нужна чаша или оберег"
			var why := altar_site(p.pos)
			if why != "":
				return why
			return ""
		if at[0].done or at[0].holy:
			return "алтарь уже горит" if at[0].done else "алтарь уже освящён"
		if not complete(at[0]):
			if not (not at[0].bowl and p.bowl > 0 or not at[0].sign and p.sign > 0):
				return "алтарю не хватает: %s — принесите" % ", ".join(ALTAR_PARTS.filter(func(k): return not at[0][k]).map(func(k): return PART_NAME[k]))
			return ""
		if p.relic <= 0:
			return "алтарь собран — зажечь его нужна свеча (в стогах)"
		if tasks.any(func(t): return t.pos == p.pos and t.sealed >= turn):
			return "алтарь потушен — зажечь можно через %d ход(а)" % (tasks.filter(func(t): return t.pos == p.pos)[0].sealed - turn + 1)
		if tasks.any(func(t): return t.pos == p.pos and t.by != "" and t.by != p.id):
			return "у этого алтаря уже идёт чужой обряд"
	if o.get("douse", false):
		if p.role != Role.SEEKER:
			return "тушит только искатель"
		if not tasks.any(func(t): return t.pos == to and not t.holy and (t.done or not complete(t))):
			return "здесь нет огня или недособранного алтаря"
	if o.get("dig", false):
		if p.role != Role.HIDER:
			return "искать тайник может только прятун"
		if loot_kind_at(to) == "":
			return "здесь нет тайника: свечи — в стогах, обереги — на деревьях и в буреломе, чаши — у изб"
		if carried(p) >= CARRY:
			return "руки заняты (%d детали) — заложите алтарь или передайте союзнику" % CARRY
	if o.has("give"):
		var mate: Dictionary = players.get(o.give, {})
		if p.role != Role.HIDER or mate.is_empty() or mate.role != Role.HIDER or mate.caught or mate.id == p.id or carried(p) <= 0:
			return "передать нечего или некому"
	if o.get("hide", false) and (p.role != Role.HIDER or grid.get_cell(to) != Grid.Cell.HIDE):
		return "спрятаться можно только в стогу или кусте"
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


func soul_signal(id: String, cell: Vector2i) -> String:
	rev += 1
	var p: Dictionary = players.get(id, {})
	if p.is_empty() or p.role != Role.HIDER or not p.caught:
		return "знак подаёт только душа"
	if not grid.inside(cell):
		return "вне поля"
	signals = signals.filter(func(s): return s.owner != id)
	signals.append({pos = cell, turn = turn, owner = id})
	if turn - p.get("mirage", -MIRAGE_EVERY) >= MIRAGE_EVERY:     # морок: из клети душа шумит там, где укажет, — искатель слышит
		p.mirage = turn
		noises.append({pos = cell, turn = turn + 1})
		events.append("%s навёл морок" % id)
	return ""


func choose_perk(id: String, idx: int) -> String:
	rev += 1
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


# ---------- встреча-решение (M7) ----------

const SEEKER_CHOICES := ["grab", "cutoff", "blind"]
const HIDER_CHOICES := ["flee", "fight", "decoy"]


## Текущая встреча, ждущая выбора этого игрока: {} если нет.
func pending_encounter(id: String) -> Dictionary:
	if phase != Phase.ENCOUNTER or enc_queue.is_empty():
		return {}
	var e: Dictionary = enc_queue[0]
	if (e.seeker == id or e.hider == id) and not e.choices.has(id):
		return e
	return {}


func choose(id: String, choice: String) -> String:
	rev += 1
	var e := pending_encounter(id)
	if e.is_empty():
		return "нет встречи"
	var p: Dictionary = players[id]
	var allowed: Array = SEEKER_CHOICES if p.role == Role.SEEKER else HIDER_CHOICES
	if not allowed.has(choice):
		return "нет такого действия"
	if choice == "decoy" and p.items.decoy <= 0:
		return "нет приманки"
	e.choices[id] = choice
	_run_encounters()
	return ""


func _default_choice(p: Dictionary) -> String:
	var o: Dictionary = orders.get(p.id, {})
	if p.role == Role.SEEKER:
		var c: String = o.get("stance", p.get("stance", "grab"))
		return c if SEEKER_CHOICES.has(c) else "grab"
	var h: String = o.get("on_found", p.get("on_found", "flee"))
	if h == "decoy" and p.items.decoy <= 0:
		h = "flee"
	return h if HIDER_CHOICES.has(h) else "flee"


func _queue_encounter(s: Dictionary, h: Dictionary, by_hider: bool, from_hide := false, ambushed := false) -> void:
	if enc_queue.any(func(e): return e.hider == h.id):
		return
	enc_queue.append({seeker = s.id, hider = h.id, by_hider = by_hider, from_hide = from_hide, ambushed = ambushed, choices = {},
		vulnerable = vulnerable(s) or from_hide})   # уязвимость — на момент нападения, до хода искателя


## Разыгрывает очередь встреч; если нужен выбор человека — пауза в Phase.ENCOUNTER.
func _run_encounters() -> void:
	rev += 1
	while not enc_queue.is_empty():
		var e: Dictionary = enc_queue[0]
		var s: Dictionary = players[e.seeker]
		var h: Dictionary = players[e.hider]
		if h.caught or s.caught or Grid.dist(s.pos, h.pos) > 1:
			enc_queue.pop_front()
			continue
		for p in [s, h]:
			if not e.choices.has(p.id) and not live.has(p.id):
				e.choices[p.id] = _default_choice(p)
		if not (e.choices.has(s.id) and e.choices.has(h.id)):
			phase = Phase.ENCOUNTER
			return
		enc_queue.pop_front()
		_encounter(s, h, e)
		if phase == Phase.OVER:
			enc_queue.clear()
			return
	phase = Phase.ORDERS
	orders.clear()
	_end_turn()


func _encounter(s: Dictionary, h: Dictionary, e: Dictionary) -> void:
	var sc: String = e.choices[s.id]
	var hc: String = e.choices[h.id]
	var tired: bool = hc == "flee" and h.stamina < FLEE_COST
	if hc == "flee" or (hc == "decoy" and sc == "cutoff"):
		h.stamina = maxi(0, h.stamina - FLEE_COST)
	if hc == "decoy":
		h.items.decoy -= 1
	var was_vulnerable: bool = e.vulnerable
	var ctx := {tracked = s.get("tracked", false) and not e.by_hider, ambushed = e.ambushed, by_hider = e.by_hider, tired = tired}
	var r := Combat.clash(rng, s, h, sc, hc, ctx)
	r.vulnerable = was_vulnerable
	encounters.append({turn = turn, seeker = s.id, hider = h.id, by_hider = e.by_hider, from_hide = e.from_hide, ambushed = e.ambushed,
		tracked = ctx.tracked, tired = tired, r = r, s_stats = {agility = s.agility, strength = s.strength}, h_stats = {agility = h.agility, strength = h.strength}})
	events.append("встреча %s и %s → %s %s" % [s.id, h.id, r.result, r])
	h.hidden = false
	if r.result == "caught" and h.wound <= 0:     # первый проигрыш — вырвался ценой всего, что нёс, и раной; второй, пока ранен, — клеть
		r.result = "torn"
	match r.result:
		"torn":
			var lost := ""
			for k in ["sign", "bowl", "candle"]:          # в борьбе выпадает одна деталь — свечу берегут до последнего
				if lost == "" and h[FIELD[k]] > 0:
					h[FIELD[k]] -= 1
					relics.append({pos = h.pos, kind = k, loose = true})
					for role in [Role.SEEKER, Role.HIDER]:
						known.get_or_add(role, {})[h.pos] = true
					lost = PART_ACC[k]
			h.wound = WOUND
			score[Role.SEEKER] += PTS.tear
			events.append("%s вырвался%s и ранен" % [h.id, ", но выронил " + lost if lost != "" else ""])
			_step_away(h, s)
		"caught":
			h.caught = true
			h.caught_turn = turn
			score[Role.SEEKER] += PTS.catch
			_drop(h)                          # всё, что нёс, падает на месте поимки
			s.strength += 1
			s.coins += 3
		"stunned":
			s.stunned = 2
			h.wound = maxi(h.wound, 2)       # драка не проходит даром и победителю
			h.points += 2
			if was_vulnerable and s.get("spirit_turn", 0) != turn:
				s.spirit_turn = turn       # не больше одной потери духа за ход
				s.spirit -= 1
				h.points += 3
				score[Role.HIDER] += PTS.spirit
				events.append("%s теряет дух (%d)" % [s.id, s.spirit])
				if s.spirit <= 0:
					_break(s)
			_step_away(h, s)
		"escaped":
			h.wound = WOUND
			events.append("%s ранен — кровь выдаст его след" % h.id)
			_step_away(h, s)


func _step_away(h: Dictionary, s: Dictionary) -> void:
	var best: Vector2i = h.pos
	for c in grid.reach(h.pos, 2):
		if Grid.dist(c, s.pos) > Grid.dist(best, s.pos) and not players.values().any(func(q): return q.pos == c and q.id != h.id and not q.caught):
			best = c
	h.pos = best


# ---------- разыгрывание ----------

func _resolve_turn() -> void:
	_resolve_hiders()
	if phase == Phase.OVER:
		return
	_resolve_seekers()
	_run_encounters()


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


func _stamina(p: Dictionary, steps: int, sprint: bool) -> void:
	if sprint:
		p.stamina -= SPRINT_COST
	elif steps == 0:
		p.stamina = mini(STAMINA, p.stamina + 2)
	else:
		p.stamina = mini(STAMINA, p.stamina + 1)


func _resolve_hiders() -> void:
	var seekers := _active(Role.SEEKER)
	for h in _active(Role.HIDER):
		var o: Dictionary = orders[h.id]
		h.on_found = o.get("on_found", "flee")
		h.rescue_mode = o.get("rescue", "")
		var was_hidden: bool = h.hidden
		_shop_and_items(h, o)
		if o.has("decoy"):
			h.items.decoy -= 1
			decoys.append({pos = o.decoy, turn = turn + 1, owner = h.id})
		var sprint: bool = o.get("sprint", false)
		var sp := speed(h, sprint)
		if o.get("use", "") == "herb":
			sp = base_speed(h) + (SPRINT if sprint else 0)
		var route := grid.path(h.pos, o.get("move", h.pos), sp)
		if route.is_empty():
			route = [h.pos]
		h.relocate = false
		_stamina(h, route.size() - 1, sprint)
		if h.cloak_turns > 0:
			h.cloak_turns -= 1
		else:
			for c in route.slice(1):    # в укрытии следов нет; в дождь живут 2 хода; кровь раненого — везде
				if h.wound > 0 or (grid.get_cell(c) != Grid.Cell.COVER and grid.get_cell(c) != Grid.Cell.FORD):
					tracks.append({pos = c, turn = turn + 1, owner = h.id, life = mini(h.track_life, 2) if weather == "дождь" else h.track_life})
			if h.wound > 0 and route.size() == 1:
				tracks.append({pos = h.pos, turn = turn + 1, owner = h.id, life = 2})     # кровь натекает и на месте
		h.pos = route[-1]
		h.hidden = o.get("hide", false) and grid.get_cell(h.pos) == Grid.Cell.HIDE
		if route.size() > 1 and was_hidden:
			events.append("%s вышел из укрытия" % h.id)
		if weather == "листва" and (route.size() > 2 or sprint):
			rustles.append({pos = h.pos, turn = turn + 1})
		if weather == "вороны" and grid.get_cell(h.pos) == Grid.Cell.COVER and route.size() > 1:
			crows.append({pos = h.pos, turn = turn + 1})
		for x in relics.filter(func(x): return x.get("loose", false) and x.pos == h.pos):    # упавшее — подобрать без броска
			if carried(h) >= CARRY:
				break
			relics.erase(x)
			h[FIELD[x.kind]] += 1
			events.append("%s подобрал %s" % [h.id, PART_ACC[x.kind]])
		if o.get("dig", false):
			var kind := loot_kind_at(h.pos)
			var act: String = LOOT_ACT.get(kind, "dig")
			var ids: Array = MODES[act].map(func(x): return x.id)
			var dmode: String = o.get("mode", "") if o.get("mode", "") in ids else ids[0]
			var dt := _roll(h, act, dmode, h.pos)
			if dmode in ["rake", "smash", "tear"] or dt == "fumble":       # громкий способ — искатель слышит, где
				noises.append({pos = h.pos, turn = turn + 1})
				alarms.append({pos = h.pos, turn = turn + 1, owner = "*", kind = "dig"})
			var hit: Array = relics.filter(func(x): return x.pos == h.pos and not x.get("loose", false))
			if dt in ["fail", "fumble"]:
				events.append("%s шарил в тайнике — ничего не нащупал" % h.id)       # могло и остаться: пусто не отмечаем
			elif hit.is_empty():
				dug.append({pos = h.pos, turn = turn})
				events.append("%s искал тайник — пусто" % h.id)
			elif carried(h) >= CARRY:
				events.append("%s: руки заняты" % h.id)
			else:
				relics.erase(hit[0])
				var k: String = hit[0].get("kind", "candle")
				h[FIELD[k]] += 1
				dug.append({pos = h.pos, turn = turn})
				events.append("%s нашёл %s" % [h.id, PART_ACC[k]])
		if o.has("intent") and carried(h) > 0:
			intents[h.id] = {pos = o.intent, turn = turn}
		else:
			intents.erase(h.id)          # свернул с пути — метка снимается сразу
		if o.has("snare"):
			h.items.snare -= 1
			snares.append({pos = o.snare, owner = h.id})
		for t in traps.duplicate():
			var reach: int = players[t.owner].trap_reach if players.has(t.owner) else 0
			if route.any(func(c): return Grid.dist(c, t.pos) <= reach):
				traps.erase(t)
				if _roll(h, "dodge", "dodge", t.pos) in ["success", "crit"]:
					events.append("%s увернулся от капкана" % h.id)
					continue
				alarms.append({pos = h.pos, turn = turn + 1, owner = t.owner, kind = "trap"})
				if players.has(t.owner):
					players[t.owner].coins += 1
				events.append("капкан %s сработал на %s" % [t.owner, h.id])
		if h.stunned > 0:
			h.stunned -= 1
		var placing := false
		if o.get("ritual", false):
			var at: Array = tasks.filter(func(t): return t.pos == h.pos)
			if at.is_empty() or not complete(at[0]):
				placing = true
				_place(h, at[0] if not at.is_empty() else {}, o)
		for t in tasks:
			if t.done or t.holy:
				continue
			var ritual: bool = o.get("ritual", false) and t.pos == h.pos and not placing
			if t.by == h.id and not ritual:
				t.work = 0          # ушёл, спрятался или бросил обряд — работа сброшена
				t.by = ""
			if ritual and burning() >= MAX_FIRES:      # третий огонь не берётся, пока горят два: у искателя есть время ответить
				events.append("%s: алтарь не принимает огонь — уже горят %d" % [h.id, MAX_FIRES])
				continue
			if ritual:
				t.by = h.id
				t.work += 1
				noises.append({pos = h.pos + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1)), turn = turn + 1})
				var rmode: String = o.get("mode", "calm") if o.get("mode", "") in ["calm", "loud"] else "calm"
				var rt := _roll(h, "ritual", rmode, t.pos)
				if rmode == "loud" or rt in ["partial", "fumble"]:      # громко — искатель знает, где обряд
					alarms.append({pos = t.pos, turn = turn + 1, owner = "*", kind = "ritual"})
				if rt in ["fail", "fumble"]:
					t.work = 0
					t.by = ""
					events.append("%s: огонь не занялся" % h.id)
					continue
				if t.work >= TASK_WORK:
					var echo: bool = tasks.any(func(x): return x != t and x.done and not x.holy and grid.travel(x.pos, t.pos) >= ECHO_APART)
					t.done = true
					t.lit = turn - (ECHO if echo else 0)     # огни перекликаются: второй вдали от первого горит короче
					t.by = ""
					t.work = 0
					h.relic -= 1
					for role in [Role.SEEKER, Role.HIDER]:
						known.get_or_add(role, {})[t.pos] = true
					h.coins += 2
					h.points += 3
					events.append("%s зажёг алтарь — %d хода до освящения%s" % [h.id, HOLD - 1 - (ECHO if echo else 0), " (огни перекликаются)" if echo else ""])
				else:
					events.append("%s начал обряд (%d из %d)" % [h.id, t.work, TASK_WORK])
		if grid.get_cell(h.pos) == Grid.Cell.RISKY:
			h.coins += 1
			h.points += 1
		if o.has("betray"):
			var ally: Dictionary = players[o.betray]
			alarms.append({pos = ally.pos, turn = turn + 1, owner = "*", kind = "betray"})
			h.points += 2
			events.append("%s выдал %s" % [h.id, ally.id])
		# M8: нападение прятуна — вплотную к уязвимому искателю или из укрытия
		if o.get("attack", false):
			var done := false
			for s in seekers:
				if Grid.dist(s.pos, h.pos) <= 1 and (vulnerable(s) or was_hidden):
					_queue_encounter(s, h, true, was_hidden and route.size() <= 2)
					done = true
					break
			if not done:
				events.append("%s хотел напасть, но некого" % h.id)
	_dogs(Role.HIDER)


## Собаки лают на всякого, кто закончил фазу рядом с будкой: слышит другая сторона.
func _dogs(role: int) -> void:
	for k in kennels:
		for p in _active(role):
			if Grid.dist(p.pos, k) <= BARK:
				barks.append({pos = k, turn = turn, role = role})
				events.append("собака лает у будки %s" % str(k))
				break
	for h in _active(Role.HIDER):             # передать детали союзнику рядом — сколько у него поместится
		var o: Dictionary = orders.get(h.id, {})
		if not o.has("give") or not players.has(o.give):
			continue
		var mate: Dictionary = players[o.give]
		if mate.caught or Grid.dist(mate.pos, h.pos) > 1:
			events.append("%s: %s далеко — передать не вышло" % [h.id, o.give])
			continue
		var gave: Array = []
		for k in ["candle", "bowl", "sign"]:
			while h[FIELD[k]] > 0 and carried(mate) < CARRY:
				h[FIELD[k]] -= 1
				mate[FIELD[k]] += 1
				gave.append(PART_ACC[k])
		if not gave.is_empty():
			events.append("%s передал %s %s" % [h.id, mate.id, ", ".join(gave)])


# ponytail: искатели разыгрываются по очереди добавления; для нескольких — общий проход «движение всех → встречи»
func _resolve_seekers() -> void:
	for s in _active(Role.SEEKER):
		var o: Dictionary = orders[s.id]
		s.stance = o.get("stance", "grab")
		_shop_and_items(s, o)
		if o.has("trap"):
			traps.append({pos = o.trap, owner = s.id})
			s.items.trap -= 1
		for h in _active(Role.HIDER):
			h.ambushed = Grid.dist(h.pos, s.pos) > sense_radius(h)
		var sprint: bool = o.get("sprint", false)
		var sp := speed(s, sprint)
		if o.get("use", "") == "herb":
			sp = base_speed(s)
		var route := grid.path(s.pos, o.get("move", s.pos), sp)
		if route.is_empty():
			route = [s.pos]
		# по пройденным клеткам, по порядку: силок — стоп и в силке до конца следующего хода; вплотную к прятуну — столкнулись, стоп
		for i in range(1, route.size()):
			var hit: Array = snares.filter(func(n): return n.pos == route[i])
			if not hit.is_empty():
				snares.erase(hit[0])
				var st := _roll(s, "spot", "spot", route[i])
				if st in ["success", "crit"]:
					events.append("%s заметил силок и снял его" % s.id)
					continue
				route = route.slice(0, i + 1)
				s.snared = 1 if st == "partial" else 2
				if st == "fumble":
					s.stunned = maxi(s.stunned, 1)
				events.append("%s попал в силок" % s.id)
				break
			if _active(Role.HIDER).any(func(h): return not h.hidden and Grid.dist(h.pos, route[i]) <= 1):
				route = route.slice(0, i + 1)
				break
		var follow: int = s.follow
		s.tracked = route.any(func(c): return tracks.any(func(t): return t.pos == c and turn - t.turn <= follow))
		_stamina(s, route.size() - 1, sprint)
		s.pos = route[-1]
		for x in relics.filter(func(x): return x.get("loose", false) and route.has(x.pos)):     # упавшие детали — растоптаны
			relics.erase(x)
			events.append("%s растоптал %s" % [s.id, PART_ACC[x.kind]])
		if s.stunned > 0:
			s.stunned -= 1
		if s.snared > 0:
			s.snared -= 1
		if o.get("douse", false):
			for t in tasks.filter(func(t): return t.pos == s.pos and not t.done and not t.holy and not complete(t)):    # недособранный алтарь — разорить наверняка; собранный освящён и стоит
				tasks.erase(t)
				score[Role.SEEKER] += PTS.scatter
				s.coins += 1
				events.append("%s разорил алтарь" % s.id)
			for t in tasks:
				if t.pos == s.pos and t.done:
					var tier := _roll(s, "douse", "stomp" if route.size() == 1 else "run", t.pos)
					if tier in ["fail", "fumble"]:
						s.stamina = maxi(0, s.stamina - 1)
						if tier == "fumble":
							s.stunned = maxi(s.stunned, 1)
						events.append("%s не сбил огонь%s" % [s.id, " и обжёгся" if tier == "fumble" else ""])
						continue
					if tier == "partial":
						s.stamina = maxi(0, s.stamina - 2)
					t.done = false
					t.sealed = turn + SEAL + (2 if tier in ["sure", "crit"] else 0)
					tasks_done = tasks.filter(func(x): return x.done).size()
					s.coins += 1
					doused += 1
					score[Role.SEEKER] += PTS.douse
					events.append("%s потушил алтарь" % s.id)
		# обыск (M5)
		if o.has("search"):
			var found := false
			var smode: String = o.get("mode", "careful")
			var tier := _roll(s, "search", smode, o.search)
			if smode == "rough":
				noises.append({pos = o.search, turn = turn + 1})
				if grid.get_cell(o.search) == Grid.Cell.HIDE and not relics.any(func(x): return x.pos == o.search):
					grid.set_cell(o.search, Grid.Cell.OPEN)
					ruined.append(o.search)
			if tier == "fumble":
				noises.append({pos = s.pos, turn = turn + 1})
			for h in _active(Role.HIDER):
				if h.pos == o.search and h.hidden:
					if tier in ["fail", "fumble"]:
						continue                      # не заметил — прятун остался в стогу
					h.hidden = false
					found = true
					events.append("обыск: %s найден" % h.id)
					if tier == "crit":
						s.tracked = true
					_queue_encounter(s, h, false, false, tier != "partial")
			for n in snares.duplicate():
				if n.pos == o.search:
					snares.erase(n)
					found = true
					events.append("обыск: найден силок")
			if not found:
				searched.append({pos = o.search, turn = turn, owner = s.id})
				events.append("обыск: пусто — стог разворошён" if ruined.has(o.search) else "обыск: пусто")
		for h in _active(Role.HIDER):
			if Grid.dist(h.pos, s.pos) <= 1 and not h.hidden:
				_queue_encounter(s, h, false, false, h.ambushed)


## Дух кончился — не поражение: искатель сломлен, отступает к клети и приходит в себя BROKEN ходов.
## Прятунам — +PTS.broken и окно для обрядов; удачная засада весит, но искатель может отыграться.
func _break(s: Dictionary) -> void:
	s.spirit = SPIRIT
	s.pos = cage if cage.x >= 0 else s.pos
	s.stunned = BROKEN
	s.snared = 0
	s.fog = 0
	score[Role.HIDER] += PTS.broken
	events.append("%s сломлен — отступает к клети на %d хода" % [s.id, BROKEN])


func _end_turn() -> void:
	_dogs(Role.SEEKER)
	for t in tasks:
		if t.done and turn - t.lit + 1 >= HOLD:
			t.done = false
			t.holy = true
			score[Role.HIDER] += PTS.holy
			events.append("алтарь освящён")
	tasks_done = tasks.filter(func(x): return x.holy).size()
	scout()
	tracks = tracks.filter(func(t): return turn - t.turn < t.life)
	for h in _active(Role.HIDER):
		h.points += 1
		_warmth(h)
		if h.wound > 0:
			h.wound -= 1
		if zone_active() and not in_zone(h.pos):      # туман: виден всем, теряет силы, на второй ход пропадает
			h.fog = h.get("fog", 0) + 1
			h.hidden = false
			h.stamina = maxi(0, h.stamina - 2)
			alarms.append({pos = h.pos, turn = turn + 1, owner = "*", kind = "zone"})
			var last: bool = _active(Role.HIDER).filter(func(q): return not q.caught).size() <= 1
			if h.fog >= 2 and last:                  # последнего туман не забирает: финал решает искатель, а не погода
				h.stamina = 0
				events.append("%s в тумане — последний, туман выдаёт его" % h.id)
			elif h.fog >= 2:                           # второй ход подряд за кругом — туман забирает в клеть
				h.caught = true
				h.caught_turn = turn
				_drop(h)
				score[Role.SEEKER] += PTS.fog
				events.append("туман забрал %s" % h.id)
			else:
				events.append("%s в тумане за кругом" % h.id)
		else:
			h.fog = 0
	for s in _active(Role.SEEKER):
		s.coins += 1
		if zone_active() and not in_zone(s.pos):     # и искателя туман не щадит: второй ход за кругом — минус дух
			s.fog += 1
			if s.fog >= 2:
				s.fog = 0
				s.spirit -= 1
				score[Role.HIDER] += PTS.spirit
				events.append("туман вытянул дух у %s (%d)" % [s.id, s.spirit])
				if s.spirit <= 0:
					_break(s)
			else:
				events.append("%s в тумане за кругом" % s.id)
		else:
			s.fog = 0
	if _active(Role.HIDER).is_empty():          # сами из клети не возвращаются: всех поймал — победа
		_finish(Role.SEEKER, "пойманы все прятуны")
	elif maxi(score[Role.SEEKER], score[Role.HIDER]) >= WIN_SCORE and score[Role.SEEKER] != score[Role.HIDER]:
		# дошли до цели — побеждает тот, кто впереди; равный счёт на финише — играют дальше до первого перевеса
		var w := Role.SEEKER if score[Role.SEEKER] > score[Role.HIDER] else Role.HIDER
		_finish(w, ("искатель набрал %d очков" if w == Role.SEEKER else "прятуны набрали %d очков") % score[w])
	elif turn >= DAWN:          # рассвет: туман сжат до точки — решает счёт; ничья — прятуны дожили до утра
		_finish(Role.SEEKER if score[Role.SEEKER] > score[Role.HIDER] else Role.HIDER, "рассвет, счёт %d : %d" % [score[Role.SEEKER], score[Role.HIDER]])
	elif turn >= MAX_TURNS:
		var sw: bool = score[Role.SEEKER] >= score[Role.HIDER]     # предохранитель: ничья — искателю
		_finish(Role.SEEKER if sw else Role.HIDER, "%d-й ход, счёт %d : %d" % [MAX_TURNS, score[Role.SEEKER], score[Role.HIDER]])
	else:
		var was := current_round()
		turn += 1
		phase = Phase.ORDERS
		if zone_radius() != zone_radius(turn - 1):
			events.append("туман сходится: круг %d" % zone_radius())
			if turn == ZONE_START:
				events.append("туман поднялся")
		for sh in shifts:
			if sh.turn == turn:
				if sh.kind == "weather" and flags.weather and sh.value != weather:
					weather = sh.value
					events.append("погода сменилась: %s" % weather)
				elif sh.kind == "night" and time_of_day != "night":
					time_of_day = "night"
					events.append("стемнело: фонарь светит ближе, следы хуже видно")
		_rescue()
		if weather == "гроза" and rng.randf() < 0.3:
			flash = turn
			events.append("молния осветила всю округу")
		if current_round() != was:
			_new_round()


static func mode_info(act: String, mode: String) -> Dictionary:
	for x in MODES.get(act, []):
		if x.id == mode:
			return x
	return MODES[act][0] if MODES.has(act) else {}


func burning() -> int:
	return tasks.filter(func(x): return x.done and not x.holy).size()


## Развилка глазами искателя: два самых срочных огня, до которых можно успеть; оба порядка — по настоящим приказам.
## Тушение — тоже приказ: на бегу гасит в ход прихода (бросок), стоя у огня — следующим ходом (наверняка).
## У огня: plan (first — начать с него; after — сначала другой; one — к обоим не успеть) и odds — шанс всей цепочки.
func _pair_plan(me: Dictionary, vt: Array) -> void:
	var md: Dictionary = mode_info("douse", "run")
	var p_run := works_chance(roll_bonus(me, md.stat), md.dc)
	var fires: Array = vt.filter(func(t): return t.done and maxi(t.eta, 1) <= t.burn)
	fires.sort_custom(func(a, b): return a.burn < b.burn)
	if fires.size() < 2:
		return
	var a: Dictionary = fires[0]
	var b: Dictionary = fires[1]
	var walker := me.duplicate()
	walker.snared = 0
	walker.stunned = 0
	walker.pos = a.pos
	var ab := _chain(a.eta, a.burn, eta(walker, b.pos), b.burn, p_run)
	walker.pos = b.pos
	var ba := _chain(b.eta, b.burn, eta(walker, a.pos), a.burn, p_run)
	a.plan = "first" if ab > 0.0 and ab >= ba else ("after" if ba > 0.0 else "one")
	b.plan = "first" if ba > 0.0 and ba > ab else ("after" if ab > 0.0 else "one")
	a.odds = maxf(ab, ba)
	b.odds = a.odds
	a.other = b.pos
	b.other = a.pos


## Цепочка «первый огонь, затем второй»: лучший шанс погасить оба (0 — не успеть).
## Каждый огонь: затоптать наверняка (дойти и ещё ход) или на бегу в ход прихода (шанс p_run).
func _chain(e1: int, burn1: int, gap: int, burn2: int, p_run: float) -> float:
	var best := 0.0
	for sure1 in [true, false]:
		var t1: int = (e1 + 1) if sure1 else e1
		if e1 == 0 and not sure1 or t1 > burn1:
			continue
		var arrive := t1 + gap
		var p1: float = 1.0 if sure1 else p_run
		if arrive + 1 <= burn2:
			best = maxf(best, p1)
		elif arrive <= burn2:
			best = maxf(best, p1 * p_run)
	return best


## Бонус к броску: параметр героя; раненый и окоченевший — хуже.
func roll_bonus(p: Dictionary, stat: String) -> int:
	return Combat.mod(p.get(stat, 10)) - (1 if p.get("wound", 0) > 0 else 0) - (2 if p.role == Role.HIDER and p.warmth <= 0 else 0)


## Действие удаётся и при частичном успехе (тушение — с потерей сил, обыск — без внезапности, выручка — шумно): шанс, 0..1.
static func works_chance(bonus: int, dc: int) -> float:
	return chance(bonus, dc - 4)


## Шанс хотя бы успеха, 0..1.
static func chance(bonus: int, dc: int) -> float:
	return clampf((21.0 - (dc - bonus)) / 20.0, 0.05, 0.95)


func _roll(p: Dictionary, act: String, mode: String, pos: Vector2i) -> String:
	var info := mode_info(act, mode)
	if info.stat == "":
		rolls.append({turn = turn, id = p.id, act = act, mode = mode, die = 0, bonus = 0, dc = 0, total = 0, tier = "sure", pos = pos})
		return "sure"
	var die := rng.randi_range(1, 20)
	var bonus := roll_bonus(p, info.stat)
	var total := die + bonus
	var tier := "crit" if die == 20 else ("fumble" if die == 1 else ("success" if total >= info.dc else ("partial" if total >= info.dc - 4 else "fail")))
	rolls.append({turn = turn, id = p.id, act = act, mode = mode, die = die, bonus = bonus, dc = info.dc, total = total, tier = tier, pos = pos})
	events.append("бросок %s %s: %d%+d=%d против %d — %s" % [p.id, act, die, bonus, total, info.dc, tier])
	return tier


## Тепло: огонь греет (и выдаёт), стог укрывает, чистое поле студит. Окоченевший медленнее, без рывка и дрожит — слышно.
func _warmth(h: Dictionary) -> void:
	var wet := weather in ["дождь", "гроза", "дымка"]
	var cell := grid.get_cell(h.pos)
	if tasks.any(func(t): return t.done and Grid.dist(t.pos, h.pos) <= FIRE_WARM):
		h.warmth = mini(WARMTH, h.warmth + 2)
	elif h.hidden:
		h.warmth = mini(WARMTH, h.warmth + 1)
	elif cell != Grid.Cell.COVER and cell != Grid.Cell.RISKY:
		h.warmth = maxi(0, h.warmth - (1 if turn % (2 if wet else COLD_EVERY) == 0 else 0))     # в сырость — раз в 2 хода, в сухую — раз в 3
	if h.warmth <= 0:
		noises.append({pos = h.pos, turn = turn + 1})
		events.append("%s дрожит от холода" % h.id)


## Выручалочка: пойманный сидит в клети у старта искателя; товарищ закончил ход рядом с клетью — выручил.
func _rescue() -> void:
	for h in players.values():
		if h.role != Role.HIDER or not h.caught or h.caught_turn >= turn:
			continue
		var by: Array = _active(Role.HIDER).filter(func(q): return Grid.dist(q.pos, cage) <= 1 and q.stunned <= 0 and q.get("rescue_mode", "") != "")
		if by.is_empty():
			continue
		var r: Dictionary = by[0]
		var mode: String = r.rescue_mode
		r.rescue_mode = ""
		var near: bool = _active(Role.SEEKER).any(func(q): return Grid.dist(q.pos, cage) <= RESCUE_SAFE)
		var tier := _roll(r, "rescue", mode, cage) if near else "sure"
		if mode == "break" or tier in ["partial", "fail", "fumble"]:
			alarms.append({pos = cage, turn = turn, owner = "*", kind = "rescue"})
		if tier in ["fail", "fumble"]:
			if tier == "fumble":
				r.stunned = maxi(r.stunned, 1)
			events.append("%s не смог открыть клеть" % r.id)
			continue
		h.caught = false
		h.pos = r.pos
		h.fog = 0
		h.hidden = false
		h.stamina = STAMINA
		h.warmth = WARMTH / 2
		score[Role.HIDER] += PTS.rescue
		events.append("%s выручил %s из клети" % [r.id, h.id])


func _new_round() -> void:
	events.append("раунд %d" % current_round())
	if rng.randf() < 0.3:
		wind = Vector2i(-wind.y, wind.x)
		events.append("ветер переменился: дует %s" % WIND_NAMES[wind])
	for p in players.values():
		if p.caught:
			continue
		if p.role == Role.HIDER:
			p.relocate = true
		if not flags.perks:
			continue
		var pool: Array = Content.PERKS.filter(func(k): return k.side == -1 or k.side == p.role)
		var picks: Array = []
		for i in 3:
			picks.append(pool.pop_at(rng.randi() % pool.size()))
		p.perk_choices = picks


func _finish(side: int, reason: String) -> void:
	winner = side
	win_reason = reason
	phase = Phase.OVER
	if mode == "ffa" and side == Role.HIDER:
		var best := -1
		for h in _active(Role.HIDER):
			if h.points > best:
				best = h.points
				winner_id = h.id
	events.append("конец партии: победили %s — %s%s" % ["искатели" if side == Role.SEEKER else "прятуны", reason, (" (%s)" % winner_id) if winner_id != "" else ""])


# ---------- что видит игрок ----------

static func band_of(d: int) -> String:
	if d <= BAND_NEAR:
		return "рядом"
	return "близко" if d <= BAND_CLOSE else "далеко"


## Круг близости (M2): у искателя — до ближайшего прятуна (и спрятанного тоже), у прятуна — до искателя.
func band(id: String) -> String:
	var me: Dictionary = players[id]
	var d := 1 << 30
	for p in _active(Role.HIDER if me.role == Role.SEEKER else Role.SEEKER):
		d = mini(d, Grid.dist(p.pos, me.pos))
	return band_of(d)


func track_strength(s: Dictionary, t: Dictionary) -> float:
	var life: int = t.get("life", TRACK_MAX_AGE)
	var age: int = turn - t.turn
	if age >= life:
		return 0.0
	var sight := track_sight(s) + (1 if weather == "дождь" and age == 0 else 0)
	var beyond: int = maxi(0, Grid.dist(t.pos, s.pos) - lamp_radius(s))
	if beyond > sight:
		return 0.0
	return (1.0 - float(age) / life) * (1.0 - float(beyond) / (sight + 1))


## Чутьё прятуна без свечи: направление и полоса расстояния до ближайшего тайника со свечой — {} если свеча есть.
func _scent(me: Dictionary) -> Dictionary:
	var near := _near_loot(me)
	if near.is_empty():
		return {}
	var dd: int = Grid.dist(near.pos, me.pos)
	return {dir = direction(me.pos, near.pos), kind = near.kind, lo = 0 if dd <= 2 else (3 if dd <= 5 else 6), hi = 2 if dd <= 2 else (5 if dd <= 5 else 99)}


## Что «Чутьё» ищет: ближайший тайник с тем, чего у прятуна нет (свеча, чаша, оберег), пока руки свободны.
func _near_loot(me: Dictionary) -> Dictionary:
	if me.role != Role.HIDER or me.caught or carried(me) >= CARRY:
		return {}
	var want: Array = ["candle", "bowl", "sign"].filter(func(k): return me[FIELD[k]] <= 0)
	var near := {}
	for x in relics:
		if x.get("kind", "candle") in want and (near.is_empty() or Grid.dist(x.pos, me.pos) < Grid.dist(near.pos, me.pos)):
			near = {pos = x.pos, kind = x.get("kind", "candle")}
	return near


static func direction(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	if absi(d.x) >= absi(d.y):
		return Vector2i(signi(d.x), 0) if d.x != 0 else Vector2i(0, -1)
	return Vector2i(0, signi(d.y))


## Запах идёт от src к dst, если dst по ветру от src (M9).
func downwind(src: Vector2i, dst: Vector2i) -> bool:
	if grid.inside(src) and grid.get_cell(src) == Grid.Cell.FORD:
		return false            # вода смывает запах
	var d := Vector2(dst - src)
	return d.length() > 0.0 and d.normalized().dot(Vector2(wind)) >= 0.5 and Grid.dist(src, dst) <= SMELL


## Голоса навыков. Правило честности: голос с sure=true всегда говорит правду.
func voices_for(id: String) -> Array:
	var me: Dictionary = players[id]
	var vr := RandomNumberGenerator.new()
	vr.seed = hash([seed_value, turn, phase, id])
	var out: Array = []
	var acc: float = 0.55 + TIME[time_of_day].voice + me.voice_bonus + 0.1 * me.sight_bonus
	if me.role == Role.SEEKER and not me.caught:
		# Выслеживание читает только видимый след (улику): куда он ведёт и сколько ему ходов
		var best: Dictionary = {}
		var best_k := 0.0
		for t in tracks:
			var k := track_strength(me, t)
			if k > best_k and players.has(t.owner) and not players[t.owner].caught:
				best_k = k
				best = t
		if not best.is_empty():
			var truth := direction(best.pos, players[best.owner].pos)
			var right := vr.randf() < acc + 0.3 * best_k
			var dir := truth
			if not right:
				var wrong: Array = DIRS.keys().filter(func(k): return k != truth)
				dir = wrong[vr.randi() % wrong.size()]
			var sure := right and best_k >= 0.6
			var age: int = maxi(0, turn - best.turn)     # следы этого хода помечены следующим
			var when := "свежий" if age == 0 else ("оставлен ход назад" if age == 1 else "оставлен %d хода назад" % age)
			out.append({skill = "Выслеживание", sure = sure, src = best.pos, age = age,
				text = ("След %s — он %s. Уверен." if sure else "След %s… кажется, он %s.") % [when, DIRS[dir]]})
		for h in _active(Role.HIDER):
			if downwind(h.pos, me.pos):
				var close := Grid.dist(h.pos, me.pos) <= 4
				out.append({skill = "Нюх", sure = close, text = ("Пахнет человеком %s. Близко." if close else "Ветер несёт запах %s…") % DIRS[direction(me.pos, h.pos)]})
				break
		if turn <= 2 and not _active(Role.HIDER).is_empty():   # первая улика: куда разбежались
			var hs: Array = _active(Role.HIDER)
			hs.sort_custom(func(a, b): return Grid.dist(a.pos, me.pos) < Grid.dist(b.pos, me.pos))
			out.append({skill = "Чутьё охотника", sure = false, text = "Ближе всего кто-то %s." % DIRS[direction(me.pos, hs[0].pos)]})
		for b in barks.filter(func(x): return x.turn >= turn - 1 and x.role == Role.HIDER):
			out.append({skill = "Слух", sure = true, text = "Собака залаяла у будки %s — там кто-то из них." % DIRS[direction(me.pos, b.pos)]})
		for d in decoys.filter(func(x): return x.turn == turn):
			out.append({skill = "Слух", sure = false, text = "Шорох %s… или показалось?" % DIRS[direction(me.pos, d.pos)]})
		for r in rustles.filter(func(x): return x.turn == turn and Grid.dist(x.pos, me.pos) <= 7):
			out.append({skill = "Слух", sure = false, text = "Сухая листва хрустнула %s." % DIRS[direction(me.pos, r.pos)]})
	elif me.role == Role.HIDER and not me.caught:
		var r: int = sense_radius(me)
		for s in _active(Role.SEEKER):
			var d: int = Grid.dist(s.pos, me.pos)
			if d <= r:
				out.append({skill = "Страх", sure = true, text = "Шаги %s. Близко. Не дыши." % DIRS[direction(me.pos, s.pos)]})
			elif d <= r + 2:
				out.append({skill = "Страх", sure = false, text = "Будто бы фонарь %s…" % DIRS[direction(me.pos, s.pos)]})
			if downwind(s.pos, me.pos):
				out.append({skill = "Дым", sure = true, text = "Тянет дымом фонаря %s. Он с наветренной стороны — тебя не учует." % DIRS[direction(me.pos, s.pos)]})
			elif downwind(me.pos, s.pos):
				out.append({skill = "Нюх", sure = true, text = "Ветер дует от тебя к нему — он может учуять."})
			if vulnerable(s) and d <= r:
				out.append({skill = "Хитрость", sure = true, text = "Он %s — сейчас можно напасть." % ("в силке" if s.snared > 0 else "оглушён")})
		if me.sense > 0:
			for h in _active(Role.HIDER):
				if h.id != id and Grid.dist(h.pos, me.pos) <= r:
					out.append({skill = "Чутьё", sure = true, text = "Свой %s, рядом." % DIRS[direction(me.pos, h.pos)]})
		var nl := _near_loot(me)                 # «Чутьё»: воск, звон чаши, шорох оберега — где искать недостающее
		if not nl.is_empty():
			var dd: int = Grid.dist(nl.pos, me.pos)
			var what: String = {candle = "воском", bowl = "медью чаши", sign = "травой оберега"}[nl.kind]
			if dd == 0:
				out.append({skill = "Чутьё", sure = true, text = "%s — прямо здесь, ищите тайник (G)." % PART_NAME[nl.kind].capitalize()})
			else:
				out.append({skill = "Чутьё", sure = dd <= 2, text = ("Совсем рядом, %s, пахнет %s." if dd <= 2 else ("Где-то %s тянет %s…" if dd <= 5 else "Далеко %s еле слышно %s…")) % [DIRS[direction(me.pos, nl.pos)], what]})
		for b in barks.filter(func(x): return x.turn >= turn - 1 and x.role == Role.SEEKER):
			out.append({skill = "Слух", sure = true, text = "Собака лает на искателя у будки %s." % DIRS[direction(me.pos, b.pos)]})
		for sg in signals.filter(func(x): return x.turn == turn):
			out.append({skill = "Душа", sure = true, text = "Душа %s подаёт знак." % sg.owner})
	return out


## Туман войны: только то, что этот игрок вправе знать.
## Кэш взгляда: игра спрашивает его много раз за кадр, а состояние меняется только приказами и встречами.
## Включает игра (cache_views); тесты правят поля напрямую — им кэш не нужен.
var cache_views := false
var rev := 0
var _views := {}


func view_for(id: String) -> Dictionary:
	if not cache_views:
		return _build_view(id)
	var key := [rev, turn, phase, events.size()]
	var hit: Dictionary = _views.get(id, {})
	if hit.get("key", []) != key:
		hit = {key = key, view = _build_view(id)}
		_views[id] = hit
	return hit.view


func _build_view(id: String) -> Dictionary:
	var me: Dictionary = players[id]
	var v := {
		turn = turn, phase = phase, round = current_round(), time = time_of_day, mode = mode, weather = weather,
		wind = wind, wind_name = WIND_NAMES[wind],
		rolls = rolls.filter(func(x): return x.turn == turn - 1 or x.turn == turn), cage = cage, ruined = ruined.duplicate(), caged = players.values().filter(func(q): return q.role == Role.HIDER and q.caught).map(func(q): return q.id),
		zone = {center = zone_c(), grow = zone_grow(), radius = zone_radius(), next = zone_next().get("radius", zone_radius()), shrink_in = zone_next().get("turn", turn) - turn},
		me = me.duplicate(true), others = [], tracks = [], traps = [], snares = [], alarms = [], noises = [],
		signals = [], decoys = [], crows = crows.filter(func(c): return c.turn == turn).map(func(c): return c.pos),
		# обряд виден всем сквозь туман войны: алтарь и прогресс, но не кто его ведёт
		voices = voices_for(id), tasks = tasks.filter(func(t): return t.done or t.holy or t.work > 0 or is_known(me.role, t.pos)).map(func(t): return {pos = t.pos, done = t.done, work = t.work, mine = t.by == id, holy = t.holy, bowl = t.get("bowl", true), sign = t.get("sign", true), sealed = maxi(0, t.sealed - turn + 1), burn = (HOLD - (turn + (0 if phase == Phase.ORDERS else 1) - t.lit)) if t.done else 0,
			eta = eta(me, t.pos) if (t.done or not complete(t)) and me.role == Role.SEEKER and not me.caught else 0}),
		tasks_total = tasks.size(), doused = doused, score_s = score[Role.SEEKER], score_h = score[Role.HIDER], win_score = WIN_SCORE,
		dug = dug.map(func(x): return x.pos) if me.role == Role.HIDER else [],
		scent = _scent(me),
		loose = relics.filter(func(x): return x.get("loose", false) and is_known(me.role, x.pos)).map(func(x): return {pos = x.pos, kind = x.kind}),
		shift = shifts.filter(func(x): return x.turn > turn and x.turn - turn <= SHIFT_WARN and (x.kind == "night" and time_of_day != "night" or x.kind == "weather" and flags.weather and x.value != weather)).map(func(x): return {in_turns = x.turn - turn, text = ("стемнеет" if x.kind == "night" else "погода: " + x.value)}),
		intents = intents.keys().filter(func(k): return me.role == Role.HIDER and k != id and players.has(k) and not players[k].caught and tasks.any(func(t): return t.pos == intents[k].pos and not t.done and not t.holy)).map(func(k): return {id = k, pos = intents[k].pos, eta = eta(players[k], intents[k].pos)}),
		barks = barks.filter(func(b): return b.turn >= turn - 1 and b.role != me.role).map(func(b): return b.pos),
		flash = flash == turn, kennels = kennels.duplicate(),
		tasks_done = tasks_done, tasks_to_win = TASKS_TO_WIN,
		shops = shops.keys().filter(func(k): return shops[k] == me.role and is_known(me.role, k)) if flags.shop else [],
		flags = flags.duplicate(), spirit_max = SPIRIT, stamina_max = STAMINA, task_work = TASK_WORK,
		searched = searched.filter(func(x): return x.owner == id).map(func(x): return {pos = x.pos, turn = x.turn}),
		lamp = lamp_radius(me) if me.role == Role.SEEKER else 0,
		band = band(id) if not me.caught else "",
		encounter = pending_encounter(id).duplicate(true),
		winner = winner, winner_id = winner_id, win_reason = win_reason,
	}
	if me.role == Role.SEEKER:
		var lr := lamp_radius(me)
		for p in players.values():
			if p.id != id and (p.role == Role.SEEKER or (Grid.dist(p.pos, me.pos) <= lr and not p.hidden)):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught})
		for t in tracks:
			var k := track_strength(me, t)
			if k > 0.0:
				v.tracks.append({pos = t.pos, strength = k})
		for d in decoys.filter(func(x): return x.turn == turn and Grid.dist(x.pos, me.pos) <= lr + track_sight(me)):
			v.tracks.append({pos = d.pos, strength = 0.9})
		v.traps = traps.filter(func(t): return t.owner == id).map(func(t): return t.pos)
		v.alarms = alarms.filter(func(a): return (a.owner == id or a.owner == "*") and a.turn == turn).map(func(a): return a.pos)
		# шум задачи слышно на 7 клеток, по ветру — через всю карту
		v.noises = noises.filter(func(n): return n.turn == turn and (Grid.dist(n.pos, me.pos) <= 7 or Vector2(me.pos - n.pos).normalized().dot(Vector2(wind)) >= 0.5)).map(func(n): return n.pos)
	else:
		var r: int = sense_radius(me)
		for p in players.values():
			if p.id == id:
				continue
			var near: bool = Grid.dist(p.pos, me.pos) <= r
			if (p.role == Role.SEEKER and (near or me.caught)) or (p.role == Role.HIDER and (me.sense > 0 and near or p.caught)):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught, vulnerable = vulnerable(p) if p.role == Role.SEEKER else false})
		v.signals = signals.filter(func(s): return s.turn == turn).map(func(s): return s.pos)
		v.decoys = decoys.filter(func(d): return d.owner == id and d.turn == turn).map(func(d): return d.pos)
		v.snares = snares.map(func(n): return n.pos)     # силки свои у всей команды
	if flash == turn:          # молния: все видят всех в этот ход
		for p in players.values():
			if p.id != id and not v.others.any(func(o): return o.id == p.id):
				v.others.append({id = p.id, role = p.role, pos = p.pos, caught = p.caught, vulnerable = vulnerable(p) if p.role == Role.SEEKER else false})
	if me.role == Role.SEEKER and not me.caught:
		_pair_plan(me, v.tasks)
	return v
