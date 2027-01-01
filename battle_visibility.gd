class_name BattleVisibility
extends RefCounted


# A viewer sees a point within VISION_RANGE that no sight-blocking terrain hides.
static func can_see(viewer: Vector2, point: Vector2, terrain: Array) -> bool:
	return viewer.distance_to(point) <= GameConfig.VISION_RANGE and not BattleGeometry.sight_blocked(viewer, point, terrain)


static func team_sees_point(units: Array, team: String, point: Vector2, terrain: Array) -> bool:
	for unit in units:
		if unit["team"] == team and can_see(unit["pos"], point, terrain):
			return true
	return false


# IDs of the opposing units the given team can currently see.
static func visible_enemy_ids(units: Array, team: String, terrain: Array) -> Dictionary:
	var ids: Dictionary = {}
	for unit in units:
		if unit["team"] != team and team_sees_point(units, team, unit["pos"], terrain):
			ids[unit["id"]] = true
	return ids
