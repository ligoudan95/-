@tool
extends RefCounted
class_name BattleGrid

const DIRECTIONS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
var bounds: Rect2i
var walls: Array[Vector2i]


func _init(map: EncounterDefinition) -> void:
	bounds = Rect2i(Vector2i.ZERO, map.board_size)
	walls = map.walls.duplicate()


func open(cell: Vector2i) -> bool:
	return bounds.has_point(cell) and not walls.has(cell)


static func distance(a: Vector2i, b: Vector2i) -> int:
	var delta := (b - a).abs()
	return delta.x + delta.y


# All walkable terrain costs one. FIFO insertion order resolves equal routes.
func paths(start: Vector2i, occupied: Dictionary, budget: int) -> Dictionary:
	var frontier := [start]
	var routes := {start: []}
	var index := 0
	while index < frontier.size():
		var cell: Vector2i = frontier[index]
		index += 1
		var route: Array = routes[cell]
		if route.size() >= budget:
			continue
		for direction: Vector2i in DIRECTIONS:
			var next := cell + direction
			if open(next) and not occupied.has(next) and not routes.has(next):
				routes[next] = route + [next]
				frontier.append(next)
	return routes


func via(start: Vector2i, points: Array, occupied: Dictionary, budget: int) -> Array:
	var route := []
	var current := start
	for point in points:
		if not point is Vector2i or current == point or start == point:
			return []
		var options := paths(current, occupied, budget - route.size())
		if not options.has(point):
			return []
		route.append_array(options[point])
		current = point
	return route


# Compare the next vertical/horizontal boundary times using integers. A tie
# crosses a corner and touches both side cells, in either traversal direction.
func visible(a: Vector2i, b: Vector2i) -> bool:
	if not open(a) or not open(b):
		return false
	var delta := (b - a).abs()
	var step := (b - a).sign()
	var cell := a
	var crossed := Vector2i.ZERO
	while cell != b:
		var tx := (2 * crossed.x + 1) * delta.y
		var ty := (2 * crossed.y + 1) * delta.x
		if tx == ty:
			if not open(cell + Vector2i(step.x, 0)) or not open(cell + Vector2i(0, step.y)):
				return false
		if tx <= ty:
			cell.x += step.x
			crossed.x += 1
		if ty <= tx:
			cell.y += step.y
			crossed.y += 1
		if not open(cell):
			return false
	return true
