class_name BattleUnitState
extends RefCounted


static func occupied(units: Array[Dictionary], cell: Vector2i, except_id: String) -> bool:
	for other in units:
		if other["id"] != except_id and other["pos"] == cell:
			return true
	return false


static func unit_at(units: Array[Dictionary], cell: Vector2i) -> Dictionary:
	for unit in units:
		if unit["pos"] == cell:
			return unit
	return {}


static func unit_by_id(units: Array[Dictionary], unit_id: String) -> Dictionary:
	for unit in units:
		if unit["id"] == unit_id:
			return unit
	return {}


static func unit_name(unit_id: String, snapshot: Array[Dictionary]) -> String:
	var unit := unit_by_id(snapshot, unit_id)
	if unit.is_empty():
		return unit_id
	return "%s %s" % ["Blue" if unit["team"] == "player" else "Red", unit["kind"]]


static func projected_hp(unit: Dictionary, damage_by_target: Dictionary) -> int:
	if unit.is_empty():
		return 0
	return int(unit["hp"]) - int(damage_by_target.get(unit["id"], 0))


static func unit_at_projected(
	units: Array[Dictionary],
	cell: Vector2i,
	except_id: String,
	damage_by_target: Dictionary
) -> Dictionary:
	for unit in units:
		if unit["id"] == except_id or unit["pos"] != cell:
			continue
		if projected_hp(unit, damage_by_target) > 0:
			return unit
	return {}


static func occupied_by_living_unit(
	units: Array[Dictionary],
	cell: Vector2i,
	except_id: String,
	damage_by_target: Dictionary
) -> bool:
	return not unit_at_projected(units, cell, except_id, damage_by_target).is_empty()


static func copy_units(source: Array[Dictionary]) -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for unit in source:
		copy.append(unit.duplicate(true))
	return copy


static func first_unit_on_attack_line(
	units: Array[Dictionary],
	origin: Vector2i,
	destination: Vector2i,
	attacker_id: String,
	intended_target_id: String,
	damage_by_target: Dictionary = {}
) -> Dictionary:
	var line := destination - origin
	var line_length_squared: int = line.x * line.x + line.y * line.y
	var first_unit: Dictionary = {}
	var first_projection: int = line_length_squared + 1
	for unit in units:
		if unit["id"] == attacker_id or unit["id"] == intended_target_id:
			continue
		if projected_hp(unit, damage_by_target) <= 0:
			continue
		var offset: Vector2i = unit["pos"] - origin
		var projection: int = offset.x * line.x + offset.y * line.y
		if projection <= 0 or projection > line_length_squared:
			continue
		if offset.x * line.y - offset.y * line.x != 0:
			continue
		if projection < first_projection:
			first_projection = projection
			first_unit = unit
	return first_unit


static func team_has_units(units: Array[Dictionary], team: String) -> bool:
	for unit in units:
		if unit["team"] == team:
			return true
	return false


static func total_hp(units: Array[Dictionary], team: String) -> int:
	var total := 0
	for unit in units:
		if unit["team"] == team:
			total += maxi(int(unit["hp"]), 0)
	return total


static func remove_unit(units: Array[Dictionary], unit_id: String) -> void:
	for index in range(units.size() - 1, -1, -1):
		if units[index]["id"] == unit_id:
			units.remove_at(index)
			return
