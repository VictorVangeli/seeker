extends Node2D
## Играбельное поле. Рисует только то, что отдаёт view_for() игрока-человека.
## Слои как в concept/genart/topdown.html: карта и мазковое кольцо фонаря → свет и туман (light.gdshader)
## → клетки хода, следы, предметы, фигуры → виньетка и зерно (frame.gdshader). Справа — панель с кнопками.
## Аргументы: `-- autoplay`, `-- shot <png>`, `seed <n>`, `as <id>`, `time day|dusk|night`, `mode team|ffa`,
## `skip <ход>` (боты играют за человека до хода), `rules` (показать правила на снимке), `size WxH`, `hover <клетка>`.

const Grid := preload("res://core/grid.gd")
const Match := preload("res://core/match.gd")
const Content := preload("res://core/content.gd")
const Bots := preload("res://game/bots.gd")

const C := 54            # клетка, px
const UNIT := C / 40.0   # px на единицу концепта (там клетка 40)
const MAPW := 16 * C
static var MAPS: Array = []        # пул раскладок assets/maps/layouts.json (genart genLayout); фон — assets/maps/map_N_<время>.webp
static var map_no := -1
static var MAP: Array = [   # раскладка партии; по умолчанию — карта 0, то же в concept/genart/topdown.html GAME_MAP. Районы: деревня (СЗ), ельник (СВ), река с двумя бродами и мостом, бурелом (ЮЗ), хутор (ЮВ)
	"..TT...:..~~.TTT",
	".####..:..~~.TTT",
	".####d.:..~~..TT",
	".####..:..ff..TT",
	"...:::::..~~....",
	"h..:TT..~~~.h...",
	"...:TT..~~..TT..",
	"::::::::bb::TT::",
	"TT...h..~~...###",
	"TT......~~..d###",
	"..rr...~~....###",
	"..rrr..~~.h.:TT.",
	".rrr..~~....:TT.",
	"TT..h.~~..T.:...",
	"TT....ff..T.:.TT",
	"......~~....:.TT",
]
const N := 16
const CELL_OF := {"#": Grid.Cell.WALL, "~": Grid.Cell.WALL, "d": Grid.Cell.WALL, "T": Grid.Cell.COVER, "r": Grid.Cell.RISKY, "h": Grid.Cell.HIDE, "f": Grid.Cell.FORD}
const IDS := ["S", "H1", "H2", "H3"]

# Палитра концепта (OCHRE, сумерки) и цвета ролей из DESIGN.md
const COL := {
	grass = Color("#45553a"), grass2 = Color("#4b5b3e"), water = Color("#2b3f45"), roof = Color("#6b4a32"),
	tree = Color("#1f3328"), tree_hi = Color("#30483a"), risky = Color("#5b6236"),
	lamp = Color("#d99a45"), ink = Color("#151613"), paper = Color("#e6dcc0"), muted = Color("#9a9078"),
	ochre = Color("#d9a64a"), rust = Color("#b2553f"), cold = Color("#8fb0d8"),
	seeker = Color("#8e2e22"), hider = Color("#4a6a9a"), soul = Color("#a6e0d8"), trap = Color("#c9a830"),
	shop = Color("#ad66a0"), task = Color("#f2ead6"),
}
const TIME_LIGHT := {   # из TIME концепта: затемнение, тень, туман, сила тумана, свет
	"day": {dark = 0.0, shade = Color("#000000"), fog = Color("#a9b4ad"), fog_a = 1.0, light = Color("#d99a45")},
	"dusk": {dark = 0.15, shade = Color("#0e100b"), fog = Color("#a9b4ad"), fog_a = 0.9, light = Color("#d99a45")},   # Q28: дневная палитра, чуть темнее
	"night": {dark = 0.74, shade = Color("#070a14"), fog = Color("#5c6478"), fog_a = 0.7, light = Color("#ffc46a")},
}
const CELL_TEXT := {
	Grid.Cell.OPEN: "Трава — открытое место.",
	Grid.Cell.COVER: "Крона — укрытие и тайник: следов не остаётся, может лежать свеча.",
	Grid.Cell.RISKY: "Бурелом — тайник: здесь может лежать свеча. Прятун, закончивший здесь ход, получает монету.",
	Grid.Cell.WALL: "Изба или болото — не пройти.",
	Grid.Cell.FORD: "Брод — 3 шага, но вода не держит ни следов, ни запаха.",
	Grid.Cell.HIDE: "Стог — спрятавшийся тут невидим даже в свете фонаря; искатель найдёт только обыском. Может лежать свеча.",
}

var m: Match
var rng := RandomNumberGenerator.new()
var human := {}
var viewer := "S"
var target := Vector2i(-1, -1)
var hover := Vector2i(-1, -1)
var aim := ""                     # "trap" | "decoy" — что ставим кликом
var order_extra := {}             # trap/decoy/buy/use/betray к текущему ходу
var on_found := "flee"
var log_lines: Array = []             # лента: {turn, icon, text, col}
var dice_anim: Array = []             # броски к показу: {r, t0} — кубик катится у героя, потом итог
var rolls_seen := 0
const TIER := {crit = ["Блестяще!", "#f3d26a"], success = ["Успех", "#9fd08a"], partial = ["С ценой", "#e8c878"], fail = ["Провал", "#e0603a"], fumble = ["Беда!", "#ff5a3a"], sure = ["Наверняка", "#cfc5aa"]}
const ROLL_NAME := {"search": "Обыск", "douse": "Тушение", "rescue": "Выручка", "ritual": "Алтарь", "dig": "Стог", "pry": "Изба", "take": "Дерево", "spot": "Силок", "dodge": "Капкан"}
const ROLL_OUTCOME := {
	search = {crit = "нашли и застали врасплох — у вас преимущество", success = "кто был в стогу — найден", partial = "нашли, но прятун успел опомниться", fail = "если кто-то и был в стогу — вы его не заметили", fumble = "не заметили и нашумели", sure = "стог разворошён — кто был, найден; прятуны слышали шум"},
	douse = {crit = "огонь сбит, алтарь не зажечь дольше", success = "огонь сбит", partial = "огонь сбит, но вы обожглись: −2 силы", fail = "огонь горит, вы обожглись: −1 сила", fumble = "огонь горит, вы обожглись и оглушены", sure = "огонь затоптан, алтарь не зажечь дольше"},
	ritual = {crit = "вышло", success = "вышло", partial = "вышло, но искатель слышал где", fail = "не вышло — попробуйте снова", fumble = "не вышло, искатель слышал где", sure = "вышло, искатель слышал где"},
	pry = {crit = "изба вскрыта", success = "изба вскрыта", partial = "изба вскрыта", fail = "замок не поддался", fumble = "замок не поддался, грохот слышен", sure = "выломано, грохот слышен"},
	take = {crit = "оберег снят", success = "место обшарено", partial = "место обшарено", fail = "не отвязался", fumble = "не отвязался, треск слышен", sure = "сорвано, треск слышен"},
	dig = {crit = "тайник обшарен до дна", success = "тайник обшарен", partial = "тайник обшарен", fail = "ничего не нащупали — свеча могла остаться", fumble = "ничего не нащупали и нашумели", sure = "тайник перерыт, искатель слышал"},
	spot = {crit = "силок замечен и снят", success = "силок замечен и снят", partial = "попались, но вырвались быстрее", fail = "попались в силок", fumble = "попались и упали — оглушены", sure = ""},
	dodge = {crit = "капкан не захлопнулся", success = "капкан не захлопнулся", partial = "капкан звякнул — искатель знает, где вы", fail = "капкан звякнул — искатель знает, где вы", fumble = "капкан звякнул — искатель знает, где вы", sure = ""},
	rescue = {crit = "клеть открыта", success = "клеть открыта", partial = "клеть открыта, но искатель слышал", fail = "клеть не поддалась, искатель слышал", fumble = "клеть не поддалась, вы оглушены, искатель слышал", sure = "клеть открыта"},
}
var off_flags := {}
var action := "move"              # главное действие хода — одно
var course_route: Array = []          # кэш пути до course: путь ищется ~1 мс, кадр не должен его пересчитывать
var course := Vector2i(-1, -1)    # куда игрок идёт несколько ходов: клик по дальней клетке; каждый ход шаг к ней
var advice := {}
var pops: Array = []               # всплывающие над клеткой итоги: {text, sub, pos, t0, col}
var note_turn := -1
var turn_note := ""
var score_seen := ""
var tips_seen := {}                 # пояснения механик, уже показанные в этой партии
var tip_queue: Array = []
## Пояснение механики — один раз, когда она впервые встретилась. Коротко: что это и что делать.
const TIPS := {
	"fog": ["Туман", "С %d-го хода круг во всю карту сжимается — по клетке за ход. За кругом: прятуна видно, второй ход подряд — туман забирает его в клеть; искатель теряет свет, а потом дух. [b]Как бороться:[/b] держаться внутри; каждый горящий или освящённый алтарь раздвигает круг и тянет его к себе."],
	"snare_h": ["Силок (N)", "Поставьте на клетку рядом с местом, куда идёте. Искатель его не видит. Наступит — стоит ход и уязвим: подойдите и «Напасть» (A), победа отнимет у него дух (+1)."],
	"snare_s": ["Вы в силке", "Ход стоите на месте и уязвимы: прятун рядом может напасть и отнять дух. Обыск (F) снимает силки на соседней клетке."],
	"cage": ["Клеть", "Пойманный сидит в клети у старта искателя. Товарищ, вставший рядом, «Выручить» (Y) — освободит (+1 прятунам). Сам он не вернётся: пойманы все — искатель победил."],
	"cage_s": ["Клеть", "Пойманный ждёт в клети у вашего старта. Прятуны попробуют его выручить — стерегите клеть или ловите остальных. Сам он не выйдет: поймаете всех — победа."],
	"fire_s": ["Огонь на алтаре", "Горит несколько ходов (срок — в карточке у огня), потом алтарь освящён: +%d прятунам. Дойдите и «Потушить» (E): +%d вам. Над огнём видно, успеваете ли. Загорится второй вдали — к обоим не успеть: выбирайте, какой тушить."],
	"fire_h": ["Огонь горит", "Алтарь освятится, если догорит (+%d). Срок — в карточке у огня. Искатель видит огонь и пойдёт тушить. [b]Развилка:[/b] зажгите второй алтарь в 9+ шагах пути (брод, обход реки и изб считаются) — огни перекликаются, второй горит на 2 хода меньше, и к обоим искатель не успеет."],
	"spirit": ["Дух искателя", "Отнять дух: победить искателя в драке, когда он в силке или оглушён, или он сам задержится в тумане. Каждый дух — +1 прятунам; дух 0 — искатель сломлен: +2 прятунам, он 3 хода приходит в себя у клети — окно для обрядов."],
	"dice": ["Бросок", "Рискованное действие решает кубик d20 + параметр героя против сложности. Шанс видно на кнопках способа (1, 2) до приказа."],
}                # итог прошлого хода одной строкой: причина и следствие
var goal := {}                     # шаги к победе этого хода: строки чек-листа и клетка-цель с подписью                  # совет хода искателю: {move, why, douse?, search?} — клавиша V
var timer_on := true
var phase_left := 0.0             # таймер фазы, с
var phase_key := ""               # ход+фаза, для которых заведён таймер и показан баннер
var disp := {}                    # id -> позиция фишки на экране (анимация хода)
var anim := {}                    # id -> {pts: точки пути с началом, t0, dur} — плавный проход по клеткам
var zone_disp := -1.0
var flash_seen := 0
var crow_t := {}                  # клетка -> время взлёта ворон
var banner: Label
var flash_rect: ColorRect
const PHASE_TIME := {Match.Phase.ORDERS: 20.0, Match.Phase.ENCOUNTER: 12.0}   # приказы (все разом), встреча
const ACTS := {
	"move": {name = "Идти", key = "W", side = -1, text = "Просто перейти на выбранную клетку (или остаться). Кликните клетку в подсвеченной зоне."},
	"dig": {name = "Искать", key = "G", side = 1, text = "Обшарить тайник, куда идёте: в стогах — свечи, на деревьях и в буреломе — обереги, у изб — чаши. Тихо — бросок, громко — наверняка, но слышно. В руках не больше %d деталей." % Match.CARRY},
	"ritual": {name = "Алтарь", key = "E", side = 1, text = "На святой земле (открытое поле, не у изб, в %d+ клетках от другого алтаря, не под фонарём) заложить чашу и оберег; собранный алтарь зажечь свечой. Огонь горит %d хода — догорел, алтарь освящён." % [Match.ALTAR_APART, Match.HOLD]},
	"give": {name = "Передать", key = "X", side = 1, text = "Отдать свои детали союзнику, который окажется рядом после хода."},
	"hide": {name = "Спрятаться", key = "Z", side = 1, text = "Закончить ход в стогу и затаиться: невидимы даже в свете фонаря. Найдёт только обыск. Обряд в стогу не ведут."},
	"snare": {name = "Силок", key = "N", side = 1, text = "Поставить силок рядом с клеткой, куда идёте. Искатель его не видит; попав, стоит ход и уязвим."},
	"decoy": {name = "Приманка", key = "D", side = 1, text = "Бросить приманку: искатель увидит ложный свежий след и услышит шорох."},
	"attack": {name = "Напасть", key = "A", side = 1, text = "Хитрость: если искатель в силке или оглушён, подойти вплотную и напасть. Победа в драке отнимает у него 1 дух."},
	"douse": {name = "Потушить", key = "E", side = 0, text = "Дойти до горящего алтаря и затоптать огонь: алтарь гаснет, и %d хода его нельзя зажечь."},
	"ravage": {name = "Разорить", key = "E", side = 0, text = "Дойти до недособранного алтаря прятунов и разорить его наверняка: детали пропадают, вам +%d. Собранный алтарь уже не разорить — только тушить, когда загорится." % Match.PTS.scatter},
	"search": {name = "Обыск", key = "F", side = 0, text = "Обыскать стог рядом с клеткой, куда идёте: спрятанный найден и застигнут врасплох; силок снят. Пустой обыск отмечается."},
	"rescue": {name = "Выручить", key = "Y", side = 1, text = "Встать рядом с клетью у старта искателя и выпустить пойманного товарища. Искатель далеко — без броска; рядом — способ решает кубик."},
	"trap": {name = "Капкан", key = "T", side = 0, text = "Поставить капкан рядом с клеткой, куда идёте: прошедший прятун поднимет тревогу на карте."},
}
const ACT_GAIN := {"dig": "свеча · чаша · оберег", "ritual": "собрать и зажечь", "give": "детали союзнику", "hide": "фонарь не видит", "snare": "искатель застрянет",
	"decoy": "ложный след", "attack": "−1 дух искателю", "douse": "+%d", "ravage": "+%d", "search": "найти в стогу", "rescue": "+%d, товарищ свободен", "trap": "тревога на карте"}
var time_of_day := "dusk"
var game_mode := "team"
var soul_seen := 0
var stop_turn := 0
var enc_seen := 0
var roll_log: Array = []           # лоток кубиков: последние проверки {head, num, tier, out, turn}
var facing := {}                  # id -> направление взгляда
var last_pos := {}
var rules_seen := false
var tex := {}
var font: Font
var font_ui: Font                 # гротеск для мелких подписей HUD: читается лучше засечек
var title: Control                # заставка главного окна

var board: Node2D                 # поле целиком: масштабируется под экран
var lamp: ColorRect
var paint: ColorRect
var light: ColorRect
var modal_scroll: ScrollContainer
var side := float(MAPW)          # сторона поля на экране
var top: Node2D
var frame: ColorRect
var ui := {}                      # элементы панели
var modal: PanelContainer
var modal_text: RichTextLabel
var modal_queue: Array[String] = []
var modal_choices: HFlowContainer
var modal_ok: Button
var tip: PanelContainer
var tip_text: RichTextLabel
var hud: Control                  # слой HUD поверх карты
var fear: ColorRect               # края экрана цветом близости
var toast: PanelContainer
var cam := Vector2.ZERO           # центр камеры в координатах карты
var seen := {}                    # разведанные клетки — для миникарты
var peek := false                 # камера смотрит в точку с миникарты
var free_cam := false             # игрок двигал карту сам — не возвращать к герою до нового хода
var zoom := 1.0
var dragging := false
var safe := Rect2()               # часть экрана, не закрытая полосами HUD
var peek_until := 0
const ACT_ICON := {move = "→", ritual = "◆", dig = "✚", hide = "◐", snare = "∞", decoy = "✱", attack = "⚔", douse = "✕", search = "⌕", trap = "⊗"}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var arg := func(k: String, d: String) -> String: return args[args.find(k) + 1] if args.has(k) and args.find(k) + 1 < args.size() else d
	time_of_day = arg.call("time", "dusk")
	if not TIME_LIGHT.has(time_of_day):
		time_of_day = "dusk"
	game_mode = arg.call("mode", "team")
	for k in arg.call("off", "").split(",", false):     # off shop,perks,weather — выключить системы
		off_flags[k] = false
	stop_turn = int(arg.call("skip", "0"))
	RenderingServer.set_default_clear_color(COL.ink)
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Georgia", "PT Serif", "Noto Serif", "DejaVu Serif", "serif"])
	font = sys
	var sans := SystemFont.new()
	sans.font_names = PackedStringArray(["Helvetica Neue", "Inter", "Segoe UI", "Arial", "sans-serif"])
	font_ui = sans
	_load_assets()
	_build_layers()
	_build_ui()
	_build_title()
	title.visible = args.has("title") or not (args.has("shot") or args.has("autoplay"))
	rules_seen = (args.has("shot") or args.has("autoplay")) and not args.has("rules")
	new_match(int(arg.call("seed", str(int(Time.get_unix_time_from_system())))), arg.call("as", ""))
	if args.has("autoplay"):
		human.clear()
		m.live.clear()
		_advance()
		if m.phase != Match.Phase.OVER:
			print("AUTOPLAY STUCK phase=%d pending=%s" % [m.phase, _pending()])
		print("AUTOPLAY OK turns=%d winner=%s tasks=%d events=%d" % [m.turn, Match.Role.keys()[m.winner], m.tasks_done, m.events.size()])
		get_tree().quit(0 if m.phase == Match.Phase.OVER else 1)
	elif args.has("shot"):
		if args.has("size"):
			var wh: PackedStringArray = arg.call("size", "1152x648").split("x")
			get_window().size = Vector2i(int(wh[0]), int(wh[1]))
			for i in 3:
				await get_tree().process_frame
			_layout()
		if args.has("act"):                  # снимок с выбранным действием: видно способы и шансы
			_select(arg.call("act", "move"))
		if args.has("dice"):                 # снимок с кубиком на итоге броска
			dice_anim = [{r = {turn = m.turn, id = viewer, act = "search", mode = "careful", die = 14, bonus = 1, dc = 9, total = 15, tier = "success", pos = m.players[viewer].pos}, t0 = Time.get_ticks_msec() / 1000.0 - 1.2}]
		if args.has("goto"):                 # снимок с проложенным дальним путём (клик по далёкой клетке)
			var gi := int(arg.call("goto", "0"))
			course = Vector2i(gi % N, gi / N)
			target = _step_toward(course)
			action = _auto_action(target)
			_redraw()
		if args.has("pop"):                  # снимок с итогом хода над героем
			pops = [{text = "Чаша найдена!", sub = "Ищите оберег — и закладывайте алтарь на святой земле (E)", col = COL.ochre, pos = m.players[viewer].pos, t0 = Time.get_ticks_msec() / 1000.0 - 1.0}]
		if args.has("fullrules"):            # снимок полных правил (H)
			_show_rules()
		if args.has("hover"):
			hover = Vector2i(int(arg.call("hover", "0")) % N, int(arg.call("hover", "0")) / N)
			_redraw()
			_place_tip(board.to_global(_center(hover)))
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(args[args.find("shot") + 1])
		get_tree().quit()


# ---------- ассеты и слои ----------

## ponytail: PNG читаются напрямую с диска, без импорта Godot; для экспорта сборки — перевести на load() импортированных ресурсов.
func _load_assets() -> void:
	for name in ["map_day", "map_dusk", "seeker", "hider", "soul", "trap", "shop_seeker", "shop_hider", "task", "footprint", "decoy", "fire", "leaf", "smoke", "crow", "snare",
		"icon_move", "icon_ritual", "icon_dig", "icon_hide", "icon_snare", "icon_decoy", "icon_attack", "icon_douse", "icon_search", "icon_trap"]:
		var path := ProjectSettings.globalize_path("res://assets/%s.png" % name)
		if FileAccess.file_exists(path) and not tex.has(name):
			var img := Image.load_from_file(path)
			if img:
				tex[name] = ImageTexture.create_from_image(img)
	for name in ["splash", "portrait_H1", "portrait_H2", "portrait_H3"]:   # живопись: заставка (она же портрет искателя) и прятуны
		var wp := ProjectSettings.globalize_path("res://assets/%s.webp" % name)
		if FileAccess.file_exists(wp):
			var wi := Image.load_from_file(wp)
			if wi:
				tex[name] = ImageTexture.create_from_image(wi)
	var map_name := "map_dusk" if time_of_day == "night" else "map_day"   # Q28: дневная палитра; «чуть темнее» даёт свет
	if tex.has(map_name):
		tex.map = tex[map_name]
	elif tex.has("map_dusk"):
		tex.map = tex.map_dusk


func _build_layers() -> void:
	board = Node2D.new()
	board.draw.connect(_draw_board)
	add_child(board)
	paint = _shader_rect("res://game/paint.gdshader", true)
	paint.visible = not tex.has("map")          # запечённый фон уже написан маслом
	_backbuffer()
	lamp = _shader_rect("res://game/lamp.gdshader")
	_backbuffer()
	light = _shader_rect("res://game/light.gdshader", true)
	top = Node2D.new()
	top.draw.connect(_draw_top)
	board.add_child(top)
	_ambient()
	_backbuffer()
	frame = _shader_rect("res://game/frame.gdshader", true)


## Анимации окружения: листья по ветру над всем полем, дым из труб изб. Текстуры — из genart.
func _ambient() -> void:
	if tex.has("leaf"):
		var lv := CPUParticles2D.new()
		lv.name = "leaves"
		lv.texture = tex.leaf
		lv.amount = 18
		lv.lifetime = 9.0
		lv.preprocess = 9.0
		lv.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		lv.emission_rect_extents = Vector2(MAPW, MAPW) / 2
		lv.position = Vector2(MAPW, MAPW) / 2
		lv.gravity = Vector2.ZERO
		lv.initial_velocity_min = 14.0
		lv.initial_velocity_max = 30.0
		lv.spread = 18.0
		lv.angular_velocity_min = -90.0
		lv.angular_velocity_max = 90.0
		lv.scale_amount_min = 0.06 * UNIT
		lv.scale_amount_max = 0.1 * UNIT
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 0))
		ramp.add_point(0.15, Color(1, 1, 1, 0.85))
		ramp.add_point(0.85, Color(1, 1, 1, 0.85))
		ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
		lv.color_ramp = ramp
		top.add_child(lv)


## Раскладка партии: фон из пула, маска света (свет ложится на траву, тропу и воду; избы и кроны — поверх своими мазками), дым из труб.
func _apply_map() -> void:
	var t := "dusk" if time_of_day == "night" else "day"
	var path := ProjectSettings.globalize_path("res://assets/maps/map_%d_%s.webp" % [map_no, t])
	var img := Image.load_from_file(path) if map_no >= 0 and FileAccess.file_exists(path) else null
	if img:
		tex.map = ImageTexture.create_from_image(img)
	elif tex.has("map_" + t):
		tex.map = tex["map_" + t]
	var mask := Image.create(N * 10, N * 10, false, Image.FORMAT_L8)  # 4 единицы концепта на пиксель
	var crowns := tree_crowns()
	for py in N * 10:
		for px in N * 10:
			var u := Vector2(px * 4 + 2, py * 4 + 2)
			var free: bool = not MAP[py / 10][px / 10] in ["#", "h"] and not crowns.any(func(c): return u.distance_to(c[0]) < c[1])
			mask.set_pixel(px, py, Color.WHITE if free else Color.BLACK)
	lamp.material.set_shader_parameter("mask", ImageTexture.create_from_image(mask))
	for n in get_tree().get_nodes_in_group("smoke"):
		n.free()
	if not tex.has("smoke"):
		return
	var seen := {}
	for y in N:
		for x in N:
			if MAP[y][x] != "#" or seen.has(Vector2i(x, y)):
				continue
			var x1 := x
			while x1 + 1 < N and MAP[y][x1 + 1] == "#":
				x1 += 1
			var y1 := y
			while y1 + 1 < N and MAP[y1 + 1][x] == "#":
				y1 += 1
			for yy in range(y, y1 + 1):
				for xx in range(x, x1 + 1):
					seen[Vector2i(xx, yy)] = true
			var sm := CPUParticles2D.new()   # труба — как в genart: X + 0.7·W + 6, Y + 15 (единицы концепта)
			sm.position = Vector2(x * 40 + (x1 - x + 1) * 40 * 0.7 + 6, y * 40 + 15) * UNIT
			sm.texture = tex.smoke
			sm.amount = 7
			sm.lifetime = 4.5
			sm.preprocess = 4.5
			sm.gravity = Vector2.ZERO
			sm.direction = Vector2(0, -1)
			sm.spread = 12.0
			sm.initial_velocity_min = 8.0
			sm.initial_velocity_max = 14.0
			sm.scale_amount_min = 0.08 * UNIT
			sm.scale_amount_max = 0.12 * UNIT
			var grow := Curve.new()
			grow.add_point(Vector2(0, 0.5))
			grow.add_point(Vector2(1, 1.6))
			sm.scale_amount_curve = grow
			var fade := Gradient.new()
			fade.set_color(0, Color(1, 1, 1, 0.55))
			fade.set_color(1, Color(1, 1, 1, 0))
			sm.color_ramp = fade
			sm.add_to_group("smoke")
			top.add_child(sm)


func _backbuffer() -> void:
	var bb := BackBufferCopy.new()
	bb.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT   # поле масштабируется — копируем весь экран
	board.add_child(bb)


func _shader_rect(path: String, wide := false) -> ColorRect:
	var r := ColorRect.new()
	r.size = Vector2(MAPW, MAPW) * (3.0 if wide else 1.0)     # wide — и за краем карты, без шва
	r.position = Vector2(-MAPW, -MAPW) if wide else Vector2.ZERO
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(path)
	r.material = mat
	board.add_child(r)
	return r


