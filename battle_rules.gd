class_name BattleRules
extends RefCounted



# Units created without morale fields (old tests, fresh spawns) count as steady and not routing.
static func morale_of(unit: Dictionary) -> int:
	return int(unit.get("morale", GameConfig.MAX_MORALE))


static func is_routing(unit: Dictionary) -> bool:
	return int(unit.get("routing", 0)) > 0


# Routing units run straight toward their home edge (Blue: bottom, Red: top), as far as they can.
static func flee_destination(
	unit: Dictionary,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> Vector2i:
	var home := Vector2i(0, 1) if unit["team"] == "player" else Vector2i(0, -1)
	for distance in range(movement_range(unit), 0, -1):
		var cell: Vector2i = unit["pos"] + home * distance
		if can_move_to(unit, cell, units, terrain, board_size) and not occupied(units, cell, unit["id"]):
			return cell
	return unit["pos"]


# Cells a team can currently see: within GameConfig.VISION_RANGE of one of its units with no wall in between.
static func visible_cells(
	units: Array[Dictionary],
	team: String,
	terrain: Dictionary,
	board_size: int,
	vision: int = GameConfig.VISION_RANGE
) -> Dictionary:
	var seen: Dictionary = {}
	for unit in units:
		if unit["team"] != team:
			continue
		var origin: Vector2i = unit["pos"]
		for y in range(maxi(0, origin.y - vision), mini(board_size, origin.y + vision + 1)):
			for x in range(maxi(0, origin.x - vision), mini(board_size, origin.x + vision + 1)):
				var cell := Vector2i(x, y)
				if seen.has(cell) or manhattan(origin, cell) > vision:
					continue
				if cell == origin or has_line_of_sight(origin, cell, terrain):
					seen[cell] = true
	return seen


# IDs of the opposing units standing on cells the given team can see.
static func visible_enemy_ids(
	units: Array[Dictionary],
	team: String,
	terrain: Dictionary,
	board_size: int
) -> Dictionary:
	var seen := visible_cells(units, team, terrain, board_size)
	var ids: Dictionary = {}
	for unit in units:
		if unit["team"] != team and seen.has(unit["pos"]):
			ids[unit["id"]] = true
	return ids


static func order_priority(order: BattleOrder) -> int:
	match order.kind:
		BattleOrder.Kind.CHARGE:
			return 5
		BattleOrder.Kind.ATTACK:
			return 4
		BattleOrder.Kind.MOVE:
			return 3
		BattleOrder.Kind.DEFEND:
			return 2
		BattleOrder.Kind.NONE:
			return 0
	return 1


# Keeps only the `limit` most important orders (used for the AI's command points).
static func limit_orders(orders: Dictionary, limit: int, rng: RandomNumberGenerator) -> Dictionary:
	var ranked: Array[Dictionary] = []
	for unit_id in orders:
		ranked.append({
			"id": unit_id,
			"score": float(order_priority(get_order(orders, unit_id))) + rng.randf_range(0.0, 0.9),
		})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])
	var limited: Dictionary = {}
	for index in range(mini(limit, ranked.size())):
		limited[ranked[index]["id"]] = orders[ranked[index]["id"]]
	return limited


static func movement_range(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "move"))


static func movement_range_for(unit: Dictionary, keep_facing: bool) -> int:
	return floori(movement_range(unit) / 2.0) if keep_facing else movement_range(unit)


# Units that fire reload for a round afterwards; reloading = true in the unit dictionary blocks shooting.
static func needs_reload(unit: Dictionary) -> bool:
	return bool(UnitTypes.stat(unit, "reloads"))


static func is_reloading(unit: Dictionary) -> bool:
	return bool(unit.get("reloading", false))


static func is_spiked(unit: Dictionary) -> bool:
	return bool(unit.get("spiked", false))


static func attack_range(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "attack_range"))


# Units such as cannons cannot hit targets that are too close.
static func min_attack_range(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "min_attack_range"))


static func in_attack_range(unit: Dictionary, from: Vector2i, to: Vector2i) -> bool:
	var distance := manhattan(from, to)
	return distance <= attack_range(unit) and distance >= min_attack_range(unit)


