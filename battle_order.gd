class_name BattleOrder
extends RefCounted

enum Kind {
	NONE,
	MOVE,
	ATTACK,
	CHARGE,
	DEFEND,
	ROTATE,
	OVERWATCH,
}

var kind: Kind = Kind.NONE
# Destination of a move or charge, or the aim point of a ground shot (metres).
var target: Vector2 = Vector2.ZERO
var target_id: String = ""
# Half-distance move that keeps the unit's current facing.
var keep_facing: bool = false
# Facing (radians) a rotate order turns the unit to, at any angle.
var facing: float = 0.0


static func rotate_to(new_facing: float) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.ROTATE
	order.facing = wrapf(new_facing, -PI, PI)
	return order


static func move_to(point: Vector2, hold_facing: bool = false) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.MOVE
	order.target = point
	order.keep_facing = hold_facing
	return order


static func attack(unit_id: String) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.ATTACK
	order.target_id = unit_id
	return order


## Fires at a point (no unit targeted). A breaching unit damages a wall standing on that point.
static func attack_point(point: Vector2) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.ATTACK
	order.target = point
	return order


func is_ground_attack() -> bool:
	return kind == Kind.ATTACK and target_id.is_empty()


static func charge_to(point: Vector2) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.CHARGE
	order.target = point
	return order


static func simple(action_kind: Kind) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = action_kind
	return order


func duplicate_order() -> BattleOrder:
	var copy := BattleOrder.new()
	copy.kind = kind
	copy.target = target
	copy.target_id = target_id
	copy.keep_facing = keep_facing
	copy.facing = facing
	return copy


func type_name() -> String:
	match kind:
		Kind.MOVE:
			return "move"
		Kind.ATTACK:
			return "attack"
		Kind.CHARGE:
			return "charge"
		Kind.DEFEND:
			return "defend"
		Kind.ROTATE:
			return "rotate"
		Kind.OVERWATCH:
			return "overwatch"
	return ""


func is_empty() -> bool:
	return kind == Kind.NONE
