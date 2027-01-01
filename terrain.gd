class_name Terrain
extends RefCounted

# Terrain is a Dictionary mapping Vector2i cell -> terrain id (a key of TYPES). Cells that are not
# in the dictionary are open ground. To add a terrain type, add an entry here, then (optionally)
# list it in GameConfig.TERRAIN_GENERATION so battles place it.
#
# Keys:
#   label         - shown in hints
#   blocks_move   - units cannot enter, walk through or charge through the cell
#   blocks_sight  - blocks line of sight for attacks and fog of war
#   color / edge  - placeholder fill and outline colours
#   glyph         - small mark drawn in the cell
#   hp            - damage a breaching weapon (see unit_types.gd breaches_walls) must deal to remove it
const TYPES := {
	"wall": {
		"label": "Wall",
		"blocks_move": true,
		"blocks_sight": true,
		"hp": 15,
		"color": Color(0.30, 0.32, 0.31),
		"edge": Color(0.62, 0.65, 0.61),
		"glyph": "X",
	},
	"forest": {
		"label": "Forest",
		"blocks_move": false,
		"blocks_sight": true,
		"color": Color(0.14, 0.30, 0.17),
		"edge": Color(0.30, 0.55, 0.32),
		"glyph": "T",
	},
	"water": {
		"label": "Water",
		"blocks_move": true,
		"blocks_sight": false,
		"color": Color(0.12, 0.24, 0.42),
		"edge": Color(0.30, 0.50, 0.75),
		"glyph": "~",
	},
	# Smoke from firing lasts two rounds: "smoke" turns into "smoke_fading" after one, then clears.
	"smoke": {
		"label": "Smoke",
		"blocks_move": false,
		"blocks_sight": true,
		"hidden_in_fog": true,
		"color": Color(0.58, 0.60, 0.58),
		"edge": Color(0.78, 0.80, 0.78),
		"glyph": "%",
	},
	"smoke_fading": {
		"label": "Thin smoke",
		"blocks_move": false,
		"blocks_sight": true,
		"hidden_in_fog": true,
		"color": Color(0.46, 0.48, 0.47),
		"edge": Color(0.66, 0.68, 0.66),
		"glyph": "·",
	},
}


static func type_at(terrain: Dictionary, cell: Vector2i) -> String:
	return terrain.get(cell, "")


static func blocks_movement(terrain: Dictionary, cell: Vector2i) -> bool:
	var id: String = terrain.get(cell, "")
	return not id.is_empty() and bool(TYPES[id].get("blocks_move", false))


static func blocks_sight(terrain: Dictionary, cell: Vector2i) -> bool:
	var id: String = terrain.get(cell, "")
	return not id.is_empty() and bool(TYPES[id].get("blocks_sight", false))


static func max_hp(id: String) -> int:
	return int(TYPES.get(id, {}).get("hp", 0))


static func has_sight_blockers(terrain: Dictionary) -> bool:
	for cell in terrain:
		if blocks_sight(terrain, cell):
			return true
	return false


# Convenience for tests and scenarios: {cell: id, ...} from a list of cells.
static func of(id: String, cells: Array) -> Dictionary:
	var terrain: Dictionary = {}
	for cell in cells:
		terrain[cell] = id
	return terrain
