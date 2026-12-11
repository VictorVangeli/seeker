extends RefCounted
## Сетка-локация: типы клеток, проходимость, достижимость за N шагов.

enum Cell { OPEN, COVER, RISKY, WALL, HIDE }   # HIDE — стог или куст, где можно спрятаться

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


## BFS в обход стен: {клетка: родитель} для всех клеток не дальше steps шагов.
func reach(from: Vector2i, steps: int) -> Dictionary:
	var parent := {from: from}
	var frontier: Array[Vector2i] = [from]
	for _i in steps:
		var next: Array[Vector2i] = []
		for c in frontier:
			for d in DIRS:
				var n := c + d
				if passable(n) and not parent.has(n):
					parent[n] = c
					next.append(n)
		frontier = next
	return parent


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
