class_name GameConfig
extends RefCounted

# Central rules and balance numbers. Distances are metres and time is seconds.
# Per-unit-type stats live in unit_types.gd, terrain in terrain.gd and AI tuning in enemy_ai.gd.

# Battlefield: a continuous 300 x 300 m area. Blue deploys along the bottom edge, Red along the top.
const BOARD_SIZE := Vector2(300.0, 300.0)
const BOARD_RECT := Rect2(0.0, 0.0, 300.0, 300.0)
const OBJECTIVE_POS := Vector2(150.0, 150.0)
const OBJECTIVE_RADIUS := 15.0
const OBJECTIVE_ROUNDS_TO_WIN := 4

# Units may be dragged anywhere inside their own zone before round 1.
const DEPLOYMENT_ZONES := {
	"player": Rect2(0.0, 220.0, 300.0, 80.0),
	"enemy": Rect2(0.0, 0.0, 300.0, 80.0),
}
# Height of each side's starting line.
const HOME_Y := {"player": 290.0, "enemy": 10.0}

# Every unit is a circle of this radius. Two units may not overlap.
const UNIT_RADIUS := 4.5
# Units squeeze through terrain in a half-size formation, so terrain checks use this smaller radius.
const UNIT_TERRAIN_RADIUS := UNIT_RADIUS * 0.5
const WALL_THICKNESS := 8.0
# A breaching hit weakens a circle of this radius along the wall; overlapping circles add up.
const WALL_DAMAGE_RADIUS := 8.0
# Half-width of the gap a hole opens in a wall.
const WALL_HOLE_RADIUS := 7.0

# Each side may give orders to this many units per round (the rest hold position).
const COMMAND_POINTS := 4
const VISION_RANGE := 190.0
# Vision is a cone centred on the facing; this is the half-angle on each side (180 degrees in total).
const VISION_HALF_ARC := PI / 2.0
# Side length of the square cells used to draw the fog of war.
const FOG_CELL_SIZE := 5.0

# A round lasts ROUND_SECONDS and is simulated as SUBSTEPS fixed steps.
const ROUND_SECONDS := 15.0
const SUBSTEPS := 30

# A target is in the firing arc when it lies within this angle of the facing on either side.
const FIRING_HALF_ARC := PI / 4.0
# Shots leave smoke circles along the line of fire. Smoke lasts SMOKE_ROUNDS rounds.
const SMOKE_RADIUS := 15.0
const SMOKE_ROUNDS := 2
const SMOKE_SPAWN_DISTANCES := [10.0, 20.0, 30.0]
# Each battle rolls a random wind direction and speed (m/s); existing smoke drifts with it every round.
const WIND_MIN_SPEED := 0.3
const WIND_MAX_SPEED := 1.5
# Forest hides a target only from viewers and targets deeper than this from its edge.
const FOREST_EDGE_SIGHT := 10.0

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
const ROUT_NEIGHBOUR_RANGE := 40.0
const MORALE_RECOVERY := 10

# Army morale pool: 1 per HP lost, extra for routs and defeats; holding the objective drains the foe.
const ARMY_MORALE := 30
const ARMY_ROUT_LOSS := 4
const ARMY_DEFEAT_LOSS := 3
const ARMY_OBJECTIVE_DRAIN := 2

# Starting armies: one unit of each entry per side, placed on its home line at column x (metres).
const LINEUP := [
	{"kind": "Pikemen", "x": 75.0},
	{"kind": "LightGun", "x": 105.0},
	{"kind": "Musketeers", "x": 145.0},
	{"kind": "Cannon", "x": 185.0},
	{"kind": "Cavalry", "x": 225.0},
]

# Terrain placed at the start of each battle, in order. See main.gd _generate_terrain().
const TERRAIN_GENERATION := [
	{"type": "wall", "count": 2, "min_length": 40.0, "max_length": 100.0},
	{"type": "forest", "count": 2, "min_size": 30.0, "max_size": 60.0},
	{"type": "water", "count": 1, "min_size": 40.0, "max_size": 80.0},
	{"type": "mud", "count": 2, "min_size": 30.0, "max_size": 50.0},
]

# Movement speed multiplier for units standing in mud.
const MUD_SPEED_FACTOR := 0.5


static func in_deployment_zone(team: String, point: Vector2) -> bool:
	return DEPLOYMENT_ZONES[team].has_point(point)


static func spawn_units() -> Array[Dictionary]:
	var spawned: Array[Dictionary] = []
	for team in ["player", "enemy"]:
		var facing := -PI / 2.0 if team == "player" else PI / 2.0
		var counts: Dictionary = {}
		for entry in LINEUP:
			var kind: String = entry["kind"]
			counts[kind] = int(counts.get(kind, 0)) + 1
			spawned.append({
				"id": "%s_%s%d" % ["p" if team == "player" else "e", kind.to_lower(), counts[kind]],
				"team": team,
				"kind": kind,
				"weight": UnitTypes.kind_stat(kind, "weight"),
				"pos": Vector2(entry["x"], HOME_Y[team]),
				"facing": facing,
				"hp": UnitTypes.kind_stat(kind, "hp"),
			})
	return spawned
