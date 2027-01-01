class_name BattleVisibility
extends RefCounted


# Cells a team can currently see: within GameConfig.VISION_RANGE of one of its units with no wall in between.
static func visible_cells(
	units: Array[Dictionary],
	team: String,
	terrain: Dictionary,
	board_size: int,
	vision: int = GameConfig.VISION_RANGE
) -> Dictionary:
	var seen: Dictionary = {}
	for unit in units:
		if unit["team"] != team:
			continue
		var origin: Vector2i = unit["pos"]
		for y in range(maxi(0, origin.y - vision), mini(board_size, origin.y + vision + 1)):
			for x in range(maxi(0, origin.x - vision), mini(board_size, origin.x + vision + 1)):
				var cell := Vector2i(x, y)
				if seen.has(cell) or BattleGeometry.manhattan(origin, cell) > vision:
					continue
				if cell == origin or BattleGeometry.has_line_of_sight(origin, cell, terrain):
					seen[cell] = true
	return seen


# IDs of the opposing units standing on cells the given team can see.
static func visible_enemy_ids(
	units: Array[Dictionary],
	team: String,
	terrain: Dictionary,
	board_size: int
) -> Dictionary:
	var seen := visible_cells(units, team, terrain, board_size)
	var ids: Dictionary = {}
	for unit in units:
		if unit["team"] != team and seen.has(unit["pos"]):
			ids[unit["id"]] = true
	return ids