## Кроны деревьев в единицах концепта (клетка 40): блок 2×2 — большое дерево R = 42, одиночное — R = 26.
## Те же правила в concept/genart/topdown.html (sceneGrid). Укрытие — все клетки блока.
static func tree_crowns() -> Array:
	var out: Array = []
	var used := {}
	var t := func(x: int, y: int) -> bool: return x < N and y < N and MAP[y][x] == "T" and not used.has(Vector2i(x, y))
	for y in N:
		for x in N:
			if not t.call(x, y):
				continue
			var big: bool = t.call(x + 1, y) and t.call(x, y + 1) and t.call(x + 1, y + 1)
			var n := 2 if big else 1
			for dy in n:
				for dx in n:
					used[Vector2i(x + dx, y + dy)] = true
			out.append([Vector2(x + n / 2.0, y + n / 2.0) * 40.0, 42.0 if big else 26.0])
	return out


# ---------- панель: текст и кнопки ----------

## Дизайн-система HUD: одна карточка на всё — тёмная подложка, тонкая рамка, цветная кромка слева по смыслу.
## Шрифты: заголовок — книжный 15, текст — 12, подпись — 11. Отступ 8, скругление 3.
const PANEL_BG := Color(0.07, 0.064, 0.05, 0.88)
const PANEL_LINE := Color(0.85, 0.7, 0.42, 0.22)
const PAD := 8


func _card_style(accent := Color(0, 0, 0, 0), pad := PAD, bg := PANEL_BG) -> StyleBoxFlat:
	var s := _box(bg, PANEL_LINE, pad)
	s.set_corner_radius_all(3)
	if accent.a > 0:
		s.border_width_left = 2
		s.border_color = PANEL_LINE
		s.border_blend = false
	return s


func _accent_style(accent: Color, pad := PAD) -> StyleBoxFlat:     # рамка тонкая, кромка слева — цветом смысла
	var s := _card_style(Color(0, 0, 0, 0), pad)
	s.set_border_width_all(0)
	s.border_width_left = 2
	s.border_color = accent
	return s


func _box(bg: Color, border: Color, pad := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_content_margin_all(pad)
	s.set_corner_radius_all(2)
	return s


func _build_ui() -> void:
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 14
	theme.set_color("font_color", "Button", COL.paper)
	theme.set_color("font_disabled_color", "Button", Color(COL.muted, 0.6))
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_stylebox("normal", "Button", _box(Color("#2a2620"), Color(COL.ochre, 0.45), 6))
	theme.set_stylebox("hover", "Button", _box(Color("#3a3226"), COL.ochre, 6))
	theme.set_stylebox("pressed", "Button", _box(Color("#4a3a22"), COL.ochre, 6))
	theme.set_stylebox("disabled", "Button", _box(Color("#1d1b18"), Color(COL.muted, 0.2), 6))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("panel", "TooltipPanel", _box(Color("#221f1a"), COL.ochre, 8))
	theme.set_color("font_color", "TooltipLabel", COL.paper)
	theme.set_color("default_color", "RichTextLabel", COL.paper)

	fear = ColorRect.new()
	fear.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fs := Shader.new()
	fs.code = """shader_type canvas_item;
uniform vec4 col = vec4(0.56, 0.69, 0.85, 1.0);
uniform float k = 0.3;
uniform float aspect = 1.6;
void fragment() {
	vec2 d = min(UV, 1.0 - UV);
	float e = min(d.x * aspect, d.y);
	COLOR = vec4(col.rgb, k * smoothstep(0.2, 0.0, e));
}"""
	fear.material = ShaderMaterial.new()
	fear.material.shader = fs
	add_child(fear)

	hud = Control.new()
	hud.theme = theme
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.draw.connect(_draw_pointers)
	add_child(hud)
	var rich := func(parent: Control, w := 0.0, ui_font := false, size := 14) -> RichTextLabel:
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if w > 0 else TextServer.AUTOWRAP_OFF
		r.custom_minimum_size.x = w
		r.mouse_filter = Control.MOUSE_FILTER_PASS
		if ui_font:
			r.add_theme_font_override("normal_font", font_ui)
			r.add_theme_font_override("bold_font", font_ui)
		r.add_theme_font_size_override("normal_font_size", size)
		r.add_theme_font_size_override("bold_font_size", size)
		r.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		r.add_theme_constant_override("shadow_offset_y", 1)
		parent.add_child(r)
		return r
	var card := func(bg := PANEL_BG, line := PANEL_LINE) -> PanelContainer:
		var pc := PanelContainer.new()
		var st := _box(bg, line, PAD)
		st.set_corner_radius_all(3)
		st.shadow_color = Color(0, 0, 0, 0.35)
		st.shadow_size = 6
		pc.add_theme_stylebox_override("panel", st)
		return pc

	# затемнение сверху и снизу: подписи читаются на любой карте, а поле не закрыто
	for top_side in [true, false]:
		var g := Gradient.new()
		g.set_color(0, Color(COL.ink, 0.72))
		g.set_color(1, Color(COL.ink, 0.0))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.width = 4
		gt.height = 64
		gt.fill_from = Vector2(0, 0) if top_side else Vector2(0, 1)
		gt.fill_to = Vector2(0, 1) if top_side else Vector2(0, 0)
		var tr := TextureRect.new()
		tr.texture = gt
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(tr)
		ui["shade_top" if top_side else "shade_bottom"] = tr

	# ===== слева сверху: ход и таймер =====
	ui.top = VBoxContainer.new()
	ui.top.add_theme_constant_override("separation", 6)
	ui.top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.top)
	ui.phase = rich.call(ui.top, 0.0, false, 17)
	ui.phase.tooltip_text = "Все отдают приказы тайно и одновременно; ход разыгрывается, когда приказы есть у всех."
	ui.tbar = Control.new()                 # время на приказ — догорающая свеча
	ui.tbar.custom_minimum_size = Vector2(150, 20)
	ui.tbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.tbar.draw.connect(_draw_clock)
	ui.top.add_child(ui.tbar)

	# ===== по центру сверху: счёт гонки и одна строка обстановки =====
	ui.score_box = VBoxContainer.new()
	ui.score_box.add_theme_constant_override("separation", 4)
	ui.score_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.score_box)
	ui.score = rich.call(ui.score_box, 0.0, false, 15)
	ui.score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var rule := ColorRect.new()
	rule.color = Color(COL.ochre, 0.3)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.score_box.add_child(rule)
	ui.sub = rich.call(ui.score_box, 0.0, true, 11)
	ui.sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ===== справа сверху: ветер и кнопки-ссылки =====
	ui.sys = HBoxContainer.new()
	ui.sys.add_theme_constant_override("separation", 2)
	hud.add_child(ui.sys)
	ui.map_btn = _link(ui.sys, "Карта", "M", func(): ui.mini_panel.visible = not ui.mini_panel.visible; _place_hud(), "Миникарта разведанного: клик — посмотреть туда.")
	ui.log_btn = _link(ui.sys, "Журнал", "J", func(): ui.log_panel.visible = not ui.log_panel.visible; _place_hud(), "Что случилось за последние ходы.")
	ui.rules = _link(ui.sys, "Правила", "H", func(): _show_rules(), "Правила вашей роли.")
	ui.again = _link(ui.sys, "Заново", "R", func(): new_match(int(Time.get_unix_time_from_system())), "Новая партия и случайная роль.")

	# ===== справа под ними: миникарта и журнал (по кнопкам) =====
	ui.right = VBoxContainer.new()
	ui.right.add_theme_constant_override("separation", 8)
	ui.right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.right)
	ui.mini_panel = card.call()
	ui.right.add_child(ui.mini_panel)
	ui.mini = Control.new()
	ui.mini.custom_minimum_size = Vector2(150, 150)
	ui.mini.draw.connect(_draw_mini)
	ui.mini.gui_input.connect(_mini_input)
	ui.mini.tooltip_text = "Только разведанное; рамка — что на экране. Клик — посмотреть туда."
	ui.mini_panel.add_child(ui.mini)
	ui.mini_panel.visible = false
	ui.log_panel = card.call()
	ui.right.add_child(ui.log_panel)
	ui.log = rich.call(ui.log_panel, 280.0, true, 12)
	ui.log_panel.visible = false

	# ===== слева под ходом: шаги к победе =====
	ui.goal = card.call()
	ui.goal.add_theme_stylebox_override("panel", _accent_style(Color(COL.ochre, 0.8)))
	ui.goal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.goal)
	ui.goal_text = rich.call(ui.goal, 210.0, true, 12)
	ui.goal_text.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ===== по центру под счётом: пояснение механики, впервые встреченной =====
	ui.tipcard = card.call()
	ui.tipcard.add_theme_stylebox_override("panel", _accent_style(Color("#9cb8d8")))
	ui.tipcard.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.tipcard.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ui.tipcard.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: _close_tip())
	ui.tipcard.visible = false
	hud.add_child(ui.tipcard)
	ui.tip_text = rich.call(ui.tipcard, 250.0, true, 12)
	ui.tip_text.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ===== слева под шагами: голоса навыков =====
	ui.voices = VBoxContainer.new()
	ui.voices.add_theme_constant_override("separation", 4)
	ui.voices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui.voices)

	# ===== над панелью приказа: перки и лавка =====
	ui.choices = HFlowContainer.new()
	ui.choices.add_theme_constant_override("h_separation", 6)
	ui.choices.alignment = FlowContainer.ALIGNMENT_END
	hud.add_child(ui.choices)

	# ===== слева над героем: лоток кубиков — какая проверка, что выпало, что вышло =====
	ui.tray = card.call()
	ui.tray.add_theme_stylebox_override("panel", _accent_style(COL.ochre, 6))
	ui.tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.tray.visible = false
	hud.add_child(ui.tray)
	ui.tray_text = rich.call(ui.tray, 236.0, true, 11)
	ui.tray_text.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ===== слева снизу: карточка героя с портретом =====
	ui.left = card.call()
	ui.left.get_theme_stylebox("panel").set_content_margin_all(0)
	hud.add_child(ui.left)
	var lh := HBoxContainer.new()
	lh.add_theme_constant_override("separation", 0)
	ui.left.add_child(lh)
	ui.portrait = TextureRect.new()
	ui.portrait.custom_minimum_size = Vector2(46, 0)
	ui.portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ui.portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	ui.portrait.clip_contents = true
	lh.add_child(ui.portrait)
	var lm := MarginContainer.new()
	for side_name in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		lm.add_theme_constant_override(side_name, 6 if side_name in ["margin_top", "margin_bottom"] else 10)
	lh.add_child(lm)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 2)
	lm.add_child(lv)
	ui.role = rich.call(lv, 0.0, true, 11)
	ui.head = rich.call(lv, 0.0, false, 14)
	ui.dash = rich.call(lv, 190.0, true, 11)

	# ===== справа снизу: приказ одной фразой, действия ссылками, большая кнопка =====
	ui.mid = card.call()
	ui.mid.get_theme_stylebox("panel").set_content_margin_all(PAD)
	hud.add_child(ui.mid)
	ui.bar = ui.mid
	var mh := BoxContainer.new()         # на узком экране — столбцом: кнопка хода под действиями
	mh.add_theme_constant_override("separation", 12)
	ui.mid.add_child(mh)
	ui.mid_box = mh
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 3)
	ov.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mh.add_child(ov)
	ui.hint = rich.call(ov, 300.0, true, 11)
	var oh := HBoxContainer.new()
	oh.add_theme_constant_override("separation", 10)
	ov.add_child(oh)
	ui.order_icon = TextureRect.new()
	ui.order_icon.custom_minimum_size = Vector2(22, 22)
	ui.order_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ui.order_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ui.order_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	oh.add_child(ui.order_icon)
	ui.order = rich.call(oh, 260.0, false, 14)
	ui.order.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var acts := HFlowContainer.new()
	acts.add_theme_constant_override("h_separation", 2)
	acts.add_theme_constant_override("v_separation", 2)
	ov.add_child(acts)
	ui.acts = {}
	for k in ACTS:
		var kk: String = k
		var b := _link(acts, ACTS[k].name, ACTS[k].key, func(): _select(kk), "", tex.get("icon_" + k))
		b.toggle_mode = true
		var bx := _box(Color(0.1, 0.09, 0.07, 0.9), Color(COL.paper, 0.28), 0)   # похоже на кнопку: рамка и фон
		bx.set_corner_radius_all(4)
		b.add_theme_stylebox_override("normal", bx)
		var hov := bx.duplicate()
		hov.border_color = Color(COL.ochre, 0.8)
		b.add_theme_stylebox_override("hover", hov)
		var g := Label.new()                 # что даст действие — сразу на кнопке
		g.add_theme_font_override("font", font_ui)
		g.add_theme_font_size_override("font_size", 11)
		g.add_theme_color_override("font_color", Color(COL.ochre.lightened(0.15), 0.85))
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hb: HBoxContainer = b.get_meta("box")
		hb.add_child(g)
		hb.move_child(g, hb.get_child_count() - 2)
		b.set_meta("gain", g)
		ui.acts[k] = b
	ui.sprint = _link(acts, "Рывок", "Q", func(): _toggle("sprint"), "Ещё +%d клетка за ход ценой %d выносливости. Стоять — +2 выносливости, идти — +1. Кроны и бурелом стоят 2 шага, брод — 3." % [Match.SPRINT, Match.SPRINT_COST])
	ui.sprint.toggle_mode = true
	ui.use = _link(acts, "Предмет", "U", func(): _cycle_use(m.players[viewer]); _redraw(), "")
	ui.betray = _link(acts, "Выдать", "X", func(): _cycle_betray(m.players[viewer]); _redraw(), "Только в режиме «каждый за себя»: искатель увидит, где стоит выбранный товарищ, а вы получите 2 очка.")
	ui.go_box = ui.mid
	ui.go = _link(mh, "Отдать приказ", "Enter", _confirm, "Отдать приказ. Все отдают приказы тайно и одновременно; когда приказы есть у всех — ход разыгрывается разом.")
	ui.go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ui.go.custom_minimum_size = Vector2(136, 32)
	var gl: Label = ui.go.get_meta("label")
	ui.go.get_meta("key").add_theme_color_override("font_color", Color(COL.ink, 0.7))
	ui.go.get_meta("key").get_parent().get_theme_stylebox("panel").border_color = Color(COL.ink, 0.45)
	gl.add_theme_font_override("font", font)
	gl.add_theme_font_size_override("font_size", 14)
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var gs := _box({"normal": Color("#d9b46a"), "hover": Color("#e8c47a"), "pressed": Color("#c9a35a"), "disabled": Color(1, 1, 1, 0.06)}[st_name], Color("#f3dc9c") if st_name != "disabled" else Color(COL.muted, 0.3), 10)
		gs.set_corner_radius_all(3)
		gs.set_border_width_all(1)
		ui.go.add_theme_stylebox_override(st_name, gs)

	var panel := func(bg: Color, line: Color, pad: int) -> PanelContainer:
		var pc: PanelContainer = card.call(bg, line)
		pc.get_theme_stylebox("panel").set_content_margin_all(pad)
		hud.add_child(pc)
		return pc

	# плашка тревоги
	toast = panel.call(PANEL_BG, PANEL_LINE, 6)
	toast.add_theme_stylebox_override("panel", _accent_style(Color("#e0603a"), 6))
	var tl := Label.new()
	tl.add_theme_color_override("font_color", Color("#ff9a7a"))
	tl.add_theme_font_override("font", font_ui)
	tl.add_theme_font_size_override("font_size", 13)
	toast.add_child(tl)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.modulate.a = 0.0

	tip = PanelContainer.new()
	tip.add_theme_stylebox_override("panel", _card_style(Color(0, 0, 0, 0), PAD, Color(0.07, 0.064, 0.05, 0.95)))
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.theme = theme
	tip_text = RichTextLabel.new()
	tip_text.bbcode_enabled = true
	tip_text.fit_content = true
	tip_text.scroll_active = false
	tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_text.custom_minimum_size = Vector2(260, 0)
	tip_text.add_theme_font_override("normal_font", font_ui)
	tip_text.add_theme_font_size_override("normal_font_size", 12)
	tip_text.add_theme_font_size_override("bold_font_size", 14)
	tip.add_child(tip_text)
	tip.visible = false
	add_child(tip)

	flash_rect = ColorRect.new()
	flash_rect.color = Color(0.92, 0.95, 1.0, 0.0)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash_rect)
	banner = Label.new()
	banner.theme = theme
	banner.add_theme_font_size_override("font_size", 18)
	banner.add_theme_color_override("font_color", COL.paper)
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	banner.add_theme_constant_override("outline_size", 8)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.modulate.a = 0.0
	add_child(banner)

	modal = PanelContainer.new()
	modal.theme = theme
	modal.add_theme_stylebox_override("panel", _box(Color(0.09, 0.085, 0.07, 0.96), COL.ochre, 22))
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 14)
	modal.add_child(mv)
	modal_scroll = ScrollContainer.new()
	modal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mv.add_child(modal_scroll)
	modal_text = RichTextLabel.new()
	modal_text.bbcode_enabled = true
	modal_text.fit_content = true
	modal_text.scroll_active = false
	modal_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_scroll.add_child(modal_text)
	modal_choices = HFlowContainer.new()
	modal_choices.add_theme_constant_override("h_separation", 8)
	modal_choices.add_theme_constant_override("v_separation", 8)
	mv.add_child(modal_choices)
	modal_ok = _button(mv, "Понятно ⏎", _close_modal, "")
	modal_ok.size_flags_horizontal = Control.SIZE_SHRINK_END
	modal.visible = false
	add_child(modal)
	get_viewport().size_changed.connect(_layout)
	_layout()


## Карта на весь экран, камера следует за героем; HUD — панелями по углам.
func _layout() -> void:
	var win := Vector2(get_window().size)
	var bw := clampf(win.x, 420.0, 720.0)
	var base := Vector2i(1152, 648) if win.x >= win.y * 1.2 else Vector2i(int(bw), int(bw * win.y / win.x))
	if get_window().content_scale_size != base:
		get_window().content_scale_size = base
		return                              # придёт новый size_changed
	var vs := get_viewport_rect().size
	side = minf(vs.x, vs.y)
	hud.size = vs
	if title:
		title.size = vs
		var art: TextureRect = title.get_node("art")
		art.size = vs
		var col: VBoxContainer = title.get_node("menu")
		col.reset_size()
		var narrow := vs.x < vs.y
		col.position = Vector2(vs.x * 0.56, vs.y * 0.5 - col.size.y / 2) if not narrow else Vector2((vs.x - col.size.x) / 2, vs.y - col.size.y - 40)
	fear.size = vs
	fear.material.set_shader_parameter("aspect", vs.x / vs.y)
	flash_rect.position = Vector2.ZERO
	flash_rect.size = vs
	_place_hud()
	_camera(true)
	_fit_modal()
	if m:
		_redraw()


## Масштаб: в свободную часть экрана входит ~10 рядов клеток; колесо мыши меняет zoom.
func _scale() -> float:
	var fit: float = minf(safe.size.x / (12.0 * C), safe.size.y / (9.5 * C))
	return fit * zoom


## Камера держит точку cam в центре свободной части экрана (между полосами HUD).
## Карту можно сдвинуть так, чтобы любой её край дошёл до края свободной части, — дальше нельзя.
func _camera(snap := false) -> void:
	var sc := _scale()
	board.scale = Vector2.ONE * sc
	var mapsz := Vector2(MAPW, MAPW) * sc
	var want := safe.get_center() - cam * sc
	for ax in 2:
		var lo: float = safe.end[ax] - mapsz[ax] - safe.size[ax] * 0.22
		var hi: float = safe.position[ax] + safe.size[ax] * 0.22
		want[ax] = clampf(want[ax], lo, hi) if lo <= hi else safe.get_center()[ax] - mapsz[ax] / 2
	board.position = want if snap else board.position.lerp(want, 1.0 - exp(-get_process_delta_time() * 11.0))   # мягко и одинаково при любом FPS


## Клетки хода важнее панелей: панель, которая легла на них (или на героя и цель), почти исчезает и пропускает клики.
func _unblock() -> void:
	if not m or not board:
		return
	var k: float = board.scale.x
	var cells: Array = _reachable().keys()
	cells.append(m.players[viewer].pos)
	cells.append(target)
	var rects: Array = cells.map(func(c): return Rect2(board.position + Vector2(c) * C * k, Vector2(C, C) * k).abs())
	for pnl in [ui.voices, ui.right, ui.choices, toast]:
		var r: Rect2 = pnl.get_global_rect().abs()
		var hit: bool = pnl.visible and rects.any(func(x): return x.intersects(r))
		pnl.modulate.a = lerpf(pnl.modulate.a, 0.18 if hit else (1.0 if pnl != toast else pnl.modulate.a), 0.25)
		if pnl != toast:
			pnl.mouse_filter = Control.MOUSE_FILTER_IGNORE if hit else (Control.MOUSE_FILTER_IGNORE if pnl in [ui.voices, ui.right] else Control.MOUSE_FILTER_STOP)


## Заставка главного окна: живописный кадр искателя, название и «Играть».
func _build_title() -> void:
	title = Control.new()
	title.theme = hud.theme
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(title)
	var bg := ColorRect.new()
	bg.color = Color("#14140f")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title.add_child(bg)
	var art := TextureRect.new()
	art.name = "art"
	art.texture = tex.get("splash")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_child(art)
	var col := VBoxContainer.new()
	col.name = "menu"
	col.add_theme_constant_override("separation", 10)
	title.add_child(col)
	var big := Label.new()
	big.text = "Искатель"
	big.add_theme_font_size_override("font_size", 64)
	big.add_theme_color_override("font_color", Color("#efe2c2"))
	big.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	big.add_theme_constant_override("shadow_offset_y", 3)
	col.add_child(big)
	var sub := Label.new()
	sub.text = "Прятки при свете фонаря. Прятуны зажигают алтари —\nискатель ловит их и тушит огни. Кто первым наберёт %d очков." % Match.WIN_SCORE
	sub.add_theme_font_override("font", font_ui)
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color("#b8ad90"))
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	var play := _link(col, "Играть", "Enter", _start, "Новая партия: роль выпадает случайно.")
	play.custom_minimum_size = Vector2(260, 56)
	play.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var pl: Label = play.get_meta("label")
	pl.add_theme_font_override("font", font)
	pl.add_theme_font_size_override("font_size", 20)
	pl.add_theme_color_override("font_color", COL.ink)
	play.get_meta("key").add_theme_color_override("font_color", Color(COL.ink, 0.7))
	play.get_meta("key").get_parent().get_theme_stylebox("panel").border_color = Color(COL.ink, 0.45)
	for st_name in ["normal", "hover", "pressed"]:
		var gs := _box({"normal": Color("#d9b46a"), "hover": Color("#e8c47a"), "pressed": Color("#c9a35a")}[st_name], Color("#f3dc9c"), 10)
		gs.set_corner_radius_all(3)
		play.add_theme_stylebox_override(st_name, gs)
	var links := HBoxContainer.new()
	links.add_theme_constant_override("separation", 6)
	col.add_child(links)
	_link(links, "Правила", "H", func(): _start(); _show_rules(), "Правила роли — откроются в начале партии.")
	_link(links, "Выйти", "", func(): get_tree().quit(), "")


func _start() -> void:
	var tw := create_tween()
	tw.tween_property(title, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func(): title.visible = false; title.modulate.a = 1.0)


func _place_hud() -> void:
	var vs := get_viewport_rect().size
	var narrow := vs.x < 760.0
	var mg := 8.0 if narrow else 18.0
	ui.shade_top.position = Vector2.ZERO
	ui.shade_top.size = Vector2(vs.x, 120)
	ui.shade_bottom.position = Vector2(0, vs.y - 110)
	ui.shade_bottom.size = Vector2(vs.x, 110)
	ui.top.reset_size()
	ui.top.position = Vector2(mg + 4, mg)
	ui.sys.reset_size()
	ui.sys.position = Vector2(vs.x - ui.sys.size.x - mg, mg - 4)
	ui.sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if narrow else TextServer.AUTOWRAP_OFF
	ui.sub.custom_minimum_size.x = vs.x - 2 * mg if narrow else 0.0
	ui.score_box.reset_size()
	ui.score_box.position = Vector2((vs.x - ui.score_box.size.x) / 2, mg - 2 if not narrow else ui.sys.position.y + ui.sys.size.y + 4)
	ui.right.reset_size()
	ui.right.position = Vector2(vs.x - ui.right.size.x - mg, ui.sys.position.y + ui.sys.size.y + 10)
	ui.tipcard.reset_size()
	ui.tipcard.position = Vector2(vs.x - ui.tipcard.size.x - mg, ui.right.position.y + (ui.right.size.y + 8 if ui.mini_panel.visible or ui.log_panel.visible else 0.0))   # справа под ссылками: центр карты свободен
	ui.goal.reset_size()
	ui.goal.position = Vector2(mg, maxf(ui.top.position.y + ui.top.size.y, ui.score_box.position.y + ui.score_box.size.y) + 10)
	ui.goal.visible = not narrow
	ui.voices.reset_size()
	ui.voices.position = Vector2(mg, (ui.goal.position.y + ui.goal.size.y + 8) if not narrow else ui.goal.position.y)
	# низ: герой слева, приказ справа; на узком экране приказ во всю ширину, герой над ним
	ui.portrait.visible = not narrow
	ui.mid_box.vertical = narrow
	ui.mid_box.add_theme_constant_override("separation", 10 if narrow else 12)
	for b in ui.links:                    # на телефоне клавиш нет — рамки с клавишами прячем
		if b.has_meta("key") and not b.has_meta("gain"):
			b.get_meta("key").get_parent().visible = not narrow
		b.custom_minimum_size.x = 0.0 if b != ui.go else b.custom_minimum_size.x
		_link_set(b, b.get_meta("label").text)
	_link_set(ui.rules, "?" if narrow else "Правила")
	_link_set(ui.again, "↻" if narrow else "Заново")
	var hero_w: float = 0.0 if narrow else ui.left.get_combined_minimum_size().x
	var w: float = vs.x - 2 * mg if narrow else minf(580.0, vs.x - hero_w - 3 * mg)
	ui.go.custom_minimum_size = Vector2(w - 28, 34) if narrow else Vector2(136, 32)
	ui.hint.custom_minimum_size.x = w - 28 if narrow else w - ui.go.custom_minimum_size.x - 60
	ui.order.custom_minimum_size.x = ui.hint.custom_minimum_size.x - 40
	ui.mid.reset_size()
	ui.mid.size.x = w
	ui.mid.position = Vector2(vs.x - w - mg, vs.y - ui.mid.size.y - mg)
	ui.left.reset_size()
	ui.left.position = Vector2(mg, ui.mid.position.y - ui.left.size.y - 8) if narrow else Vector2(mg, vs.y - ui.left.size.y - mg)
	ui.tray.reset_size()
	ui.tray.position = Vector2(mg, ui.left.position.y - ui.tray.size.y - 8)
	ui.choices.reset_size()
	ui.choices.size.x = w
	ui.choices.position = Vector2(ui.mid.position.x, ui.mid.position.y - ui.choices.size.y - 8 - (ui.left.size.y + 8 if narrow else 0.0))
	var top_h: float = ui.score_box.position.y + ui.score_box.size.y
	var bottom: float = minf(ui.mid.position.y, ui.left.position.y)
	safe = Rect2(0, top_h, vs.x, bottom - top_h + (40.0 if not narrow else 0.0))
	toast.reset_size()
	toast.position = Vector2((vs.x - toast.size.x) / 2, top_h + 10)
	banner.position = Vector2(0, top_h + 56)
	banner.size = Vector2(vs.x, 40)


