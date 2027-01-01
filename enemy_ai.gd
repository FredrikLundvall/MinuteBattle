class_name EnemyAI
extends RefCounted

# Red's planner. It only reads the round-start snapshot (through the same fog of war as the player),
# never the player's submitted orders. Tune behaviour via WEIGHTS and the per-type ai_* keys in
# unit_types.gd; change the decision order in generate_orders().
const WEIGHTS := {
	"charge_min_score": 2.5,        # a charge is only ordered when its score reaches this
	"kill_bonus": 3.0,              # extra charge score when it would kill
	"attack_wound_weight": 0.7,     # prefers shooting targets that are already hurt
	"attack_objective_bonus": 1.0,  # prefers targets standing on the objective
	"attack_jitter": 0.2,
	"charge_jitter": 0.2,
	"move_jitter": 0.25,
	"objective_distance": 0.2,      # position score per metre from the objective (lower is better)
	"objective_hold": 4.0,          # bonus for standing inside the objective circle
	"objective_leave_penalty": 3.0,
	"enemy_distance": 0.035,        # position score per metre from the nearest visible player unit
	"flank_bonus": 1.5,             # bonus per visible player unit whose facing the spot lies behind
	"occupied_penalty": 20.0,
	"threat_attack": 4.0,           # penalty for a spot a player unit could shoot
	"threat_charge": 6.0,           # penalty for a spot a player unit could charge
}


# Picks Red's starting spots inside its deployment zone. Each unit type has a preferred distance
# from the objective: Pikemen take the front, Cavalry the flanks, guns and Cannon the rear.
static func tactical_deployment(units: Array[Dictionary], terrain: Array, zone: Rect2, objective: Vector2) -> void:
	var taken: Array[Vector2] = []
	for unit in units:
		if unit["team"] == "player":
			taken.append(unit["pos"])
	for kind in ["Pikemen", "Cavalry", "Musketeers", "LightGun", "Cannon"]:
		for unit in units:
			if unit["team"] != "enemy" or unit["kind"] != kind:
				continue
			var best_point: Vector2 = unit["pos"]
			var best_score := INF
			var y := zone.position.y + 5.0
			while y <= zone.end.y - 5.0:
				var x := zone.position.x + 5.0
				while x <= zone.end.x - 5.0:
					var point := Vector2(x, y)
					x += 6.0
					if not BattleGeometry.position_clear(point, terrain) or _overlaps(point, taken):
						continue
					var score := _deployment_score(kind, point, objective)
					if score < best_score:
						best_score = score
						best_point = point
				y += 6.0
			unit["pos"] = best_point
			taken.append(best_point)


static func _overlaps(point: Vector2, taken: Array[Vector2]) -> bool:
	for other in taken:
		if other.distance_to(point) < 2.0 * GameConfig.UNIT_RADIUS:
			return true
	return false


static func _deployment_score(kind: String, point: Vector2, objective: Vector2) -> float:
	var distance := point.distance_to(objective)
	var centre := GameConfig.BOARD_SIZE.x / 2.0
	match kind:
		"Cavalry":
			return -absf(point.x - centre) * 0.1 + 0.03 * absf(distance - 100.0)
		"Musketeers":
			return absf(distance - 80.0)
		"LightGun":
			return absf(distance - 50.0)
		"Cannon":
			return absf(distance - 140.0) + 0.05 * point.y
	return distance


