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
# Keys: label, order (BattleOrder.Kind), targeting ("cell" pick a square, "unit" pick a target unit,
# "none" applies at once), hint (status text shown when chosen).
const ACTIONS := {
	"move": {
		"label": "Move", "order": BattleOrder.Kind.MOVE, "targeting": "cell",
		"hint": "Move: full range, faces the last step walked; units that can overrun may target occupied squares.",
	},
	"half_move": {
		"label": "March", "order": BattleOrder.Kind.MOVE, "targeting": "cell",
		"hint": "Flank march: half range, keeps the current facing; units that can overrun may target occupied squares.",
	},
	"attack": {
		"label": "Attack", "order": BattleOrder.Kind.ATTACK, "targeting": "unit",
		"hint": "Attack targets within range and the facing arc (45 degrees either side) are highlighted. Ranged units can also fire at an empty square in that arc, and the shot carries on along its line; cannons and light guns can breach walls.",
	},
	"charge": {
		"label": "Charge", "order": BattleOrder.Kind.CHARGE, "targeting": "cell",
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
static func unavailable_reason(
	action_id: String,
	unit: Dictionary,
	units: Array[Dictionary],
	terrain: Dictionary,
	board_size: int,
	can_target: Callable
) -> String:
	match action_id:
		"overwatch":
			if BattleRules.is_spiked(unit):
				return "Spiked."
			if BattleRules.is_reloading(unit):
				return "Reloading."
			return ""
		"move", "half_move", "charge":
			var radius := BattleRules.movement_range(unit)
			var origin: Vector2i = unit["pos"]
			for dy in range(-radius, radius + 1):
				var span := radius - absi(dy)
				for dx in range(-span, span + 1):
					var cell := origin + Vector2i(dx, dy)
					if action_id == "charge":
						if BattleRules.can_charge_to(unit, cell, terrain, board_size):
							return ""
					elif BattleRules.can_move_to(unit, cell, units, terrain, board_size, action_id == "half_move"):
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
			for y in range(board_size):
				for x in range(board_size):
					if BattleRules.can_fire_at_cell(unit, Vector2i(x, y), units, terrain, board_size):
						return ""
			return "No visible enemy or empty square in range and firing arc."
	return ""