func _fit_modal() -> void:
	var w := minf(side - 40, 640.0)
	modal_text.custom_minimum_size.x = w - 48
	modal_scroll.custom_minimum_size = Vector2(w - 44, minf(side - 130, modal_text.get_content_height() + 4))
	modal.reset_size()
	modal.size.x = w
	var vs := get_viewport_rect().size
	modal.position = Vector2((vs.x - w) / 2, maxf(16, (vs.y - modal.size.y) / 2))


## Кнопка-ссылка HUD: иконка, подпись гротеском и клавиша в рамке. Подпись и цвет меняет _link_set.
func _link(parent: Control, text: String, key: String, cb: Callable, tip := "", icon: Texture2D = null) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(cb)
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", _box(Color(COL.paper, 0.07), Color(0, 0, 0, 0), 0))
	var sel := _box(Color(COL.ochre, 0.16), Color(COL.ochre, 0.7), 0)
	sel.set_border_width_all(0)
	sel.border_width_bottom = 2
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("hover_pressed", sel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if icon:
		var ic := TextureRect.new()
		ic.texture = icon
		ic.custom_minimum_size = Vector2(16, 16)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(ic)
	var l := Label.new()
	l.add_theme_font_override("font", font_ui)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", COL.paper)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	if key != "":
		var kc := PanelContainer.new()
		var ks := _box(Color(0, 0, 0, 0), Color(COL.paper, 0.45), 0)
		ks.set_corner_radius_all(3)
		ks.content_margin_left = 4
		ks.content_margin_right = 4
		ks.content_margin_top = 0
		ks.content_margin_bottom = 0
		kc.add_theme_stylebox_override("panel", ks)
		kc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		kc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var kl := Label.new()
		kl.text = key
		kl.add_theme_font_override("font", font_ui)
		kl.add_theme_font_size_override("font_size", 10)
		kl.add_theme_color_override("font_color", Color(COL.paper, 0.75))
		kc.add_child(kl)
		h.add_child(kc)
	b.set_meta("label", l)
	b.set_meta("box", h)
	ui.get_or_add("links", []).append(b)
	if key != "":
		b.set_meta("key", h.get_child(h.get_child_count() - 1).get_child(0))
	parent.add_child(b)
	_link_set(b, text)
	return b


func _link_set(b: Button, text: String, col := Color(-1, 0, 0)) -> void:
	var l: Label = b.get_meta("label")
	l.text = text
	if col.r >= 0:
		l.add_theme_color_override("font_color", col)
	var h: HBoxContainer = b.get_meta("box")
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x if b.has_meta("wide") else 0.0, h.get_combined_minimum_size().x + 16)
	b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, 30)


func _button(parent: Control, text: String, cb: Callable, tooltip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ---------- партия ----------

static func pick_human(r: RandomNumberGenerator, forced := "") -> String:
	return forced if IDS.has(forced) else IDS[r.randi() % IDS.size()]


## Партия на карте игры — одна сборка для игры, баланса и проверок.
static func build_match(seed_value: int, time := "dusk", mode := "team", weather := "", flags := {}, hiders := 3) -> Match:
	if MAPS.is_empty() and FileAccess.file_exists("res://assets/maps/layouts.json"):
		MAPS = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/layouts.json"))
	if not MAPS.is_empty():
		map_no = absi(seed_value) % MAPS.size()
		MAP = MAPS[map_no]
	var g := Grid.new(N, N)
	for y in N:
		for x in N:
			g.set_cell(Vector2i(x, y), CELL_OF.get(MAP[y][x], Grid.Cell.OPEN))
	var mm := Match.new(g, seed_value, time, mode, weather)
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var seeker_kits: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.SEEKER)
	var hider_kits: Array = Content.ROLES.keys().filter(func(k): return Content.ROLES[k].side == Content.HIDER)
	for i in hider_kits.size():                 # перемешиваем своим rng — партия воспроизводима по зерну
		var j := r.randi() % hider_kits.size()
		var tmp = hider_kits[i]
		hider_kits[i] = hider_kits[j]
		hider_kits[j] = tmp
	var spawn := _spawns(r)
	mm.add_player("S", Match.Role.SEEKER, spawn.S, {role = seeker_kits[r.randi() % seeker_kits.size()], strength = 12, agility = 11, endurance = 12})
	for i in hiders:
		var id: String = IDS[i + 1]
		mm.add_player(id, Match.Role.HIDER, spawn[id], {role = hider_kits[i], agility = 12 + r.randi() % 3})
	var stones: Array = []          # алтарей нет: алтари прятуны собирают сами
	mm.set_tasks(stones)
	mm.place_zone()
	mm.set_kennels(_cells(["d"]))
	var spots: Array = []                       # тайники — в стогах, буреломе и под кронами
	for y in N:
		for x in N:
			if MAP[y][x] == "h":           # свечи — в стогах; чаши и обереги раскладывает матч (у изб, на деревьях)
				spots.append(Vector2i(x, y))
	mm.set_relics(spots)
	var kit := 0
	for h in mm.players.values():         # каждый прятун начинает с одной деталью: чаша или оберег по очереди
		if h.role == Match.Role.HIDER:
			h[Match.ALTAR_PARTS[kit % 2]] = 1
			kit += 1
	var open: Array = _cells([".", ":"]).filter(func(c): return not stones.has(c) and not spawn.values().has(c))
	var near: Array = open.filter(func(c): return Grid.dist(c, spawn.S) >= 3 and Grid.dist(c, spawn.S) <= 5)
	var far: Array = open.filter(func(c): return Grid.dist(c, spawn.S) >= 7)
	mm.set_shop(near[r.randi() % near.size()], Match.Role.SEEKER)
	mm.set_shop(far[r.randi() % far.size()], Match.Role.HIDER)
	mm.set_flags(flags)
	mm.scout()
	mm.cache_views = true          # взгляд пересчитывается только после приказа или встречи
	return mm


## Клетки раскладки с данными символами.
static func _cells(chars: Array) -> Array:
	var out: Array = []
	for y in N:
		for x in N:
			if MAP[y][x] in chars:
				out.append(Vector2i(x, y))
	return out


static func _nearest(cells: Array, to: Vector2) -> Vector2i:
	var best: Vector2i = cells[0]
	for c in cells:
		if Vector2(c).distance_to(to) < Vector2(best).distance_to(to):
			best = c
	return best


## Старты: искатель у середины, прятуны — в трёх случайных углах.
static func _spawns(r: RandomNumberGenerator) -> Dictionary:
	var open := _cells([".", ":"])
	var mid: Array = open.filter(func(c): return Grid.dist(c, Vector2i(8, 7)) <= 2)
	var out := {S = mid[r.randi() % mid.size()] if not mid.is_empty() else _nearest(open, Vector2(8, 7))}
	var corners: Array = [Vector2(0, 0), Vector2(N - 1, 0), Vector2(0, N - 1), Vector2(N - 1, N - 1)]
	corners.remove_at(r.randi() % 4)
	for i in 3:
		out[IDS[i + 1]] = _nearest(open, corners[i])
	return out


func new_match(seed_value: int, forced := "") -> void:
	rng.seed = seed_value
	rng.randi()
	var me := pick_human(rng, forced)
	m = build_match(seed_value, time_of_day, game_mode, "", off_flags)      # трое прятунов: алтарь долго собирать — без союзников не успеть
	_apply_map()
	human = {me: true}
	m.live = {me: true}        # встреча ждёт решения человека
	viewer = me
	soul_seen = 0
	enc_seen = 0
	roll_log = []
	if ui.has("tray"):
		ui.tray.visible = false
	dice_anim = []
	rolls_seen = 0
	course = Vector2i(-1, -1)
	pops = []
	score_seen = ""
	turn_note = ""
	tips_seen = {}
	facing = {}
	last_pos = {}
	disp = {}
	anim = {}
	seen = {}
	peek = false
	crow_t = {}
	zone_disp = -1.0
	flash_seen = 0
	phase_key = ""
	modal_queue.clear()
	var kit: Dictionary = Content.ROLES[m.players[me].role_id]
	log_lines = []
	_feed("Вы — %s «%s»: %s." % ["искатель" if me == "S" else "прятун " + me, kit.name, kit.text], "★", COL.ochre)
	_feed("Ветер дует %s, на локации: %s." % [m.WIND_NAMES[m.wind], m.weather], "≈", COL.cold)
	paint.material.set_shader_parameter("seed", float(seed_value % 1000))
	light.material.set_shader_parameter("seed", float(seed_value % 97))
	if not rules_seen:
		rules_seen = true
		modal_queue.push_front(_intro_text())
		_next_modal()
	_advance()


## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
## Боты отдают приказы, пока очередь не дойдёт до человека (или до конца партии).
func _advance() -> void:
	var guard := 0
	while m.phase != Match.Phase.OVER and guard < 1000:
		guard += 1
		if m.phase == Match.Phase.ENCOUNTER:
			if not human.is_empty() and not m.pending_encounter(viewer).is_empty():
				_ask_encounter()
				break
			if human.is_empty():
				m.live.clear()         # автопрогон: решают по умолчанию
			m._run_encounters()
			if m.phase == Match.Phase.ENCOUNTER:
				break
			continue
		if m.players[viewer].caught and human.has(viewer) and m.phase == Match.Phase.ORDERS and soul_seen < m.turn and m.turn >= stop_turn:
			soul_seen = m.turn       # душа смотрит ход и может подать знак, «Дальше» — следующий
			break
		var pending := _pending()
		if pending.is_empty():
			break
		var id: String = pending[0]
		for q in m.players.values():          # души ботов наводят морок
			if q.caught and q.role == Match.Role.HIDER and not human.get(q.id, false):
				Bots.soul(m, q.id)
		if human.get(id, false) and m.turn >= stop_turn:
			_reset_input()
			_digest()
			break
		var before := m.events.size()
		var o := Bots.hider_order(m, id, rng) if m.players[id].role == Match.Role.HIDER else Bots.seeker_order(m, id, rng)
		if m.submit(id, o) != "":
			m.submit(id, {})     # бот ошибся — стоит на месте
		_collect(before)
	_explain_encounters()
	if m.phase == Match.Phase.OVER and human.has(viewer):
		var who := "Победили искатели" if m.winner == Match.Role.SEEKER else "Победили прятуны"
		var mine: bool = m.winner == m.players[viewer].role and (m.winner_id == "" or m.winner_id == viewer)
		modal_queue.append("[center][font_size=40][color=#%s]%s[/color][/font_size]\n[font_size=18]%s[/font_size]\n[color=#9a9078]%s · счёт %d : %d · ходов %d[/color][/center]\n\n[b]Ваш вклад:[/b] %s\n\n[color=#9a9078]Новая партия — R.[/color]" % [
			"f3d26a" if mine else "e0603a", "ПОБЕДА" if mine else "ПОРАЖЕНИЕ", who + (" — лучший %s" % m.winner_id if m.winner_id != "" else ""), m.win_reason,
			m.score[Match.Role.SEEKER], m.score[Match.Role.HIDER], m.turn, _contribution()])
		_flash_end(mine)
		_feed("Конец партии: %s — %s." % [who.to_lower(), m.win_reason], "★", COL.ochre)
		_next_modal()
	_redraw()


## Что сделали именно вы — по событиям партии.
func _contribution() -> String:
	var ev: Array = m.events
	var parts: Array = []
	var n := func(pred: Callable) -> int: return ev.filter(pred).size()
	if m.players[viewer].role == Match.Role.SEEKER:
		parts.append("поймали %d" % n.call(func(e): return e.begins_with("встреча %s " % viewer) and e.contains("→ caught")))
		parts.append("потушили огней %d" % n.call(func(e): return e == "%s потушил алтарь" % viewer))
	else:
		parts.append("нашли свечей %d" % n.call(func(e): return e == "%s нашёл свечу" % viewer))
		parts.append("зажгли огней %d" % n.call(func(e): return e.begins_with("%s зажёг алтарь" % viewer)))
		parts.append("выручили %d" % n.call(func(e): return e.begins_with("%s выручил" % viewer)))
		parts.append("ушли от искателя %d" % n.call(func(e): return e.begins_with("встреча ") and e.contains(" %s → escaped" % viewer)))
	parts.append("бросков %d" % m.rolls.filter(func(r): return r.id == viewer and r.tier != "sure").size())
	return ", ".join(parts) + "."


## Конец партии: вспышка цвета исхода на весь экран — видно сразу, кто победил.
func _flash_end(win: bool) -> void:
	flash_rect.color = Color("#f3d26a", 0.0) if win else Color("#e0603a", 0.0)
	var tw := create_tween()
	tw.tween_property(flash_rect, "color:a", 0.35, 0.25)
	tw.tween_property(flash_rect, "color:a", 0.0, 1.4)


func _pending() -> Array:
	if m.phase != Match.Phase.ORDERS:
		return []
	var ids: Array = m.players.values().filter(func(p): return not p.caught and not m.orders.has(p.id)).map(func(p): return p.id)
	ids.sort_custom(func(a, b): return not human.get(a, false) and human.get(b, false))   # боты — первыми, человек — последним
	return ids


func _collect(before: int) -> void:
	var t0 := Time.get_ticks_msec() / 1000.0
	for r in m.rolls.slice(rolls_seen):           # броски своей стороны — кубиком на карте и строкой в журнале
		if m.players.has(r.id) and m.players[r.id].role == m.players[viewer].role:
			dice_anim.append({r = r, t0 = t0 + 0.9 * dice_anim.size()})
			var md: Dictionary = Match.mode_info(r.act, r.mode)
			var head: String = "%s «%s»" % [ROLL_NAME[r.act], md.name]
			var num: String = "" if r.tier == "sure" else " %d%+d = %d против %d." % [r.die, r.bonus, r.total, r.dc]
			_log_roll(head, "" if r.tier == "sure" else "d20 %d %+d = %d · нужно %d" % [r.die, r.bonus, r.total, r.dc], r.tier, ROLL_OUTCOME[r.act][r.tier], r.id)
			_feed("%s:%s %s — %s." % [head, num, TIER[r.tier][0], ROLL_OUTCOME[r.act][r.tier]], "⚄", Color(TIER[r.tier][1]))
	if m.rolls.size() > rolls_seen:
		_tip_once("dice")
	rolls_seen = m.rolls.size()
	if note_turn != m.turn:
		note_turn = m.turn
		turn_note = ""
	var notes: Array = []
	for e in m.events.slice(before):
		var hf := _humanize(e)
		if not hf.is_empty() and hf.col in [COL.rust, COL.ochre] and notes.size() < 2 and not notes.has(hf.text):
			notes.append(hf.text)
	var me_now: Dictionary = m.players[viewer]
	if m.zone_active() and not me_now.caught and not m.in_zone(me_now.pos, m.turn + 1):
		notes.append("ваша клетка на следующем ходу окажется в тумане")
	if not notes.is_empty():
		turn_note = " ".join(notes) if turn_note == "" else turn_note + " " + " ".join(notes)
	for e in m.events.slice(before):
		var f := _humanize(e)
		_pop_for(e, t0)
		var mine_side: bool = m.players[viewer].role == Match.Role.SEEKER
		if e.ends_with("попал в силок"):
			_tip_once("snare_s" if mine_side else "spirit")
		elif e.begins_with("встреча") and e.contains("→ caught"):
			_tip_once("cage_s" if mine_side else "cage")
		elif e.contains("зажёг алтарь"):
			_tip_once("fire_s" if mine_side else "fire_h")
		elif e.contains("теряет дух") or e.begins_with("туман вытянул"):
			_tip_once("spirit")
		if not f.is_empty():
			_feed(f.text, f.icon, f.col)
			if f.icon == "▲" or f.col == COL.rust:
				_toast(f.text)


## Срок огня — из того же события, что и правило (с перекличкой короче): один источник для итога, карты и подсказки.
func _burn_of(e: String) -> int:
	var n := e.get_slice("— ", 1).to_int()
	return n if n > 0 else Match.HOLD


## Последствие своего хода — крупно над героем: что нашёл, что вышло и что делать дальше.
func _pop_for(e: String, t0: float) -> void:
	var me: Dictionary = m.players[viewer]
	var mine := e.begins_with(viewer + " ")
	var pop := {}
	if mine and e.contains(" нашёл "):
		var what := e.get_slice(" нашёл ", 1)
		pop = {text = {"свечу": "Свеча найдена!", "чашу": "Чаша найдена!"}.get(what, "Оберег найден!"), sub = "Свеча — зажечь собранный алтарь (E)" if what == "свечу" else "Заложите в алтарь на святой земле — бледные мазки (E)", col = COL.ochre}
	elif mine and e.contains("заложил"):
		pop = {text = "Алтарь собран!" if e.contains("собран") else "Деталь заложена", sub = "Теперь свеча из стога — и зажечь (E)" if e.contains("собран") else "Не хватает детали — принесите её", col = COL.ochre}
	elif mine and (e.contains("не встала") or e.contains("светит — заложить")):
		pop = {text = "Не вышло", sub = "Попробуйте ещё раз — или подальше от фонаря", col = COL.rust}
	elif mine and e.contains("искал тайник — пусто"):
		pop = {text = "Пусто", sub = "Тайник отмечен ✕. Следуйте «Чутью» — тёплые мазки", col = COL.muted}
	elif mine and e.contains("зажёг алтарь"):
		pop = {text = "Огонь зажжён · круг шире", sub = "Горит %d хода — уводите искателя, догорит: +%d" % [_burn_of(e), Match.PTS.holy], col = Color("#f3a040")}
	elif e == "алтарь освящён" and me.role == Match.Role.HIDER:
		pop = {text = "+%d · алтарь освящён" % Match.PTS.holy, sub = "", col = COL.ochre}
	elif e.begins_with(viewer + " потушил"):
		pop = {text = "+%d · огонь потушен" % Match.PTS.douse, sub = "", col = COL.paper}
	elif e.begins_with("встреча " + viewer) and e.contains("→ caught"):
		pop = {text = "+%d · поймали!" % Match.PTS.catch, sub = "Пленник в клети у вашего старта", col = COL.paper}
	elif e.begins_with("обыск: пусто") and me.role == Match.Role.SEEKER:
		pop = {text = "Пусто", sub = "Стог отмечен — ищите по уликам", col = COL.muted}
	if not pop.is_empty():
		pop.pos = me.pos
		pop.t0 = t0
		pops.append(pop)


## Свеча хода: воск тает вместе со временем на приказ, пламя дрожит; под конец — красное и чаще.
func _draw_clock() -> void:
	var c: Control = ui.tbar
	var total: float = PHASE_TIME.get(m.phase, 20.0)
	var k := clampf(phase_left / total, 0.0, 1.0)
	var hurry := phase_left < 6.0
	var ms := Time.get_ticks_msec() / 1000.0
	var y := 18.0
	var full := 120.0
	var w := full * k
	c.draw_rect(Rect2(0, y - 3, full, 6), Color(1, 1, 1, 0.08))                       # подсвечник: след догоревшего
	c.draw_rect(Rect2(0, y - 3, w, 6), Color("#e9dcb8") if not hurry else Color("#e8b8a0"))   # воск
	c.draw_rect(Rect2(0, y - 3, w, 2), Color(1, 1, 1, 0.25))
	var tip := Vector2(w, y - 3)
	c.draw_line(tip, tip + Vector2(0, -3), Color(0.15, 0.12, 0.1), 1.5)                 # фитиль
	var fl := 1.0 + 0.18 * sin(ms * (17.0 if hurry else 9.0)) + 0.08 * sin(ms * 23.0)
	var fc := Color("#ff6a3a") if hurry else Color("#f3b24a")
	c.draw_circle(tip + Vector2(0, -7 * fl), 7.0 * fl, Color(fc, 0.18))
	c.draw_colored_polygon(PackedVector2Array([tip + Vector2(-3, -3), tip + Vector2(0, -12 * fl), tip + Vector2(3, -3)]), fc)
	c.draw_circle(tip + Vector2(0, -4), 2.2, Color("#fff2c0"))
	c.draw_string(font_ui, Vector2(full + 10, y + 4), "%d с" % ceili(phase_left), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, fc if hurry else COL.paper)
	c.tooltip_text = "Время на приказ: свеча догорит — ход уйдёт по текущему плану."


func _tip_once(key: String) -> void:
	if tips_seen.has(key) or not TIPS.has(key):
		return
	tips_seen[key] = true
	var body: String = TIPS[key][1]
	if "%d" in body:
		body = body % {"fog": [Match.ZONE_START], "cage": [], "cage_s": [], "fire_s": [Match.PTS.holy, Match.PTS.douse], "fire_h": [Match.PTS.holy]}[key]
	tip_queue.append("[b][color=#f3d26a]%s[/color][/b]\n%s\n[color=#7a7058][font_size=10]клик — закрыть[/font_size][/color]" % [TIPS[key][0], body])
	_show_tip()


func _show_tip() -> void:
	if ui.tipcard.visible or tip_queue.is_empty() or modal.visible:
		return
	ui.tip_text.text = tip_queue.pop_front()
	ui.tipcard.visible = true
	ui.tipcard.modulate.a = 0.0
	_place_hud()
	create_tween().tween_property(ui.tipcard, "modulate:a", 1.0, 0.25)


func _close_tip() -> void:
	ui.tipcard.visible = false
	_show_tip()


func _toast(text: String) -> void:
	(toast.get_child(0) as Label).text = "▲  " + text
	_place_hud()
	var tw := create_tween()
	tw.tween_property(toast, "modulate:a", 1.0, 0.2)
	tw.tween_interval(3.0)
	tw.tween_property(toast, "modulate:a", 0.0, 0.6)


func _feed(text: String, icon: String, col: Color) -> void:
	log_lines.append({turn = m.turn, icon = icon, text = text, col = col})
	if log_lines.size() > 60:
		log_lines = log_lines.slice(-60)


## Сводка улик к ходу человека — из view_for(), то есть только то, что он вправе знать.
func _digest() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	if v.zone.radius >= 50 and v.zone.shrink_in > 0 and v.zone.shrink_in <= Match.ZONE_WARN or v.zone.radius < 50:
		_tip_once("fog")
	if me.role == Match.Role.HIDER and m.turn >= 3 and me.items.get("snare", 0) > 0:
		_tip_once("snare_h")
	if v.alarms.size() > 0:
		_feed("Тревога: %d отметк%s на карте — там только что был прятун." % [v.alarms.size(), "а" if v.alarms.size() == 1 else "и"], "▲", COL.rust)
	if v.noises.size() > 0:
		_feed("Слышен шум обряда %s." % Match.DIRS[Match.direction(me.pos, v.noises[0])], "◆", COL.paper)
	if v.crows.size() > 0:
		_feed("Вороны взлетели — кто-то под кроной (отмечено).", "✕", COL.muted)
	if v.signals.size() > 0:
		_feed("Душа подаёт знак (отмечено).", "●", COL.soul)