# context: {"terrain", "objective", "command_points", "rng"}
static func generate_orders(round_start: Array[Dictionary], context: Dictionary) -> Dictionary:
	var terrain: Array = context["terrain"]
	var objective: Vector2 = context["objective"]
	var rng: RandomNumberGenerator = context["rng"]
	var result: Dictionary = {}
	var player_units: Array[Dictionary] = []
	var seen := BattleRules.visible_enemy_ids(round_start, "enemy", terrain)
	for unit in round_start:
		if unit["team"] == "player" and seen.has(unit["id"]):
			player_units.append(unit)

	for enemy in round_start:
		if enemy["team"] != "enemy" or BattleRules.is_routing(enemy):
			continue
		var actions := BattleRules.enumerate_unit_actions(enemy, round_start, terrain)
		var attack_targets: Array[Dictionary] = actions["attack_targets"]
		var in_range_targets: Array[Dictionary] = actions["in_range_targets"]

		var best_charge: Dictionary = {}
		var best_charge_score := -INF
		for player in player_units:
			var stop := BattleRules.charge_stop_point(enemy["pos"], player["pos"])
			if not BattleRules.can_charge_to(enemy, stop, terrain):
				continue
			var score := _charge_score(enemy, player) + rng.randf_range(0.0, WEIGHTS["charge_jitter"])
			if score > best_charge_score:
				best_charge_score = score
				best_charge = player
		if not best_charge.is_empty() and best_charge_score >= WEIGHTS["charge_min_score"]:
			result[enemy["id"]] = BattleOrder.charge_to(BattleRules.charge_stop_point(enemy["pos"], best_charge["pos"]))
			continue

		if not attack_targets.is_empty():
			var best_target: Dictionary = attack_targets[0]
			var best_attack_score := -INF
			for target in attack_targets:
				var score: float = (UnitTypes.stat(target, "hp") - int(target["hp"])) * WEIGHTS["attack_wound_weight"]
				if target["pos"].distance_to(objective) <= GameConfig.OBJECTIVE_RADIUS:
					score += WEIGHTS["attack_objective_bonus"]
				score += rng.randf_range(0.0, WEIGHTS["attack_jitter"])
				if score > best_attack_score:
					best_attack_score = score
					best_target = target
			result[enemy["id"]] = BattleOrder.attack(best_target["id"])
			continue

		var aim := _best_ground_target(enemy, player_units, round_start, terrain, rng)
		if aim != Vector2.INF:
			result[enemy["id"]] = BattleOrder.attack_point(aim)
			continue

		if _should_overwatch(enemy, player_units):
			result[enemy["id"]] = BattleOrder.simple(BattleOrder.Kind.OVERWATCH)
			continue

		if not in_range_targets.is_empty():
			var target: Dictionary = in_range_targets[rng.randi_range(0, in_range_targets.size() - 1)]
			result[enemy["id"]] = rotation_toward(enemy, target["pos"], rng)
			continue

		var best_point: Vector2 = enemy["pos"]
		var best_score := _position_score(enemy, enemy["pos"], player_units, round_start, terrain, objective)
		for point in actions["move_cells"]:
			var score := _position_score(enemy, point, player_units, round_start, terrain, objective)
			score += rng.randf_range(0.0, WEIGHTS["move_jitter"])
			if score < best_score:
				best_score = score
				best_point = point
		if not best_point.is_equal_approx(enemy["pos"]):
			result[enemy["id"]] = BattleOrder.move_to(best_point)
		elif UnitTypes.stat(enemy, "ai_idle") == "defend" and BattleRules.can_defend(enemy):
			var threatened := _threat_level(enemy, enemy["pos"], player_units, terrain) > 0.0
			var in_objective: bool = enemy["pos"].distance_to(objective) <= GameConfig.OBJECTIVE_RADIUS
			result[enemy["id"]] = BattleOrder.simple(
				BattleOrder.Kind.DEFEND if threatened or in_objective else BattleOrder.Kind.ROTATE_CW
			)
		else:
			var focus: Vector2 = objective
			if not player_units.is_empty():
				var closest: Dictionary = player_units[0]
				for player in player_units:
					if enemy["pos"].distance_to(player["pos"]) < enemy["pos"].distance_to(closest["pos"]):
						closest = player
				focus = closest["pos"]
			result[enemy["id"]] = rotation_toward(enemy, focus, rng)
	return BattleRules.limit_orders(result, command_cap(round_start, context["command_points"]), rng)


static func command_cap(round_start: Array[Dictionary], command_points: int) -> int:
	var ready := 0
	for unit in round_start:
		if unit["team"] == "enemy" and not BattleRules.is_routing(unit):
			ready += 1
	return mini(command_points, ready)


# A loaded ranged unit with nothing to shoot or charge holds overwatch when a visible Blue unit could walk
# into its range and firing arc this round (its range plus the Blue unit's movement).
static func _should_overwatch(enemy: Dictionary, player_units: Array[Dictionary]) -> bool:
	if not UnitTypes.has_action(enemy, "overwatch") or BattleRules.is_reloading(enemy) or BattleRules.is_spiked(enemy):
		return false
	for player in player_units:
		var reach := BattleRules.attack_range(enemy) + BattleRules.movement_range(player)
		if enemy["pos"].distance_to(player["pos"]) <= reach:
			return true
	return false


