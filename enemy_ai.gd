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
	"objective_distance": 2.0,      # position score per square from the objective (lower is better)
	"objective_hold": 4.0,          # bonus for standing on the objective
	"objective_leave_penalty": 3.0,
	"enemy_distance": 0.35,         # position score per square from the nearest visible player unit
	"occupied_penalty": 20.0,
	"threat_attack": 4.0,           # penalty for a square a player unit could shoot
	"threat_charge": 6.0,           # penalty for a square a player unit could charge
}


# Picks Red's starting squares inside its deployment zone. Each unit type has a preferred distance
# from the objective: Pikemen take the front, Cavalry the flanks, guns and Cannon the rear.
static func tactical_deployment(units: Array[Dictionary], terrain: Dictionary, zone: Rect2i, board_size: int, objective: Vector2i) -> void:
	var taken: Dictionary = {}
	for unit in units:
		if unit["team"] == "player":
			taken[unit["pos"]] = true
	for kind in ["Pikemen", "Cavalry", "Musketeers", "LightGun", "Cannon"]:
		for unit in units:
			if unit["team"] != "enemy" or unit["kind"] != kind:
				continue
			var best_cell: Vector2i = unit["pos"]
			var best_score := INF
			for y in range(zone.position.y, zone.end.y):
				for x in range(zone.position.x, zone.end.x):
					var cell := Vector2i(x, y)
					if cell.x >= board_size or cell.y >= board_size or taken.has(cell) or Terrain.blocks_movement(terrain, cell):
						continue
					var score := _deployment_score(kind, cell, objective, board_size)
					if score < best_score:
						best_score = score
						best_cell = cell
			unit["pos"] = best_cell
			taken[best_cell] = true


static func _deployment_score(kind: String, cell: Vector2i, objective: Vector2i, board_size: int) -> float:
	var distance := BattleRules.manhattan(cell, objective)
	var centre := (board_size - 1) / 2.0
	match kind:
		"Pikemen":
			return float(distance)
		"Cavalry":
			return -absf(cell.x - centre) + 0.3 * absf(distance - 10)
		"Musketeers":
			return absf(distance - 8)
		"LightGun":
			return absf(distance - 5)
		"Cannon":
			return absf(distance - 14) + 0.5 * cell.y
	return float(distance)


# context: {"terrain", "board_size", "objective", "command_points", "rng"}
static func generate_orders(round_start: Array[Dictionary], context: Dictionary) -> Dictionary:
	var terrain: Dictionary = context["terrain"]
	var board_size: int = context["board_size"]
	var objective: Vector2i = context["objective"]
	var rng: RandomNumberGenerator = context["rng"]
	var result: Dictionary = {}
	var player_units: Array[Dictionary] = []
	var seen := BattleRules.visible_enemy_ids(round_start, "enemy", terrain, board_size)
	for unit in round_start:
		if unit["team"] == "player" and seen.has(unit["id"]):
			player_units.append(unit)

	for enemy in round_start:
		if enemy["team"] != "enemy" or BattleRules.is_routing(enemy):
			continue
		var actions := BattleRules.enumerate_unit_actions(enemy, round_start, terrain, board_size)
		var attack_targets: Array[Dictionary] = actions["attack_targets"]
		var in_range_targets: Array[Dictionary] = actions["in_range_targets"]

		var best_charge: Dictionary = {}
		var best_charge_score := -INF
		for player in player_units:
			if not (player["pos"] in actions["charge_cells"]):
				continue
			var score := _charge_score(enemy, player) + rng.randf_range(0.0, WEIGHTS["charge_jitter"])
			if score > best_charge_score:
				best_charge_score = score
				best_charge = player
		if not best_charge.is_empty() and best_charge_score >= WEIGHTS["charge_min_score"]:
			result[enemy["id"]] = BattleOrder.charge_to(best_charge["pos"])
			continue

		if not attack_targets.is_empty():
			var best_target: Dictionary = attack_targets[0]
			var best_attack_score := -INF
			for target in attack_targets:
				var score: float = (UnitTypes.stat(target, "hp") - int(target["hp"])) * WEIGHTS["attack_wound_weight"]
				if target["pos"] == objective:
					score += WEIGHTS["attack_objective_bonus"]
				score += rng.randf_range(0.0, WEIGHTS["attack_jitter"])
				if score > best_attack_score:
					best_attack_score = score
					best_target = target
			result[enemy["id"]] = BattleOrder.attack(best_target["id"])
			continue

		var wall_cell := _best_wall_target(enemy, player_units, round_start, terrain, board_size, rng)
		if wall_cell != Vector2i(-1, -1):
			result[enemy["id"]] = BattleOrder.attack_cell(wall_cell)
			continue

		if _should_overwatch(enemy, player_units):
			result[enemy["id"]] = BattleOrder.simple(BattleOrder.Kind.OVERWATCH)
			continue

		if not in_range_targets.is_empty():
			var target: Dictionary = in_range_targets[rng.randi_range(0, in_range_targets.size() - 1)]
			result[enemy["id"]] = rotation_toward(enemy, target["pos"], rng)
			continue

		var best_cell: Vector2i = enemy["pos"]
		var best_score := _position_score(enemy, enemy["pos"], player_units, round_start, context)
		for cell in actions["move_cells"]:
			var score := _position_score(enemy, cell, player_units, round_start, context)
			score += rng.randf_range(0.0, WEIGHTS["move_jitter"])
			if score < best_score:
				best_score = score
				best_cell = cell
		if best_cell != enemy["pos"]:
			result[enemy["id"]] = BattleOrder.move_to(best_cell)
		elif UnitTypes.stat(enemy, "ai_idle") == "defend" and BattleRules.can_defend(enemy):
			var threatened := _threat_level(enemy, enemy["pos"], player_units, context) > 0.0
			result[enemy["id"]] = BattleOrder.simple(
				BattleOrder.Kind.DEFEND if threatened or enemy["pos"] == objective else BattleOrder.Kind.ROTATE_CW
			)
		else:
			var focus: Vector2i = objective
			if not player_units.is_empty():
				var closest: Dictionary = player_units[0]
				for player in player_units:
					if BattleRules.manhattan(enemy["pos"], player["pos"]) < BattleRules.manhattan(enemy["pos"], closest["pos"]):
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
		if BattleRules.manhattan(enemy["pos"], player["pos"]) <= reach:
			return true
	return false