## Событие ядра → строка ленты с учётом того, что игрок вправе знать. {} — не показывать.
func _humanize(e: String) -> Dictionary:
	var seeker: bool = m.players[viewer].role == Match.Role.SEEKER
	var mine := e.begins_with(viewer + " ")
	if e.begins_with("встреча") or e.begins_with("конец партии"):
		return {}                        # встречи — отдельным окном, конец — итогом
	if (e.contains("взял перк") or e.contains(" купил ")) and not mine:
		return {}                        # чужие перки и покупки не видны
	if e.contains("зажёг алтарь"):
		var left := _burn_of(e)
		return {text = "Загорелся алтарь! %d хода до освящения — потушите его (E)." % left if seeker else e.get_slice(" ", 0) + " зажёг алтарь: держитесь %d хода, пока не освятится." % left, icon = "▲", col = COL.ochre}
	if e.contains("потушил алтарь"):
		return {text = ("Вы потушили алтарь." if mine else "Искатель потушил алтарь — %d хода его нельзя зажечь." % Match.SEAL), icon = "✕", col = COL.cold if seeker else COL.rust}
	if e == "алтарь освящён":
		return {text = "Алтарь освящён — его уже не потушить. %s" % ("Ваш фонарь тускнеет." if seeker else "Фонарь искателя тускнеет."), icon = "✦", col = COL.rust if seeker else COL.ochre}
	if e.contains("искал тайник — пусто"):
		return {} if seeker else ({text = "Тайник пуст — отмечен ✕.", icon = "✕", col = COL.muted} if e.begins_with(viewer + " ") else {})
	if e.contains(" нашёл "):
		return {} if seeker else {text = ("Вы нашли " if mine else e.get_slice(" ", 0) + " нашёл ") + e.get_slice(" нашёл ", 1) + ".", icon = "◆", col = COL.ochre}
	if e.contains("заложил"):
		return {text = "Прятуны собирают алтарь — тревога выдаст где.", icon = "◆", col = COL.rust} if seeker else {text = e + ".", icon = "◆", col = COL.ochre}
	if e.contains("разорил алтарь"):
		return {text = "Алтарь разорён: +%d." % Match.PTS.scatter, icon = "✕", col = COL.ochre} if seeker else {text = "Искатель разорил алтарь — детали пропали.", icon = "✕", col = COL.rust}
	if e.contains("растоптал"):
		return {text = e + ".", icon = "✕", col = COL.ochre if seeker else COL.rust}
	if e.contains("вырвался"):
		return {text = e + ".", icon = "!", col = COL.ochre if seeker else COL.rust}
	if e.contains("навёл морок"):
		return {} if seeker else {text = ("Ваш морок: искатель услышит шум там, куда вы указали." if mine else "Душа %s навела морок — искатель слышит ложный шум." % e.get_slice(" ", 0)), icon = "◎", col = COL.soul}
	if e.contains("последний, туман выдаёт"):
		return {text = "Последний прятун в тумане — он выдан и выдохся, ловите!" if seeker else "%s в тумане — последний: туман не заберёт, но выдаёт и выматывает." % e.get_slice(" ", 0), icon = "!", col = COL.rust}
	if e.contains("передал") or e.contains("подобрал"):
		return {} if seeker else {text = e + ".", icon = "◆", col = COL.paper}
	if e.contains("искал тайник"):
		return {text = "Тайник пуст — клетка отмечена.", icon = "·", col = COL.muted} if mine else {}
	if e.contains("начал обряд"):
		var prog := e.get_slice("(", 1).trim_suffix(")").replace(" из ", "/")
		return {text = "Начат обряд у алтаря (%s) — его видно сквозь туман. Скорее туда!" % prog, icon = "◆", col = COL.ochre} if seeker else {text = e.get_slice(" ", 0) + " ведёт обряд у алтаря (%s)." % prog, icon = "◆", col = COL.paper}
	if e.contains("завершил обряд"):
		var n := e.get_slice("(", 1).trim_suffix(")")
		return {text = ("Прятуны завершили обряд: алтарей %s." if seeker else e.get_slice(" ", 0) + " завершил обряд: алтарей %s.") % n.replace(" из ", "/"), icon = "◆", col = COL.ochre}
	if e.begins_with("капкан"):
		return {text = "Сработал капкан — на карте тревога." if seeker else "Кто-то из наших задел капкан — искатель знает место.", icon = "▲", col = COL.rust}
	if e.contains("попал в силок"):
		return {text = "Вы попали в силок: ход не двигаетесь и уязвимы." if seeker else "Искатель попал в силок — можно напасть!", icon = "✕", col = COL.ochre}
	if e.contains("теряет дух"):
		return {text = "Искатель теряет дух: осталось %s." % e.get_slice("(", 1).trim_suffix(")"), icon = "✦", col = COL.rust}
	if e.begins_with("обыск:"):
		if not seeker:
			return {text = "Искатель нашёл в стогу " + e.get_slice(" ", 1) + "!", icon = "⌕", col = COL.rust} if e.ends_with("найден") else {}
		return {text = {"пусто": "Обыск: пусто — клетка отмечена.", "пусто — стог разворошён": "Обыск: пусто — стог разворошён, прятаться в нём больше нельзя.", "найден силок": "Обыск: найден и снят силок."}.get(e.substr(7), "Обыск: в стогу кто-то есть!"), icon = "⌕", col = COL.paper}
	if e.contains("вышел из укрытия") or e.contains("хотел напасть"):
		return {} if seeker or not mine else {text = "Вы вышли из стога." if e.contains("укрытия") else "Напасть не на кого: искатель не уязвим.", icon = "·", col = COL.muted}
	if e.contains(" выдал "):
		return {text = "Предательство: искатель узнал место одного из прятунов.", icon = "▲", col = COL.rust}
	if e.begins_with("бросок "):
		return {}
	if e.ends_with("не смог открыть клеть"):
		return {text = "Кто-то пытался вскрыть клеть — у вашего старта!", icon = "▲", col = COL.rust} if seeker else {}
	if e.contains(" не сбил огонь"):
		return {}
	if e.contains(" выручил "):
		return {text = e[0].to_upper() + e.substr(1) + (" — пойманный снова в игре." if seeker else " — товарищ снова с вами!"), icon = "▲", col = COL.cold if not seeker else COL.rust}
	if e.ends_with("дрожит от холода"):
		var mine_cold: bool = e.begins_with(viewer)
		return {} if not (seeker or mine_cold) else {text = "Вы окоченели: идёте медленнее, дрожь слышно. Согрейтесь у огня или в стогу." if mine_cold else "Кто-то стучит зубами от холода — искатель слышит дрожь.", icon = "❄", col = COL.cold}
	if e.begins_with("погода сменилась"):
		return {text = "Погода сменилась: %s." % WEATHER_TEXT.get(e.get_slice(": ", 1), e.get_slice(": ", 1)), icon = "≈", col = COL.rust}
	if e.begins_with("стемнело"):
		return {text = "Стемнело: фонарь светит ближе, следы видно хуже — прятунам легче, искателю — по уликам.", icon = "☾", col = COL.rust}
	if e.contains("алтарь не принимает огонь"):
		return {text = "Алтарь не принял огонь: одновременно горят не больше %d. Ждите, пока один догорит или погаснет." % Match.MAX_FIRES, icon = "◇", col = COL.rust}
	if e.contains(" сломлен "):
		return {text = ("Вы сломлены: %d хода приходите в себя у клети. Прятуны +%d." if seeker else "Искатель сломлен и отступил к клети на %d хода (+%d) — время зажигать!") % [Match.BROKEN, Match.PTS.broken], icon = "✦", col = COL.rust}
	if e.contains(" ранен "):
		return {text = ("Вы ранены: %d хода кровь оставляет след везде." % Match.WOUND) if e.begins_with(viewer) else ("Прятун ранен — ищите кровавый след." if seeker else e[0].to_upper() + e.substr(1) + "."), icon = "✚", col = COL.rust}
	if e == "туман поднялся":
		return {text = "Поднялся туман: круг сжимается по клетке за ход. Кто за кругом — выдаёт себя и гаснет.", icon = "◎", col = COL.rust}
	if e.begins_with("туман сходится"):           # каждый ход — тихо, без тревоги: круг виден на карте
		var me_out: bool = m.zone_active() and not m.in_zone(m.players[viewer].pos) and not m.players[viewer].caught
		return {text = "Вы за кругом тумана — в круг!", icon = "◎", col = COL.rust} if me_out else {}
	if e.begins_with("туман забрал"):
		return {text = "Туман забрал %s — он в клети, выручайте." % e.get_slice(" ", 2), icon = "◎", col = COL.rust}
	if e.begins_with("туман вытянул дух"):
		return {text = "Туман вытянул у вас дух — вернитесь в круг!" if seeker else "Туман вытянул дух у искателя (+%d вам)." % Match.PTS.spirit, icon = "◎", col = COL.rust}
	if e.ends_with("в тумане за кругом") and m.players.has(e.get_slice(" ", 0)) and m.players[e.get_slice(" ", 0)].role == Match.Role.SEEKER:
		return {text = "Вы в тумане за кругом: ещё ход — и он вытянет дух." , icon = "◎", col = COL.rust} if seeker else {}
	if e.ends_with("в тумане за кругом"):
		return {text = e.get_slice(" ", 0) + " в тумане за кругом: виден и слабеет.", icon = "◎", col = COL.rust}
	if e.begins_with("раунд"):     # раунд — только перки; про туман говорит его собственное событие
		return {}
	if e.begins_with("ветер"):
		return {text = "В" + e.substr(1) + ".", icon = "≈", col = COL.cold}
	return {text = e[0].to_upper() + e.substr(1) + ".", icon = "·", col = COL.paper}


func _log_roll(head: String, num: String, tier: String, out: String, who: String) -> void:
	roll_log.push_front({head = head, num = num, tier = tier, out = out, who = who, turn = m.turn})
	roll_log = roll_log.slice(0, 8)
	_tray_text()


## Лоток: сверху ваши проверки (ярко), ниже — союзников (с именем, приглушённо): видно, кто что сделал и что вышло.
func _tray_text() -> void:
	if not ui.has("tray_text"):
		return
	var mine: Array = roll_log.filter(func(r): return r.who == viewer).slice(0, 2)
	var ally: Array = roll_log.filter(func(r): return r.who != viewer).slice(0, 2)
	ui.tray.visible = not roll_log.is_empty()
	var t := ""
	for part in [[mine, "ВАШИ БРОСКИ", 1.0], [ally, "СОЮЗНИКИ", 0.62]]:
		if part[0].is_empty():
			continue
		if t != "":
			t += "\n"
		t += "[color=#%s]%s[/color]" % [Color(COL.ochre if part[2] == 1.0 else COL.muted, 0.9).to_html(), part[1]]
		for idx in part[0].size():
			var r: Dictionary = part[0][idx]
			var a: float = part[2] * (1.0 if idx == 0 else 0.7)
			var old := "" if r.turn >= m.turn - 1 else " [color=#%s](ход %d)[/color]" % [Color(COL.muted, a).to_html(), r.turn]
			t += "\n[color=#%s]%s%s[/color] — [color=#%s][b]%s[/b][/color]%s" % [Color(COL.paper, a).to_html(), ("" if r.who == viewer else r.who + ": "), r.head, Color(TIER[r.tier][1], a).to_html(), TIER[r.tier][0], old]
			if r.num != "":
				t += "\n[color=#%s]   %s[/color]" % [Color(COL.muted, a).to_html(), r.num]
			t += "\n[color=#%s]   → %s[/color]" % [Color(COL.paper, 0.85 * a).to_html(), r.out]
	ui.tray_text.text = t


func _explain_encounters() -> void:
	const RES := {torn = "прятун вырвался, выронив деталь", caught = "прятун пойман", stunned = "искатель оглушён", escaped = "прятун ушёл"}
	while enc_seen < m.encounters.size():
		var e: Dictionary = m.encounters[enc_seen]
		enc_seen += 1
		var mine: bool = viewer == e.seeker or viewer == e.hider
		if human.has(viewer):
			_feed("Встреча %s и %s: %s." % [e.seeker, e.hider, RES[e.r.result]], "⚔", COL.rust if e.r.result == "caught" else COL.ochre)
		var my_side: bool = mine or m.players[viewer].role == m.players[e.hider].role
		if my_side:
			var hider_side: bool = m.players[viewer].role == Match.Role.HIDER
			var good: bool = (not e.r.result in ["caught", "torn"]) == hider_side
			var nums := "" if e.r.roll.is_empty() else ("d20 + %s: прятун %d, искатель %d" % ["ловкость" if e.r.kind == "flee" else "сила", e.r.roll[0], e.r.roll[1]])
			_log_roll("Встреча %s · %s" % [e.hider, "погоня" if e.r.kind == "flee" else ("драка" if e.r.kind == "fight" else "приманка")], nums, "success" if good else "fail", RES[e.r.result], e.hider)
		if mine and human.has(viewer):
			modal_queue.append(_encounter_text(e))
	_next_modal()


const CHOICE_NAMES := {grab = "схватить", cutoff = "отрезать путь", blind = "ослепить фонарём", flee = "бежать", fight = "драться", decoy = "бросить приманку"}


func _encounter_text(e: Dictionary) -> String:
	var r: Dictionary = e.r
	var me_seeker: bool = viewer == e.seeker
	var t := "[font_size=22]Встреча: %s и %s[/font_size]\n" % [e.seeker, e.hider]
	if e.by_hider:
		t += "[color=#d9a64a]Прятун напал сам%s.[/color]\n" % (" из стога" if e.from_hide else "")
	t += "Искатель выбрал [b]«%s»[/b], прятун — [b]«%s»[/b].\n\n" % [CHOICE_NAMES[r.s_choice], CHOICE_NAMES[r.h_choice]]
	if r.roll.is_empty():
		t += "Приманка увела искателя — броска не было.\n"
	else:
		var stat := "ловкость" if r.kind == "flee" else "сила"
		t += "[b]%s[/b]: d20 + %s — прятун [b]%d[/b], искатель [b]%d[/b].\n" % ["Погоня" if r.kind == "flee" else "Драка", stat, r.roll[0], r.roll[1]]
		var why: Array = []
		if e.tracked:
			why.append("искатель шёл по свежему следу — [color=#d9a64a]преимущество[/color] ему")
		if e.ambushed:
			why.append("прятун застигнут врасплох — [color=#b2553f]помеха[/color] ему")
		if e.by_hider:
			why.append("нападение — преимущество прятуну, помеха искателю в драке")
		if e.get("tired", false):
			why.append("у прятуна нет сил бежать — помеха")
		if r.h_choice == "decoy" and r.s_choice == "cutoff":
			why.append("путь отрезан — приманка не сработала, пришлось бежать")
		elif r.s_choice == "cutoff":
			why.append("отрезанный путь мешает бегу, но в драке мешает самому искателю")
		elif r.s_choice == "blind":
			why.append("фонарь слепит в драке, но в погоне помогает прятуну")
		if not why.is_empty():
			t += "[color=#9a9078]" + "; ".join(why) + ".[/color]\n"
	t += "\n[font_size=18]"
	match r.result:
		"caught":
			t += "Прятун пойман и становится душой." + (" Ваша сила +1, +3 монеты." if me_seeker else " Вы — душа: видите искателя и подаёте знаки своим.")
		"torn":
			t += "Прятун вырвался, выронив деталь, и ранен: следующая поимка, пока ранен, — клеть."
		"stunned":
			t += "Искатель оглушён на 2 хода: скорость вдвое ниже."
			if r.vulnerable:
				t += " [color=#b2553f]Он был уязвим — теряет 1 дух.[/color]"
		"escaped":
			t += "Прятун ушёл на 2 клетки."
	return t + "[/font_size]"


## Встреча ждёт решения: окно с тремя тайными выборами.
func _ask_encounter() -> void:
	var e := m.pending_encounter(viewer)
	var me: Dictionary = m.players[viewer]
	var seeker: bool = me.role == Match.Role.SEEKER
	var foe: String = e.hider if seeker else e.seeker
	var t := "[font_size=22]Встреча с %s[/font_size]\n" % ("прятуном " + foe if seeker else "искателем")
	if e.by_hider:
		t += "[color=#d9a64a]%s[/color]\n" % ("На вас напали!" if seeker else "Вы напали на искателя.")
	elif e.ambushed and not seeker:
		t += "[color=#b2553f]Вас застигли врасплох — бросок с помехой.[/color]\n"
	t += "Выберите тайно — соперник выбирает одновременно.\n\n"
	if seeker:
		t += "[b]Схватить[/b] — честная проверка без поправок.\n[b]Отрезать путь[/b] — против бега: помеха прятуну, приманка не сработает; против драки: помеха вам.\n[b]Ослепить фонарём[/b] — против драки: помеха прятуну; против бега: преимущество ему."
	else:
		t += "[b]Бежать[/b] — d20 + ловкость; выиграл — уходишь на 2 клетки, проиграл — пойман. Стоит %d выносливости (у вас %d)%s.\n" % [Match.FLEE_COST, me.stamina, ", без сил — с помехой" if me.stamina < Match.FLEE_COST else ""]
		t += "[b]Драться[/b] — d20 + сила; выиграл — искатель оглушён на 2 хода%s, проиграл — пойман.\n" % (" и [color=#b2553f]теряет дух[/color]" if Match.new(m.grid).vulnerable(m.players[e.seeker]) or e.from_hide else "")
		t += "[color=#9a9078]%s[/color]\n" % ("Вы ранены — проигрыш значит клеть." if m.players[viewer].wound > 0 else "Проигрыш без раны — вырветесь, но выроните деталь и будете ранены.")
		t += "[b]Приманка[/b] (×%d) — уходишь без броска, если искатель не отрезал путь." % me.items.decoy
	modal_queue.push_front(t)
	modal.visible = false
	_next_modal()
	for ch in modal_choices.get_children():
		ch.queue_free()
	var opts: Array = Match.SEEKER_CHOICES if seeker else Match.HIDER_CHOICES
	for i in opts.size():
		var c: String = opts[i]
		var b := _button(modal_choices, "%d · %s" % [i + 1, CHOICE_NAMES[c].left(1).to_upper() + CHOICE_NAMES[c].substr(1)], func(): _choose(c), "")
		b.disabled = c == "decoy" and me.items.decoy <= 0
	modal_ok.visible = false


func _choose(c: String) -> void:
	if m.choose(viewer, c) != "":
		return
	for ch in modal_choices.get_children():
		ch.queue_free()
	modal_ok.visible = true
	modal.visible = false
	var before := m.events.size()
	_collect(before)
	_advance()


const PART_WHERE := {candle = "в стогах", bowl = "у изб", sign = "под деревьями и в буреломе"}


## Что сделает «Алтарь» (E) на этой клетке: заложить что-то, начать новый или зажечь.
func _altar_verb(me: Dictionary, c: Vector2i) -> String:
	var at: Array = m.tasks.filter(func(t): return t.pos == c)
	if not at.is_empty() and Match.complete(at[0]):
		return "зажечь алтарь свечой"
	var put: Array = Match.ALTAR_PARTS.filter(func(k): return me[k] > 0 and (at.is_empty() or not at[0][k])).map(func(k): return Match.PART_ACC[k])
	return ("заложить " if not at.is_empty() else "начать алтарь: заложить ") + " и ".join(put)


## Следующий шаг прятуна одной фразой: что есть, чего не хватает, где искать.
func _next_step(me: Dictionary, v: Dictionary) -> String:
	var have: Array = ["bowl", "sign", "candle"].filter(func(k): return me[Match.FIELD[k]] > 0).map(func(k): return Match.PART_NAME[k])
	var head := ("У вас " + " и ".join(have) + ". ") if not have.is_empty() else "В руках пусто. "
	var ready: Array = v.tasks.filter(func(t): return not t.done and not t.holy and t.bowl and t.sign)
	if me.relic > 0 and not ready.is_empty():
		return head + "Собранный алтарь есть — встаньте на него и «Алтарь» (E): зажечь свечой."
	var open_altar: Array = v.tasks.filter(func(t): return not t.done and not t.holy and not (t.bowl and t.sign))
	if me.bowl + me.sign > 0:
		var need: Array = open_altar.filter(func(t): return not t.bowl and me.bowl > 0 or not t.sign and me.sign > 0)
		if not need.is_empty():
			return head + "Ваш союзник начал алтарь — отнесите деталь туда и «Алтарь» (E)."
		var missing: Array = Match.ALTAR_PARTS.filter(func(k): return me[k] <= 0)
		if missing.is_empty():
			return head + "Встаньте на святую землю (бледные мазки) и «Алтарь» (E): заложить обе."
		return head + "Можно начать алтарь на святой земле (E) — или сперва найти %s %s (G)." % [Match.PART_ACC[missing[0]], PART_WHERE[missing[0]]]
	if not ready.is_empty():
		return head + "Алтарь собран — нужна свеча: ищите %s (G)." % PART_WHERE.candle
	if not open_altar.is_empty():
		var lack: Array = Match.ALTAR_PARTS.filter(func(k): return not open_altar[0][k])
		return head + "Алтарю союзника не хватает: %s — ищите %s (G)." % [Match.PART_NAME[lack[0]], PART_WHERE[lack[0]]]
	return head + "Ищите чашу %s или оберег %s (G)." % [PART_WHERE.bowl, PART_WHERE.sign]


## Вступление: три строки вместо правил. Остальное объясняется по ходу, когда механика впервые встретится.
func _intro_text() -> String:
	var me: Dictionary = m.players[viewer]
	var kit: Dictionary = Content.ROLES[me.role_id]
	var seeker: bool = me.role == Match.Role.SEEKER
	var t := "[font_size=22]%s «%s»[/font_size]\n\n" % ["Вы — искатель" if seeker else "Вы — прятун " + viewer, kit.name]
	t += "[b]Цель — %d очков.[/b] Счёт вверху по центру, под ним — сколько осталось и как добрать.\n\n" % Match.WIN_SCORE
	if seeker:
		t += "[color=#f3d26a]+%d[/color] поймать прятуна — подойти вплотную.\n[color=#f3d26a]+%d[/color] потушить огонь на алтаре — огни видны всем.\n[color=#f3d26a]+%d[/color] разорить недособранный алтарь (E) — тревога «обряд» выдаёт, где прятуны его закладывают; выроненные детали топчете по пути.\n\n" % [Match.PTS.catch, Match.PTS.douse, Match.PTS.scatter]
	else:
		t += "[color=#f3d26a]1.[/color] Собрать алтарь: [color=#d8955a]чаша[/color] у изб + [color=#a8c98a]оберег[/color] под деревьями — на святой земле, «Алтарь» (E): [color=#f3d26a]+%d[/color].\n[color=#f3d26a]2.[/color] Зажечь его [color=#f3d26a]свечой[/color] из стога — догорит, [color=#f3d26a]+%d[/color].\n[color=#f3d26a]3.[/color] Не попасться искателю: он разоряет недособранные алтари.\n\n[color=#e8c878]Сейчас: %s[/color]\n\n" % [Match.PTS.build, Match.PTS.holy, _next_step(me, m.view_for(viewer))]
	t += "[b]Как ходить:[/b] кликните клетку, проверьте строку приказа внизу, Enter. Все ходят одновременно и тайно.\n\n"
	t += "[color=#9a9078]Слева — шаги к победе. Новое (туман, силки, клеть) объясним, когда встретится. Все правила — H.[/color]"
	return t


func _rules_text() -> String:
	var me: Dictionary = m.players[viewer]
	var kit: Dictionary = Content.ROLES[me.role_id]
	var t := ""
	if me.role == Match.Role.SEEKER:
		t = "[font_size=22]Вы — искатель «%s»[/font_size]\n[color=#9a9078]%s[/color]\n\n" % [kit.name, kit.text]
		t += "[b]Цель:[/b] первым набрать %d очков. Вам: поймали прятуна — +%d, потушили огонь — +%d. Прятунам: освятили алтарь — +%d, отняли у вас дух — +%d. Таймера нет: круг тумана поднимается на %d-м ходу во всю карту и сжимается по клетке за ход до двух — следующий край виден пунктиром. За кругом ваш фонарь светит на 2 клетки меньше, второй ход подряд там отнимает дух, а прятун виден вам, теряет силы и на второй ход туман уводит его в клеть (+%d вам). Финальный круг всегда накрывает алтарь — там и решится партия. Поймали всех разом — победа сразу. При равном счёте на финише играют до перевеса. «Совет хода» (V) подскажет, куда идти и почему. Ушедший от вас прятун ранен и оставляет кровавый след; окоченевший дрожит — слышно. Пойманные сидят в клети у вашего старта: стерегите её или гонитесь за остальными. Пустой стог после обыска разворошён — прятаться в нём больше нельзя. Зажжённый алтарь горит %d хода, и его огонь виден всем: успейте дойти и потушить (E). Потушенный %d хода не зажечь. Каждый освящённый алтарь гасит ваш фонарь на клетку, каждый потушенный огонь возвращает свет. [color=#b2553f]Берегите дух:[/color] у вас %d; если прятун победит вас в драке, когда вы в силке, оглушены или он выскочил из стога, — минус 1. Дух 0 — вы сломлены: отступаете к клети на 3 хода, прятунам +2.\n\n" % [Match.WIN_SCORE, Match.PTS.catch, Match.PTS.douse, Match.PTS.holy, Match.PTS.spirit, Match.ZONE_START, Match.PTS.fog, Match.HOLD, Match.SEAL, Match.SPIRIT]
		t += "[b]Кубик.[/b] Обыск и тушение решает d20 + ловкость против сложности; шанс виден на кнопках способа (1, 2). Обыск «аккуратно» тихий, но может не заметить спрятанного; «разворошить» находит наверняка, шумит и рушит стог. Огонь, к которому подошли этим ходом, сбиваете броском; стоя у него с начала хода — затаптываете наверняка. [b]Круг[/b]: горящие и освящённые алтари раздвигают туман к себе (до +%d). Лимита ходов нет: с %d-го хода туман дожимает круг, пока кто-то не победит.\n\n" % [Match.ZONE_GROW, Match.ENDGAME]
		t += "[b]Ход:[/b] все отдают приказы тайно и одновременно, потом ход разыгрывается разом: прятуны не знают, куда пойдёте вы, вы — куда они. Кликните клетку в подсвеченной зоне, затем «Сделать ход». Рывок (Q) — дальше, но тратит выносливость.\n\n"
		t += "[b]Что вы видите:[/b] всё в свете фонаря, кроме спрятанных в стогах. [b]Круг близости[/b] вокруг вас: широкий синий — прятуны далеко, жёлтый — близко (3–5 клеток), тесный красный — рядом (1–2). Круг «рядом», а в свете никого — обыщите стог (F).\n\n"
		t += "[b]Улики:[/b] шум обряда (кольца), тревоги капканов, вороны, следы. «Выслеживание» читает только видимый след, «Нюх» — запах по ветру. Жёлтый голос уверен и не лжёт.\n\n"
		t += "[b]Встреча:[/b] закончите ход рядом с прятуном или пройдите вплотную — оба тайно выбираете действие, затем d20."
	else:
		t = "[font_size=22]Вы — прятун %s «%s»[/font_size]\n[color=#9a9078]%s[/color]\n\n" % [viewer, kit.name, kit.text]
		t += "[b]Цель:[/b] первыми набрать %d очков: собрать алтарь — +%d, освятить алтарь — +%d, отнять у искателя дух — +%d. Искатель получает +%d за пойманного и +%d за потушенный огонь. Таймера нет: круг тумана поднимается на %d-м ходу во всю карту и сжимается по клетке за ход — следующий край виден пунктиром. Кто закончил ход за кругом — виден искателю и теряет 2 силы; второй ход подряд — туман забирает в клеть (+%d искателю). Финальный круг всегда накрывает алтарь.\n\n[b]Выживание.[/b] [color=#9cb8d8]Тепло[/color]: в чистом поле оно уходит (в дождь, грозу и дымку — каждый ход), в стогу возвращается, у горящего огня — быстрее всего, но огонь видят все. Окоченели — идёте медленнее, без рывка, и искатель слышит дрожь. [color=#b2553f]Рана[/color]: ушли от искателя — %d хода кровь оставляет след везде, даже в стогу. [b]Клеть[/b]: пойманного уводят в клеть у старта искателя; закончите ход рядом с ней — выручите товарища (+%d); сам он не выйдет, пойманы все — поражение. Пустой стог после обыска разворошён — укрытий становится меньше. [b]Кубик[/b]: выручка рядом с искателем — бросок: «тихо отпереть» (ловкость) он не услышит, «выломать» (сила) почти наверняка, но шумно. [b]Огни раздвигают туман[/b]: каждый горящий и освящённый алтарь расширяет круг и тянет его к себе — зажигайте, чтобы жить дольше. Лимита ходов нет.\n\n" % [Match.WIN_SCORE, Match.PTS.build, Match.PTS.holy, Match.PTS.spirit, Match.PTS.catch, Match.PTS.douse, Match.ZONE_START, Match.PTS.fog, Match.WOUND, Match.PTS.rescue]
		t += "[b]Алтарь из трёх частей.[/b] [color=#d8955a]Чаша[/color] — у изб: «Вскрыть» (ловкость, тихо) или «Выломать» (сила, грохот). [color=#a8c98a]Оберег[/color] — на деревьях и в буреломе: «Снять» (бросок) или «Сорвать» (наверняка, треск). [color=#f3d26a]Свеча[/color] — в стогах: «Ощупью» или «Перерыть». Всё — «Искать» (G); в руках не больше %d деталей, союзнику рядом можно «Передать» (X). Мазки на карте — где пахнет недостающим: ярче — ближе и по «Чутью».\n\n" % Match.CARRY
		t += "[b]Святая земля.[/b] Алтарь ставят на открытом поле: не в воде, не в стогу и не под деревьями, не у изб, в %d+ клетках от другого алтаря и не в свете фонаря искателя — пока несёте деталь, такие клетки рядом отмечены бледными мазками. «Алтарь» (E): заложить чашу и оберег, потом собранный алтарь зажечь свечой. Огонь горит %d хода (одновременно не больше двух), искатель видит его и может потушить; догорел — освящён навсегда. Собранный алтарь даёт +%d сразу и стоит до конца; недособранный искатель разоряет (+%d), выроненные детали — топчет.\n\n" % [Match.ALTAR_APART, Match.HOLD, Match.PTS.build, Match.PTS.scatter]
		t += "[b]Ход:[/b] все отдают приказы тайно и одновременно, потом ход разыгрывается разом. Искатель не знает, куда вы пойдёте, — но и вы не знаете, куда он.\n\n"
		t += "[b]Прятаться:[/b] в стогу «Спрятаться» (Z) — невидимы даже в свете фонаря, но искатель может обыскать стог. В деревьях следов нет.\n\n"
		t += "[b]Страх[/b] — ваш круг близости: чем ближе искатель, тем теснее и краснее. «Дым» значит, что вы с подветренной стороны и он вас не учует.\n\n"
		t += "[b]Охота хитростью:[/b] силок (N) на соседнюю клетку — искатель его не видит. Попавший в силок или оглушённый уязвим: «Напасть» (A); победа в драке отнимает у него дух. Дух 0 — искатель сломлен: 3 хода у клети, вам +2.\n\n"
		t += "[b]Встреча:[/b] тайно выберите — бежать, драться или приманка. Бег стоит %d выносливости.\n\n[b]Клеть и возвращение:[/b] пойманный сидит в клети у старта искателя. Товарищ рядом с клетью — «Выручить» (Y). Сами из клети не выйти, но душа влияет: кликом подаёт знак своим, а раз в %d хода наводит морок — ложный шум, который слышит искатель. Пойманы все — победа искателя; последнего свободного туман не забирает, только выдаёт. Первая поимка — не клеть: вы вырываетесь, роняя одну деталь, и ранены; поймали раненого — в клеть." % [Match.FLEE_COST, Match.MIRAGE_EVERY]
	return t


