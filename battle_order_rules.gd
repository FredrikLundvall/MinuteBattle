class_name BattleOrderRules
extends RefCounted


static func order_priority(order: BattleOrder) -> int:
	match order.kind:
		BattleOrder.Kind.CHARGE:
			return 5
		BattleOrder.Kind.ATTACK:
			return 4
		BattleOrder.Kind.MOVE:
			return 3
		BattleOrder.Kind.DEFEND, BattleOrder.Kind.OVERWATCH:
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
	if not BattleUnitStats.allows_order(unit, order.kind):
		return BattleOrder.new()
	return order
