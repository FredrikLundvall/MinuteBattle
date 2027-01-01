class_name BattleGeometry
extends RefCounted


static func manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


static func is_inside_board(cell: Vector2i, board_size: int) -> bool:
	return cell.x >= 0 and cell.x < board_size and cell.y >= 0 and cell.y < board_size


# Columns run A-Z, then AA, AB, ... for boards wider than 26.
static func column_name(x: int) -> String:
	if x < 26:
		return String.chr(65 + x)
	return String.chr(64 + floori(x / 26.0)) + String.chr(65 + x % 26)


static func cell_name(cell: Vector2i, board_size: int) -> String:
	return "%s%d" % [column_name(cell.x), board_size - cell.y]


static func facing_name(facing: Vector2i) -> String:
	if facing == Vector2i(0, -1):
		return "North"
	if facing == Vector2i(0, 1):
		return "South"
	if facing == Vector2i(-1, 0):
		return "West"
	if facing == Vector2i(1, 0):
		return "East"
	return "North"


static func rotate_facing_clockwise(facing: Vector2i) -> Vector2i:
	return Vector2i(-facing.y, facing.x)


static func rotate_facing_counterclockwise(facing: Vector2i) -> Vector2i:
	return Vector2i(facing.y, -facing.x)


static func facing_toward(origin: Vector2i, target: Vector2i, current_facing: Vector2i) -> Vector2i:
	var delta := target - origin
	if delta == Vector2i.ZERO:
		return current_facing
	if absi(delta.x) > absi(delta.y):
		return Vector2i(signi(delta.x), 0)
	if absi(delta.y) > absi(delta.x):
		return Vector2i(0, signi(delta.y))
	if delta.x != 0:
		return Vector2i(signi(delta.x), 0)
	return Vector2i(0, signi(delta.y))


static func movement_path(origin: Vector2i, destination: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var current := origin
	var horizontal_direction := 1 if destination.x > current.x else -1
	for _step in range(absi(destination.x - current.x)):
		current.x += horizontal_direction
		path.append(current)
	var vertical_direction := 1 if destination.y > current.y else -1
	for _step in range(absi(destination.y - current.y)):
		current.y += vertical_direction
		path.append(current)
	return path


# Shortest walkable route (4-neighbour steps, walls impassable; units do not block).
# Uses the straight horizontal-then-vertical route when it is clear. Empty if unreachable.
static func walk_path(
	origin: Vector2i,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int
) -> Array[Vector2i]:
	if origin == destination or Terrain.blocks_movement(terrain, destination):
		return []
	if is_path_clear(origin, destination, terrain):
		return movement_path(origin, destination)
	var came_from := {origin: origin}
	var queue: Array[Vector2i] = [origin]
	var head := 0
	var directions: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < queue.size():
		var current := queue[head]
		head += 1
		if current == destination:
			break
		for direction in directions:
			var next := current + direction
			if came_from.has(next) or not is_inside_board(next, board_size) or Terrain.blocks_movement(terrain, next):
				continue
			came_from[next] = current
			queue.append(next)
	if not came_from.has(destination):
		return []
	var path: Array[Vector2i] = []
	var step := destination
	while step != origin:
		path.push_front(step)
		step = came_from[step]
	return path


static func is_path_clear(
	origin: Vector2i,
	destination: Vector2i,
	terrain: Dictionary
) -> bool:
	for cell in movement_path(origin, destination):
		if Terrain.blocks_movement(terrain, cell):
			return false
	return true


static func is_in_field_of_fire(origin: Vector2i, target: Vector2i, facing: Vector2i) -> bool:
	var to_target := Vector2(target - origin)
	if to_target == Vector2.ZERO:
		return false
	return Vector2(facing).normalized().dot(to_target.normalized()) >= cos(PI / 4.0) - 0.0001


static func count_squares_moved_inside_field_of_fire(
	origin: Vector2i,
	destination: Vector2i,
	fire_origin: Vector2i,
	facing: Vector2i
) -> int:
	var exposed_squares := 0
	for cell in movement_path(origin, destination):
		if is_in_field_of_fire(fire_origin, cell, facing):
			exposed_squares += 1
	return exposed_squares


static func chance_of_full_damage(exposed_squares: int) -> float:
	return 1.0 - pow(0.5, exposed_squares)


# True when the straight line between two cell centers crosses no wall cell
# (the origin and destination cells themselves are ignored).
static func has_line_of_sight(
	origin: Vector2i,
	destination: Vector2i,
	terrain: Dictionary
) -> bool:
	if not Terrain.has_sight_blockers(terrain):
		return true
	var start := Vector2(origin) + Vector2(0.5, 0.5)
	var end := Vector2(destination) + Vector2(0.5, 0.5)
	var steps := 64
	for i in range(1, steps):
		var point := start.lerp(end, float(i) / steps)
		var cell := Vector2i(floori(point.x), floori(point.y))
		if cell != origin and cell != destination and Terrain.blocks_sight(terrain, cell):
			return false
	return true


# Cells crossed by the line of fire from origin to destination, in order, excluding origin.
# Samples the same line as has_line_of_sight().
static func line_of_fire_cells(origin: Vector2i, destination: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var start := Vector2(origin) + Vector2(0.5, 0.5)
	var end := Vector2(destination) + Vector2(0.5, 0.5)
	var steps := 64
	for i in range(1, steps + 1):
		var point := start.lerp(end, float(i) / steps)
		var cell := Vector2i(floori(point.x), floori(point.y))
		if cell != origin and not cells.has(cell):
			cells.append(cell)
	return cells