func _show_rules() -> void:
	modal_queue.push_front(_rules_text())
	modal.visible = false
	_next_modal()


func _next_modal() -> void:
	if modal.visible or modal_queue.is_empty():
		return
	if ui.tipcard.visible:                 # окно важнее пояснения: пояснение подождёт
		tip_queue.push_front(ui.tip_text.text)
		ui.tipcard.visible = false
	modal_text.text = modal_queue.pop_front()
	modal.visible = true
	modal.modulate.a = 0.0
	create_tween().tween_property(modal, "modulate:a", 1.0, 0.22)
	_fit_modal()
	await get_tree().process_frame          # высота текста известна после раскладки
	_fit_modal()


func _close_modal() -> void:
	modal.visible = false
	_show_tip()
	_next_modal()


func _reset_input() -> void:
	var me: Dictionary = m.players[viewer]
	target = me.pos
	aim = ""
	order_extra = {}
	if course == me.pos:
		course = Vector2i(-1, -1)
	if course.x >= 0 and not me.caught:
		target = _step_toward(course)       # путь продолжается сам
	action = _auto_action(target)


## Самая дальняя по пути к цели клетка, куда хватит шага этого хода.
func _step_toward(goal: Vector2i) -> Vector2i:
	var me: Dictionary = m.players[viewer]
	var route := m.grid.path(me.pos, goal, 999)
	var reach := _reachable()
	var best: Vector2i = me.pos
	for c in route:
		if reach.has(c):
			best = c
	return best


## Действие по клетке: на алтаре со свечой — зажечь, тайник без свечи — искать, стог рядом с искателем — спрятаться,
## у клети — выручить, огонь — потушить. Игроку не нужно помнить клавиши: клик делает очевидное.
func _auto_action(c: Vector2i) -> String:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	if me.caught:
		return "move"
	var cell := m.grid.get_cell(c)
	if me.role == Match.Role.SEEKER:
		if v.tasks.any(func(t): return t.pos == c and t.done):
			return "douse"
		if v.tasks.any(func(t): return t.pos == c and not t.done and not t.holy and not (t.bowl and t.sign)):
			return "ravage"
		return "move"
	if c == me.pos and m.submit_check(viewer, {move = c, ritual = true}) == "":
		return "ritual"
	if not v.caged.is_empty() and Grid.dist(c, v.cage) <= 1:
		return "rescue"
	if m.loot_kind_at(c) != "" and me[Match.FIELD[m.loot_kind_at(c)]] <= 0 and not v.dug.has(c) and Match.carried(me) < Match.CARRY:
		return "dig"
	if cell == Grid.Cell.HIDE and v.band != "далеко":
		return "hide"
	return "move"


## Союзник, которому можно отдать детали: рядом с клеткой, куда идёте.
func _give_to(v: Dictionary) -> String:
	for o in v.others:
		if o.role == Match.Role.HIDER and not o.caught and Grid.dist(o.pos, target) <= 1:
			return o.id
	return ""


## Почему действие сейчас недоступно ("" — доступно).
func _act_reason(k: String, v: Dictionary) -> String:
	var me: Dictionary = v.me
	var a: Dictionary = ACTS[k]
	if a.side != -1 and a.side != me.role:
		return "не ваша роль"
	match k:
		"dig":
			if m.loot_kind_at(target) == "":
				return "тайники: стога — свечи, деревья и бурелом — обереги, у изб — чаши"
			if Match.carried(me) >= Match.CARRY:
				return "руки заняты — заложите алтарь или передайте"
		"ritual":
			if target != me.pos:
				return "у алтаря стоят весь ход — выберите свою клетку"
			var why := m.submit_check(viewer, {move = me.pos, ritual = true})
			if why != "":
				return why
		"give":
			if Match.carried(me) <= 0:
				return "в руках пусто"
			if _give_to(v) == "":
				return "союзника рядом нет"
		"hide":
			if m.grid.get_cell(target) != Grid.Cell.HIDE:
				return "выберите клетку со стогом"
		"douse":
			if not v.tasks.any(func(t): return t.done and not t.holy and _reachable().has(t.pos)):
				return "нет горящего алтаря в пределах шага"
		"ravage":
			if not v.tasks.any(func(t): return not t.done and not t.holy and not (t.bowl and t.sign) and _reachable().has(t.pos)):
				return "нет недособранного алтаря в пределах шага"
		"rescue":
			if v.caged.is_empty():
				return "в клети никого"
			if not _reachable().keys().any(func(c): return Grid.dist(c, v.cage) <= 1):
				return "клеть далеко: подойдите к старту искателя"
		"snare":
			if me.items.snare <= 0:
				return "силков нет"
		"decoy":
			if me.items.decoy <= 0:
				return "приманок нет"
		"trap":
			if me.items.trap <= 0:
				return "капканов нет"
		"attack":
			if not v.others.any(func(o): return o.role == Match.Role.SEEKER and o.get("vulnerable", false)) and m.grid.get_cell(me.pos) != Grid.Cell.HIDE:
				return "искатель не уязвим (не в силке, не оглушён), а вы не в стогу"
	return ""


## Кубик над героем: 0,7 с катится (грани мелькают), потом число, сумма и итог; держится 2,4 с.
func _draw_dice() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	dice_anim = dice_anim.filter(func(a): return now - a.t0 < 3.2)
	var slot := 0
	var base_y: float = ui.mid.position.y - (ui.choices.size.y + 8.0 if ui.choices.get_child_count() > 0 else 0.0) - 10.0
	var vsz := get_viewport_rect().size
	for a in dice_anim:
		var age: float = now - a.t0
		if age < 0:
			continue
		var r: Dictionary = a.r
		var c := Vector2(vsz.x - 16 - 250 + 34, base_y - slot * 62.0)       # кубики — в своём углу над приказом, поле не закрывают
		slot += 1
		var fade := clampf((3.2 - age) / 0.5, 0.0, 1.0)
		var tc := Color(TIER[r.tier][1])
		if r.tier == "sure":
			hud.draw_string(font, c + Vector2(-120, 0), "✓ " + TIER[r.tier][0], HORIZONTAL_ALIGNMENT_CENTER, 240, 20, Color(tc, fade))
			continue
		var rolling := age < 0.7
		var face: int = (randi() % 20 + 1) if rolling else r.die
		var ang: float = (0.7 - age) * 9.0 if rolling else 0.0
		var sz := 44.0
		var md: Dictionary = Match.mode_info(r.act, r.mode)
		var plate := Rect2(c + Vector2(-34, -sz * 1.25), Vector2(250, sz * 1.25))     # плашка над героем: кубик слева, итог справа
		var sb := _accent_style(Color(tc if not rolling else COL.ochre, fade), 0)
		sb.bg_color = Color(PANEL_BG, PANEL_BG.a * fade)
		hud.draw_style_box(sb, plate)
		var dc: Vector2 = plate.position + Vector2(30, plate.size.y / 2)
		hud.draw_set_transform(dc, ang, Vector2.ONE)
		var pts := PackedVector2Array()
		for i in 6:                               # шестигранник — силуэт d20 сверху
			pts.append(Vector2.from_angle(TAU * i / 6.0 + PI / 6) * 22.0)
		hud.draw_colored_polygon(pts, Color("#2a2418", fade))
		pts.append(pts[0])
		hud.draw_polyline(pts, Color(tc if not rolling else COL.ochre, fade), 2.0, true)
		hud.draw_string(font, Vector2(-20, 7), str(face), HORIZONTAL_ALIGNMENT_CENTER, 40, 19, Color(COL.paper, fade))
		hud.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var tx: Vector2 = plate.position + Vector2(62, 20)
		var who: String = "ВЫ" if r.id == viewer else r.id          # чей бросок — первым словом
		hud.draw_string(font_ui, tx, "%s · %s · %s" % [who, ROLL_NAME[r.act], md.name], HORIZONTAL_ALIGNMENT_LEFT, 180, 12, Color(COL.ochre.lightened(0.2) if r.id == viewer else COL.muted.lightened(0.3), fade))
		if rolling:
			hud.draw_string(font, tx + Vector2(0, 22), "бросок…", HORIZONTAL_ALIGNMENT_LEFT, 180, 18, Color(COL.paper, fade))
		else:
			hud.draw_string(font, tx + Vector2(0, 22), TIER[r.tier][0], HORIZONTAL_ALIGNMENT_LEFT, 90, 19, Color(tc, fade))
			hud.draw_string(font_ui, tx + Vector2(92, 21), "%d%+d = %d / %d" % [r.die, r.bonus, r.total, r.dc], HORIZONTAL_ALIGNMENT_LEFT, 96, 12, Color(COL.paper, 0.85 * fade))
	if not dice_anim.is_empty():
		hud.queue_redraw()


## Способы рискованного действия: шанс от параметров героя, цена провала. Тушение — способ определяет то, где вы стоите.
## Набор способов действия: поиск зависит от тайника — стог, изба или дерево.
func _mode_act() -> String:
	return Match.LOOT_ACT.get(m.loot_kind_at(target), "dig") if action == "dig" else action


func _mode_choices(me: Dictionary, v: Dictionary) -> void:
	var act := _mode_act()
	var modes: Array = Match.MODES[act]
	if act != "douse" and not modes.any(func(x): return x.id == order_extra.get("mode", "")):
		order_extra.mode = modes[0].id
	for i in modes.size():
		var md: Dictionary = modes[i]
		var id: String = md.id
		var label: String = md.name
		if md.stat == "":
			label += " — наверняка"
		else:
			label += " — %d%%" % roundi(100 * Match.works_chance(m.roll_bonus(me, md.stat), md.dc))
		if act == "rescue" and md.stat != "" and not m.players.values().any(func(q): return q.role == Match.Role.SEEKER and not q.caught and Grid.dist(q.pos, v.cage) <= Match.RESCUE_SAFE):
			label = md.name + " — искатель далеко, без броска"
		var cur: bool = (order_extra.get("mode", "") == id) if act != "douse" else ((target == me.pos) == (id == "stomp"))
		var b := _button(ui.choices, ("● " if cur else "○ ") + "%d · %s" % [i + 1, label], func(): if act != "douse": order_extra.mode = id; _redraw(), md.text + (". Бонус: %+d (%s)" % [m.roll_bonus(me, md.stat), {"agility": "ловкость", "strength": "сила"}[md.stat]] if md.stat != "" else ""))
		b.disabled = act == "douse" and not cur


## Сколько не хватает до победы и чем это набрать — одной строкой для своей стороны.
func _path_to_win(v: Dictionary, seeker: bool) -> String:
	var need: int = v.win_score - (v.score_s if seeker else v.score_h)
	if need <= 0:
		return ""
	if seeker:
		return "до победы %d: %d огня или %d поимки" % [need, ceili(need / float(Match.PTS.douse)), ceili(need / float(Match.PTS.catch))]
	var fires: int = ceili(need / float(Match.PTS.holy))
	return "до победы %d: освятить %d алтар%s" % [need, fires, "ь" if fires == 1 else ("я" if fires < 5 else "ей")]


## Шаги к победе своей роли: что сделано, что сейчас, куда идти. {lines: [[текст, "done"|"now"|"next"|"warn"]], cell, label}.
func _objective(v: Dictionary) -> Dictionary:
	var me: Dictionary = v.me
	var out := {lines = [], cell = Vector2i(-1, -1), label = ""}
	if me.caught:
		out.lines.append(["Вы в клети. Выйти можно, только если товарищ выручит (встанет рядом).", "now"])
		out.lines.append(["Кликните клетку: знак союзникам, а раз в %d хода — морок, ложный шум для искателя. Уведите его от алтарей и от клети." % Match.MIRAGE_EVERY, "now"])
		return out
	var near := func(cells: Array) -> Vector2i:
		var best := Vector2i(-1, -1)
		for c in cells:
			if best.x < 0 or Grid.dist(c, me.pos) < Grid.dist(best, me.pos):
				best = c
		return best
	var fires: Array = v.tasks.filter(func(t): return t.done)
	if me.role == Match.Role.SEEKER:
		var seen: Array = v.others.filter(func(o): return o.role == Match.Role.HIDER and not o.caught)
		var clues: Array = v.alarms + v.noises + v.barks.map(func(b): return b if b is Vector2i else b.pos) + v.crows
		out.lines.append(["Найти огонь или прятуна: улики — шум, лай, тревоги ▲, следы", "done" if not (fires.is_empty() and seen.is_empty()) else "now"])
		if not fires.is_empty():
			fires.sort_custom(func(a, b): return a.eta < b.eta)
			var f: Dictionary = fires[0]
			out.lines.append(["Потушить огонь (+%d): дойдёте за %d, освятится через %d%s" % [Match.PTS.douse, f.eta, f.burn, "" if f.eta <= f.burn else " — не успеть"], "now" if f.eta <= f.burn else "warn"])
			out.cell = f.pos
			out.label = "огонь · %d хода" % f.burn
		else:
			out.lines.append(["Потушить огонь (+%d) — огни видны всем" % Match.PTS.douse, "next"])
		var raw: Array = v.tasks.filter(func(t): return not t.done and not t.holy and not (t.bowl and t.sign))
		if not raw.is_empty():
			raw.sort_custom(func(a, b): return a.eta < b.eta)
			out.lines.append(["Прятуны собирают алтарь — дойдите (~%d хода) и «Разорить» (E): +%d, пока не собран" % [raw[0].eta, Match.PTS.scatter], "now" if fires.is_empty() else "next"])
			if out.cell.x < 0:
				out.cell = raw[0].pos
				out.label = "алтарь · разорить"
		out.lines.append(["Поймать прятуна (+%d): подойдите вплотную" % Match.PTS.catch, "now" if not seen.is_empty() and fires.is_empty() else "next"])
		if out.cell.x < 0 and not seen.is_empty():
			out.cell = seen[0].pos
			out.label = "прятун"
		elif out.cell.x < 0 and not clues.is_empty():
			out.cell = clues[0]
			out.label = "улика"
	else:
		var stones: Array = v.tasks.filter(func(t): return not t.done and not t.holy and t.sealed == 0).map(func(t): return t.pos)
		if me.warmth <= 2:
			out.lines.append(["Мёрзнете (тепло %d): к огню или в стог" % me.warmth, "warn"])
		if v.zone.radius < 20 and not m.in_zone(me.pos):
			out.lines.append(["Вы за кругом тумана — в круг, иначе заберёт", "warn"])
		if not v.caged.is_empty():
			out.lines.append(["Товарищ в клети ▦ — встаньте рядом и «Выручить» (+%d)" % Match.PTS.rescue, "now" if Grid.dist(me.pos, v.cage) <= 6 else "next"])
		var has_candle: bool = me.relic > 0
		var altars: Array = v.tasks.filter(func(t): return not t.done and not t.holy)
		var ready: Array = altars.filter(func(t): return t.bowl and t.sign and t.sealed == 0).map(func(t): return t.pos)
		var parts: bool = me.bowl + me.sign > 0
		var built: bool = not ready.is_empty()
		out.lines.append([_next_step(me, v), "now"])
		out.lines.append(["Алтарь собран (+%d)" % Match.PTS.build, "done" if built else "next"])
		out.lines.append(["Зажечь его свечой (E): +%d, если догорит" % Match.PTS.holy, "now" if has_candle and built else "next"])
		if not fires.is_empty():
			var f: Dictionary = fires[0]
			out.lines.append(["Огонь горит: ещё %d хода — уводите искателя" % f.burn, "now"])
		if has_candle and built:
			out.cell = near.call(ready)
			out.label = "алтарь · зажечь"
		elif parts:
			var need: Array = altars.filter(func(t): return not t.bowl and me.bowl > 0 or not t.sign and me.sign > 0).map(func(t): return t.pos)
			out.cell = near.call(need)
			out.label = "алтарь · заложить"
		else:
			var want: Array = ["candle", "bowl", "sign"].filter(func(k): return me[Match.FIELD[k]] <= 0)
			if not built:
				want.erase("candle")
			var spots: Array = []
			for y in N:
				for x in N:
					var c := Vector2i(x, y)
					if m.loot_kind_at(c) in want and not v.dug.has(c) and (v.zone.radius > 20 or m.in_zone(c)):
						spots.append(c)
			out.cell = near.call(spots)
			out.label = "тайник"
	return out


func _objective_text(o: Dictionary) -> String:
	var t := "[font_size=10][color=#d9a64a]ШАГИ К ПОБЕДЕ[/color][/font_size]"
	var shown: Array = o.lines.filter(func(l): return l[1] in ["now", "warn"])
	var nxt: Array = o.lines.filter(func(l): return l[1] == "next")
	if not nxt.is_empty():
		shown.append(nxt[0])
	for ln in shown:
		var mark: String = {"done": "[color=#7f9a6a]✓[/color]", "now": "[color=#f3d26a]▸[/color]", "next": "[color=#6a6250]·[/color]", "warn": "[color=#e0603a]![/color]"}[ln[1]]
		var col: String = {"done": "#7a7262", "now": "#f3e6c4", "next": "#8a8270", "warn": "#f0a080"}[ln[1]]
		t += "\n%s [color=%s]%s[/color]" % [mark, col, ln[0]]
	return t


## Решающие моменты гонки — громко, один раз за ход.
func _drama() -> void:
	if m.phase != Match.Phase.ORDERS:
		return
	var v := m.view_for(viewer)
	var fires: Array = v.tasks.filter(func(t): return t.done)
	var seeker: bool = m.players[viewer].role == Match.Role.SEEKER
	if not fires.is_empty() and v.score_h + Match.PTS.holy >= v.win_score:
		_feed("Решающий огонь! Освятят — прятуны победят." if seeker else "Решающий огонь! Освятится — победа.", "▲", COL.rust)
	elif v.score_s + Match.PTS.catch >= v.win_score:
		_feed("Ещё одна поимка или потушенный огонь — и вы победили." if seeker else "Искателю осталась одна поимка — не попадайтесь!", "▲", COL.rust)
	if v.zone.shrink_in == Match.ZONE_WARN and v.zone.radius >= 50:
		_feed("Через %d хода туман сойдётся до круга %d — всё снаружи выдаст себя." % [v.zone.shrink_in, v.zone.next], "◎", COL.rust)


## Принять совет хода: та же цель и действие, что выбрал бы опытный искатель.
func _take_advice() -> void:
	if advice.is_empty() or not _pending().has(viewer):
		return
	order_extra = {}
	action = "move"
	aim = ""
	target = advice.move
	for k in ["douse", "ritual", "dig", "hide", "attack"]:
		if advice.get(k, false):
			action = k
	if advice.has("search"):
		action = "search"
		order_extra.search = advice.search
		order_extra.mode = advice.get("mode", "careful")
	if advice.has("rescue"):
		action = "rescue"
		order_extra.mode = advice.rescue
	if advice.has("snare"):
		order_extra.snare = advice.snare
	if advice.get("sprint", false):
		order_extra.sprint = true
	_redraw()


func _select(k: String) -> void:
	var v := m.view_for(viewer)
	if not _pending().has(viewer) or _act_reason(k, v) != "":
		_redraw()
		return
	for key in ACTS:
		order_extra.erase(key)
	action = k
	aim = k if k in ["snare", "decoy", "search", "trap"] else ""
	var mids: Array = Match.MODES.get(Match.LOOT_ACT.get(m.loot_kind_at(target), "dig") if k == "dig" else k, []).map(func(x): return x.id)     # способ — свой у каждого действия
	if k != "douse" and not mids.is_empty() and not order_extra.get("mode", "") in mids:
		order_extra.mode = mids[0]
	if k == "ritual":
		target = v.me.pos
	if k == "rescue":
		var near: Array = _reachable().keys().filter(func(c): return Grid.dist(c, v.cage) <= 1)
		near.sort_custom(func(a, b): return Grid.dist(a, target) < Grid.dist(b, target))
		target = near[0]
		order_extra.mode = order_extra.get("mode", "sneak")
	if k == "search":
		order_extra.mode = order_extra.get("mode", "careful")
	if k == "ravage":
		var raw: Array = v.tasks.filter(func(t): return not t.done and not t.holy and not (t.bowl and t.sign) and _reachable().has(t.pos))
		raw.sort_custom(func(a, b): return Grid.dist(a.pos, target) < Grid.dist(b.pos, target))
		target = raw[0].pos
	if k == "douse":
		var lit: Array = v.tasks.filter(func(t): return t.done and not t.holy and _reachable().has(t.pos))
		lit.sort_custom(func(a, b): return Grid.dist(a.pos, target) < Grid.dist(b.pos, target))
		target = lit[0].pos
	_redraw()


func _set_aim(k: String) -> void:
	aim = k if aim != k else ""
	_redraw()


func _toggle(k: String) -> void:
	if order_extra.get(k, false):
		order_extra.erase(k)
	else:
		order_extra[k] = true
		if k == "ritual":
			target = m.players[viewer].pos      # обряд — стоя на месте
		if k == "hide":
			order_extra.erase("ritual")
	if not _reachable().has(target):
		target = m.players[viewer].pos
	_redraw()


# ---------- обновление экрана ----------

func _redraw() -> void:
	for p in m.players.values():
		if last_pos.has(p.id) and last_pos[p.id] != p.pos:
			facing[p.id] = Match.direction(last_pos[p.id], p.pos)
			var route := m.grid.path(last_pos[p.id], p.pos, 40)
			if route.size() < 2:
				route = [last_pos[p.id], p.pos]
			if not disp.has(p.id):
				disp[p.id] = _center(last_pos[p.id])
			var pts: Array = [disp[p.id]] + route.slice(1).map(func(c): return _center(c))
			anim[p.id] = {pts = pts, t0 = Time.get_ticks_msec() / 1000.0, dur = 0.1 + 0.14 * (pts.size() - 1)}
		elif not anim.has(p.id):
			disp[p.id] = _center(p.pos)
		last_pos[p.id] = p.pos
	var me: Dictionary = m.players[viewer]
	var sight: int = (m.lamp_radius(me) if me.role == Match.Role.SEEKER else m.sense_radius(me)) + 2
	for y in range(me.pos.y - sight, me.pos.y + sight + 1):
		for x in range(me.pos.x - sight, me.pos.x + sight + 1):
			if Grid.dist(Vector2i(x, y), me.pos) <= sight:
				seen[Vector2i(x, y)] = true
	board.queue_redraw()
	top.queue_redraw()
	_update_light()
	_update_ui()


func _ang(id: String) -> float:
	return Vector2(facing.get(id, Vector2i(0, -1))).angle() + PI / 2


## Круг близости (M2): тем теснее и горячее, чем ближе соперник.
const BAND_R := {"далеко": 5.5, "близко": 3.5, "рядом": 2.0}
const BAND_COL := {"далеко": Color("#8fb0d8"), "близко": Color("#d9a64a"), "рядом": Color("#e0603a")}


func _ring_r(v: Dictionary) -> float:
	return (v.lamp + 0.5) * C if v.lamp > 0 else (m.sense_radius(m.players[viewer]) + 0.5) * C