# A breaching unit with no unit target shoots the wall nearest a visible Blue unit, if one is in its firing arc.
# Returns (-1, -1) when there is no such wall.
static func _best_wall_target(
	enemy: Dictionary,
	player_units: Array[Dictionary],
	round_start: Array[Dictionary],
	terrain: Dictionary,
	board_size: int,
	rng: RandomNumberGenerator
) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := -INF
	for key in terrain.keys():
		var cell: Vector2i = key
		if not BattleRules.can_fire_at_cell(enemy, cell, round_start, terrain, board_size):
			continue
		var nearest := 0
		for player in player_units:
			var distance := BattleRules.manhattan(cell, player["pos"])
			nearest = distance if nearest == 0 else mini(nearest, distance)
		var score := -float(nearest) + rng.randf_range(0.0, 0.5)
		if score > best_score:
			best_score = score
			best = cell
	return best


static func rotation_toward(unit: Dictionary, target_pos: Vector2i, rng: RandomNumberGenerator) -> BattleOrder:
	var best_orders: Array[BattleOrder.Kind] = []
	var best_alignment := -INF
	for candidate in [BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180]:
		if not BattleRules.allows_order(unit, candidate):
			continue
		var candidate_facing: Vector2i
		match candidate:
			BattleOrder.Kind.ROTATE_CW:
				candidate_facing = BattleRules.rotate_facing_clockwise(unit["facing"])
			BattleOrder.Kind.ROTATE_CCW:
				candidate_facing = BattleRules.rotate_facing_counterclockwise(unit["facing"])
			_:
				candidate_facing = -unit["facing"]
		var alignment := _facing_alignment(unit["pos"], target_pos, candidate_facing)
		if alignment > best_alignment and not is_equal_approx(alignment, best_alignment):
			best_alignment = alignment
			best_orders = [candidate]
		elif is_equal_approx(alignment, best_alignment):
			best_orders.append(candidate)
	return BattleOrder.simple(best_orders[rng.randi_range(0, best_orders.size() - 1)])


static func _facing_alignment(origin: Vector2i, target: Vector2i, facing: Vector2i) -> float:
	var to_target := Vector2(target - origin)
	if to_target == Vector2.ZERO:
		return 1.0
	return Vector2(facing).normalized().dot(to_target.normalized())


static func _charge_score(charger: Dictionary, target: Dictionary) -> float:
	var path := BattleRules.movement_path(charger["pos"], target["pos"])
	var previous_cell: Vector2i = charger["pos"] if path.size() < 2 else path[path.size() - 2]
	var approach: Vector2i = previous_cell - target["pos"]
	var alignment: int = approach.x * target["facing"].x + approach.y * target["facing"].y
	var multiplier := 1 if alignment > 0 else (2 if alignment == 0 else 3)
	var damage: int = multiplier * int(UnitTypes.stat(charger, "charge_damage"))
	var score := float(damage)
	if damage >= int(target["hp"]):
		score += WEIGHTS["kill_bonus"]
	var penalty: Dictionary = UnitTypes.stat(target, "ai_charge_penalty")
	if alignment > 0:
		if not penalty.get("loaded_only", false) or not BattleRules.is_reloading(target):
			score -= float(penalty.get("front", 0.0))
	else:
		score -= float(penalty.get("flank", 0.0))
	return score


static func _position_score(
	unit: Dictionary,
	cell: Vector2i,
	player_units: Array[Dictionary],
	round_start: Array[Dictionary],
	context: Dictionary
) -> float:
	var objective: Vector2i = context["objective"]
	var score := float(BattleRules.manhattan(cell, objective)) * WEIGHTS["objective_distance"]
	if cell == objective:
		score -= WEIGHTS["objective_hold"]
	if unit["pos"] == objective and cell != objective:
		score += WEIGHTS["objective_leave_penalty"]
	var nearest_distance: int = int(context["board_size"]) * 2
	for player in player_units:
		nearest_distance = mini(nearest_distance, BattleRules.manhattan(cell, player["pos"]))
	score += float(nearest_distance) * WEIGHTS["enemy_distance"]
	if cell != unit["pos"] and BattleRules.occupied(round_start, cell, unit["id"]):
		score += WEIGHTS["occupied_penalty"]
	score += _threat_level(unit, cell, player_units, context)
	return score


static func _threat_level(unit: Dictionary, cell: Vector2i, player_units: Array[Dictionary], context: Dictionary) -> float:
	var projected_unit := unit.duplicate(true)
	projected_unit["pos"] = cell
	var score := 0.0
	for player in player_units:
		if BattleRules.can_attack_target(player, projected_unit, context["terrain"]):
			score += WEIGHTS["threat_attack"]
		if BattleRules.can_charge_to(player, cell, context["terrain"], context["board_size"]):
			score += WEIGHTS["threat_charge"]
	return score
