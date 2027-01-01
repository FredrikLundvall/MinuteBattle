class_name BattleUnitStats
extends RefCounted


# Units created without morale fields (old tests, fresh spawns) count as steady and not routing.
static func morale_of(unit: Dictionary) -> int:
	return int(unit.get("morale", GameConfig.MAX_MORALE))


static func is_routing(unit: Dictionary) -> bool:
	return int(unit.get("routing", 0)) > 0


static func movement_range(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "move"))


static func movement_range_for(unit: Dictionary, keep_facing: bool) -> int:
	return floori(movement_range(unit) / 2.0) if keep_facing else movement_range(unit)


# Units that fire reload for a round afterwards; reloading = true in the unit dictionary blocks shooting.
static func needs_reload(unit: Dictionary) -> bool:
	return bool(UnitTypes.stat(unit, "reloads"))


static func is_reloading(unit: Dictionary) -> bool:
	return bool(unit.get("reloading", false))


static func reload_rounds(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "reload_rounds"))


# Rounds still to pass before the unit can fire again (0 when ready).
static func reload_left(unit: Dictionary) -> int:
	return int(unit.get("reload_left", 0))


static func penetration_hits(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "penetration"))


static func penetration_falloff(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "penetration_falloff"))


static func is_spiked(unit: Dictionary) -> bool:
	return bool(unit.get("spiked", false))


static func attack_range(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "attack_range"))


# Units such as cannons cannot hit targets that are too close.
static func min_attack_range(unit: Dictionary) -> int:
	return int(UnitTypes.stat(unit, "min_attack_range"))


static func in_attack_range(unit: Dictionary, from: Vector2i, to: Vector2i) -> bool:
	var distance := BattleGeometry.manhattan(from, to)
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
