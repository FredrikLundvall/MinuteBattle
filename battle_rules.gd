class_name BattleRules
extends RefCounted

# Public facade over the focused rule modules, so callers keep using BattleRules.*:
# BattleGeometry (cells, facing, paths, sight), BattleUnitStats (unit stats and abilities),
# BattleUnitState (unit and order lookups), BattleOrderRules (order priority and copies),
# BattleVisibility (fog of war) and BattleActions (legal actions and movement checks).


static func morale_of(unit: Dictionary) -> int:
	return BattleUnitStats.morale_of(unit)


static func is_routing(unit: Dictionary) -> bool:
	return BattleUnitStats.is_routing(unit)


static func flee_destination(
	unit: Dictionary,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> Vector2i:
	return BattleActions.flee_destination(unit, units, terrain, board_size)


static func visible_cells(
	units: Array[Dictionary],
	team: String,
	terrain: Dictionary,
	board_size: int,
	vision: int = GameConfig.VISION_RANGE
) -> Dictionary:
	return BattleVisibility.visible_cells(units, team, terrain, board_size, vision)


static func visible_enemy_ids(
	units: Array[Dictionary],
	team: String,
	terrain: Dictionary,
	board_size: int
) -> Dictionary:
	return BattleVisibility.visible_enemy_ids(units, team, terrain, board_size)


static func order_priority(order: BattleOrder) -> int:
	return BattleOrderRules.order_priority(order)


static func limit_orders(orders: Dictionary, limit: int, rng: RandomNumberGenerator) -> Dictionary:
	return BattleOrderRules.limit_orders(orders, limit, rng)


static func movement_range(unit: Dictionary) -> int:
	return BattleUnitStats.movement_range(unit)


static func movement_range_for(unit: Dictionary, keep_facing: bool) -> int:
	return BattleUnitStats.movement_range_for(unit, keep_facing)


static func needs_reload(unit: Dictionary) -> bool:
	return BattleUnitStats.needs_reload(unit)


static func is_reloading(unit: Dictionary) -> bool:
	return BattleUnitStats.is_reloading(unit)


static func reload_rounds(unit: Dictionary) -> int:
	return BattleUnitStats.reload_rounds(unit)


static func reload_left(unit: Dictionary) -> int:
	return BattleUnitStats.reload_left(unit)


static func penetration_hits(unit: Dictionary) -> int:
	return BattleUnitStats.penetration_hits(unit)


static func penetration_falloff(unit: Dictionary) -> int:
	return BattleUnitStats.penetration_falloff(unit)


static func is_spiked(unit: Dictionary) -> bool:
	return BattleUnitStats.is_spiked(unit)


static func attack_range(unit: Dictionary) -> int:
	return BattleUnitStats.attack_range(unit)


static func min_attack_range(unit: Dictionary) -> int:
	return BattleUnitStats.min_attack_range(unit)


static func in_attack_range(unit: Dictionary, from: Vector2i, to: Vector2i) -> bool:
	return BattleUnitStats.in_attack_range(unit, from, to)


static func attack_damage(unit: Dictionary) -> int:
	return BattleUnitStats.attack_damage(unit)


static func charge_range(unit: Dictionary) -> int:
	return BattleUnitStats.charge_range(unit)


static func can_charge(unit: Dictionary) -> bool:
	return BattleUnitStats.can_charge(unit)


static func can_defend(unit: Dictionary) -> bool:
	return BattleUnitStats.can_defend(unit)


static func allows_order(unit: Dictionary, order_kind: BattleOrder.Kind) -> bool:
	return BattleUnitStats.allows_order(unit, order_kind)


static func manhattan(a: Vector2i, b: Vector2i) -> int:
	return BattleGeometry.manhattan(a, b)


static func is_inside_board(cell: Vector2i, board_size: int) -> bool:
	return BattleGeometry.is_inside_board(cell, board_size)


static func column_name(x: int) -> String:
	return BattleGeometry.column_name(x)


static func cell_name(cell: Vector2i, board_size: int) -> String:
	return BattleGeometry.cell_name(cell, board_size)


static func facing_name(facing: Vector2i) -> String:
	return BattleGeometry.facing_name(facing)


static func rotate_facing_clockwise(facing: Vector2i) -> Vector2i:
	return BattleGeometry.rotate_facing_clockwise(facing)


static func rotate_facing_counterclockwise(facing: Vector2i) -> Vector2i:
	return BattleGeometry.rotate_facing_counterclockwise(facing)


static func facing_toward(origin: Vector2i, target: Vector2i, current_facing: Vector2i) -> Vector2i:
	return BattleGeometry.facing_toward(origin, target, current_facing)


static func facing_after_move(
	unit: Dictionary,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int,
	keep_facing: bool
) -> Vector2i:
	return BattleActions.facing_after_move(unit, destination, terrain, board_size, keep_facing)


static func movement_path(origin: Vector2i, destination: Vector2i) -> Array[Vector2i]:
	return BattleGeometry.movement_path(origin, destination)


static func walk_path(
	origin: Vector2i,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int
) -> Array[Vector2i]:
	return BattleGeometry.walk_path(origin, destination, terrain, board_size)


static func is_path_clear(origin: Vector2i, destination: Vector2i, terrain: Dictionary) -> bool:
	return BattleGeometry.is_path_clear(origin, destination, terrain)


static func is_in_field_of_fire(origin: Vector2i, target: Vector2i, facing: Vector2i) -> bool:
	return BattleGeometry.is_in_field_of_fire(origin, target, facing)


static func count_squares_moved_inside_field_of_fire(
	origin: Vector2i,
	destination: Vector2i,
	fire_origin: Vector2i,
	facing: Vector2i
) -> int:
	return BattleGeometry.count_squares_moved_inside_field_of_fire(origin, destination, fire_origin, facing)


static func chance_of_full_damage(exposed_squares: int) -> float:
	return BattleGeometry.chance_of_full_damage(exposed_squares)


static func can_move_to(
	unit: Dictionary,
	cell: Vector2i,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int,
	keep_facing: bool = false
) -> bool:
	return BattleActions.can_move_to(unit, cell, units, terrain, board_size, keep_facing)


static func can_charge_to(
	unit: Dictionary,
	destination: Vector2i,
	terrain: Dictionary,
	board_size: int
) -> bool:
	return BattleActions.can_charge_to(unit, destination, terrain, board_size)


static func has_line_of_sight(origin: Vector2i, destination: Vector2i, terrain: Dictionary) -> bool:
	return BattleGeometry.has_line_of_sight(origin, destination, terrain)


static func line_of_fire_cells(origin: Vector2i, destination: Vector2i) -> Array[Vector2i]:
	return BattleGeometry.line_of_fire_cells(origin, destination)


static func can_attack_target(attacker: Dictionary, target: Dictionary, terrain: Dictionary) -> bool:
	return BattleActions.can_attack_target(attacker, target, terrain)


static func can_fire_at_cell(
	attacker: Dictionary,
	cell: Vector2i,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> bool:
	return BattleActions.can_fire_at_cell(attacker, cell, units, terrain, board_size)


static func enumerate_unit_actions(
	unit: Dictionary,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int
) -> Dictionary:
	return BattleActions.enumerate_unit_actions(unit, units, terrain, board_size)


static func occupied(units: Array[Dictionary], cell: Vector2i, except_id: String) -> bool:
	return BattleUnitState.occupied(units, cell, except_id)


static func unit_at(units: Array[Dictionary], cell: Vector2i) -> Dictionary:
	return BattleUnitState.unit_at(units, cell)


static func unit_by_id(units: Array[Dictionary], unit_id: String) -> Dictionary:
	return BattleUnitState.unit_by_id(units, unit_id)


static func unit_name(unit_id: String, snapshot: Array[Dictionary]) -> String:
	return BattleUnitState.unit_name(unit_id, snapshot)


static func projected_hp(unit: Dictionary, damage_by_target: Dictionary) -> int:
	return BattleUnitState.projected_hp(unit, damage_by_target)


static func unit_at_projected(
	units: Array[Dictionary],
	cell: Vector2i,
	except_id: String,
	damage_by_target: Dictionary
) -> Dictionary:
	return BattleUnitState.unit_at_projected(units, cell, except_id, damage_by_target)


static func occupied_by_living_unit(
	units: Array[Dictionary],
	cell: Vector2i,
	except_id: String,
	damage_by_target: Dictionary
) -> bool:
	return BattleUnitState.occupied_by_living_unit(units, cell, except_id, damage_by_target)


static func copy_units(source: Array[Dictionary]) -> Array[Dictionary]:
	return BattleUnitState.copy_units(source)


static func copy_orders(source: Dictionary) -> Dictionary:
	return BattleOrderRules.copy_orders(source)


static func get_order(orders: Dictionary, unit_id: String) -> BattleOrder:
	return BattleOrderRules.get_order(orders, unit_id)


static func order_for(unit: Dictionary, player: Dictionary, enemy: Dictionary) -> BattleOrder:
	return BattleOrderRules.order_for(unit, player, enemy)


static func first_unit_on_attack_line(
	units: Array[Dictionary],
	origin: Vector2i,
	destination: Vector2i,
	attacker_id: String,
	intended_target_id: String,
	damage_by_target: Dictionary = {}
) -> Dictionary:
	return BattleUnitState.first_unit_on_attack_line(
		units, origin, destination, attacker_id, intended_target_id, damage_by_target
	)


static func team_has_units(units: Array[Dictionary], team: String) -> bool:
	return BattleUnitState.team_has_units(units, team)


static func total_hp(units: Array[Dictionary], team: String) -> int:
	return BattleUnitState.total_hp(units, team)


static func remove_unit(units: Array[Dictionary], unit_id: String) -> void:
	BattleUnitState.remove_unit(units, unit_id)
