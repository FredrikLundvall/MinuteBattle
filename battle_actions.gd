class_name BattleActions
extends RefCounted

# Legal moves, charges and shots in continuous space. Candidate points are sampled around a unit and at
# tactical spots, and each one is checked with the same rules that resolution uses.

const RING_STEPS := 16
const RING_FRACTIONS := [0.3333, 0.6667, 1.0]
const FLANK_OFFSET := 12.0


# Routing units run straight toward their home edge (Blue: bottom, Red: top), as far as they can.
static func flee_destination(unit: Dictionary, units: Array, terrain: Array) -> Vector2:
	var home := Vector2.DOWN if unit["team"] == "player" else Vector2.UP
	for distance in range(int(BattleUnitStats.movement_range(unit)), 0, -1):
		var point: Vector2 = unit["pos"] + home * float(distance)
		if can_move_to(unit, point, units, terrain):
			return point
	return unit["pos"]


# Normal moves face the direction of the last stretch walked; half-distance (keep_facing) moves keep the facing.
static func facing_after_move(unit: Dictionary, destination: Vector2, terrain: Array, keep_facing: bool) -> float:
	if keep_facing or destination.is_equal_approx(unit["pos"]):
		return unit["facing"]
	var route := BattleGeometry.walk_path(unit["pos"], destination, terrain)
	if route.is_empty():
		return (destination - unit["pos"]).angle()
	var previous: Vector2 = unit["pos"] if route.size() < 2 else route[route.size() - 2]
	return (route[route.size() - 1] - previous).angle()


static func can_move_to(unit: Dictionary, point: Vector2, units: Array, terrain: Array, keep_facing: bool = false) -> bool:
	if point.is_equal_approx(unit["pos"]):
		return false
	var route := BattleGeometry.walk_path(unit["pos"], point, terrain)
	if route.is_empty():
		return false
	if BattleGeometry.path_length(unit["pos"], route) > BattleUnitStats.movement_range_for(unit, keep_facing) + 0.001:
		return false
	return UnitTypes.stat(unit, "can_overrun") or not BattleUnitState.occupied(units, point, unit["id"])


# A charge is a straight line within charge range and the firing arc, with a clear swept footprint.
static func can_charge_to(unit: Dictionary, destination: Vector2, terrain: Array) -> bool:
	return (
		BattleUnitStats.can_charge(unit)
		and GameConfig.BOARD_RECT.has_point(destination)
		and not destination.is_equal_approx(unit["pos"])
		and unit["pos"].distance_to(destination) <= BattleUnitStats.charge_range(unit) + 0.001
		and BattleGeometry.in_field_of_fire(unit["pos"], unit["facing"], destination)
		and BattleGeometry.path_clear(unit["pos"], destination, terrain)
	)


# Where a charge on a target ends: just touching the target's footprint, on the charger's side.
static func charge_stop_point(charger_pos: Vector2, target_pos: Vector2) -> Vector2:
	var direction := (target_pos - charger_pos).normalized()
	return target_pos - direction * 2.0 * GameConfig.UNIT_RADIUS


static func can_attack_target(attacker: Dictionary, target: Dictionary, terrain: Array) -> bool:
	return (
		not BattleUnitStats.is_reloading(attacker)
		and not BattleUnitStats.is_spiked(attacker)
		and BattleUnitStats.in_attack_range(attacker, attacker["pos"], target["pos"])
		and BattleGeometry.in_field_of_fire(attacker["pos"], attacker["facing"], target["pos"])
		and not BattleGeometry.sight_blocked(attacker["pos"], target["pos"], terrain)
	)


# Ranged units may fire at open ground or at a wall they can breach, within range, arc and sight.
static func can_fire_at_point(attacker: Dictionary, aim: Vector2, units: Array, terrain: Array) -> bool:
	if not BattleUnitStats.needs_reload(attacker) or not GameConfig.BOARD_RECT.has_point(aim):
		return false
	if BattleUnitStats.is_reloading(attacker) or BattleUnitStats.is_spiked(attacker):
		return false
	if not BattleUnitState.unit_at(units, aim).is_empty():
		return false
	if not BattleUnitStats.in_attack_range(attacker, attacker["pos"], aim):
		return false
	if not BattleGeometry.in_field_of_fire(attacker["pos"], attacker["facing"], aim):
		return false
	var feature := BattleGeometry.feature_at(aim, terrain)
	var on_wall: bool = feature >= 0 and terrain[feature]["type"] == "wall"
	if feature >= 0 and not (on_wall and UnitTypes.stat(attacker, "breaches_walls")):
		return false
	return not BattleGeometry.sight_blocked(attacker["pos"], aim, terrain, feature if on_wall else -1)


# Candidate destinations: rings around the unit at three distances, the objective, flank points beside each
# opposing unit, and cover points beside each wall. Legality is checked by the caller.
static func sample_points(unit: Dictionary, opposing: Array, terrain: Array) -> Array[Vector2]:
	var points: Array[Vector2] = []
	var radius := BattleUnitStats.movement_range(unit)
	if radius > 0.0:
		for fraction in RING_FRACTIONS:
			for step in range(RING_STEPS):
				points.append(unit["pos"] + Vector2.from_angle(TAU * step / RING_STEPS) * radius * fraction)
	points.append(GameConfig.OBJECTIVE_POS)
	for other in opposing:
		for side in [-1.0, 1.0]:
			points.append(other["pos"] + Vector2.from_angle(other["facing"] + PI / 2.0) * side * FLANK_OFFSET)
	var cover := GameConfig.WALL_THICKNESS * 0.5 + GameConfig.UNIT_RADIUS + 2.0
	for feature in terrain:
		if feature["type"] == "wall":
			var a: Vector2 = feature["a"]
			var b: Vector2 = feature["b"]
			var normal := (b - a).orthogonal().normalized() * cover
			var middle := (a + b) * 0.5
			points.append(middle + normal)
			points.append(middle - normal)
	return points


# Everything a unit could order right now, for the AI and the unit inspector.
static func enumerate_unit_actions(unit: Dictionary, units: Array, terrain: Array) -> Dictionary:
	var move_cells: Array[Vector2] = []
	var half_move_cells: Array[Vector2] = []
	var charge_cells: Array[Vector2] = []
	var attack_targets: Array[Dictionary] = []
	var in_range_targets: Array[Dictionary] = []
	var opposing: Array[Dictionary] = []
	for other in units:
		if other["team"] != unit["team"]:
			opposing.append(other)

	if BattleUnitStats.movement_range(unit) > 0.0:
		for point in sample_points(unit, opposing, terrain):
			if can_move_to(unit, point, units, terrain):
				move_cells.append(point)
			if can_move_to(unit, point, units, terrain, true):
				half_move_cells.append(point)

	for target in opposing:
		if BattleUnitStats.in_attack_range(unit, unit["pos"], target["pos"]):
			in_range_targets.append(target)
			if can_attack_target(unit, target, terrain):
				attack_targets.append(target)
		var stop := charge_stop_point(unit["pos"], target["pos"])
		if can_charge_to(unit, stop, terrain):
			charge_cells.append(stop)

	var rotations: Array[BattleOrder.Kind] = []
	for kind in [BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180]:
		if BattleUnitStats.allows_order(unit, kind):
			rotations.append(kind)

	return {
		"move_cells": move_cells,
		"half_move_cells": half_move_cells,
		"charge_cells": charge_cells,
		"attack_targets": attack_targets,
		"in_range_targets": in_range_targets,
		"rotations": rotations,
		"can_defend": BattleUnitStats.can_defend(unit),
	}
