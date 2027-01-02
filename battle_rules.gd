class_name BattleRules
extends RefCounted

# Public facade over the focused rule modules, so callers keep using BattleRules.*:
# BattleGeometry (shapes, sight, arcs, routes), BattleUnitStats (unit stats and abilities),
# BattleUnitState (unit lookups and footprints), BattleOrderRules (order priority and copies),
# BattleVisibility (fog of war) and BattleActions (legal actions and candidate points).


static func morale_of(unit: Dictionary) -> int:
	return BattleUnitStats.morale_of(unit)


static func is_routing(unit: Dictionary) -> bool:
	return BattleUnitStats.is_routing(unit)


static func movement_range(unit: Dictionary) -> float:
	return BattleUnitStats.movement_range(unit)


static func movement_range_for(unit: Dictionary, keep_facing: bool) -> float:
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


static func attack_range(unit: Dictionary) -> float:
	return BattleUnitStats.attack_range(unit)


static func min_attack_range(unit: Dictionary) -> float:
	return BattleUnitStats.min_attack_range(unit)


static func in_attack_range(unit: Dictionary, from: Vector2, to: Vector2) -> bool:
	return BattleUnitStats.in_attack_range(unit, from, to)


static func attack_damage(unit: Dictionary) -> int:
	return BattleUnitStats.attack_damage(unit)


static func charge_range(unit: Dictionary) -> float:
	return BattleUnitStats.charge_range(unit)


static func can_charge(unit: Dictionary) -> bool:
	return BattleUnitStats.can_charge(unit)


static func can_defend(unit: Dictionary) -> bool:
	return BattleUnitStats.can_defend(unit)


static func allows_order(unit: Dictionary, order_kind: BattleOrder.Kind) -> bool:
	return BattleUnitStats.allows_order(unit, order_kind)


static func flee_destination(unit: Dictionary, units: Array, terrain: Array) -> Vector2:
	return BattleActions.flee_destination(unit, units, terrain)


static func facing_after_move(unit: Dictionary, destination: Vector2, terrain: Array, keep_facing: bool) -> float:
	return BattleActions.facing_after_move(unit, destination, terrain, keep_facing)


static func visible_enemy_ids(units: Array, team: String, terrain: Array) -> Dictionary:
	return BattleVisibility.visible_enemy_ids(units, team, terrain)


static func limit_orders(orders: Dictionary, limit: int, rng: RandomNumberGenerator) -> Dictionary:
	return BattleOrderRules.limit_orders(orders, limit, rng)


static func inside_board(point: Vector2, margin: float = 0.0) -> bool:
	return BattleGeometry.inside_board(point, margin)


static func point_name(point: Vector2) -> String:
	return BattleGeometry.point_name(point)


static func facing_name(facing: float) -> String:
	return BattleGeometry.facing_name(facing)


static func walk_path(origin: Vector2, destination: Vector2, terrain: Array) -> Array[Vector2]:
	return BattleGeometry.walk_path(origin, destination, terrain)


static func path_length(origin: Vector2, route: Array[Vector2], terrain: Array = []) -> float:
	return BattleGeometry.path_length(origin, route, terrain)


static func in_field_of_fire(origin: Vector2, facing: float, target: Vector2) -> bool:
	return BattleGeometry.in_field_of_fire(origin, facing, target)


static func sight_blocked(origin: Vector2, target: Vector2, terrain: Array, ignore: int = -1) -> bool:
	return BattleGeometry.sight_blocked(origin, target, terrain, ignore)


static func can_move_to(unit: Dictionary, point: Vector2, units: Array, terrain: Array, keep_facing: bool = false) -> bool:
	return BattleActions.can_move_to(unit, point, units, terrain, keep_facing)


static func can_charge_to(unit: Dictionary, destination: Vector2, terrain: Array) -> bool:
	return BattleActions.can_charge_to(unit, destination, terrain)


static func charge_stop_point(charger_pos: Vector2, target_pos: Vector2) -> Vector2:
	return BattleActions.charge_stop_point(charger_pos, target_pos)


static func can_attack_target(attacker: Dictionary, target: Dictionary, terrain: Array) -> bool:
	return BattleActions.can_attack_target(attacker, target, terrain)


static func can_fire_at_point(attacker: Dictionary, aim: Vector2, units: Array, terrain: Array) -> bool:
	return BattleActions.can_fire_at_point(attacker, aim, units, terrain)


static func enumerate_unit_actions(unit: Dictionary, units: Array, terrain: Array) -> Dictionary:
	return BattleActions.enumerate_unit_actions(unit, units, terrain)


static func occupied(units: Array, point: Vector2, except_id: String) -> bool:
	return BattleUnitState.occupied(units, point, except_id)


static func unit_at(units: Array, point: Vector2) -> Dictionary:
	return BattleUnitState.unit_at(units, point)


static func unit_by_id(units: Array, unit_id: String) -> Dictionary:
	return BattleUnitState.unit_by_id(units, unit_id)


static func unit_name(unit_id: String, snapshot: Array) -> String:
	return BattleUnitState.unit_name(unit_id, snapshot)


static func projected_hp(unit: Dictionary, damage_by_target: Dictionary) -> int:
	return BattleUnitState.projected_hp(unit, damage_by_target)


static func unit_at_projected(units: Array, point: Vector2, except_id: String, damage_by_target: Dictionary) -> Dictionary:
	return BattleUnitState.unit_at_projected(units, point, except_id, damage_by_target)


static func occupied_by_living_unit(units: Array, point: Vector2, except_id: String, damage_by_target: Dictionary) -> bool:
	return BattleUnitState.occupied_by_living_unit(units, point, except_id, damage_by_target)


static func units_on_segment(units: Array, origin: Vector2, destination: Vector2, exclude_ids: Array, damage_by_target: Dictionary) -> Array:
	return BattleUnitState.units_on_segment(units, origin, destination, exclude_ids, damage_by_target)


static func copy_units(source: Array) -> Array[Dictionary]:
	return BattleUnitState.copy_units(source)


static func copy_orders(source: Dictionary) -> Dictionary:
	return BattleOrderRules.copy_orders(source)


static func get_order(orders: Dictionary, unit_id: String) -> BattleOrder:
	return BattleOrderRules.get_order(orders, unit_id)


static func order_for(unit: Dictionary, player: Dictionary, enemy: Dictionary) -> BattleOrder:
	return BattleOrderRules.order_for(unit, player, enemy)


static func team_has_units(units: Array, team: String) -> bool:
	return BattleUnitState.team_has_units(units, team)


static func total_hp(units: Array, team: String) -> int:
	return BattleUnitState.total_hp(units, team)


static func remove_unit(units: Array, unit_id: String) -> void:
	BattleUnitState.remove_unit(units, unit_id)