func _update_light() -> void:
	var v := m.view_for(viewer)
	var mat: ShaderMaterial = light.material
	var tl: Dictionary = TIME_LIGHT[m.time_of_day]      # время суток может смениться посреди партии
	var center := _center(v.me.pos)
	var seeker: bool = v.me.role == Match.Role.SEEKER and not v.me.caught
	mat.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	mat.set_shader_parameter("unit", UNIT)
	mat.set_shader_parameter("center_px", center)
	mat.set_shader_parameter("lantern_px", center + Vector2(10, -16).rotated(_ang(viewer)) * UNIT)
	mat.set_shader_parameter("ring_r", _ring_r(v))
	mat.set_shader_parameter("lantern", 1.0 if seeker else 0.0)
	mat.set_shader_parameter("veil", 1.0 if seeker else 0.0)
	mat.set_shader_parameter("dark", tl.dark if not v.me.caught else 0.0)
	mat.set_shader_parameter("shade", Vector3(tl.shade.r, tl.shade.g, tl.shade.b))
	mat.set_shader_parameter("fog_col", Vector3(tl.fog.r, tl.fog.g, tl.fog.b))
	mat.set_shader_parameter("light_col", Vector3(tl.light.r, tl.light.g, tl.light.b))
	mat.set_shader_parameter("zone_c", _center(v.zone.center))
	mat.set_shader_parameter("zone_r", (v.zone.radius + 0.5) * C if v.zone.radius < 20 else 99999.0)
	mat.set_shader_parameter("wind", Vector2(v.wind).angle())
	mat.set_shader_parameter("fog_a", tl.fog_a * (1.8 if v.weather == "дымка" else 1.0))
	frame.material.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	frame.material.set_shader_parameter("pad", float(MAPW))
	mat.set_shader_parameter("pad", float(MAPW))
	var lm: ShaderMaterial = lamp.material
	lm.set_shader_parameter("map_size", Vector2(MAPW, MAPW))
	lm.set_shader_parameter("unit", UNIT)
	lm.set_shader_parameter("lamp_px", center)
	lm.set_shader_parameter("ring_r", _ring_r(v))
	lm.set_shader_parameter("on", 1.0 if seeker else 0.0)
	lm.set_shader_parameter("light_col", Vector3(tl.light.r, tl.light.g, tl.light.b))


func _pips(n: int, total: int, on: String, off := "#4a4438") -> String:
	return "[color=%s]%s[/color][color=%s]%s[/color]" % [on, "●".repeat(clampi(n, 0, total)), off, "○".repeat(maxi(0, total - n))]


func _chip(text: String, col: Color) -> String:
	return "[bgcolor=#%s][color=#%s] %s [/color][/bgcolor] " % [Color(col, 0.22).to_html(), col.to_html(false), text]


const WIND_ARROW := {Vector2i(0, 1): "↓", Vector2i(0, -1): "↑", Vector2i(1, 0): "→", Vector2i(-1, 0): "←"}
const WEATHER_TEXT := {"ясно": "ясно", "дымка": "дымка (погода): фонарь и чутьё −1", "дождь": "дождь: следы живут 2 хода", "листва": "сухая листва: рывок слышно", "вороны": "вороны: под кронами выдают"}


func _update_ui() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var kit: Dictionary = Content.ROLES.get(me.role_id, {name = "", text = ""})
	var seeker: bool = me.role == Match.Role.SEEKER
	var my_turn: bool = _pending().has(viewer)
	ui.role.text = "[color=#9a9078]%s[/color]" % ("ИСКАТЕЛЬ" if seeker else ("ДУША " if me.caught else "ПРЯТУН ") + viewer)
	ui.head.text = "[color=%s]%s[/color]" % ["#f2e6c8" if not me.caught else "#a6e0d8", kit.name]
	var ptex: Texture2D = tex.get("splash" if seeker else "portrait_" + viewer)
	if ptex:
		var at := AtlasTexture.new()               # портрет — лицо с живописного кадра
		at.atlas = ptex
		at.region = Rect2(ptex.get_width() * 0.14, 0, ptex.get_width() * 0.34, ptex.get_height() * 0.72)
		ui.portrait.texture = at
	else:
		ui.portrait.texture = tex.get("seeker" if seeker else ("soul" if me.caught else "hider"))
	ui.portrait.modulate = Color(0.7, 0.85, 0.9, 0.7) if me.caught else Color.WHITE
	var inv: Array = []
	for k in me.items:
		if me.items[k] > 0:
			inv.append("%s ×%d" % [Content.ITEMS[k].name, me.items[k]])
	ui.left.tooltip_text = "%s\nЦель: %s\nсила %d · ловкость %d · шаг %d кл. · монеты %d · очки %d\nснаряжение: %s" % [kit.text,
		"ловите прятунов и тушите огни — первым до %d очков" % v.win_score if seeker else "найти свечи и освящать алтари — первыми до %d очков" % v.win_score,
		me.strength, me.agility, m.speed(m.players[viewer], order_extra.get("sprint", false)), me.coins, me.points, ", ".join(inv) if inv else "—"]
	var d := ""
	if me.caught:
		d = "[color=#9a9078]Вы — душа. Кликните клетку — живые увидят знак.[/color]"
	else:
		var bc: Color = BAND_COL.get(v.band, COL.muted)
		var row := func(k: String, val: String) -> String: return "[cell][color=#9a9078]%s[/color] [/cell][cell]%s   [/cell]" % [k, val]
		if not seeker:                    # свеча — главное, что нужно знать прятуну: крупно и с подсказкой
			var bag: Array = []
			for k in ["candle", "bowl", "sign"]:
				if me[Match.FIELD[k]] > 0:
					bag.append("[color=#%s]◆ %s[/color]" % [LOOT_COL[k].to_html(false), Match.PART_NAME[k]])
			d += ("[b]В руках:[/b] " + "  ".join(bag) + " [color=#7a7058](%d/%d)[/color]\n" % [Match.carried(me), Match.CARRY]) if not bag.is_empty() else "[color=#9a9078]В руках пусто — ищите чашу, оберег и свечу (G)[/color]\n"
		d += "[table=4]"
		if seeker:
			d += row.call("Дух", "[color=#e0603a]%d[/color] / %d" % [me.spirit, v.spirit_max])
		else:
			d += row.call("Тепло", "[color=#%s]%d[/color] / %d" % ["e0603a" if me.warmth <= 2 else "f3d9a0", me.warmth, Match.WARMTH])
		d += row.call("Силы", "%d / %d" % [me.stamina, v.stamina_max])
		d += row.call("Прятун" if seeker else "Искатель", "[color=#%s]%s[/color]" % [bc.to_html(false), {"далеко": "далеко", "близко": "близко", "рядом": "РЯДОМ"}[v.band]])
		d += "[/table]"
		var fx := ""
		if me.stunned > 0:
			fx += _chip("оглушён · %d" % me.stunned, COL.rust)
		if me.snared > 0:
			fx += _chip("в силке · %d" % me.snared, COL.rust)
		if me.hidden:
			fx += _chip("спрятан", COL.cold)
		if not seeker and me.warmth <= 0:
			fx += _chip("окоченел", COL.rust)
		if not seeker and me.wound > 0:
			fx += _chip("ранен · %d" % me.wound, COL.rust)
		if me.cloak_turns > 0:
			fx += _chip("плащ · %d" % me.cloak_turns, COL.cold)
		if me.oil_round == v.round and seeker:
			fx += _chip("масло: фонарь +1", COL.ochre)
		if me.relocate:
			fx += _chip("перебежка +%d" % Match.RELOCATE, COL.cold)
		if v.zone.radius < 20 and not m.in_zone(me.pos):
			fx += _chip("в тумане!", COL.rust)
		if fx != "":
			d += "\n" + fx
	ui.dash.text = d
	goal = _objective(v)
	ui.goal_text.text = _objective_text(goal)
	var adv := _hint(v, my_turn)
	ui.hint.text = "[color=#b8ad90]%s[/color]" % (adv.substr(0, 1).to_upper() + adv.substr(1))
	ui.order.text = "[color=#f2e6c8]%s[/color]" % _order_sentence(v, my_turn)
	ui.order_icon.texture = tex.get("icon_" + action, tex.get("icon_move"))
	ui.order_icon.visible = my_turn and not me.caught

	# выбор: перки или лавка
	for ch in ui.choices.get_children():
		ch.queue_free()
	if my_turn and not me.perk_choices.is_empty():
		for i in me.perk_choices.size():
			var k: int = i
			_button(ui.choices, "%d · %s" % [i + 1, me.perk_choices[i].name], func(): m.choose_perk(viewer, k); _redraw(), "Перк навсегда до конца партии.")
	elif my_turn and action in ["search", "rescue", "douse", "ritual", "dig"]:
		_mode_choices(me, v)
	elif my_turn and v.shops.has(me.pos):
		for i in _wares(me).size():
			var id: String = _wares(me)[i]
			var it: Dictionary = Content.ITEMS[id]
			var b := _button(ui.choices, ("✓ " if order_extra.get("buy", "") == id else "") + "%d · %s — %d мон." % [i + 1, it.name, it.price], func(): _toggle_buy(id), it.text + ". Покупка случится вместе с ходом.")
			b.disabled = me.coins < it.price

	# сверху: ход и таймер слева, счёт по центру, обстановка строкой под ним
	var ph := m.phase
	var line := "Ход %d" % v.turn
	if ph == Match.Phase.ENCOUNTER:
		line += "      [color=#e0603a]Встреча[/color]"
	ui.phase.text = line
	ui.tbar.visible = my_turn and timer_on
	var mine_s: bool = seeker
	ui.score.text = "[color=#e08a6a]%sИскатель[/color]  [font_size=28][b]%d[/b][/font_size][color=#7a7058]/%d[/color]          [font_size=28][b]%d[/b][/font_size][color=#7a7058]/%d[/color]  [color=#9cb8d8]Прятуны%s[/color]" % ["[font_size=11][color=#f3d26a]вы ▸[/color][/font_size] " if mine_s else "", v.score_s, v.win_score, v.score_h, v.win_score, "" if mine_s else " [font_size=11][color=#f3d26a]◂ вы[/color][/font_size]"]
	var sc_key := "%d:%d" % [v.score_s, v.score_h]
	if sc_key != score_seen:
		if score_seen != "":                     # счёт изменился — вспышка, чтобы заметили
			ui.score_box.pivot_offset = ui.score_box.size / 2
			var tw := create_tween()
			tw.tween_property(ui.score_box, "scale", Vector2(1.15, 1.15), 0.12)
			tw.parallel().tween_property(ui.score_box, "modulate", Color(1.6, 1.4, 0.9), 0.12)
			tw.tween_property(ui.score_box, "scale", Vector2.ONE, 0.35)
			tw.parallel().tween_property(ui.score_box, "modulate", Color.WHITE, 0.6)
		score_seen = sc_key
	ui.score.tooltip_text = "Гонка до %d очков. Искателю: пойман прятун +%d, потушен огонь +%d. Прятунам: освящён алтарь +%d, отнят дух +%d." % [v.win_score, Match.PTS.catch, Match.PTS.douse, Match.PTS.holy, Match.PTS.spirit]
	var alive_n := m.players.values().filter(func(p): return not p.caught).size()
	var ptw := _path_to_win(v, me.role == Match.Role.SEEKER)
	var sub: Array = (["[color=#e8c878]%s[/color]" % ptw] if ptw != "" else []) + [ "алтарей %d · горят %d" % [v.tasks.size(), v.tasks.filter(func(x): return x.done).size()]]
	var fires_n: int = v.tasks.filter(func(t): return t.done).size()
	if fires_n > 0:
		sub.append("[color=#f08a3a]огней %d[/color]" % fires_n)
	if v.zone.radius >= 50 and v.zone.shrink_in > 0 and v.zone.shrink_in <= Match.ZONE_WARN:
		sub.append("[color=#e0704f]туман через %d[/color]" % v.zone.shrink_in)
	elif v.zone.radius < 50:
		sub.append("[color=#c9704f]круг %d%s[/color]" % [v.zone.radius, " → %d" % v.zone.next if v.zone.next < v.zone.radius and v.zone.shrink_in == 1 else ""])
	for sh in v.shift:
		sub.append("[color=#e8c878]через %d: %s[/color]" % [sh.in_turns, sh.text])
	sub.append("%s ветер %s, %s" % [WIND_ARROW[v.wind], v.wind_name, v.weather])
	ui.sub.text = "[color=#9a9078]%s[/color]" % "   ·   ".join(sub)
	ui.sub.tooltip_text = WEATHER_TEXT.get(v.weather, v.weather)

	# панель действия: одно главное действие хода
	var alive: bool = not me.caught
	ui.bar.visible = true
	for k in ACTS:
		var b: Button = ui.acts[k]
		var reason := _act_reason(k, v)
		b.visible = (ACTS[k].side == -1 or ACTS[k].side == me.role) and alive and reason == ""   # только то, что можно сейчас, — с названием
		b.disabled = reason != ""
		b.button_pressed = action == k
		var cnt := ""
		if k in ["snare", "decoy", "trap"]:
			cnt = " ×%d" % me.items[k]
		var gain: String = ACT_GAIN.get(k, "")
		if "%d" in gain:
			gain = gain % {"ritual": Match.PTS.holy, "douse": Match.PTS.douse, "rescue": Match.PTS.rescue, "ravage": Match.PTS.scatter}[k]
		# компактно: у кнопки иконка и клавиша; название и что даст — только у выбранного; полное — в подсказке
		(b.get_meta("gain") as Label).text = ""     # что даст — в подсказке и строке приказа
		b.custom_minimum_size.x = 0
		if b.has_meta("key"):
			(b.get_meta("key") as Label).get_parent().visible = true
		_link_set(b, ACTS[k].name + cnt, COL.ochre.lightened(0.25) if action == k else COL.paper)
		b.tooltip_text = ACTS[k].name + cnt + ("  [" + ACTS[k].key + "]") + (" — " + gain if gain != "" else "") + "\n\n" + (ACTS[k].text % (Match.TASK_WORK if k == "ritual" else Match.SEAL) if "%d" in ACTS[k].text else ACTS[k].text) + ("" if reason == "" else "\n\nСейчас нельзя: " + reason)
	ui.acts.move.visible = false             # идти — по клику на клетку; ссылка не нужна
	_link_set(ui.go, "Дальше" if me.caught else ("Отдать приказ" if my_turn or not alive else "Ждём…"), COL.ink if (my_turn or me.caught) else COL.muted)
	ui.go.disabled = m.phase == Match.Phase.OVER or (alive and not my_turn)
	ui.sprint.visible = alive
	ui.sprint.disabled = not my_turn or me.stamina < Match.SPRINT_COST or me.snared > 0
	ui.sprint.modulate.a = 0.38 if ui.sprint.disabled else 1.0
	ui.sprint.button_pressed = order_extra.get("sprint", false)
	var usable := _usable(me)
	ui.use.visible = alive and not usable.is_empty()
	ui.use.disabled = not my_turn
	var u: String = order_extra.get("use", "")
	_link_set(ui.use, ("«%s»" % Content.ITEMS[u].name) if u != "" else "Предмет")
	ui.use.tooltip_text = "Использовать предмет в этом ходу (нажимайте, чтобы перебрать):\n" + "\n".join(["oil", "cloak", "herb"].filter(func(k): return Content.ITEMS[k].side == me.role).map(func(k): return "%s — %s" % [Content.ITEMS[k].name, Content.ITEMS[k].text]))
	ui.betray.visible = not seeker and alive and game_mode == "ffa"
	_link_set(ui.betray, ("Выдать %s" % order_extra.betray) if order_extra.has("betray") else "Выдать")

	# лента: три последних события
	var lt := "[font_size=11][color=#9a9078]ЖУРНАЛ[/color][/font_size]"
	var shown: Array = log_lines.slice(-8)
	for i in shown.size():
		var e: Dictionary = shown[i]
		var a := 1.0 if i >= shown.size() - 2 else 0.6
		lt += "\n[color=#%s]%s  %s[/color]" % [Color(e.col, a).to_html(), e.icon, e.text]
	ui.log.text = lt
	ui.log.tooltip_text = "\n".join(log_lines.slice(-12).map(func(e): return "ход %d · %s" % [e.turn, e.text]))
	# голоса: уверенный — яркая рамка, догадка — тусклая
	for ch in ui.voices.get_children():
		ch.queue_free()
	var said := {}
	for vo in v.voices:
		if said.has(vo.text) or said.size() >= 2:     # одна и та же улика — один раз
			continue
		said[vo.text] = true
		var pc := PanelContainer.new()
		var st := _accent_style(COL.ochre if vo.sure else Color(COL.muted, 0.5), 6)
		pc.add_theme_stylebox_override("panel", st)
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.custom_minimum_size.x = 196
		r.add_theme_font_override("normal_font", font_ui)
		r.add_theme_font_size_override("normal_font_size", 11)
		r.text = "[font_size=9][color=#%s]%s[/color][/font_size]  [color=%s]%s[/color]" % [("d9a64a" if vo.sure else "9a9078"), vo.skill.to_upper(), "#f3d9a0" if vo.sure else "#cfc5aa", vo.text]
		pc.mouse_filter = Control.MOUSE_FILTER_IGNORE     # голоса не мешают кликать по клеткам под ними
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pc.add_child(r)
		ui.voices.add_child(pc)
	# страх: края экрана цветом близости
	var bcol: Color = BAND_COL.get(v.band, COL.muted)
	fear.material.set_shader_parameter("col", bcol)
	fear.visible = not me.caught and v.band != ""
	_place_hud.call_deferred()
	hud.queue_redraw()
	ui.mini.queue_redraw()


func _hint(v: Dictionary, my_turn: bool) -> String:
	var me: Dictionary = v.me
	if m.phase == Match.Phase.OVER:
		return "партия окончена. «Новая партия» — сыграть ещё."
	if m.phase == Match.Phase.ENCOUNTER:
		return "встреча! Выберите действие в окне."
	if me.caught:
		return "вы — душа. Кликните клетку — живые прятуны увидят знак и услышат голос «Душа». «Дальше» — следующий ход."
	if not my_turn:
		return "ходят другие игроки…"
	if not me.perk_choices.is_empty():
		return "новый раунд — выберите перк кнопкой над панелью (или он выберется сам при ходе)."
	match aim:
		"trap": return "кликните [b]соседнюю[/b] клетку — туда встанет капкан."
		"snare": return "кликните [b]соседнюю[/b] с целью клетку — туда встанет силок."
		"search": return "кликните клетку рядом с местом, куда идёте — её обыщете. [color=#e8c878]%s: %s.[/color]" % [Match.mode_info("search", order_extra.get("mode", "careful")).name, Match.mode_info("search", order_extra.get("mode", "careful")).text]
		"decoy": return "кликните клетку не дальше %d от себя — туда полетит приманка." % me.decoy_reach
	var t := ""
	if me.role == Match.Role.SEEKER:
		var lead := ""
		var fires: Array = v.tasks.filter(func(x): return x.done)
		fires.sort_custom(func(a, b): return a.eta < b.eta)
		if not fires.is_empty():
			var f: Dictionary = fires[0]
			lead = ("[color=#e0603a]Огонь %s: освятится через %d, путь %d — успеваете, «Потушить» (E).[/color] " if f.eta <= f.burn else "[color=#b2553f]Огонь %s: освятится через %d, путь %d — не успеть.[/color] ") % [Match.DIRS[Match.direction(me.pos, f.pos)] if f.pos != me.pos else "здесь", f.burn, f.eta]
			if fires.size() > 1:
				lead += "Огней %d — выберите один. " % fires.size()
		elif v.band == "рядом" and not v.others.any(func(o): return o.role == Match.Role.HIDER and not o.caught):
			lead = "Круг «рядом», а в свете никого — обыщите стог (F). "
		var tip := ("[color=#e8c878]Совет (V): %s.[/color] " % advice.why) if advice.has("why") else ""
		t = lead + (tip if tip != "" else "Кликните клетку, куда идти.")
	else:
		var stone: bool = v.tasks.any(func(x): return x.pos == me.pos and not x.done and not x.holy)
		var wax: Array = v.voices.filter(func(x): return x.skill == "Чутьё")
		var here := m.submit_check(viewer, {move = me.pos, ritual = true})
		if here == "":
			t = "здесь можно работать у алтаря — «Алтарь» (E), стоя на месте: заложить деталь или зажечь свечой."
		elif m.grid.get_cell(me.pos) == Grid.Cell.HIDE or m.grid.get_cell(target) == Grid.Cell.HIDE:
			t = "стог — «Спрятаться» (Z): станете невидимы даже в свете фонаря."
		else:
			t = ("[color=#f6d06a]%s[/color] " % wax[0].text if not wax.is_empty() else "") + "Чаша — у изб, оберег — на деревьях и в буреломе, свеча — в стогах: «Искать» (G). Мазки на карте — где пахнет недостающим; бледные косые — святая земля для алтаря."
		if advice.has("why"):                    # совет хода важнее общей справки
			t = "[color=#e8c878]Совет (V): %s.[/color]" % advice.why
		for o in v.others:
			if o.role == Match.Role.SEEKER and o.get("vulnerable", false):
				t = "[color=#d9a64a]Искатель уязвим — подойдите вплотную и «Напасть» (A)![/color] " + t
	if action in ["rescue", "douse"] and my_turn:
		var md := Match.mode_info(action, order_extra.get("mode", "sneak") if action == "rescue" else ("stomp" if target == me.pos else "run"))
		t = "[color=#e8c878]%s: %s.[/color] " % [md.name, md.text] + t
	if v.shops.has(me.pos):
		t = "вы в своей лавке — купите что-нибудь кнопкой над панелью. " + t
	if turn_note != "" and my_turn:          # что случилось за прошлый ход — держится до приказа
		t = "[color=#f0c890]Прошлый ход: %s[/color]\n" % turn_note + t
	return t


func _toggle_buy(id: String) -> void:
	if order_extra.get("buy", "") == id:
		order_extra.erase("buy")
	else:
		order_extra.buy = id
	_redraw()


# ---------- ввод ----------

func _unhandled_input(ev: InputEvent) -> void:
	if title and title.visible:
		if ev is InputEventKey and ev.pressed and ev.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			_start()
		return
	if ev is InputEventKey and ev.pressed:
		if modal.visible and modal_choices.get_child_count() > 0:
			if ev.keycode >= KEY_1 and ev.keycode <= KEY_3:
				var opts: Array = Match.SEEKER_CHOICES if m.players[viewer].role == Match.Role.SEEKER else Match.HIDER_CHOICES
				_choose(opts[ev.keycode - KEY_1])
			return
		if modal.visible and ev.keycode in [KEY_ENTER, KEY_SPACE, KEY_KP_ENTER, KEY_ESCAPE]:
			_close_modal()
			return
		var me: Dictionary = m.players[viewer]
		var v := m.view_for(viewer)
		match ev.keycode:
			KEY_R:
				new_match(int(Time.get_unix_time_from_system()))
			KEY_P:
				paint.visible = not paint.visible
			KEY_C:
				free_cam = false
				zoom = 1.0
			KEY_M:
				ui.mini_panel.visible = not ui.mini_panel.visible
				_place_hud()
			KEY_J:
				ui.log_panel.visible = not ui.log_panel.visible
				_place_hud()
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				free_cam = true
				cam += Vector2({KEY_LEFT: Vector2i(-1, 0), KEY_RIGHT: Vector2i(1, 0), KEY_UP: Vector2i(0, -1), KEY_DOWN: Vector2i(0, 1)}[ev.keycode]) * C * 2
			KEY_H:
				_show_rules()
			KEY_V:
				_take_advice()
			KEY_W:
				_select("move")
			KEY_T:
				_select("trap")
			KEY_D:
				_select("decoy")
			KEY_F:
				_select("search")
			KEY_N:
				_select("snare")
			KEY_E:
				_select(("ravage" if _act_reason("douse", v) != "" else "douse") if me.role == Match.Role.SEEKER else "ritual")
			KEY_Z:
				_select("hide")
			KEY_G:
				_select("dig")
			KEY_X:
				_select("give")
			KEY_Y:
				_select("rescue")
			KEY_A:
				_select("attack")
			KEY_Q:
				if ui.sprint.visible and not ui.sprint.disabled:
					_toggle("sprint")
			KEY_U:
				_cycle_use(me)
			KEY_X:
				_cycle_betray(me)
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				var i: int = ev.keycode - KEY_1
				if not me.perk_choices.is_empty():
					m.choose_perk(viewer, i)
				elif action in ["search", "rescue", "ritual", "dig"] and i < Match.MODES[_mode_act()].size():
					order_extra.mode = Match.MODES[_mode_act()][i].id
					_redraw()
				elif v.shops.has(me.pos) and i < _wares(me).size():
					_toggle_buy(_wares(me)[i])
			KEY_ENTER, KEY_SPACE, KEY_KP_ENTER:
				_confirm()
		_redraw()
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var before := board.to_local(ev.position)
		zoom = clampf(zoom * (1.12 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1 / 1.12), 0.6, 2.2)
		free_cam = true
		cam = before + (safe.get_center() - ev.position) / _scale()
		_camera(true)
	elif ev is InputEventMouseButton and ev.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		dragging = ev.pressed
	elif ev is InputEventMouseMotion and dragging:
		free_cam = true
		cam -= ev.relative / board.scale.x
		_camera(true)
	elif ev is InputEventMouseMotion:
		var lp := board.to_local(ev.position)
		var c := Vector2i(lp / C)
		var h := c if lp.x >= 0 and lp.y >= 0 and m.grid.inside(c) else Vector2i(-1, -1)
		if h != hover:
			hover = h
			top.queue_redraw()
		_place_tip(ev.position)
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		if modal.visible:
			return
		var lp := board.to_local(ev.position)
		var c := Vector2i(lp / C)
		if lp.x < 0 or lp.y < 0 or not m.grid.inside(c) or m.phase == Match.Phase.OVER:
			return
		if m.players[viewer].caught:
			var err := m.soul_signal(viewer, c)
			_feed("Вы подали знак." if err == "" else "Нельзя: " + err, "●", COL.soul)
		elif aim in ["trap", "snare", "search"]:
			var from: Vector2i = target       # ставят и обыскивают с клетки, куда придут
			var near: bool = Grid.dist(c, from) <= (0 if aim != "search" else 1) + (1 if aim != "search" else 0) and m.grid.passable(c)
			if aim == "snare" and c == from:
				near = false
			if near:
				order_extra[aim] = c
				aim = ""
			else:
				_feed("%s — только на соседнюю с местом хода клетку." % {"trap": "Капкан", "snare": "Силок", "search": "Обыск"}[aim], "·", COL.muted)
		elif aim == "decoy":
			if Grid.dist(c, m.players[viewer].pos) <= m.players[viewer].decoy_reach and m.grid.passable(c):
				order_extra.decoy = c
				aim = ""
			else:
				_feed("Приманка так далеко не долетит.", "·", COL.muted)
		elif _reachable().has(c):
			target = c
			course = Vector2i(-1, -1)
			for k in ACTS:
				order_extra.erase(k)
			action = _auto_action(c)
			if action == "rescue":
				order_extra.mode = order_extra.get("mode", "sneak")
		elif m.grid.passable(c) and not m.grid.path(m.players[viewer].pos, c, 999).is_empty():
			course = c                            # дальняя клетка — путь на несколько ходов
			target = _step_toward(c)
			action = _auto_action(target)
			_feed("Путь проложен: дойдёте примерно за %d хода — шаг за шагом сам." % m.eta(m.players[viewer], c), "→", COL.paper)
		else:
			_feed("Туда не пройти.", "·", COL.muted)
		_redraw()