# A breaching unit with no unit target shoots the wall midpoint nearest a visible Blue unit, if it can fire there.
# Returns Vector2.INF when there is no such wall.
static func _best_ground_target(
	enemy: Dictionary,
	player_units: Array[Dictionary],
	round_start: Array[Dictionary],
	terrain: Array,
	rng: RandomNumberGenerator
) -> Vector2:
	var best := Vector2.INF
	var best_score := -INF
	for feature in terrain:
		if feature["type"] != "wall":
			continue
		var aim: Vector2 = (feature["a"] + feature["b"]) * 0.5
		if not BattleRules.can_fire_at_point(enemy, aim, round_start, terrain):
			continue
		var nearest := 0.0
		for player in player_units:
			var distance: float = aim.distance_to(player["pos"])
			nearest = distance if nearest == 0.0 else minf(nearest, distance)
		var score := -nearest * 0.1 + rng.randf_range(0.0, 0.5)
		if score > best_score:
			best_score = score
			best = aim
	return best


# Orders the rotation that points the unit's facing closest to the target.
static func rotation_toward(unit: Dictionary, target_pos: Vector2, rng: RandomNumberGenerator) -> BattleOrder:
	var best_kinds: Array[BattleOrder.Kind] = []
	var best_error := INF
	var bearing: float = (target_pos - unit["pos"]).angle()
	for candidate in [BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180]:
		if not BattleRules.allows_order(unit, candidate):
			continue
		var facing := BattleGeometry.facing_after_rotation(unit["facing"], candidate)
		var error := absf(angle_difference(facing, bearing))
		if error < best_error - 0.0001:
			best_error = error
			best_kinds = [candidate]
		elif absf(error - best_error) <= 0.0001:
			best_kinds.append(candidate)
	if best_kinds.is_empty():
		return BattleOrder.new()
	return BattleOrder.simple(best_kinds[rng.randi_range(0, best_kinds.size() - 1)])


# Damage and penalty of charging a target from the charger's position, with the impact side.
static func _charge_score(charger: Dictionary, target: Dictionary) -> float:
	var side := BattleGeometry.impact_side(charger["pos"] - target["pos"], target["facing"])
	var damage: int = BattleGeometry.impact_multiplier(side) * int(UnitTypes.stat(charger, "charge_damage"))
	var score := float(damage)
	if damage >= int(target["hp"]):
		score += WEIGHTS["kill_bonus"]
	var penalty: Dictionary = UnitTypes.stat(target, "ai_charge_penalty")
	if side == "front":
		if not penalty.get("loaded_only", false) or not BattleRules.is_reloading(target):
			score -= float(penalty.get("front", 0.0))
	else:
		score -= float(penalty.get("flank", 0.0))
	return score


static func _position_score(
	unit: Dictionary,
	point: Vector2,
	player_units: Array[Dictionary],
	round_start: Array[Dictionary],
	terrain: Array,
	objective: Vector2
) -> float:
	var score: float = point.distance_to(objective) * WEIGHTS["objective_distance"]
	var radius := GameConfig.OBJECTIVE_RADIUS
	if point.distance_to(objective) <= radius:
		score -= WEIGHTS["objective_hold"]
	if unit["pos"].distance_to(objective) <= radius and point.distance_to(objective) > radius:
		score += WEIGHTS["objective_leave_penalty"]
	var nearest_distance := 0.0
	if not player_units.is_empty():
		nearest_distance = INF
		for player in player_units:
			nearest_distance = minf(nearest_distance, point.distance_to(player["pos"]))
	score += nearest_distance * WEIGHTS["enemy_distance"]
	for player in player_units:
		var from_player: Vector2 = (point - player["pos"]).normalized()
		if from_player.dot(Vector2.from_angle(player["facing"])) < -0.5:
			score -= WEIGHTS["flank_bonus"]
	if point.distance_to(unit["pos"]) > 0.01 and BattleUnitState.occupied(round_start, point, unit["id"]):
		score += WEIGHTS["occupied_penalty"]
	score += _threat_level(unit, point, player_units, terrain)
	return score


static func _threat_level(unit: Dictionary, point: Vector2, player_units: Array[Dictionary], terrain: Array) -> float:
	var projected_unit := unit.duplicate(true)
	projected_unit["pos"] = point
	var score := 0.0
	for player in player_units:
		if BattleRules.can_attack_target(player, projected_unit, terrain):
			score += WEIGHTS["threat_attack"]
		if BattleRules.can_charge_to(player, point, terrain):
			score += WEIGHTS["threat_charge"]
	return score
