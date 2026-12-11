extends RefCounted
## Сетка-локация: типы клеток, проходимость, достижимость за N шагов.

enum Cell { OPEN, COVER, RISKY, WALL, HIDE, FORD }   # HIDE — стог; FORD — брод: 3 шага, без следов и запаха

var w: int
var h: int
var cells := PackedInt32Array()


func _init(width := 12, height := 12) -> void:
	w = width
	h = height
	cells.resize(w * h)
	cells.fill(Cell.OPEN)


func inside(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < w and p.y < h


func get_cell(p: Vector2i) -> int:
	return cells[p.y * w + p.x]


func set_cell(p: Vector2i, c: int) -> void:
	cells[p.y * w + p.x] = c


func passable(p: Vector2i) -> bool:
	return inside(p) and get_cell(p) != Cell.WALL


static func dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Цена входа в клетку: под кронами и в буреломе — 2 шага (короткий путь лесом медленный, зато без следов).
func cost(p: Vector2i) -> int:
	var c := get_cell(p)
	if c == Cell.FORD:
		return 3
	return 2 if c == Cell.COVER or c == Cell.RISKY else 1


## Дейкстра в обход стен: {клетка: родитель} для всех клеток, куда хватит steps шагов.
## ponytail: линейный поиск минимума — поле 12×12; кучу — если карты станут большими.
func reach(from: Vector2i, steps: int) -> Dictionary:
	var parent := {from: from}
	var dist := {from: 0}
	var open: Array[Vector2i] = [from]
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if dist[open[i]] < dist[open[bi]]:
				bi = i
		var c: Vector2i = open.pop_at(bi)
		for d in DIRS:
			var n := c + d
			if not passable(n):
				continue
			var nd: int = dist[c] + cost(n)
			if nd <= steps and nd < dist.get(n, 1 << 30):
				dist[n] = nd
				parent[n] = c
				open.append(n)
	return parent


## Цена пути from→to в шагах (кроны 2, брод 3) или 1<<30, если пути нет.
func travel(from: Vector2i, to: Vector2i) -> int:
	var p := path(from, to, 999)
	if p.is_empty():
		return 1 << 30
	var sum := 0
	for i in range(1, p.size()):
		sum += cost(p[i])
	return sum


## Путь from→to (включая обе клетки) или пустой массив, если не дойти за steps.
func path(from: Vector2i, to: Vector2i, steps: int) -> Array[Vector2i]:
	var parent := reach(from, steps)
	var out: Array[Vector2i] = []
	if not parent.has(to):
		return out
	var c := to
	while c != from:
		out.push_front(c)
		c = parent[c]
	out.push_front(from)
	return out