func _place_tip(at: Vector2) -> void:
	if hover.x < 0 or modal.visible:
		tip.visible = false
		return
	tip_text.text = _cell_info(hover)
	tip.reset_size()
	var p := at + Vector2(18, 18)
	var vs := get_viewport_rect().size
	if p.x + tip.size.x > vs.x:
		p.x = at.x - tip.size.x - 12
	if p.y + tip.size.y > vs.y:
		p.y = at.y - tip.size.y - 12
	tip.position = p
	tip.visible = true


const CELL_NAME := {Grid.Cell.OPEN: "Трава", Grid.Cell.COVER: "Крона", Grid.Cell.RISKY: "Бурелом", Grid.Cell.WALL: "Изба / болото",
	Grid.Cell.FORD: "Брод", Grid.Cell.HIDE: "Стог"}
const CLICK_DOES := {"move": "идти сюда", "dig": "дойти и обшарить тайник", "hide": "дойти и спрятаться в стогу",
	"ritual": "заложить деталь или зажечь алтарь", "douse": "дойти и потушить огонь", "ravage": "дойти и разорить алтарь", "rescue": "дойти к клети и выручить товарища"}


## Подсказка клетки: что это, что сделает клик, что здесь можно — только из view_for().
func _cell_info(c: Vector2i) -> String:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var title: String = CELL_NAME[m.grid.get_cell(c)]
	var facts: Array[String] = []
	var warn: Array[String] = []
	for o in v.others:
		if o.pos == c:
			title = ("Душа " if o.caught else "") + ("Искатель" if o.role == Match.Role.SEEKER else "Прятун " + o.id)
	if c == me.pos:
		title = "Вы · " + title
	facts.append(CELL_TEXT[m.grid.get_cell(c)])
	for t in v.tasks:
		if t.pos == c:
			title = "Алтарь ◇"
			if t.holy:
				facts = ["Освящён — очки прятунам уже начислены."]
			elif t.done:
				title = "Огонь на алтаре"
				facts = ["Горит ещё %d хода, потом алтарь освящён (+%d прятунам). Искатель видит огонь сквозь туман и может его потушить (+%d искателю)." % [t.burn, Match.PTS.holy, Match.PTS.douse]]
			elif t.sealed > 0:
				facts = ["Затоптан: зажечь можно через %d хода." % t.sealed]
			else:
				facts = ["Собран — встаньте со свечой и «Алтарь» (E): огонь горит %d хода и раздвигает круг тумана. Догорел — +%d прятунам." % [Match.HOLD, Match.PTS.holy]] if Match.complete(t) else ["Недособран: не хватает %s. Искатель может его разорить." % ", ".join(Match.ALTAR_PARTS.filter(func(k): return not t[k]).map(func(k): return Match.PART_NAME[k]))]
				if v.tasks.filter(func(x): return x.done).size() >= Match.MAX_FIRES:
					warn.append("Уже горят %d огня — третий не возьмётся, пока один не догорит или не погаснет." % Match.MAX_FIRES)
	for it in v.intents:
		if it.pos == c:
			warn.append("%s идёт зажечь этот алтарь (~%d хода) — ваш огонь лучше в %d+ шагах пути отсюда: развилка." % [it.id, it.eta, Match.ECHO_APART])
	if c == v.cage:
		title = "Клеть"
		facts = ["Сюда уводят пойманных%s. Товарищ рядом с клетью может выручить (Y)." % ("" if v.caged.is_empty() else (": " + ", ".join(v.caged)))]
	if me.role == Match.Role.HIDER and v.dug.has(c):
		warn.append("Тайник уже обыскан — пусто.")
	elif me.role == Match.Role.HIDER and me.relic <= 0 and m.grid.get_cell(c) in [Grid.Cell.HIDE, Grid.Cell.RISKY, Grid.Cell.COVER]:
		facts.append("Не обыскан: свеча может быть здесь.")
	if v.ruined.has(c):
		warn.append("Стог разворошён — прятаться нельзя.")
	if v.shops.has(c):
		facts.append("Ваша лавка: встаньте сюда, чтобы купить снаряжение.")
	for t in v.tracks:
		if t.pos == c:
			facts.append("След, свежесть %d%%. Чей — неизвестно; может быть приманкой." % roundi(t.strength * 100))
	if v.traps.has(c):
		facts.append("Ваш капкан: прятун пройдёт — будет тревога.")
	if v.alarms.has(c):
		warn.append("Тревога: здесь только что был прятун.")
	if v.noises.has(c):
		warn.append("Шум обряда рядом.")
	if v.snares.has(c):
		facts.append("Силок прятунов: искатель его не видит.")
	if v.crows.has(c):
		warn.append("Вороны взлетели: под кроной кто-то есть.")
	for x in v.searched:
		if x.pos == c:
			facts.append("Обыскано на ходу %d — пусто." % x.turn)
	if v.signals.has(c):
		facts.append("Знак души.")
	if v.decoys.has(c):
		facts.append("Ваша приманка.")
	if v.zone.radius < 20 and not m.in_zone(c):
		warn.append("За кругом тумана: прятуна выдаст, второй ход — заберёт; искатель теряет свет и дух.")
	var click := ""
	if not me.caught and _pending().has(viewer) and m.grid.passable(c):
		if c == me.pos:
			var aa := _auto_action(c)
			click = "остаться" if aa == "move" else CLICK_DOES[aa]
		elif _reachable().has(c):
			click = CLICK_DOES[_auto_action(c)] + " · за этот ход"
		elif not m.grid.path(me.pos, c, 999).is_empty():
			click = "проложить путь · дойдёте за %d хода" % m.eta(m.players[viewer], c)
	elif m.grid.get_cell(c) == Grid.Cell.WALL:
		click = ""
	var out := "[b][color=#f3d26a]%s[/color][/b]" % title
	if click != "":
		out += "\n[color=#e8c878]▸ Клик: %s[/color]" % click
	for w in warn:
		out += "\n[color=#f0a080]! %s[/color]" % w
	out += "\n[color=#b8ae96]%s[/color]" % "\n".join(facts)
	return out


func _wares(me: Dictionary) -> Array:
	return Content.ITEMS.keys().filter(func(k): return Content.ITEMS[k].side == me.role)


func _usable(me: Dictionary) -> Array:
	return ["oil", "cloak", "herb"].filter(func(k): return Content.ITEMS[k].side == me.role and (me.items[k] > 0 or order_extra.get("buy", "") == k))


func _cycle_use(me: Dictionary) -> void:
	var usable := _usable(me)
	usable.append("")
	var cur: String = order_extra.get("use", "")
	var nxt: String = usable[(usable.find(cur) + 1) % usable.size()]
	if nxt == "":
		order_extra.erase("use")
	else:
		order_extra.use = nxt


func _cycle_betray(me: Dictionary) -> void:
	if game_mode != "ffa" or me.role != Match.Role.HIDER:
		return
	var allies: Array = m.view_for(viewer).others.filter(func(o): return o.role == Match.Role.HIDER and not o.caught).map(func(o): return o.id)
	allies.append("")
	var cur: String = order_extra.get("betray", "")
	var nxt: String = allies[(allies.find(cur) + 1) % allies.size()]
	if nxt == "":
		order_extra.erase("betray")
	else:
		order_extra.betray = nxt


func verb_needs_stay(a: String) -> bool:
	return a in ["dig", "ritual", "hide", "douse", "ravage", "search", "rescue"]


## Приказ одной фразой: «Пройти 2 клетки и потушить огонь».
func _order_sentence(v: Dictionary, my_turn: bool) -> String:
	var me: Dictionary = v.me
	if m.phase == Match.Phase.OVER:
		return "Партия окончена"
	if me.caught:
		return "Вы — душа: кликните клетку — знак своим%s" % (" и морок искателю" if m.turn - m.players[viewer].get("mirage", -Match.MIRAGE_EVERY) >= Match.MIRAGE_EVERY else " (морок — через %d)" % (Match.MIRAGE_EVERY - m.turn + m.players[viewer].mirage))
	if m.phase == Match.Phase.ENCOUNTER:
		return "Встреча — выберите действие в окне"
	if not my_turn:
		return "Приказ отдан — ждём остальных"
	var parts: Array = []
	var n: int = maxi(0, m.grid.path(me.pos, target, 99).size() - 1)
	if n > 0:
		parts.append("пройти %d %s%s" % [n, ["клетку", "клетки", "клеток"][0 if n % 10 == 1 and n % 100 != 11 else (1 if n % 10 in [2, 3, 4] and not n % 100 in [12, 13, 14] else 2)], " рывком" if order_extra.get("sprint", false) else ""])
	elif verb_needs_stay(action):
		parts.append("остаться")
	var verb := {dig = ("искать " + Match.PART_ACC.get(m.loot_kind_at(target), "в тайнике")), ritual = _altar_verb(me, target) if action == "ritual" else "", ravage = "разорить алтарь", give = "передать детали", hide = "спрятаться", attack = "напасть", douse = "потушить огонь", search = "обыскать стог", trap = "поставить капкан", snare = "поставить силок", decoy = "бросить приманку", rescue = "выручить товарища"}
	if verb.has(action):
		var vtxt: String = verb[action]
		if action in ["search", "rescue", "douse"]:
			var md: Dictionary = Match.mode_info(action, order_extra.get("mode", {"search": "careful", "rescue": "sneak", "douse": "run", "ritual": "calm", "dig": "feel"}[action]))
			if not md.is_empty():
				vtxt += " (%s)" % md.name.to_lower()
		if action in ["snare", "decoy", "search", "trap"] and not order_extra.has(action):
			vtxt += " — кликните клетку для этого"
		parts.append(vtxt)
	for k in ["buy", "use"]:
		if order_extra.has(k):
			parts.append(("купить «%s»" if k == "buy" else "использовать «%s»") % Content.ITEMS[order_extra[k]].name)
	if order_extra.has("betray"):
		parts.append("выдать %s" % order_extra.betray)
	if parts.is_empty():
		return "Остаться на месте — кликните клетку, куда идти"
	var txt: String = parts[0] if parts.size() == 1 else ", ".join(parts.slice(0, -1)) + " и " + parts[-1]
	if course.x >= 0 and course != target:
		txt += " · к отмеченной цели ещё ~%d хода" % maxi(1, m.eta(m.players[viewer], course) - 1)
	return txt.substr(0, 1).to_upper() + txt.substr(1)


func _reachable() -> Dictionary:
	var p: Dictionary = m.players[viewer]
	return m.grid.reach(p.pos, m.speed(p, order_extra.get("sprint", false))) if _pending().has(viewer) else {}


func _confirm() -> void:
	if modal.visible:
		_close_modal()
		return
	if m.phase == Match.Phase.OVER:
		return
	if m.players[viewer].caught:
		_advance()
		return
	if not _pending().has(viewer):
		return
	var o := {move = target}
	o.merge(order_extra)
	var me_p: Dictionary = m.players[viewer]
	if me_p.role == Match.Role.HIDER and Match.carried(me_p) > 0:      # союзникам видно: «иду к этому алтарю»
		for aim_c in [target, course]:
			if aim_c.x >= 0 and m.tasks.any(func(t): return t.pos == aim_c and not t.done and not t.holy):
				o.intent = aim_c
				break
	if action in ["ritual", "hide", "attack", "douse", "dig"]:
		o[action] = true
	elif action == "give":
		o.give = _give_to(m.view_for(viewer))
	elif action == "ravage":
		o.douse = true
	elif action == "rescue":
		o.rescue = order_extra.get("mode", "sneak")
	elif action in ["snare", "decoy", "search", "trap"] and not order_extra.has(action):
		_feed("Сначала кликните клетку для «%s»." % ACTS[action].name, "·", COL.rust)
		_redraw()
		return
	var before := m.events.size()
	var err := m.submit(viewer, o)
	if err != "":
		_feed("Нельзя: " + err, "·", COL.rust)
		order_extra = {}
		action = "move"
	else:
		_collect(before)
	_advance()


# ---------- отрисовка: карта и кольцо фонаря (под светом) ----------

func _center(c: Vector2i) -> Vector2:
	return Vector2(c) * C + Vector2(C, C) / 2


func _h(a: int, b: int) -> float:
	return float(hash([a, b, m.seed_value]) % 10000) / 10000.0


func _draw_board() -> void:
	if tex.has("map"):
		# за краем поля — та же местность зеркально; туман и тьма слоёв продолжаются поверх, шва нет
		board.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR
		var tw := float(tex.map.get_width())
		board.draw_texture_rect_region(tex.map, Rect2(-MAPW, -MAPW, MAPW * 3, MAPW * 3), Rect2(-tw, -tw, tw * 3, tw * 3))
		board.draw_texture_rect(tex.map, Rect2(0, 0, MAPW, MAPW), false)
	else:
		_draw_flat_map()


func _draw_flat_map() -> void:
	board.draw_rect(Rect2(0, 0, MAPW, MAPW), COL.grass)
	for y in N:
		for x in N:
			var c := Vector2i(x, y)
			var r := Rect2(Vector2(c) * C, Vector2(C, C))
			match MAP[y][x]:
				"#": board.draw_rect(r.grow(-1), COL.roof)
				"~": board.draw_rect(r, COL.water)
				"r": board.draw_rect(r, Color(COL.risky, 0.8))
				"h":
					board.draw_circle(_center(c), C * 0.38, Color("#b08a4a"))
					board.draw_circle(_center(c) - Vector2(4, 4), C * 0.2, Color("#d2b06a"))
				"T":
					board.draw_circle(_center(c), C * 0.45, COL.tree)
					board.draw_circle(_center(c) - Vector2(5, 5), C * 0.25, COL.tree_hi)


# ---------- отрисовка: поверх света ----------

func _sprite(cv: CanvasItem, name: String, cell: Vector2i, angle: float, mod: Color, scale := 1.0, at := Vector2.INF) -> void:
	var c := _center(cell) if at == Vector2.INF else at
	if tex.has(name):
		var s := 56.0 * UNIT * scale       # спрайт запечён на 56 единиц концепта
		cv.draw_set_transform(c, angle)
		cv.draw_texture_rect(tex[name], Rect2(-s / 2, -s / 2, s, s), false, mod)
		cv.draw_set_transform(Vector2.ZERO)
		return
	match name:
		"footprint":
			cv.draw_circle(c + Vector2(-6, 4), 4, Color(0.07, 0.09, 0.06, mod.a * 0.85))
			cv.draw_circle(c + Vector2(6, -4), 4, Color(0.07, 0.09, 0.06, mod.a * 0.85))
		"task":
			cv.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(12, 0), c + Vector2(0, 14), c + Vector2(-12, 0)]), Color(COL.task, mod.a))
		"trap":
			cv.draw_arc(c, C * 0.28, 0, TAU, 12, COL.trap, 3.0)
		_:
			cv.draw_circle(c, C * 0.3, {seeker = COL.seeker, hider = COL.hider, soul = COL.soul}.get(name, COL.shop))


func _zone_rect(center: Vector2i, r: int) -> Rect2:
	var a := Vector2(center - Vector2i(r, r)).clamp(Vector2.ZERO, Vector2(N, N)) * C
	var b := Vector2(center + Vector2i(r + 1, r + 1)).clamp(Vector2.ZERO, Vector2(N, N)) * C
	return Rect2(a, b - a)


func _process(dt: float) -> void:
	if not m or not top:
		return
	var v := m.view_for(viewer)
	var busy := false
	# таймер фазы: истёк — отдаём текущий план (или выбор по умолчанию во встрече)
	var key := "%d:%d" % [m.turn, m.phase]
	if key != phase_key:
		phase_key = key
		phase_left = PHASE_TIME.get(m.phase, 20.0)
		free_cam = false
		advice = {}
		if m.phase == Match.Phase.ORDERS and _pending().has(viewer) and not m.players[viewer].caught:
			var arng := RandomNumberGenerator.new()
			arng.seed = hash([m.seed_value, m.turn])
			advice = Bots.seeker_order(m, viewer, arng, true) if m.players[viewer].role == Match.Role.SEEKER else Bots.hider_order(m, viewer, arng, true)
		_drama()
		_banner()
	if timer_on and anim.is_empty() and not (modal.visible and modal_choices.get_child_count() == 0):   # время идёт, когда поле готово
		if _pending().has(viewer) or not m.pending_encounter(viewer).is_empty():
			phase_left -= dt
			if phase_left <= 0.0:
				phase_left = 0.0
				if not m.pending_encounter(viewer).is_empty():
					_choose(Match.SEEKER_CHOICES[0] if m.players[viewer].role == Match.Role.SEEKER else Match.HIDER_CHOICES[0])
				else:
					if action in ["snare", "decoy", "search", "trap"] and not order_extra.has(action):
						action = "move"        # незавершённый приказ (клетка не выбрана) — отдаём только движение
					_confirm()
					_feed("Время вышло — ход отдан по текущему плану.", "⌛", COL.rust)
			if Engine.get_process_frames() % 10 == 0:
				_update_ui()
			ui.tbar.queue_redraw()
	# фишки идут по клеткам пути: разгон и торможение на весь путь, шаг-подскок на каждой клетке
	var now_s := Time.get_ticks_msec() / 1000.0
	for id in anim.keys():
		var a: Dictionary = anim[id]
		var k := clampf((now_s - a.t0) / a.dur, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 2.2)                 # сразу в путь, мягкое торможение в конце — без вязкого разгона
		var segs: int = a.pts.size() - 1
		var f := e * segs
		var si := mini(int(f), segs - 1)
		var u := f - si
		var p0: Vector2 = a.pts[si]
		var p1: Vector2 = a.pts[si + 1]
		disp[id] = p0.lerp(p1, u) + Vector2(0, -sin(u * PI) * C * 0.06 * (1.0 - k * 0.5))
		var dv := p1 - p0
		if dv.length() > 1.0:
			facing[id] = Vector2i(dv.sign()) if absf(dv.x) > absf(dv.y) * 2 or absf(dv.y) > absf(dv.x) * 2 else facing.get(id, Vector2i(0, -1))
		if k >= 1.0:
			disp[id] = a.pts[-1]
			anim.erase(id)
		busy = true
	if not peek and not free_cam:
		cam = disp.get(viewer, _center(m.players[viewer].pos))
	_camera()
	_unblock()
	if peek and Time.get_ticks_msec() > peek_until:
		peek = false
	var bn: float = 0.32 if v.band == "далеко" else (0.42 if v.band == "близко" else 0.5 + 0.2 * sin(Time.get_ticks_msec() / 160.0))
	fear.material.set_shader_parameter("k", bn)
	hud.queue_redraw()
	# зона сжимается плавно
	var zr: float = (v.zone.radius + 0.5) * C if v.zone.radius < 20 else 30.0 * C
	if zone_disp < 0:
		zone_disp = zr
	if absf(zone_disp - zr) > 0.5:
		zone_disp = lerpf(zone_disp, zr, minf(1.0, dt * 2.5))
		busy = true
	# молния
	if v.flash and flash_seen != m.turn:
		flash_seen = m.turn
		var tw := create_tween()
		tw.tween_property(flash_rect, "color:a", 0.75, 0.05)
		tw.tween_property(flash_rect, "color:a", 0.1, 0.12)
		tw.tween_property(flash_rect, "color:a", 0.55, 0.05)
		tw.tween_property(flash_rect, "color:a", 0.0, 0.6)
	for c in v.crows:
		if not crow_t.has(c):
			crow_t[c] = Time.get_ticks_msec()
	# дым гнётся по ветру
	for sm in get_tree().get_nodes_in_group("smoke"):
		sm.direction = Vector2(Vector2(v.wind) * 0.6 + Vector2(0, -1)).normalized()
	var lv := top.get_node_or_null("leaves")
	if lv:
		lv.direction = Vector2(v.wind)
	top.queue_redraw()                           # на поле всегда что-то живёт: флажок цели, итоги хода, огни; кадр слоя ~1 мс


const MINI_COL := {".": Color("#3c4a33"), ":": Color("#6b5a3c"), "b": Color("#6b5a3c"), "T": Color("#1f3328"), "#": Color("#5a3e2a"), "d": Color("#5a3e2a"), "~": Color("#25383e"), "f": Color("#3b5258"), "r": Color("#4a4a2c"), "h": Color("#8a7a4a")}


func _draw_mini() -> void:
	if not m:
		return
	var v := m.view_for(viewer)
	var c: Control = ui.mini
	var k: float = minf(c.size.x, c.size.y) / N
	c.draw_set_transform(Vector2((c.size.x - k * N) / 2, 0))
	for y in N:
		for x in N:
			var known: bool = seen.has(Vector2i(x, y))
			c.draw_rect(Rect2(Vector2(x, y) * k, Vector2(k, k)), MINI_COL.get(MAP[y][x], COL.grass) if known else Color("#141410"))
	var dot := func(p: Vector2i, col: Color, r: float) -> void: c.draw_circle((Vector2(p) + Vector2(0.5, 0.5)) * k, r, col)
	for t in v.tasks:
		dot.call(t.pos, Color("#f2ead6") if t.holy else (Color("#f08a3a") if t.done else Color("#8a8270")), k * (0.5 if t.done or t.holy else 0.38))
	for s in v.shops:
		c.draw_rect(Rect2(Vector2(s) * k + Vector2(1, 1), Vector2(k - 2, k - 2)), COL.shop)
	for p in v.alarms:
		dot.call(p, Color("#e0603a"), k * 0.5)
		c.draw_arc((Vector2(p) + Vector2(0.5, 0.5)) * k, k * 0.95, 0, TAU, 16, Color("#e0603a"), 1.5)
	for p in v.noises:
		c.draw_arc((Vector2(p) + Vector2(0.5, 0.5)) * k, k * 0.8, 0, TAU, 16, COL.paper, 1.2)
	for p in v.crows + v.barks:
		dot.call(p, COL.muted, k * 0.35)
	for o in v.others:
		dot.call(o.pos, COL.seeker if o.role == Match.Role.SEEKER else (COL.soul if o.caught else COL.hider), k * 0.42)
	dot.call(v.me.pos, Color.WHITE, k * 0.5)
	dot.call(v.me.pos, COL.seeker if v.me.role == Match.Role.SEEKER else COL.hider, k * 0.32)
	var vs := get_viewport_rect().size
	var a := -board.position / board.scale.x / C
	c.draw_rect(Rect2(a * k, vs / board.scale.x / C * k).intersection(Rect2(Vector2.ZERO, Vector2(k, k) * N)), Color(COL.paper, 0.8), false, 1.5)
	c.draw_set_transform(Vector2.ZERO)


func _mini_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var k: float = minf(ui.mini.size.x, ui.mini.size.y) / N
		cam = (ev.position - Vector2((ui.mini.size.x - k * N) / 2, 0)) / k * C
		peek = true
		peek_until = Time.get_ticks_msec() + 2500


const LOOT_COL := {candle = Color("#f3d26a"), bowl = Color("#d8955a"), sign = Color("#a8c98a")}


## Мазок кистью: сужается к концам, чуть изогнут.
func _brush(t: CanvasItem, a: Vector2, b: Vector2, col: Color, w: float) -> void:
	var n := (b - a).orthogonal().normalized() * (b - a).length() * 0.12
	var prev := a
	for i in range(1, 7):
		var f := i / 6.0
		var p := a.lerp(b, f) + n * sin(f * PI)
		t.draw_line(prev, p, col, maxf(0.8, w * sin((f - 0.08) * PI)), true)
		prev = p


## Подсказки прятуну мазками: где тайник с недостающим (ярче — ближе и по «Чутью») и святая земля для алтаря.
func _draw_hints(t: CanvasItem, v: Dictionary) -> void:
	var me: Dictionary = v.me
	var ms := Time.get_ticks_msec() / 1000.0
	if Match.carried(me) < Match.CARRY:
		var want: Array = ["candle", "bowl", "sign"].filter(func(k): return me[Match.FIELD[k]] <= 0)
		for y in range(me.pos.y - 5, me.pos.y + 6):
			for x in range(me.pos.x - 5, me.pos.x + 6):
				var c := Vector2i(x, y)
				var kind := m.loot_kind_at(c)
				if not kind in want or v.dug.has(c):
					continue
				var d := Grid.dist(c, me.pos)
				if d > 5:
					continue
				var hot: bool = not v.scent.is_empty() and v.scent.kind == kind and d >= int(v.scent.lo) and d <= int(v.scent.hi) and Match.direction(me.pos, c) == v.scent.dir
				var al: float = (0.55 + 0.25 * sin(ms * 2.5 + x + y)) if hot else 0.12 + 0.28 * (1.0 - d / 6.0)
				var cc := _center(c) + Vector2(C * 0.18, -C * 0.2)
				var col: Color = LOOT_COL[kind]
				_brush(t, cc + Vector2(-9, 5), cc + Vector2(9, -4), Color(col, al), 4.0 if hot else 2.5)
				if hot:
					_brush(t, cc + Vector2(-6, 10), cc + Vector2(7, 4), Color(col, al * 0.7), 2.5)
	if me.bowl + me.sign > 0:            # святая земля рядом — бледные косые мазки
		for y in range(me.pos.y - 6, me.pos.y + 7):
			for x in range(me.pos.x - 6, me.pos.x + 7):
				var c := Vector2i(x, y)
				if Grid.dist(c, me.pos) > 6 or m.altar_site(c) != "":
					continue
				var cc := _center(c)
				var al := 0.16 + 0.06 * sin(ms * 1.5 + x * 0.7 + y)
				_brush(t, cc + Vector2(-C * 0.3, C * 0.2), cc + Vector2(C * 0.25, -C * 0.25), Color(0.95, 0.9, 0.75, al), 2.0)
				_brush(t, cc + Vector2(-C * 0.1, C * 0.35), cc + Vector2(C * 0.35, -C * 0.05), Color(0.95, 0.9, 0.75, al * 0.7), 1.5)


