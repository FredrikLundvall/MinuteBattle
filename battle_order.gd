class_name BattleOrder
extends RefCounted

enum Kind {
	NONE,
	MOVE,
	ATTACK,
	CHARGE,
	DEFEND,
	ROTATE_CW,
	ROTATE_CCW,
	ROTATE_180,
	OVERWATCH,
}

var kind: Kind = Kind.NONE
var target: Vector2i = Vector2i.ZERO
var target_id: String = ""
# Half-distance move that keeps the unit's current facing.
var keep_facing: bool = false


static func move_to(cell: Vector2i, hold_facing: bool = false) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.MOVE
	order.target = cell
	order.keep_facing = hold_facing
	return order


static func attack(unit_id: String) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.ATTACK
	order.target_id = unit_id
	return order


## Fires at a square (no unit targeted). Walls on the square can be breached by breaches_walls units.
static func attack_cell(cell: Vector2i) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.ATTACK
	order.target = cell
	return order


func is_ground_attack() -> bool:
	return kind == Kind.ATTACK and target_id.is_empty()


static func charge_to(cell: Vector2i) -> BattleOrder:
	var order := BattleOrder.new()
	order.kind = Kind.CHARGE
	order.target = cell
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
		Kind.ROTATE_CW:
			return "rotate_cw"
		Kind.ROTATE_CCW:
			return "rotate_ccw"
		Kind.ROTATE_180:
			return "rotate_180"
		Kind.OVERWATCH:
			return "overwatch"
	return ""


func is_empty() -> bool:
	return kind == Kind.NONE
