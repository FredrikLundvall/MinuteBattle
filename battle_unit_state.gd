class_name BattleUnitState
extends RefCounted

# Units are circles of GameConfig.UNIT_RADIUS. Occupancy means overlapping footprints.


static func occupied(units: Array, point: Vector2, except_id: String) -> bool:
	for other in units:
		if other["id"] != except_id and other["pos"].distance_to(point) < 2.0 * GameConfig.UNIT_RADIUS - 0.0001:
			return true
	return false


# The first unit whose footprint covers the point, or an empty dictionary.
static func unit_at(units: Array, point: Vector2) -> Dictionary:
	for unit in units:
		if unit["pos"].distance_to(point) <= GameConfig.UNIT_RADIUS:
			return unit
	return {}


static func unit_by_id(units: Array, unit_id: String) -> Dictionary:
	for unit in units:
		if unit["id"] == unit_id:
			return unit
	return {}


static func unit_name(unit_id: String, snapshot: Array) -> String:
	var unit := unit_by_id(snapshot, unit_id)
	if unit.is_empty():
		return unit_id
	return "%s %s" % ["Blue" if unit["team"] == "player" else "Red", unit["kind"]]


static func projected_hp(unit: Dictionary, damage_by_target: Dictionary) -> int:
	if unit.is_empty():
		return 0
	return int(unit["hp"]) - int(damage_by_target.get(unit["id"], 0))


static func unit_at_projected(units: Array, point: Vector2, except_id: String, damage_by_target: Dictionary) -> Dictionary:
	for unit in units:
		if unit["id"] == except_id or unit["pos"].distance_to(point) > GameConfig.UNIT_RADIUS:
			continue
		if projected_hp(unit, damage_by_target) > 0:
			return unit
	return {}


static func occupied_by_living_unit(units: Array, point: Vector2, except_id: String, damage_by_target: Dictionary) -> bool:
	for unit in units:
		if unit["id"] == except_id or projected_hp(unit, damage_by_target) <= 0:
			continue
		if unit["pos"].distance_to(point) < 2.0 * GameConfig.UNIT_RADIUS - 0.0001:
			return true
	return false


static func copy_units(source: Array) -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for unit in source:
		copy.append(unit.duplicate(true))
	return copy


# Living units whose footprint the segment from origin to destination touches, nearest first.
# Each entry is {"unit": unit, "t": entry parameter along the segment}.
static func units_on_segment(
	units: Array,
	origin: Vector2,
	destination: Vector2,
	exclude_ids: Array,
	damage_by_target: Dictionary
) -> Array:
	var hits: Array = []
	for unit in units:
		if unit["id"] in exclude_ids or projected_hp(unit, damage_by_target) <= 0:
			continue
		var t := BattleGeometry.segment_circle_entry(origin, destination, unit["pos"], GameConfig.UNIT_RADIUS)
		if t >= 0.0:
			hits.append({"unit": unit, "t": t})
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t"] < b["t"])
	return hits


static func team_has_units(units: Array, team: String) -> bool:
	for unit in units:
		if unit["team"] == team:
			return true
	return false


static func total_hp(units: Array, team: String) -> int:
	var total := 0
	for unit in units:
		if unit["team"] == team:
			total += maxi(int(unit["hp"]), 0)
	return total


static func remove_unit(units: Array, unit_id: String) -> void:
	for index in range(units.size() - 1, -1, -1):
		if units[index]["id"] == unit_id:
			units.remove_at(index)
			return
