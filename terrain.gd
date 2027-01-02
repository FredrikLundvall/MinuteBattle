class_name Terrain
extends RefCounted

# Terrain is an Array of feature Dictionaries in metres. Every feature has a "type" (a key of TYPES)
# plus its shape:
#   wall   - "a", "b": segment ends; "damage_spots": [{"center", "damage"}] weakening circles from breaching fire
#            (overlapping circles add up; enough damage opens a hole, see BattleResolution)
#   forest - "rect": Rect2; blocks sight only for viewers and targets deeper than 10 m inside it
#   water  - "rect": Rect2; blocks movement and charges, not sight or shots
#   mud    - "rect": Rect2; slows movement inside it (GameConfig.MUD_SPEED_FACTOR), blocks nothing
#   smoke  - "center": circle of GameConfig.SMOKE_RADIUS; "rounds_left": rounds until it clears
# To add a terrain type, add an entry here and teach BattleGeometry about its shape.
const TYPES := {
	"wall": {
		"label": "Wall",
		"blocks_move": true,
		"hp": 15,
		"color": Color(0.30, 0.32, 0.31),
		"edge": Color(0.62, 0.65, 0.61),
		"glyph": "X",
	},
	"forest": {
		"label": "Forest",
		"blocks_move": false,
		"color": Color(0.14, 0.30, 0.17),
		"edge": Color(0.30, 0.55, 0.32),
		"glyph": "T",
	},
	"water": {
		"label": "Water",
		"blocks_move": true,
		"color": Color(0.12, 0.24, 0.42),
		"edge": Color(0.30, 0.50, 0.75),
		"glyph": "~",
	},
	"mud": {
		"label": "Mud",
		"blocks_move": false,
		"color": Color(0.36, 0.26, 0.16),
		"edge": Color(0.55, 0.42, 0.28),
		"glyph": "=",
	},
	"smoke": {
		"label": "Smoke",
		"blocks_move": false,
		"hidden_in_fog": true,
		"color": Color(0.58, 0.60, 0.58),
		"edge": Color(0.78, 0.80, 0.78),
		"glyph": "%",
	},
}


static func make_wall(a: Vector2, b: Vector2) -> Dictionary:
	return {"type": "wall", "a": a, "b": b, "damage_spots": []}


# Total damage of the weakening circles covering a point on a wall.
static func wall_damage_at(wall: Dictionary, point: Vector2) -> int:
	var total := 0
	for spot in wall["damage_spots"]:
		if spot["center"].distance_to(point) <= GameConfig.WALL_DAMAGE_RADIUS:
			total += int(spot["damage"])
	return total


# HP left at the weakest point of a wall.
static func wall_remaining_hp(wall: Dictionary) -> int:
	var worst := 0
	for spot in wall["damage_spots"]:
		worst = maxi(worst, wall_damage_at(wall, spot["center"]))
	return int(TYPES["wall"]["hp"]) - worst


static func make_area(type: String, rect: Rect2) -> Dictionary:
	return {"type": type, "rect": rect}


static func make_smoke(center: Vector2, rounds: int) -> Dictionary:
	return {"type": "smoke", "center": center, "rounds_left": rounds}