## Указатели к важному за краем экрана: тревоги, шум обряда, огни, вороны, лай, знаки душ.
func _draw_pointers() -> void:
	if not m:
		return
	_draw_dice()
	var v := m.view_for(viewer)
	var vs := get_viewport_rect().size
	var me: Vector2i = v.me.pos
	var pts: Array = []
	for p in v.alarms:
		pts.append([p, Color("#e0603a"), "Тревога"])
	for t in v.tasks:
		if t.done:
			pts.append([t.pos, Color("#f08a3a"), ("Огонь · освятится через %d · путь %d" % [t.burn, t.eta]) if t.eta > 0 else "Огонь · %d" % t.burn])
	for p in v.noises:
		pts.append([p, COL.paper, "Шум обряда"])
	for p in v.crows:
		pts.append([p, COL.muted, "Вороны"])
	for p in v.barks:
		pts.append([p, COL.ochre, "Лай"])
	for p in v.signals:
		pts.append([p, COL.soul, "Знак души"])
	var inset := Rect2(safe.position + Vector2(70, 30), Vector2(safe.size.x - 140, minf(ui.mid.position.y, ui.left.position.y) - safe.position.y - 60))
	var placed: Array = []
	var k: float = board.scale.x
	var scr := func(c: Vector2i) -> Vector2: return board.position + _center(c) * k
	# путь пунктиром и рамка-уголки у цели хода
	if _pending().has(viewer) and target != me and not v.me.caught:
		var path := m.grid.path(me, target, 99)
		for i in range(1, path.size()):
			var a: Vector2 = scr.call(path[i - 1])
			var b: Vector2 = scr.call(path[i])
			var seg := (b - a)
			var steps := int(seg.length() / 9.0)
			for j in steps:
				if j % 2 == 0:
					hud.draw_line(a + seg * (float(j) / steps), a + seg * (float(j + 1) / steps), Color(COL.paper, 0.75), 2.0)
			if i < path.size() - 1:
				hud.draw_circle(b, 3.5, COL.paper)
		var tc: Vector2 = scr.call(target)
		var hs := C * k * 0.5
		for sx in [-1, 1]:
			for sy in [-1, 1]:
				var corner := tc + Vector2(sx, sy) * hs
				hud.draw_line(corner, corner - Vector2(sx * hs * 0.35, 0), COL.ochre.lightened(0.3), 2.0)
				hud.draw_line(corner, corner - Vector2(0, sy * hs * 0.35), COL.ochre.lightened(0.3), 2.0)
	# огни в кадре — подпись рядом: успеет ли искатель / сколько держать прятунам
	var reach := _reachable()
	for t in v.tasks:
		if not t.done:
			continue
		var fp: Vector2 = scr.call(t.pos)
		if not inset.grow(40).has_point(fp):
			continue
		var seeker: bool = v.me.role == Match.Role.SEEKER
		var head := ""
		var col := COL.ochre
		var sub := ""
		var plan := ""
		if seeker:                     # одна подпись у огня: срок, путь и риск — из view, как в правилах
			head = "Дойти за %d · до освящения %d" % [t.eta, t.burn] if t.eta > 0 else "Вы у огня · до освящения %d" % t.burn
			if t.eta > t.burn:
				sub = "не успеть — выберите другую цель"
				col = Color("#c9704f")
			elif t.eta == 0:
				sub = "стоя у огня — затоптать наверняка (E)"
			elif t.eta < t.burn:
				sub = "дойдёте с запасом — затопчете наверняка"
			else:
				var md: Dictionary = Match.mode_info("douse", "run")
				sub = "тушить на бегу: погаснет в %d%% случаев" % roundi(100.0 * Match.works_chance(m.roll_bonus(m.players[viewer], md.stat), md.dc))
			match t.get("plan", ""):          # развилка: оба порядка сравнены по настоящим приказам; риск броска — отдельной строкой
				"first", "after":
					plan = "сначала этот, потом второй огонь — успеете к обоим" if t.plan == "first" else "сначала второй огонь, потом этот — успеете к обоим"
					sub = "без бросков — наверняка" if t.odds >= 0.999 else "шанс погасить оба: %d%% (часть — на бегу)" % roundi(100.0 * t.odds)
					col = Color("#9cc78a") if t.plan == "first" else col
				"one":
					plan = "развилка: к обоим не успеть — этот потушите, второй освятится"
					col = Color("#e8c878")
		else:
			head = "Освятится через %d" % t.burn
			sub = ("ваш огонь — " if t.mine else "") + "уводите искателя; второй огонь в %d+ шагах пути — на 2 хода быстрее" % Match.ECHO_APART
		var lines: Array = ([plan] if plan != "" else []) + [sub]
		var tw: float = font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		for ln in lines:
			tw = maxf(tw, font_ui.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
		tw += 24
		var bh: float = 26.0 + 16.0 * lines.size()
		var left_side: bool = fp.x + C * k * 0.6 + tw > vs.x - 10
		var bx: float = fp.x - C * k * 0.6 - tw if left_side else fp.x + C * k * 0.6
		var box := Rect2(Vector2(bx, fp.y - bh / 2), Vector2(tw, bh))
		var st := _accent_style(Color(col, 0.8), 0)
		if left_side:
			st.border_width_left = 0
			st.border_width_right = 2
		hud.draw_style_box(st, box)
		hud.draw_line(fp + Vector2((-1 if left_side else 1) * C * k * 0.42, 0), Vector2(box.end.x if left_side else box.position.x, fp.y), Color(col, 0.6), 1.0)
		hud.draw_string(font, box.position + Vector2(12, 19), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col.lightened(0.25))
		for li in lines.size():
			hud.draw_string(font_ui, box.position + Vector2(12, 36 + 16 * li), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL.paper, 0.9 if li == 0 and plan != "" else 0.72))
	for it in pts:
		var sp: Vector2 = board.position + _center(it[0]) * board.scale.x
		if inset.grow(40).has_point(sp):
			continue
		var c := vs / 2
		var dir := (sp - c).normalized()
		var tt := INF                                  # луч из центра до рамки inset
		if dir.x != 0:
			tt = minf(tt, ((inset.end.x if dir.x > 0 else inset.position.x) - c.x) / dir.x)
		if dir.y != 0:
			tt = minf(tt, ((inset.end.y if dir.y > 0 else inset.position.y) - c.y) / dir.y)
		var at := c + dir * tt
		var col: Color = it[1]
		var text := "%s · %d кл." % [it[2], Grid.dist(it[0], me)]
		var w := font_ui.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 34
		var r := Rect2(at - Vector2(w / 2, 13), Vector2(w, 26))
		r.position = r.position.clamp(Vector2(4, 4), vs - r.size - Vector2(4, 4))
		var along := Vector2(0, 30) if absf(dir.x) > absf(dir.y) else Vector2(w + 6, 0)   # не класть указатели друг на друга
		var base := r.position
		for off in [1, -1, 2, -2, 3, -3, 4]:
			if not placed.any(func(x): return x.intersects(r)):
				break
			r.position = (base + along * off).clamp(Vector2(4, 4), vs - r.size - Vector2(4, 4))
		placed.append(r)
		var pst := _card_style(Color(0, 0, 0, 0), 0)
		pst.border_color = Color(col, 0.5)
		pst.set_corner_radius_all(13)
		hud.draw_style_box(pst, r)
		var ac: Vector2 = r.position + Vector2(14, 13)
		hud.draw_colored_polygon(PackedVector2Array([ac + dir * 7, ac + dir.rotated(2.4) * 6, ac + dir.rotated(-2.4) * 6]), col)
		hud.draw_string(font_ui, r.position + Vector2(26, 17), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col.lightened(0.2))


## Баннер смены фазы поверх поля.
func _banner() -> void:
	if not banner or m.phase == Match.Phase.OVER:
		return
	var txt: String = {Match.Phase.ORDERS: "Ход %d" % m.turn, Match.Phase.ENCOUNTER: "Встреча!"}.get(m.phase, "")
	var mine: bool = _pending().has(viewer) or not m.pending_encounter(viewer).is_empty()
	banner.text = txt + ("  —  ваш ход" if mine else "")
	banner.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.25)
	tw.tween_interval(0.9)
	tw.tween_property(banner, "modulate:a", 0.0, 0.5)


func _draw_top() -> void:
	var v := m.view_for(viewer)
	var me: Dictionary = v.me
	var t := top
	# зона хода: как в концепте — заливка .10/.05 и контур .6/.3, ближние ярче
	var reach := _reachable()
	for c in reach:
		var d := Grid.dist(c, me.pos)
		if d == 0:
			continue
		var near := 1.0 if d == 1 else 0.5
		var r := Rect2(Vector2(c) * C + Vector2(3, 3) * UNIT, Vector2(C, C) - Vector2(6, 6) * UNIT)
		t.draw_rect(r, Color8(240, 200, 130, int(255 * 0.10 * near)))
		t.draw_rect(r, Color8(240, 215, 160, int(255 * 0.6 * near)), false, 1.5 * UNIT)
	if not reach.is_empty() and target != me.pos:
		var r := Rect2(Vector2(target) * C + Vector2(3, 3) * UNIT, Vector2(C, C) - Vector2(6, 6) * UNIT)
		t.draw_rect(r, Color8(240, 200, 130, 70))
		t.draw_rect(r, Color("#f0d7a0"), false, 2.5)
	for tr in v.tracks:
		_sprite(t, "footprint", tr.pos, 0.0, Color(1, 1, 1, 0.25 + 0.75 * tr.strength), 0.75)
	for tk in v.tasks:
		if tk.work > 0 and not tk.done:      # обряд: сияние видно всем сквозь туман, дуга прогресса
			var pc := _center(tk.pos)
			var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 220.0)
			t.draw_circle(pc, C * 0.62, Color(COL.ochre, 0.18 * pulse))
			t.draw_arc(pc, C * 0.55, -PI / 2, -PI / 2 + TAU * float(tk.work) / v.task_work, 32, Color(COL.ochre, 0.95), 3.5, true)
			t.draw_arc(pc, C * 0.55, 0, TAU, 32, Color(COL.ochre, 0.25), 1.5, true)
		var whole := Match.complete(tk)
		_sprite(t, "task", tk.pos, 0.0, Color(1, 1, 1, 0.45 if tk.sealed > 0 else (1.0 if whole else 0.4)), 0.85 if whole else 0.6)
		if not tk.done and not tk.holy:        # стадии алтаря: чаша и оберег мазками, чего нет — пунктиром
			var ac := _center(tk.pos)
			var bc := Color("#d8955a") if tk.bowl else Color(COL.paper, 0.35)
			var sc := Color("#a8c98a") if tk.sign else Color(COL.paper, 0.35)
			t.draw_arc(ac + Vector2(-C * 0.22, C * 0.28), C * 0.13, 0.15, PI - 0.15, 10, bc, 3.0 if tk.bowl else 1.2, true)
			_brush(t, ac + Vector2(C * 0.16, C * 0.12), ac + Vector2(C * 0.3, C * 0.42), sc, 3.0 if tk.sign else 1.2)
			_brush(t, ac + Vector2(C * 0.32, C * 0.16), ac + Vector2(C * 0.14, C * 0.4), sc, 3.0 if tk.sign else 1.2)
		if tk.done:                           # огонь: мерцает, видно всем
			var ms := Time.get_ticks_msec() / 1000.0
			var fl := 0.92 + 0.08 * sin(ms * 11.0 + tk.pos.x) + 0.05 * sin(ms * 23.0 + tk.pos.y)
			t.draw_circle(_center(tk.pos), C * 0.7, Color(1.0, 0.55, 0.2, 0.16 * fl))
			_sprite(t, "fire", tk.pos, 0.06 * sin(ms * 7.0 + tk.pos.x), Color(1, 1, 1, 0.95), 0.75 * fl, _center(tk.pos) - Vector2(0, C * 0.12))
		elif tk.holy:                         # освящён: ровный белый огонь
			var ms := Time.get_ticks_msec() / 1000.0
			t.draw_circle(_center(tk.pos), C * 0.6, Color(1.0, 0.95, 0.8, 0.14 + 0.04 * sin(ms * 2.0)))
			_sprite(t, "fire", tk.pos, 0.0, Color(1.0, 1.0, 0.9, 0.9), 0.5, _center(tk.pos) - Vector2(0, C * 0.1))
			t.draw_string(font, _center(tk.pos) + Vector2(C * 0.26, C * 0.46), "✦", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL.paper)
		elif tk.sealed > 0:
			t.draw_arc(_center(tk.pos), C * 0.42, 0, TAU, 24, Color(COL.muted, 0.6), 1.5, true)
			t.draw_string(font, _center(tk.pos) + Vector2(C * 0.28, C * 0.46), "✕%d" % tk.sealed, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL.muted, 0.9))
	for x in v.loose:                       # выроненные детали — подобрать (прятун) или растоптать (искатель)
		var lc := _center(x.pos) + Vector2(-C * 0.25, C * 0.22)
		t.draw_circle(lc, 7.0, Color(0.05, 0.04, 0.03, 0.7))
		t.draw_circle(lc, 4.5, LOOT_COL[x.kind])
	for p in v.dug:                         # пустые тайники (видят прятуны)
		t.draw_line(_center(p) + Vector2(-7, -7), _center(p) + Vector2(7, 7), Color(COL.muted, 0.7), 2.0, true)
		t.draw_line(_center(p) + Vector2(7, -7), _center(p) + Vector2(-7, 7), Color(COL.muted, 0.7), 2.0, true)
	for s in v.shops:
		_sprite(t, "shop_seeker" if me.role == Match.Role.SEEKER else "shop_hider", s, 0.0, Color.WHITE, 0.9)
	for p in v.traps:
		_sprite(t, "trap", p, 0.0, Color.WHITE, 0.8)
	for p in v.decoys:
		_sprite(t, "decoy", p, 0.0, Color.WHITE, 0.7)
	for p in v.snares:                     # силок из genart
		_sprite(t, "snare", p, 0.0, Color.WHITE, 0.7)
	for c in v.ruined:                     # разворошённый стог: сено разбросано, укрытия нет
		var o := Vector2(c) * C
		t.draw_circle(o + Vector2(C, C) / 2, C * 0.42, Color(COL.ink, 0.45))
		for k in 14:
			var a := _h(c.x * 31 + k, c.y) * TAU
			var p0 := o + Vector2(C, C) / 2 + Vector2(_h(k, c.x) - 0.5, _h(c.y, k) - 0.5) * C * 0.9
			t.draw_line(p0, p0 + Vector2.from_angle(a) * C * 0.22, Color("#c9a65a", 0.85), 2.0, true)
	if v.cage.x >= 0:                      # клеть у старта искателя: пойманные ждут, товарищ рядом — выручит
		var o: Vector2 = Vector2(v.cage) * C + Vector2(C * 0.12, C * 0.12)
		var sz := C * 0.76
		t.draw_rect(Rect2(o, Vector2(sz, sz)), Color(COL.ink, 0.35))
		for k in 5:
			var x := o.x + sz * k / 4.0
			t.draw_line(Vector2(x, o.y), Vector2(x, o.y + sz), Color("#8a6a42"), 3.0, true)
		t.draw_rect(Rect2(o, Vector2(sz, sz)), Color("#a8844e"), false, 2.5)
		var who: String = ", ".join(v.caged) if not v.caged.is_empty() else "клеть"
		t.draw_string(font_ui, o + Vector2(-20, sz + 14), who, HORIZONTAL_ALIGNMENT_CENTER, sz + 40, 12, Color(COL.cold if not v.caged.is_empty() else COL.muted, 0.95))
	for x in v.searched:                   # пустой обыск: пунктир и номер хода
		var r := Rect2(Vector2(x.pos) * C + Vector2(5, 5), Vector2(C - 10, C - 10))
		t.draw_rect(r, Color(COL.paper, 0.35), false, 1.0)
		t.draw_string(font, r.position + Vector2(3, 12), "ход %d" % x.turn, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(COL.paper, 0.6))
	for p in crow_t.keys():                # вороны взлетают и улетают по ветру, хлопая крыльями
		var age: float = (Time.get_ticks_msec() - crow_t[p]) / 1000.0
		if age > 3.0 and not v.crows.has(p):
			crow_t.erase(p)
			continue
		for k in 3:
			var off := Vector2(-14 + k * 14, -6 * k) + (Vector2(v.wind) * 0.6 + Vector2(0, -1)) * C * minf(age, 2.5) * (0.7 + 0.2 * k)
			var flap := 0.7 + 0.3 * absf(sin(age * 14.0 + k))
			_sprite(t, "crow", p, Vector2(v.wind).angle() + PI / 2, Color(1, 1, 1, clampf(2.8 - age, 0.3, 1.0)), 0.42 * flap, _center(p) + off)
	for p in v.barks:                      # лай: дуги от будки
		var ms := Time.get_ticks_msec() / 1000.0
		for k in 3:
			var rr := C * (0.5 + fmod(ms * 0.8 + k * 0.33, 1.0) * 0.9)
			t.draw_arc(_center(p), rr, -0.9, 0.9, 12, Color(COL.ochre, 0.7 * (1.0 - fmod(ms * 0.8 + k * 0.33, 1.0))), 2.0, true)
			t.draw_arc(_center(p), rr, PI - 0.9, PI + 0.9, 12, Color(COL.ochre, 0.7 * (1.0 - fmod(ms * 0.8 + k * 0.33, 1.0))), 2.0, true)
	for o in v.others:
		_sprite(t, "soul" if o.caught else ("seeker" if o.role == Match.Role.SEEKER else "hider"), o.pos, _ang(o.id), Color(1, 1, 1, 0.8 if o.caught else 1.0), 1.0, disp.get(o.id, _center(o.pos)))
	_sprite(t, "soul" if me.caught else ("seeker" if me.role == Match.Role.SEEKER else "hider"), me.pos, _ang(viewer), Color.WHITE, 1.0, disp.get(viewer, _center(me.pos)))
	# метки событий
	for p in v.alarms:
		t.draw_arc(_center(p), C * 0.5, 0, TAU, 32, Color("#e0603a"), 3.0, true)
		t.draw_arc(_center(p), C * 0.62, 0, TAU, 32, Color(Color("#e0603a"), 0.4), 2.0, true)
	for p in v.noises:
		for k in 3:
			t.draw_arc(_center(p), C * (0.6 + k * 0.35), 0, TAU, 32, Color(COL.paper, 0.5 - k * 0.13), 1.5, true)
	for p in v.signals:
		t.draw_arc(_center(p), C * 0.4, 0, TAU, 24, COL.soul, 2.5, true)
	for k in ["trap", "decoy", "snare", "search"]:
		if order_extra.has(k):
			t.draw_arc(_center(order_extra[k]), C * 0.32, 0, TAU, 20, Color(COL.trap if k != "decoy" else COL.cold, 0.95), 2.5, true)
	if aim != "" and not order_extra.has(aim):  # куда можно применить: от клетки, куда идёте
		var from: Vector2i = me.pos if aim == "decoy" else target
		var reach_aim: int = me.decoy_reach if aim == "decoy" else 1
		var pulse := 0.45 + 0.25 * sin(Time.get_ticks_msec() / 200.0)
		for y in N:
			for x in N:
				var c := Vector2i(x, y)
				var d := Grid.dist(c, from)
				if d <= reach_aim and m.grid.passable(c) and not (aim in ["snare", "trap"] and d == 0):
					t.draw_rect(Rect2(Vector2(c) * C + Vector2(6, 6), Vector2(C - 12, C - 12)), Color(COL.trap if aim != "decoy" else COL.cold, pulse), false, 2.0)
	if v.me.role == Match.Role.HIDER and not v.me.caught:
		_draw_hints(t, v)
	for it in v.intents:                     # намерения союзников: «H2 зажжёт здесь» — развилка сговором
		var ic := _center(it.pos)
		var ms3 := Time.get_ticks_msec() / 1000.0
		for k in 12:
			var a0 := TAU * k / 12.0 + ms3 * 0.6
			t.draw_arc(ic, C * 0.46, a0, a0 + TAU / 24.0, 4, Color("#9cb8d8"), 2.5, true)
		var lbl := ("%s у алтаря — зажжёт" % it.id) if it.eta <= 0 else ("%s идёт сюда · ~%d %s" % [it.id, it.eta, "ход" if it.eta == 1 else "хода"])
		var lw2 := font_ui.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10
		var lp2 := ic + Vector2(-lw2 / 2, C * 0.5)
		t.draw_rect(Rect2(lp2, Vector2(lw2, 15)), Color(0.05, 0.06, 0.08, 0.85))
		t.draw_string(font_ui, lp2 + Vector2(5, 11), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#c8dcf0"))
	if goal.get("cell", Vector2i(-1, -1)).x >= 0 and not v.me.caught:     # цель шага: флажок и подпись
		var gc := _center(goal.cell)
		var bob := sin(Time.get_ticks_msec() / 420.0) * 3.0
		var top := gc + Vector2(0, -C * 0.62 + bob)
		t.draw_line(gc + Vector2(0, -C * 0.1), top, Color(COL.ochre, 0.9), 2.0, true)
		t.draw_colored_polygon(PackedVector2Array([top, top + Vector2(16, 5), top + Vector2(0, 10)]), Color("#f3d26a"))
		var lw := font_ui.get_string_size(goal.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14
		var pill := Rect2(top + Vector2(-lw / 2, -24), Vector2(lw, 18))
		t.draw_rect(pill, Color(0.06, 0.055, 0.045, 0.85))
		t.draw_rect(pill, Color(COL.ochre, 0.6), false, 1.0)
		t.draw_string(font_ui, pill.position + Vector2(7, 13), goal.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#f3e6c4"))
	var nowp := Time.get_ticks_msec() / 1000.0          # итоги хода: всплывают над героем стопкой и тают
	var stack := 0.0
	for pp in pops.duplicate():
		var age: float = nowp - pp.t0
		if age > 3.4:
			pops.erase(pp)
			continue
		if age < 0.0:
			continue
		var k := clampf(age / 0.35, 0.0, 1.0)
		var fade := 1.0 - clampf((age - 2.6) / 0.8, 0.0, 1.0)
		var rise := (1.0 - pow(1.0 - k, 3.0)) * C * 0.5
		var base: Vector2 = disp.get(viewer, _center(pp.pos)) + Vector2(0, -C * 0.7 - rise - stack)
		var w1 := font.get_string_size(pp.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var w2 := font_ui.get_string_size(pp.sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x if pp.sub != "" else 0.0
		var bw := maxf(w1, w2) + 22
		var bh := 30.0 if pp.sub == "" else 46.0
		var box := Rect2(base + Vector2(-bw / 2, -bh + 6), Vector2(bw, bh))
		stack += bh + 6
		var a := fade * k
		t.draw_rect(box, Color(PANEL_BG, PANEL_BG.a * a))
		t.draw_rect(box, Color(PANEL_LINE, PANEL_LINE.a * a), false, 1.0)
		t.draw_rect(Rect2(box.position, Vector2(2, bh)), Color(pp.col, a))
		t.draw_string(font, box.position + Vector2(12, 21), pp.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(pp.col.lightened(0.15), a))
		if pp.sub != "":
			t.draw_string(font_ui, box.position + Vector2(12, 38), pp.sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL.paper, 0.85 * a))
	if course.x >= 0 and _pending().has(viewer):        # дальний путь: пунктир до флажка
		if course_route.is_empty() or course_route[0] != v.me.pos or course_route[-1] != course:
			course_route = m.grid.path(v.me.pos, course, 999)
		var route := course_route
		for i in range(1, route.size()):
			if i % 2 == 0:
				t.draw_line(_center(route[i - 1]), _center(route[i]), Color(COL.paper, 0.35), 2.0, true)
		t.draw_circle(_center(course), C * 0.12, Color(COL.paper, 0.6))
	if advice.has("move") and _pending().has(viewer) and target != advice.move:   # совет хода — призрачная метка
		var ac := _center(advice.move)
		var ap := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 300.0)
		t.draw_rect(Rect2(Vector2(advice.move) * C + Vector2(4, 4), Vector2(C - 8, C - 8)), Color(COL.ochre, 0.18 * ap))
		for k in 16:
			var a0 := TAU * k / 16.0
			t.draw_arc(ac, C * 0.38, a0, a0 + TAU / 32.0, 4, Color(COL.ochre, ap), 3.5, true)
		t.draw_string(font_ui, ac + Vector2(-30, 8), "совет V", HORIZONTAL_ALIGNMENT_CENTER, 60, 13, Color(COL.ochre.lightened(0.3), ap))
	var z: Dictionary = v.zone
	if z.radius < 20 or zone_disp < 20 * C:
		t.draw_arc(_center(z.center), zone_disp, 0, TAU, 96, Color(COL.rust, 0.85), 2.5, true)
	if z.next < z.radius and z.shrink_in > 0 and z.shrink_in <= Match.ZONE_WARN:   # объявленное сужение: будущий круг пунктиром
		var nr: float = (z.next + 0.5) * C
		var a := 0.55 + 0.3 * sin(Time.get_ticks_msec() / 260.0)
		for k in 40:
			var a0 := TAU * k / 40.0
			t.draw_arc(_center(z.center), nr, a0, a0 + TAU / 80.0, 6, Color(COL.rust, a), 3.0, true)
		var lp := _center(z.center) + Vector2(0, -nr - 14)
		if z.radius >= 50:
			t.draw_string(font_ui, lp - Vector2(90, 0), "туман через %d" % z.shrink_in, HORIZONTAL_ALIGNMENT_CENTER, 180, 22, Color(COL.rust, 0.95))
		else:
			t.draw_string(font_ui, lp - Vector2(90, 0), "край на след. ходу", HORIZONTAL_ALIGNMENT_CENTER, 180, 13, Color(COL.rust, 0.8))
	if not me.caught and v.band != "":          # круг близости: теснее и горячее, когда соперник ближе
		var bc: Color = BAND_COL[v.band]
		var pulse := 1.0 if v.band != "рядом" else 0.65 + 0.35 * sin(Time.get_ticks_msec() / 160.0)
		var br: float = BAND_R[v.band] * C * (1.0 + 0.03 * sin(Time.get_ticks_msec() / 400.0))
		for k in 24:                            # пунктир
			var a0 := TAU * k / 24.0
			t.draw_arc(_center(me.pos), br, a0, a0 + TAU / 48.0, 6, Color(bc, 0.75 * pulse), 2.5 if v.band == "рядом" else 1.8, true)
	if hover.x >= 0:
		t.draw_rect(Rect2(Vector2(hover) * C + Vector2(1, 1), Vector2(C - 2, C - 2)), Color(1, 0.95, 0.85, 0.35), false, 1.0)