static func attack_damage(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "damage"))


static func charge_range(unit: Dictionary) -> int:
	return floori(movement_range(unit) * float(UnitTypes.stat(unit, "charge_factor")))


static func can_charge(unit: Dictionary) -> bool:
	return charge_range(unit) > 0


static func can_defend(unit: Dictionary) -> bool:
	return UnitTypes.has_action(unit, "defend")


# Whether the unit's type is allowed to be given this order at all (see UnitActions.ORDER_ACTION).
static func allows_order(unit: Dictionary, order_kind: BattleOrder.Kind) -> bool:
	var action_id: String = UnitActions.ORDER_ACTION.get(order_kind, "")
	return action_id.is_empty() or UnitTypes.has_action(unit, action_id)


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


# Normal moves face the direction of the last step walked; half-distance (keep_facing) moves keep the facing.
static func facing_after_move(
	unit: Dictionary,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int,
	keep_facing: bool
) -> Vector2i:
	if keep_facing or destination == unit["pos"]:
		return unit["facing"]
	var path := walk_path(unit["pos"], destination, terrain, board_size)
	if path.is_empty():
		return facing_toward(unit["pos"], destination, unit["facing"])
	var previous: Vector2i = unit["pos"] if path.size() < 2 else path[path.size() - 2]
	return path[path.size() - 1] - previous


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


static func can_move_to(
	unit: Dictionary,
	cell: Vector2i,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int,
	keep_facing: bool = false
) -> bool:
	if not is_inside_board(cell, board_size) or cell == unit["pos"]:
		return false
	var walk := walk_path(unit["pos"], cell, terrain, board_size)
	if walk.is_empty() or walk.size() > movement_range_for(unit, keep_facing):
		return false
	return UnitTypes.stat(unit, "can_overrun") or not occupied(units, cell, unit["id"])


static func can_charge_to(
	unit: Dictionary,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int
) -> bool:
	return (
		can_charge(unit)
		and is_inside_board(destination, board_size)
		and destination != unit["pos"]
		and manhattan(unit["pos"], destination) <= charge_range(unit)
		and is_in_field_of_fire(unit["pos"], destination, unit["facing"])
		and is_path_clear(unit["pos"], destination, terrain)
	)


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


static func can_attack_target(
	attacker: Dictionary,
	target: Dictionary,
	terrain: Dictionary
) -> bool:
	return (
		not is_reloading(attacker)
		and not is_spiked(attacker)
		and in_attack_range(attacker, attacker["pos"], target["pos"])
		and is_in_field_of_fire(attacker["pos"], target["pos"], attacker["facing"])
		and has_line_of_sight(attacker["pos"], target["pos"], terrain)
	)


