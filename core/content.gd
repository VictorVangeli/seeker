extends RefCounted
## Содержимое игры как данные: роли, предметы, перки. Новое — добавлением записи, без кода правил.
## ponytail: константы вместо .tres — переедут в ресурсы, когда появится редактор контента.

const SEEKER := 0
const HIDER := 1

const ROLES := {
	"hunter": {side = SEEKER, name = "Ищейка", text = "видит следы на клетку дальше, идёт по следу двухходовой давности", track_sight = 1, track_follow = 2},
	"warden": {side = SEEKER, name = "Сторож", text = "+1 капкан, капкан ловит и соседние клетки", trap = 1, trap_reach = 1},
	"brute": {side = SEEKER, name = "Силач", text = "+2 к силе", strength = 2},
	"swift": {side = HIDER, name = "Быстрый", text = "+1 к скорости", speed = 1},
	"quiet": {side = HIDER, name = "Тихий", text = "следы гаснут на ход раньше", track_life = -1},
	"sly": {side = HIDER, name = "Хитрый", text = "+1 приманка, приманка дальше", decoy = 1, decoy_reach = 2},
}

const ITEMS := {
	"trap": {side = SEEKER, price = 2, name = "Капкан", text = "ставится рядом, ловит и выдаёт прятуна"},
	"oil": {side = SEEKER, price = 3, name = "Масло", text = "+1 к кругу фонаря до конца раунда"},
	"decoy": {side = HIDER, price = 2, name = "Приманка", text = "ложный шум и ложный голос у искателя"},
	"cloak": {side = HIDER, price = 3, name = "Плащ", text = "2 хода без следов"},
	"herb": {side = HIDER, price = 1, name = "Трава", text = "снимает оглушение"},
	"snare": {side = HIDER, price = 2, name = "Силок", text = "ставится рядом, невидим искателю: попавший стоит ход и уязвим"},
}

const PERKS := [
	{id = "strength", side = -1, name = "+1 сила"},
	{id = "agility", side = -1, name = "+1 ловкость"},
	{id = "endurance", side = -1, name = "+2 выносливость"},
	{id = "sense", side = HIDER, name = "+1 чутьё"},
	{id = "lamp", side = SEEKER, name = "+1 к кругу фонаря"},
	{id = "tracker", side = SEEKER, name = "+1 к дальности следов"},
	{id = "voice", side = -1, name = "голоса точнее"},
]
