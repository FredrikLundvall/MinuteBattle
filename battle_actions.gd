class_name BattleActions
extends RefCounted


# Routing units run straight toward their home edge (Blue: bottom, Red: top), as far as they can.
static func flee_destination(
	unit: Dictionary,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> Vector2i:
	var home := Vector2i(0, 1) if unit["team"] == "player" else Vector2i(0, -1)
	for distance in range(BattleUnitStats.movement_range(unit), 0, -1):
		var cell: Vector2i = unit["pos"] + home * distance
		if can_move_to(unit, cell, units, terrain, board_size) and not BattleUnitState.occupied(units, cell, unit["id"]):
			return cell
	return unit["pos"]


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
	var path := BattleGeometry.walk_path(unit["pos"], destination, terrain, board_size)
	if path.is_empty():
		return BattleGeometry.facing_toward(unit["pos"], destination, unit["facing"])
	var previous: Vector2i = unit["pos"] if path.size() < 2 else path[path.size() - 2]
	return path[path.size() - 1] - previous


static func can_move_to(
	unit: Dictionary,
	cell: Vector2i,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int,
	keep_facing: bool = false
) -> bool:
	if not BattleGeometry.is_inside_board(cell, board_size) or cell == unit["pos"]:
		return false
	var walk := BattleGeometry.walk_path(unit["pos"], cell, terrain, board_size)
	if walk.is_empty() or walk.size() > BattleUnitStats.movement_range_for(unit, keep_facing):
		return false
	return UnitTypes.stat(unit, "can_overrun") or not BattleUnitState.occupied(units, cell, unit["id"])


static func can_charge_to(
	unit: Dictionary,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int
) -> bool:
	return (
		BattleUnitStats.can_charge(unit)
		and BattleGeometry.is_inside_board(destination, board_size)
		and destination != unit["pos"]
		and BattleGeometry.manhattan(unit["pos"], destination) <= BattleUnitStats.charge_range(unit)
		and BattleGeometry.is_in_field_of_fire(unit["pos"], destination, unit["facing"])
		and BattleGeometry.is_path_clear(unit["pos"], destination, terrain)
	)


static func can_attack_target(
	attacker: Dictionary,
	target: Dictionary,
	terrain: Dictionary
) -> bool:
	return (
		not BattleUnitStats.is_reloading(attacker)
		and not BattleUnitStats.is_spiked(attacker)
		and BattleUnitStats.in_attack_range(attacker, attacker["pos"], target["pos"])
		and BattleGeometry.is_in_field_of_fire(attacker["pos"], target["pos"], attacker["facing"])
		and BattleGeometry.has_line_of_sight(attacker["pos"], target["pos"], terrain)
	)


static func can_fire_at_cell(
	attacker: Dictionary,
	cell: Vector2i,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> bool:
	# Only ranged units fire at squares; a square must be empty ground, or a breakable wall for breaches_walls units.
	if BattleUnitStats.attack_range(attacker) <= 1 or not BattleGeometry.is_inside_board(cell, board_size):
		return false
	if BattleUnitStats.is_reloading(attacker) or BattleUnitStats.is_spiked(attacker):
		return false
	if not BattleUnitState.unit_at(units, cell).is_empty():
		return false
	if not BattleUnitStats.in_attack_range(attacker, attacker["pos"], cell):
		return false
	if not BattleGeometry.is_in_field_of_fire(attacker["pos"], cell, attacker["facing"]):
		return false
	if not BattleGeometry.has_line_of_sight(attacker["pos"], cell, terrain):
		return false
	var terrain_id := Terrain.type_at(terrain, cell)
	if terrain_id.is_empty():
		return true
	return Terrain.max_hp(terrain_id) > 0 and UnitTypes.stat(attacker, "breaches_walls")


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
		if BattleUnitStats.in_attack_range(unit, unit["pos"], target["pos"]):
			in_range_targets.append(target)
			if can_attack_target(unit, target, terrain):
				attack_targets.append(target)

	var rotations: Array[BattleOrder.Kind] = []
	for kind in [BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180]:
		if BattleUnitStats.allows_order(unit, kind):
			rotations.append(kind)

	return {
		"move_cells": move_cells,
		"half_move_cells": half_move_cells,
		"charge_cells": charge_cells,
		"attack_targets": attack_targets,
		"in_range_targets": in_range_targets,
		"rotations": rotations,
		"can_defend": BattleUnitStats.can_defend(unit),
	}
