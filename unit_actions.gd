class_name UnitActions
extends RefCounted

# Registry of everything a unit can be ordered to do. The click-a-unit menu is built from this list,
# filtered by each unit type's "actions" in unit_types.gd.
#
# To add an action:
#   1. add a BattleOrder.Kind (battle_order.gd) and an ACTIONS entry here (plus ORDER_ACTION);
#   2. teach unavailable_reason() when it is impossible;
#   3. resolve it in battle_resolution.gd;
#   4. list its id in the "actions" of the unit types that may use it.
#
# Keys: label, order (BattleOrder.Kind), targeting ("point" pick a spot, "unit" pick a target unit,
# "none" applies at once), hint (status text shown when chosen).
const ACTIONS := {
	"move": {
		"label": "Move", "order": BattleOrder.Kind.MOVE, "targeting": "point",
		"hint": "Move: up to 30 m around obstacles, faces the direction it ends up walking; units that can overrun may target occupied spots.",
	},
	"half_move": {
		"label": "March", "order": BattleOrder.Kind.MOVE, "targeting": "point",
		"hint": "Flank march: up to half range, keeps the current facing; units that can overrun may target occupied spots.",
	},
	"attack": {
		"label": "Attack", "order": BattleOrder.Kind.ATTACK, "targeting": "unit",
		"hint": "Attack targets within range and the 90 degree firing arc are highlighted. Ranged units can also fire at open ground in that arc, and the shot carries on along its line; cannons and light guns can breach walls.",
	},
	"charge": {
		"label": "Charge", "order": BattleOrder.Kind.CHARGE, "targeting": "point",
		"hint": "Choose a charge destination within the firing arc and charge range.",
	},
	"defend": {
		"label": "Defend", "order": BattleOrder.Kind.DEFEND, "targeting": "none",
		"hint": "will defend. Change its order before locking if needed.",
	},
	"rotate_cw": {
		"label": "Rotate CW", "order": BattleOrder.Kind.ROTATE_CW, "targeting": "none",
		"hint": "will rotate 90 degrees clockwise.",
	},
	"rotate_ccw": {
		"label": "Rotate CCW", "order": BattleOrder.Kind.ROTATE_CCW, "targeting": "none",
		"hint": "will rotate 90 degrees counterclockwise.",
	},
	"rotate_180": {
		"label": "Rotate 180", "order": BattleOrder.Kind.ROTATE_180, "targeting": "none",
		"hint": "will rotate 180 degrees.",
	},
	"overwatch": {
		"label": "Overwatch", "order": BattleOrder.Kind.OVERWATCH, "targeting": "none",
		"hint": "will hold fire and shoot the nearest enemy that moves into its sight, range and firing arc this round.",
	},
	"hold": {
		"label": "Hold", "targeting": "none",
		"hint": "removes this unit's order and frees its command point.",
	},
}

# The action a BattleOrder.Kind needs permission for (move covers both Move and March).
const ORDER_ACTION := {
	BattleOrder.Kind.MOVE: "move",
	BattleOrder.Kind.ATTACK: "attack",
	BattleOrder.Kind.CHARGE: "charge",
	BattleOrder.Kind.DEFEND: "defend",
	BattleOrder.Kind.ROTATE_CW: "rotate_cw",
	BattleOrder.Kind.ROTATE_CCW: "rotate_ccw",
	BattleOrder.Kind.ROTATE_180: "rotate_180",
	BattleOrder.Kind.OVERWATCH: "overwatch",
}


# Empty string when the action can be ordered now, otherwise the reason it cannot.
# can_target is a Callable(unit, target) -> bool that decides whether a visible enemy may be attacked.
static func unavailable_reason(action_id: String, unit: Dictionary, units: Array, terrain: Array, can_target: Callable) -> String:
	match action_id:
		"overwatch":
			if BattleRules.is_spiked(unit):
				return "Spiked."
			if BattleRules.is_reloading(unit):
				return "Reloading."
			return ""
		"move", "half_move", "charge":
			var actions := BattleRules.enumerate_unit_actions(unit, units, terrain)
			var key := "charge_cells" if action_id == "charge" else ("half_move_cells" if action_id == "half_move" else "move_cells")
			if not actions[key].is_empty():
				return ""
			return "No charge destination in the firing arc." if action_id == "charge" else "No legal destination."
		"attack":
			if BattleRules.is_spiked(unit):
				return "Spiked."
			if BattleRules.is_reloading(unit):
				return "Reloading."
			for target in units:
				if target["team"] != unit["team"] and can_target.call(unit, target):
					return ""
			if _has_ground_shot(unit, units, terrain):
				return ""
			return "No visible enemy or open ground in range and firing arc."
	return ""


static func _has_ground_shot(unit: Dictionary, units: Array, terrain: Array) -> bool:
	if not BattleRules.needs_reload(unit):
		return false
	var near := BattleRules.min_attack_range(unit)
	var far := BattleRules.attack_range(unit)
	for step in range(-3, 4):
		for distance in [near, (near + far) * 0.5, far]:
			var aim: Vector2 = unit["pos"] + Vector2.from_angle(unit["facing"] + step * PI / 12.0) * distance
			if BattleRules.can_fire_at_point(unit, aim, units, terrain):
				return true
	return false