static func enumerate_unit_actions(
	unit: Dictionary,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> Dictionary:
	var move_cells: Array[Vector2i] = []
	var half_move_cells: Array[Vector2i] = []
	var charge_cells: Array[Vector2i] = []
	var attack_targets: Array[Dictionary] = []
	var in_range_targets: Array[Dictionary] = []
	var target_team := "enemy" if unit["team"] == "player" else "player"

	for y in range(board_size):
		for x in range(board_size):
			var cell := Vector2i(x, y)
			if can_move_to(unit, cell, units, terrain, board_size):
				move_cells.append(cell)
			if can_move_to(unit, cell, units, terrain, board_size, true):
				half_move_cells.append(cell)
			if can_charge_to(unit, cell, terrain, board_size):
				charge_cells.append(cell)

	for target in units:
		if target["team"] != target_team:
			continue
		if in_attack_range(unit, unit["pos"], target["pos"]):
			in_range_targets.append(target)
			if can_attack_target(unit, target, terrain):
				attack_targets.append(target)

	var rotations: Array[BattleOrder.Kind] = []
	for kind in [BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180]:
		if allows_order(unit, kind):
			rotations.append(kind)

	return {
		"move_cells": move_cells,
		"half_move_cells": half_move_cells,
		"charge_cells": charge_cells,
		"attack_targets": attack_targets,
		"in_range_targets": in_range_targets,
		"rotations": rotations,
		"can_defend": can_defend(unit),
	}


static func occupied(units: Array[Dictionary], cell: Vector2i, except_id: String) -> bool:
	for other in units:
		if other["id"] != except_id and other["pos"] == cell:
			return true
	return false


static func unit_at(units: Array[Dictionary], cell: Vector2i) -> Dictionary:
	for unit in units:
		if unit["pos"] == cell:
			return unit
	return {}


static func unit_by_id(units: Array[Dictionary], unit_id: String) -> Dictionary:
	for unit in units:
		if unit["id"] == unit_id:
			return unit
	return {}


static func unit_name(unit_id: String, snapshot: Array[Dictionary]) -> String:
	var unit := unit_by_id(snapshot, unit_id)
	if unit.is_empty():
		return unit_id
	return "%s %s" % ["Blue" if unit["team"] == "player" else "Red", unit["kind"]]


static func projected_hp(unit: Dictionary, damage_by_target: Dictionary) -> int:
	if unit.is_empty():
		return 0
	return int(unit["hp"]) - int(damage_by_target.get(unit["id"], 0))


static func unit_at_projected(
	units: Array[Dictionary],
	cell: Vector2i,
	except_id: String,
	damage_by_target: Dictionary
) -> Dictionary:
	for unit in units:
		if unit["id"] == except_id or unit["pos"] != cell:
			continue
		if projected_hp(unit, damage_by_target) > 0:
			return unit
	return {}


static func occupied_by_living_unit(
	units: Array[Dictionary],
	cell: Vector2i,
	except_id: String,
	damage_by_target: Dictionary
) -> bool:
	return not unit_at_projected(units, cell, except_id, damage_by_target).is_empty()


static func copy_units(source: Array[Dictionary]) -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for unit in source:
		copy.append(unit.duplicate(true))
	return copy


static func copy_orders(source: Dictionary) -> Dictionary:
	var copy: Dictionary = {}
	for unit_id in source:
		var order: BattleOrder = source[unit_id]
		copy[unit_id] = order.duplicate_order()
	return copy


static func get_order(orders: Dictionary, unit_id: String) -> BattleOrder:
	var order = orders.get(unit_id)
	if order is BattleOrder:
		return order
	return BattleOrder.new()


static func order_for(unit: Dictionary, player: Dictionary, enemy: Dictionary) -> BattleOrder:
	var order := get_order(player if unit["team"] == "player" else enemy, unit["id"])
	if not allows_order(unit, order.kind):
		return BattleOrder.new()
	return order


static func first_unit_on_attack_line(
	units: Array[Dictionary],
	origin: Vector2i,
	destination: Vector2i,
	attacker_id: String,
	intended_target_id: String,
	damage_by_target: Dictionary = {}
) -> Dictionary:
	var line := destination - origin
	var line_length_squared: int = line.x * line.x + line.y * line.y
	var first_unit: Dictionary = {}
	var first_projection: int = line_length_squared + 1
	for unit in units:
		if unit["id"] == attacker_id or unit["id"] == intended_target_id:
			continue
		if projected_hp(unit, damage_by_target) <= 0:
			continue
		var offset: Vector2i = unit["pos"] - origin
		var projection: int = offset.x * line.x + offset.y * line.y
		if projection <= 0 or projection > line_length_squared:
			continue
		if offset.x * line.y - offset.y * line.x != 0:
			continue
		if projection < first_projection:
			first_projection = projection
			first_unit = unit
	return first_unit


static func team_has_units(units: Array[Dictionary], team: String) -> bool:
	for unit in units:
		if unit["team"] == team:
			return true
	return false


static func total_hp(units: Array[Dictionary], team: String) -> int:
	var total := 0
	for unit in units:
		if unit["team"] == team:
			total += maxi(int(unit["hp"]), 0)
	return total


static func remove_unit(units: Array[Dictionary], unit_id: String) -> void:
	for index in range(units.size() - 1, -1, -1):
		if units[index]["id"] == unit_id:
			units.remove_at(index)
			return
