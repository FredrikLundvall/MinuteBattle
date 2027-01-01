class_name UnitTypes
extends RefCounted

# All per-unit-type data lives here. To add a unit type, add one entry to TYPES (see README "Extending").
# Every key is optional; missing keys fall back to DEFAULTS. Units keep only their "kind" string,
# so changing a number here changes every unit of that kind, including the AI's.
# Distances are metres; damage and HP are whole points.
#
# Keys:
#   label / short / glyph  - full name, log/inspector name, letter drawn on the unit token
#   weight, hp             - collision weight (momentum when shoving) and starting HP
#   move                   - metres per round (a March order covers half, keeping the facing)
#   attack_range           - maximum centre-to-centre reach; min_attack_range is the closest legal target
#   damage                 - damage of a normal Attack
#   reloads                - must spend rounds reloading after it fires (and leaves smoke behind)
#   reload_rounds          - rounds it spends reloading after firing (only if reloads)
#   penetration            - max units one shot hits along its line of fire (1 = normal attack)
#   penetration_falloff    - damage lost by each unit hit after the first by a penetrating shot
#   spikes                 - an attack that lands on an adjacent "spikeable" unit spikes it
#   spikeable              - can be spiked; a spiked unit can no longer attack
#   volley                 - fires a defensive volley at a charge hitting its front (needs reloads)
#   volley_damage          - damage of that volley
#   breaches_walls         - its shots can also damage walls (see Terrain "hp")
#   charge_factor          - charge range as a fraction of move; 0 means the unit cannot charge
#   charge_damage          - base damage of a charge impact (x1 front, x2 side, x3 rear)
#   can_overrun            - may be ordered onto an occupied square (rides through/over units)
#   counter_charge         - hit back when charged head-on and not defending
#   hedge                  - Defend order reflects front charges and reduces damage taken
#   actions                - order-menu action ids this type may use (see unit_actions.gd)
#   ai_charge_penalty      - how much the AI dislikes charging this type: {"front": x, "flank": y,
#                            "loaded_only": true to apply the front penalty only while it is loaded}
#   ai_idle                - what the AI does when it has nothing better: "defend" or "face_enemy"
const DEFAULTS := {
	"label": "Unit",
	"short": "Unit",
	"glyph": "?",
	"weight": 1,
	"hp": 4,
	"move": 30.0,
	"attack_range": 12.0,
	"min_attack_range": 0.0,
	"damage": 2,
	"reloads": false,
	"reload_rounds": 1,
	"penetration": 1,
	"penetration_falloff": 1,
	"spikes": false,
	"spikeable": false,
	"volley": false,
	"volley_damage": 2,
	"breaches_walls": false,
	"charge_factor": 0.0,
	"charge_damage": 2,
	"can_overrun": false,
	"counter_charge": false,
	"hedge": false,
	"actions": ["move", "half_move", "attack", "rotate_cw", "rotate_ccw", "hold"],
	"ai_charge_penalty": {"front": 0.0, "flank": 0.0, "loaded_only": false},
	"ai_idle": "face_enemy",
}

const TYPES := {
	"Pikemen": {
		"label": "Pikemen",
		"short": "Pike",
		"glyph": "P",
		"hedge": true,
		"actions": ["move", "half_move", "attack", "defend", "rotate_cw", "rotate_ccw", "hold"],
		"ai_charge_penalty": {"front": 3.5, "flank": 1.2, "loaded_only": false},
		"ai_idle": "defend",
	},
	"Musketeers": {
		"label": "Musketeers",
		"short": "Musk",
		"glyph": "S",
		"attack_range": 100.0,
		"reloads": true,
		"volley": true,
		"actions": ["move", "half_move", "attack", "overwatch", "rotate_cw", "rotate_ccw", "hold"],
		"ai_charge_penalty": {"front": 2.0, "flank": 0.0, "loaded_only": true},
	},
	"Cannon": {
		"label": "Cannon",
		"short": "Cannon",
		"glyph": "A",
		"weight": 3,
		"move": 0.0,
		"attack_range": 200.0,
		"min_attack_range": 30.0,
		"damage": 5,
		"reloads": true,
		"reload_rounds": 3,
		"penetration": 3,
		"penetration_falloff": 1,
		"breaches_walls": true,
		"spikeable": true,
		"actions": ["attack", "overwatch", "rotate_cw", "rotate_ccw", "hold"],
	},
	"LightGun": {
		"label": "Light Gun",
		"short": "Light gun",
		"glyph": "L",
		"weight": 2,
		"move": 20.0,
		"attack_range": 110.0,
		"min_attack_range": 20.0,
		"damage": 2,
		"reloads": true,
		"breaches_walls": true,
		"spikeable": true,
		"actions": ["move", "half_move", "attack", "overwatch", "rotate_cw", "rotate_ccw", "rotate_180", "hold"],
	},
	"Cavalry": {
		"label": "Cavalry",
		"short": "Cav",
		"glyph": "C",
		"weight": 2,
		"move": 80.0,
		"attack_range": 12.0,
		"charge_factor": 0.75,
		"can_overrun": true,
		"counter_charge": true,
		"spikes": true,
		"actions": ["move", "half_move", "attack", "charge", "rotate_cw", "rotate_ccw", "rotate_180", "hold"],
		"ai_charge_penalty": {"front": 2.5, "flank": 0.0, "loaded_only": false},
	},
}


static func stat(unit: Dictionary, key: String):
	return kind_stat(str(unit.get("kind", "")), key)


static func kind_stat(kind: String, key: String):
	var definition: Dictionary = TYPES.get(kind, {})
	return definition.get(key, DEFAULTS[key])


static func has_action(unit: Dictionary, action_id: String) -> bool:
	return action_id in stat(unit, "actions")
