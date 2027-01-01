class_name GameConfig
extends RefCounted

# Central rules and balance numbers. Per-unit-type stats live in unit_types.gd,
# terrain properties in terrain.gd and AI tuning in enemy_ai.gd.

# Board and scale (1 square = 10 m, 1 round = 15 s).
const BOARD_SIZE := 30
const OBJECTIVE := Vector2i(14, 14)
const OBJECTIVE_ROUNDS_TO_WIN := 4

# Each side may give orders to this many units per round (the rest hold position).
const COMMAND_POINTS := 4
const VISION_RANGE := 19

# Deployment zones: inclusive-start rectangles (x, y, width, height) in board cells, one per team.
# Units may be dragged anywhere inside their own zone before round 1; terrain may lie inside it.
const DEPLOYMENT_ZONES := {
	"player": Rect2i(0, 22, 30, 8),
	"enemy": Rect2i(0, 0, 30, 8),
}

# Starting armies: one unit of each entry per side, placed on its home edge at column x.
# Blue starts on the bottom edge facing north, Red on the top edge facing south.
const LINEUP := [
		{"kind": "Pikemen", "x": 7},
	{"kind": "LightGun", "x": 10},
	{"kind": "Musketeers", "x": 14},
	{"kind": "Cannon", "x": 18},
	{"kind": "Cavalry", "x": 22},
]

# Terrain placed at the start of each battle, in order. Cells are kept clear of the objective and
# spawn squares and away from earlier terrain. Add an entry to place more of a terrain type.
const TERRAIN_GENERATION := [
	{"type": "wall", "segments": 2, "min_length": 4, "max_length": 10},
	{"type": "forest", "segments": 2, "min_length": 3, "max_length": 6},
	{"type": "water", "segments": 1, "min_length": 4, "max_length": 8},
]

# Defend order: damage taken from attacks is reduced by this much (Pikemen hedge).
const DEFEND_REDUCTION := 1

# Morale (per unit, 0-100). A unit at 0 routs.
const MAX_MORALE := 100
const RALLY_MORALE := 30
const ROUT_ROUNDS := 2
const MORALE_PER_HP := 10
const FLANK_MORALE_HIT := 20
const REAR_MORALE_HIT := 40
const ROUT_NEIGHBOUR_HIT := 15
const ROUT_NEIGHBOUR_RANGE := 4
const MORALE_RECOVERY := 10

# Army morale pool: 1 per HP lost, extra for routs and defeats; holding the objective drains the foe.
const ARMY_MORALE := 30
const ARMY_ROUT_LOSS := 4
const ARMY_DEFEAT_LOSS := 3
const ARMY_OBJECTIVE_DRAIN := 2


static func in_deployment_zone(team: String, cell: Vector2i) -> bool:
	return DEPLOYMENT_ZONES[team].has_point(cell)


static func spawn_units() -> Array[Dictionary]:
	var spawned: Array[Dictionary] = []
	for team in ["player", "enemy"]:
		var home_row := BOARD_SIZE - 1 if team == "player" else 0
		var facing := Vector2i(0, -1) if team == "player" else Vector2i(0, 1)
		var counts: Dictionary = {}
		for entry in LINEUP:
			var kind: String = entry["kind"]
			counts[kind] = int(counts.get(kind, 0)) + 1
			spawned.append({
				"id": "%s_%s%d" % ["p" if team == "player" else "e", kind.to_lower(), counts[kind]],
				"team": team,
				"kind": kind,
				"weight": UnitTypes.kind_stat(kind, "weight"),
				"pos": Vector2i(entry["x"], home_row),
				"facing": facing,
				"hp": UnitTypes.kind_stat(kind, "hp"),
			})
	return spawned
