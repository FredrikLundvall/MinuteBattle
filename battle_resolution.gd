class_name BattleResolution
extends RefCounted


static func resolve(
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	terrain: Dictionary,
	board_size: int,
	objective: Vector2i,
	objective_rounds_to_win: int,
	player_objective_rounds: int,
	enemy_objective_rounds: int,
	rng: RandomNumberGenerator,
	army_morale: Dictionary = {},
	wall_hp: Dictionary = {}
) -> Dictionary:
	var resolution := BattleResolution.new()
	return resolution._resolve(
		round_start, blue_orders, enemy_orders, terrain, board_size,
		objective, objective_rounds_to_win, player_objective_rounds,
		enemy_objective_rounds, rng, army_morale, wall_hp
	)


var _units: Array[Dictionary] = []
var _terrain: Dictionary = {}
# Remaining HP of walls that have been damaged (cells missing here are at full Terrain HP).
var _wall_hp: Dictionary = {}
# Damage shot at walls this round, applied after the units' damage.
var _wall_damage: Dictionary = {}
var _board_size := 9
var _objective := Vector2i.ZERO
var _rng: RandomNumberGenerator
var _volley_shooters: Dictionary = {}
# Extra morale lost by units hit on the flank or rear by a charge this round.
var _charge_morale_hits: Dictionary = {}
# Cells where a shot or volley left smoke this round, and units that a landed spike-attack hit.
var _smoke_cells: Array[Vector2i] = []
# Squares along the line of fire, starting next to the shooter, that a shot also fills with smoke.
const FIRING_SMOKE_SQUARES := 3
var _spike_targets: Dictionary = {}



func _resolve(
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	terrain: Dictionary,
	board_size: int,
	objective: Vector2i,
	objective_rounds_to_win: int,
	player_objective_rounds: int,
	enemy_objective_rounds: int,
	rng: RandomNumberGenerator,
	army_morale: Dictionary,
	wall_hp: Dictionary
) -> Dictionary:
	_units = BattleRules.copy_units(round_start)
	_terrain = terrain.duplicate()
	_wall_hp = wall_hp.duplicate()
	_wall_damage = {}
	_smoke_cells = []
	_board_size = board_size
	_objective = objective
	_rng = rng
	blue_orders = _orders_with_flight(round_start, blue_orders)
	enemy_orders = _orders_with_flight(round_start, enemy_orders)
	var log_lines: Array[String] = []
	var proposed_moves: Dictionary = {}
	var proposed_charges: Dictionary = {}
	var keep_facing_units: Dictionary = {}

	for unit in round_start:
		var order := BattleRules.order_for(unit, blue_orders, enemy_orders)
		match order.kind:
			BattleOrder.Kind.MOVE:
				if BattleRules.can_move_to(unit, order.target, round_start, _terrain, _board_size, order.keep_facing):
					proposed_moves[unit["id"]] = order.target
					if order.keep_facing:
						keep_facing_units[unit["id"]] = true
			BattleOrder.Kind.CHARGE:
				if BattleRules.can_charge_to(unit, order.target, _terrain, _board_size):
					proposed_charges[unit["id"]] = order.target

	var valid_moves: Dictionary = {}
	var overrun_damage_by_target: Dictionary = {}
	var damage_sources_by_target: Dictionary = {}
	var actual_charge_moves := _resolve_cavalry_charges(
		proposed_charges, round_start, blue_orders, enemy_orders,
		overrun_damage_by_target, damage_sources_by_target, log_lines
	)
	var actual_moves: Dictionary = proposed_moves.duplicate()
	for unit_id in actual_charge_moves:
		actual_moves[unit_id] = actual_charge_moves[unit_id]
	var destination_units: Dictionary = {}
	for unit_id in actual_moves:
		if BattleRules.projected_hp(BattleRules.unit_by_id(round_start, unit_id), overrun_damage_by_target) <= 0:
			continue
		var target: Vector2i = actual_moves[unit_id]
		if not destination_units.has(target):
			destination_units[target] = []
		destination_units[target].append(unit_id)

	var reserved_destinations: Dictionary = {}
	for target in destination_units:
		reserved_destinations[target] = true
	var assigned_destinations: Dictionary = {}

	for target in destination_units:
		var contenders: Array = destination_units[target]
		if contenders.size() < 2:
			continue
		var winner_id := _collision_winner(contenders, target, round_start)
		if BattleRules.occupied_by_living_unit(_units, target, winner_id, overrun_damage_by_target):
			log_lines.append("Collision at %s blocked; cell was occupied." % BattleRules.cell_name(target, _board_size))
			continue

		valid_moves[winner_id] = target
		assigned_destinations[target] = true
		log_lines.append("%s won the contested cell at %s." % [
			BattleRules.unit_name(winner_id, round_start), BattleRules.cell_name(target, _board_size),
		])
		for unit_id in contenders:
			if unit_id == winner_id:
				continue
			var original_position: Vector2i = BattleRules.unit_by_id(round_start, unit_id)["pos"]
			var fallback := _adjacent_cell_toward_origin(
				target, original_position,
				unit_id, reserved_destinations, assigned_destinations,
				overrun_damage_by_target
			)
			if fallback == Vector2i(-1, -1):
				log_lines.append("%s stayed at %s; no adjacent fallback cell was free." % [
					BattleRules.unit_name(unit_id, round_start), BattleRules.cell_name(original_position, _board_size),
				])
				continue
			valid_moves[unit_id] = fallback
			assigned_destinations[fallback] = true
			log_lines.append("%s was displaced from %s to %s." % [
				BattleRules.unit_name(unit_id, round_start),
				BattleRules.cell_name(original_position, _board_size),
				BattleRules.cell_name(fallback, _board_size),
			])

	for target in destination_units:
		var contenders: Array = destination_units[target]
		if contenders.size() != 1:
			continue
		var unit_id: String = contenders[0]
		if BattleRules.occupied_by_living_unit(_units, target, unit_id, overrun_damage_by_target):
			log_lines.append("%s's move from %s to %s was blocked by an occupied cell." % [
				BattleRules.unit_name(unit_id, round_start),
				BattleRules.cell_name(BattleRules.unit_by_id(round_start, unit_id)["pos"], _board_size),
				BattleRules.cell_name(target, _board_size),
			])
			continue
		valid_moves[unit_id] = target
		assigned_destinations[target] = true

	for unit_id in valid_moves:
		var moving_unit := BattleRules.unit_by_id(_units, unit_id)
		var origin: Vector2i = BattleRules.unit_by_id(round_start, unit_id)["pos"]
		moving_unit["pos"] = valid_moves[unit_id]
		var ordered_destination: Vector2i = proposed_moves.get(unit_id, moving_unit["pos"])
		moving_unit["facing"] = BattleRules.facing_after_move(
			BattleRules.unit_by_id(round_start, unit_id), ordered_destination,
			_terrain, _board_size, keep_facing_units.has(unit_id)
		)
		log_lines.append("%s moved from %s to %s facing %s." % [
			BattleRules.unit_name(unit_id, round_start),
			BattleRules.cell_name(origin, _board_size),
			BattleRules.cell_name(moving_unit["pos"], _board_size),
			BattleRules.facing_name(moving_unit["facing"]),
		])
		if proposed_moves.has(unit_id) and proposed_moves[unit_id] != moving_unit["pos"]:
			log_lines.append("%s stopped short of its ordered destination at %s." % [
				BattleRules.unit_name(unit_id, round_start),
				BattleRules.cell_name(moving_unit["pos"], _board_size),
			])

	for unit in round_start:
		var order := BattleRules.order_for(unit, blue_orders, enemy_orders)
		if order.kind not in [
			BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180,
		]:
			continue
		if not BattleRules.allows_order(unit, order.kind):
			continue
		var rotating_unit := BattleRules.unit_by_id(_units, unit["id"])
		var old_facing: Vector2i = rotating_unit["facing"]
		rotating_unit["facing"] = -old_facing if order.kind == BattleOrder.Kind.ROTATE_180 else (
			BattleRules.rotate_facing_clockwise(old_facing) if order.kind == BattleOrder.Kind.ROTATE_CW
			else BattleRules.rotate_facing_counterclockwise(old_facing)
		)
		var direction := "180 degrees" if order.kind == BattleOrder.Kind.ROTATE_180 else (
			"clockwise" if order.kind == BattleOrder.Kind.ROTATE_CW else "counterclockwise"
		)
		log_lines.append("%s at %s rotated %s from %s to %s." % [
			BattleRules.unit_name(unit["id"], round_start),
			BattleRules.cell_name(rotating_unit["pos"], _board_size),
			direction,
			BattleRules.facing_name(old_facing),
			BattleRules.facing_name(rotating_unit["facing"]),
		])

	var damage_by_target: Dictionary = overrun_damage_by_target.duplicate()
	# Reload state: a fired weapon stays blocked for its reload_rounds; a volley this round starts a reload.
	for unit in _units:
		if _volley_shooters.has(unit["id"]):
			unit["reload_left"] = BattleRules.reload_rounds(unit)
		else:
			unit["reload_left"] = maxi(int(unit.get("reload_left", 0)) - 1, 0)
		unit["reloading"] = int(unit["reload_left"]) > 0
	for attacker in round_start:
		var order := BattleRules.order_for(attacker, blue_orders, enemy_orders)
		if order.kind != BattleOrder.Kind.ATTACK:
			continue
		if BattleRules.is_reloading(attacker):
			log_lines.append("%s is reloading and cannot fire." % BattleRules.unit_name(attacker["id"], round_start))
			continue
		if BattleRules.is_spiked(attacker):
			log_lines.append("%s is spiked and cannot fire." % BattleRules.unit_name(attacker["id"], round_start))
			continue
		var target_id := order.target_id
		if order.is_ground_attack():
			target_id = _ground_shot_victim_id(attacker, order.target, round_start)
			if target_id.is_empty():
				_fire_at_ground(attacker, order.target, round_start, log_lines)
				continue
		var target := BattleRules.unit_by_id(round_start, target_id)
		if target.is_empty() or target["team"] == attacker["team"]:
			continue
		var attacker_position: Vector2i = attacker["pos"]
		var target_position: Vector2i = target["pos"]
		var current_attacker := BattleRules.unit_by_id(_units, attacker["id"])
		var attack_facing := BattleRules.facing_name(current_attacker["facing"])
		if not BattleRules.in_attack_range(attacker, attacker["pos"], target["pos"]):
			log_lines.append("%s %s -> %s %s facing %s: out of range, 0 dmg." % [
				BattleRules.unit_name(attacker["id"], round_start),
				BattleRules.cell_name(attacker_position, _board_size),
				BattleRules.unit_name(target_id, round_start),
				BattleRules.cell_name(target_position, _board_size),
				attack_facing,
			])
			continue
		if not BattleRules.is_in_field_of_fire(attacker_position, target_position, attacker["facing"]):
			log_lines.append("%s %s -> %s %s facing %s: outside 45-degree field of fire, 0 dmg." % [
				BattleRules.unit_name(attacker["id"], round_start),
				BattleRules.cell_name(attacker_position, _board_size),
				BattleRules.unit_name(target_id, round_start),
				BattleRules.cell_name(target_position, _board_size),
				attack_facing,
			])
			continue
		var resolved_target := BattleRules.unit_by_id(_units, target_id)
		var resolved_target_position: Vector2i = resolved_target["pos"]
		if (
			not BattleRules.has_line_of_sight(attacker_position, target_position, _terrain)
			or not BattleRules.has_line_of_sight(attacker_position, resolved_target_position, _terrain)
		):
			log_lines.append("%s %s -> %s: terrain blocks the attack, 0 dmg." % [
				BattleRules.unit_name(attacker["id"], round_start),
				BattleRules.cell_name(attacker_position, _board_size),
				BattleRules.unit_name(target_id, round_start),
			])
			continue
		if BattleRules.needs_reload(attacker):
			var shooter := BattleRules.unit_by_id(_units, attacker["id"])
			shooter["reload_left"] = BattleRules.reload_rounds(attacker)
			shooter["reloading"] = true
			_add_firing_smoke(current_attacker["pos"], target_position)
		var hit_target := resolved_target
		var penetrates := BattleRules.penetration_hits(attacker) > 1
		var intercepting_unit: Dictionary = {} if penetrates else BattleRules.first_unit_on_attack_line(
			_units, attacker_position, target_position, attacker["id"], target_id, overrun_damage_by_target
		)
		if not intercepting_unit.is_empty():
			hit_target = intercepting_unit
		var hit_target_id: String = hit_target["id"]
		var intercepted := hit_target_id != target_id
		if intercepted:
			log_lines.append("%s's attack on %s was intercepted by %s at %s." % [
				BattleRules.unit_name(attacker["id"], round_start),
				BattleRules.unit_name(target_id, round_start),
				BattleRules.unit_name(hit_target_id, round_start),
				BattleRules.cell_name(hit_target["pos"], _board_size),
			])
		var hit_target_order := BattleRules.order_for(hit_target, blue_orders, enemy_orders)
		var defended: bool = hit_target_order.kind == BattleOrder.Kind.DEFEND and BattleRules.can_defend(hit_target)
		var base_damage := BattleRules.attack_damage(attacker)
		var damage := base_damage - GameConfig.DEFEND_REDUCTION if defended else base_damage
		var line_cells := BattleRules.line_of_fire_cells(attacker_position, target_position)
		if _moved_through_line(hit_target_id, round_start, line_cells):
			damage = floori(damage / 2.0)
			log_lines.append("%s moved through %s's line of fire: half damage." % [
				BattleRules.unit_name(hit_target_id, round_start),
				BattleRules.unit_name(attacker["id"], round_start),
			])
		elif not intercepted and not BattleRules.is_in_field_of_fire(
			attacker_position, resolved_target_position, attacker["facing"]
		):
			var exposed_squares := BattleRules.count_squares_moved_inside_field_of_fire(
				target_position, resolved_target_position, attacker_position, attacker["facing"]
			)
			var full_damage_chance := BattleRules.chance_of_full_damage(exposed_squares)
			var full_damage := _rng.randf() < full_damage_chance
			if not full_damage:
				damage = floori(damage / 2.0)
			log_lines.append("%s moved out of %s's field of fire after %d in-arc square(s): %.1f%% full-damage chance; %s." % [
				BattleRules.unit_name(target_id, round_start),
				BattleRules.unit_name(attacker["id"], round_start),
				exposed_squares,
				full_damage_chance * 100.0,
				"full damage" if full_damage else "half damage",
			])
		var attack_result := "%s %s -> %s %s facing %s: %d dmg." % [
			BattleRules.unit_name(attacker["id"], round_start),
			BattleRules.cell_name(attacker_position, _board_size),
			BattleRules.unit_name(hit_target_id, round_start),
			BattleRules.cell_name(hit_target["pos"], _board_size),
			attack_facing,
			damage,
		]
		if defended:
			attack_result += " Defend: %d -> %d." % [base_damage, base_damage - GameConfig.DEFEND_REDUCTION]
		log_lines.append(attack_result)
		damage_by_target[hit_target_id] = int(damage_by_target.get(hit_target_id, 0)) + damage
		if not intercepted and UnitTypes.stat(attacker, "spikes") and UnitTypes.stat(hit_target, "spikeable"):
			_spike_targets[hit_target_id] = true
		_add_damage_source(
			damage_sources_by_target, hit_target_id,
			"Attack from %s" % BattleRules.unit_name(attacker["id"], round_start), damage
		)
		if penetrates:
			_apply_penetrating_hits(
				attacker, target_id, round_start, blue_orders, enemy_orders,
				base_damage, damage_by_target, damage_sources_by_target, line_cells, log_lines
			)

	_resolve_overwatch(round_start, blue_orders, enemy_orders, damage_by_target, damage_sources_by_target, log_lines)

	var eliminated: Array[String] = []
	var pool_loss := {"player": 0, "enemy": 0}
	var morale_loss: Dictionary = _charge_morale_hits.duplicate()
	for target_id in damage_by_target:
		var damaged := BattleRules.unit_by_id(_units, target_id)
		var hp_lost := clampi(int(damage_by_target[target_id]), 0, int(damaged["hp"]))
		damaged["hp"] -= damage_by_target[target_id]
		pool_loss[damaged["team"]] += hp_lost
		morale_loss[target_id] = int(morale_loss.get(target_id, 0)) + hp_lost * GameConfig.MORALE_PER_HP
		var damage_terms: Array[String] = []
		for source in damage_sources_by_target.get(target_id, []):
			damage_terms.append(str(source))
		if damage_terms.is_empty():
			damage_terms = ["No damage"]
		var team_name := "Blue" if damaged["team"] == "player" else "Red"
		log_lines.append("DAMAGE_SUMMARY|%s|%s at %s: %s = %d total; %d HP left." % [
			damaged["team"],
			"%s %s" % [team_name, damaged["kind"]],
			BattleRules.cell_name(BattleRules.unit_by_id(round_start, target_id)["pos"], _board_size),
			" + ".join(damage_terms),
			damage_by_target[target_id],
			maxi(damaged["hp"], 0),
		])
		if damaged["hp"] <= 0:
			eliminated.append(target_id)
		elif BattleRules.is_routing(damaged) and int(damage_by_target[target_id]) > 0:
			eliminated.append(target_id)
			log_lines.append("%s was caught while routing and shattered." % BattleRules.unit_name(target_id, round_start))
	for unit_id in eliminated:
		pool_loss[BattleRules.unit_by_id(round_start, unit_id)["team"]] += GameConfig.ARMY_DEFEAT_LOSS
		BattleRules.remove_unit(_units, unit_id)
		log_lines.append("%s was defeated at %s." % [
			BattleRules.unit_name(unit_id, round_start),
			BattleRules.cell_name(BattleRules.unit_by_id(round_start, unit_id)["pos"], _board_size),
		])
	# A spike lands at the end of the round, so the cannon still gets its shot in this resolution.
	for unit_id in _spike_targets:
		var spiked_unit := BattleRules.unit_by_id(_units, unit_id)
		if spiked_unit.is_empty():
			continue
		spiked_unit["spiked"] = true
		log_lines.append("%s is spiked by cavalry and can no longer fire." % BattleRules.unit_name(unit_id, round_start))

	_apply_wall_damage(log_lines)
	_resolve_morale(round_start, morale_loss, pool_loss, log_lines)

	var next_player_rounds := player_objective_rounds
	var next_enemy_rounds := enemy_objective_rounds
	var controller := ""
	var objective_unit := BattleRules.unit_at(_units, _objective)
	if not objective_unit.is_empty() and BattleRules.is_routing(objective_unit):
		objective_unit = {}
	if not objective_unit.is_empty():
		controller = objective_unit["team"]
	if controller == "player":
		next_player_rounds += 1
		next_enemy_rounds = 0
		pool_loss["enemy"] += GameConfig.ARMY_OBJECTIVE_DRAIN
	elif controller == "enemy":
		next_enemy_rounds += 1
		next_player_rounds = 0
		pool_loss["player"] += GameConfig.ARMY_OBJECTIVE_DRAIN
	else:
		next_player_rounds = 0
		next_enemy_rounds = 0

	var pools_enabled := not army_morale.is_empty()
	var next_army_morale: Dictionary = {}
	if pools_enabled:
		next_army_morale = {
			"player": int(army_morale["player"]) - int(pool_loss["player"]),
			"enemy": int(army_morale["enemy"]) - int(pool_loss["enemy"]),
		}
		log_lines.append("Army morale: Blue %d, Red %d." % [
			maxi(next_army_morale["player"], 0), maxi(next_army_morale["enemy"], 0),
		])

	if objective_unit.is_empty():
		log_lines.append("Objective at %s is uncontrolled." % BattleRules.cell_name(_objective, _board_size))
	else:
		var hold_count := next_player_rounds if objective_unit["team"] == "player" else next_enemy_rounds
		log_lines.append("%s controls objective at %s (%d/%d rounds)." % [
			BattleRules.unit_name(objective_unit["id"], round_start),
			BattleRules.cell_name(_objective, _board_size),
			hold_count,
			objective_rounds_to_win,
		])

	var game_over := false
	var winner := ""
	var result_reason := ""
	var player_alive := BattleRules.team_has_units(_units, "player")
	var enemy_alive := BattleRules.team_has_units(_units, "enemy")
	if not player_alive or not enemy_alive:
		game_over = true
		winner = "Player" if player_alive else "Enemy"
		result_reason = "all opposing units were defeated"
	elif next_player_rounds >= objective_rounds_to_win:
		game_over = true
		winner = "Player"
		result_reason = "the objective was held for five rounds"
	elif next_enemy_rounds >= objective_rounds_to_win:
		game_over = true
		winner = "Enemy"
		result_reason = "the objective was held for five rounds"
	elif pools_enabled and (next_army_morale["player"] <= 0 or next_army_morale["enemy"] <= 0):
		game_over = true
		var blue_left: int = next_army_morale["player"]
		var red_left: int = next_army_morale["enemy"]
		winner = "Player" if blue_left > red_left or (blue_left == red_left and BattleRules.total_hp(_units, "player") >= BattleRules.total_hp(_units, "enemy")) else "Enemy"
		result_reason = "the %s army's morale collapsed" % ("Red" if winner == "Player" else "Blue")

	if log_lines.is_empty():
		log_lines.append("No units moved or attacked.")
	if game_over:
		log_lines.append("%s wins - %s." % [winner, result_reason])

	_update_smoke()

	return {
		"units": _units,
		"terrain": _terrain,
		"wall_hp": _wall_hp,
		"log": "\n".join(log_lines),
		"player_objective_rounds": next_player_rounds,
		"enemy_objective_rounds": next_enemy_rounds,
		"army_morale": {
			"player": maxi(int(next_army_morale.get("player", 0)), 0),
			"enemy": maxi(int(next_army_morale.get("enemy", 0)), 0),
		} if pools_enabled else {},
		"game_over": game_over,
		"winner": winner,
		"result_reason": result_reason,
	}


func _orders_with_flight(round_start: Array[Dictionary], orders: Dictionary) -> Dictionary:
	var result := BattleRules.copy_orders(orders)
	for unit in round_start:
		if not BattleRules.is_routing(unit):
			continue
		var destination := BattleRules.flee_destination(unit, round_start, _terrain, _board_size)
		result[unit["id"]] = BattleOrder.move_to(destination) if destination != unit["pos"] else BattleOrder.new()
	return result


# Applies this round's morale changes: damage/charge hits, quiet-round recovery, routs, rallies.
func _resolve_morale(
	round_start: Array[Dictionary],
	morale_loss: Dictionary,
	pool_loss: Dictionary,
	log_lines: Array[String]
) -> void:
	var newly_routed: Array[String] = []
	for unit in _units:
		var unit_id: String = unit["id"]
		var was_routing := BattleRules.is_routing(unit)
		var loss := int(morale_loss.get(unit_id, 0))
		if loss > 0:
			unit["morale"] = maxi(BattleRules.morale_of(unit) - loss, 0)
		elif not was_routing:
			unit["morale"] = mini(BattleRules.morale_of(unit) + GameConfig.MORALE_RECOVERY, GameConfig.MAX_MORALE)
		if was_routing:
			unit["routing"] = int(unit["routing"]) - 1
			if int(unit["routing"]) <= 0:
				unit["routing"] = 0
				unit["morale"] = GameConfig.RALLY_MORALE
				log_lines.append("%s rallies with %d morale and can take orders again." % [
					BattleRules.unit_name(unit_id, round_start), GameConfig.RALLY_MORALE,
				])
		elif BattleRules.morale_of(unit) <= 0:
			_start_rout(unit, round_start, pool_loss, log_lines)
			newly_routed.append(unit_id)

	# A rout shakes nearby friends, which can chain into further routs.
	while not newly_routed.is_empty():
		var routed := BattleRules.unit_by_id(_units, newly_routed.pop_front())
		for unit in _units:
			if (
				unit["team"] != routed["team"] or unit["id"] == routed["id"]
				or BattleRules.is_routing(unit)
				or BattleRules.manhattan(unit["pos"], routed["pos"]) > GameConfig.ROUT_NEIGHBOUR_RANGE
			):
				continue
			unit["morale"] = maxi(BattleRules.morale_of(unit) - GameConfig.ROUT_NEIGHBOUR_HIT, 0)
			log_lines.append("%s is shaken by the rout of %s (morale %d)." % [
				BattleRules.unit_name(unit["id"], round_start),
				BattleRules.unit_name(routed["id"], round_start),
				BattleRules.morale_of(unit),
			])
			if BattleRules.morale_of(unit) <= 0:
				_start_rout(unit, round_start, pool_loss, log_lines)
				newly_routed.append(unit["id"])


func _start_rout(
	unit: Dictionary,
	round_start: Array[Dictionary],
	pool_loss: Dictionary,
	log_lines: Array[String]
) -> void:
	unit["routing"] = GameConfig.ROUT_ROUNDS
	pool_loss[unit["team"]] += GameConfig.ARMY_ROUT_LOSS
	log_lines.append("%s breaks and routs toward its home edge!" % BattleRules.unit_name(unit["id"], round_start))


func _resolve_cavalry_charges(
	proposed_charges: Dictionary,
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	overrun_damage_by_target: Dictionary,
	damage_sources_by_target: Dictionary,
	log_lines: Array[String]
) -> Dictionary:
	var actual_moves: Dictionary = proposed_charges.duplicate()
	var paths: Dictionary = {}
	var progress: Dictionary = {}
	var stopped: Dictionary = {}
	var logged_reciprocal_pairs: Dictionary = {}
	for unit in round_start:
		var unit_id: String = unit["id"]
		if not proposed_charges.has(unit_id) or not BattleRules.can_charge(unit):
			continue
		paths[unit_id] = BattleRules.movement_path(unit["pos"], proposed_charges[unit_id])
		progress[unit_id] = 0
		actual_moves[unit_id] = unit["pos"]

	while true:
		var damage_wave_start: Dictionary = overrun_damage_by_target.duplicate()
		var overrun_attempts: Array[Dictionary] = []
		for unit in round_start:
			var unit_id: String = unit["id"]
			if not paths.has(unit_id) or stopped.has(unit_id):
				continue
			if BattleRules.projected_hp(unit, damage_wave_start) <= 0:
				stopped[unit_id] = true
				continue

			var path: Array[Vector2i] = paths[unit_id]
			while progress[unit_id] < path.size():
				var step_index: int = progress[unit_id]
				var cell: Vector2i = path[step_index]
				var blocker := BattleRules.unit_at_projected(_units, cell, unit_id, damage_wave_start)
				if blocker.is_empty():
					progress[unit_id] += 1
					actual_moves[unit_id] = cell
					continue

				var previous_cell: Vector2i = unit["pos"] if step_index == 0 else path[step_index - 1]
				var approach: Vector2i = previous_cell - cell
				var facing: Vector2i = blocker["facing"]
				var facing_alignment: int = approach.x * facing.x + approach.y * facing.y
				if not BattleRules.is_in_field_of_fire(unit["pos"], cell, unit["facing"]):
					stopped[unit_id] = true
					log_lines.append("%s's charge was blocked at %s; the unit is outside the charge field of fire." % [
						BattleRules.unit_name(unit_id, round_start),
						BattleRules.cell_name(previous_cell, _board_size),
					])
					break
				if blocker["team"] == unit["team"]:
					stopped[unit_id] = true
					log_lines.append("%s was blocked at %s by friendly %s; normal collision rules apply." % [
						BattleRules.unit_name(unit_id, round_start),
						BattleRules.cell_name(previous_cell, _board_size),
						BattleRules.unit_name(blocker["id"], round_start),
					])
					break

				var blocker_order := BattleRules.order_for(blocker, blue_orders, enemy_orders)
				var defended: bool = blocker_order.kind == BattleOrder.Kind.DEFEND and BattleRules.can_defend(blocker)
				var base_damage := maxi(int(UnitTypes.stat(unit, "charge_damage")) - GameConfig.DEFEND_REDUCTION, 1) if defended else int(UnitTypes.stat(unit, "charge_damage"))
				var direction := "front" if facing_alignment > 0 else (
					"side" if facing_alignment == 0 else "behind"
				)
				var multiplier := 1 if direction == "front" else (2 if direction == "side" else 3)
				var overrun_damage: int = base_damage * multiplier
				var reflected := defended and direction == "front"
				if (
					direction == "front" and UnitTypes.stat(blocker, "volley")
					and not BattleRules.is_reloading(blocker)
					and blocker_order.kind != BattleOrder.Kind.ATTACK
					and not _volley_shooters.has(blocker["id"])
				):
					_volley_shooters[blocker["id"]] = true
					_add_firing_smoke(blocker["pos"], cell)
					overrun_damage_by_target[unit_id] = int(overrun_damage_by_target.get(unit_id, 0)) + int(UnitTypes.stat(blocker, "volley_damage"))
					_add_damage_source(damage_sources_by_target, unit_id, "Musket volley", int(UnitTypes.stat(blocker, "volley_damage")))
					log_lines.append("%s fires a defensive volley at the charging %s: %d damage; it must reload." % [
						BattleRules.unit_name(blocker["id"], round_start),
						BattleRules.unit_name(unit_id, round_start),
						int(UnitTypes.stat(blocker, "volley_damage")),
					])
				var damage_target_id: String = unit_id if reflected else blocker["id"]
				overrun_damage_by_target[damage_target_id] = (
					int(overrun_damage_by_target.get(damage_target_id, 0)) + overrun_damage
				)
				var source_label := "Charge %s x%d" % [direction, multiplier]
				if not reflected and direction != "front":
					_charge_morale_hits[blocker["id"]] = int(_charge_morale_hits.get(blocker["id"], 0)) + (
						GameConfig.FLANK_MORALE_HIT if direction == "side" else GameConfig.REAR_MORALE_HIT
					)
				if reflected:
					source_label = "Reflected front charge"
				_add_damage_source(damage_sources_by_target, damage_target_id, source_label, overrun_damage)
				overrun_attempts.append({
					"unit_id": unit_id,
					"target_id": blocker["id"],
					"damage": overrun_damage,
					"base_damage": base_damage,
					"defended": defended,
					"multiplier": multiplier,
					"direction": direction,
					"reflected": reflected,
					"front_counter_damage": floori(overrun_damage / 2.0)
						if direction == "front" and UnitTypes.stat(blocker, "counter_charge") and not defended
						else 0,
					"cell": cell,
				})
				stopped[unit_id] = true
				break

		if overrun_attempts.is_empty():
			break

		var attempt_pairs: Dictionary = {}
		for attempt in overrun_attempts:
			var pair_key := "%s>%s" % [attempt["unit_id"], attempt["target_id"]]
			attempt_pairs[pair_key] = true
		for attempt_index in range(overrun_attempts.size()):
			var attempt: Dictionary = overrun_attempts[attempt_index]
			var pair_key := "%s>%s" % [attempt["unit_id"], attempt["target_id"]]
			var reverse_pair_key := "%s>%s" % [attempt["target_id"], attempt["unit_id"]]
			var counter_damage := 0
			var reciprocal: bool = attempt_pairs.has(reverse_pair_key)
			if not reciprocal:
				counter_damage = attempt["front_counter_damage"]
			attempt["counter_damage"] = counter_damage
			overrun_attempts[attempt_index] = attempt
			if counter_damage > 0:
				overrun_damage_by_target[attempt["unit_id"]] = (
					int(overrun_damage_by_target.get(attempt["unit_id"], 0)) + counter_damage
				)
				_add_damage_source(
					damage_sources_by_target, attempt["unit_id"], "Front cavalry counter", counter_damage
				)
			if reciprocal:
				var mutual_key := pair_key if pair_key < reverse_pair_key else reverse_pair_key
				if not logged_reciprocal_pairs.has(mutual_key):
					logged_reciprocal_pairs[mutual_key] = true
					log_lines.append("Reciprocal cavalry overrun: both units take their listed charge damage.")

		for attempt in overrun_attempts:
			var target_id: String = attempt["target_id"]
			var target := BattleRules.unit_by_id(round_start, target_id)
			var destroyed := BattleRules.projected_hp(target, overrun_damage_by_target) <= 0
			if attempt["reflected"]:
				log_lines.append("Front Defend: %s reflects %d to %s; defender takes 0 from this charge." % [
					BattleRules.unit_name(target_id, round_start),
					attempt["damage"],
					BattleRules.unit_name(attempt["unit_id"], round_start),
				])
				log_lines.append("Reflected damage: %d base - %d Defend = %d." % [attempt["base_damage"] + GameConfig.DEFEND_REDUCTION, GameConfig.DEFEND_REDUCTION, attempt["damage"]])
				if destroyed:
					log_lines.append("%s was defeated by combined damage; cavalry halts in its square." % [
						BattleRules.unit_name(target_id, round_start),
					])
					actual_moves[attempt["unit_id"]] = attempt["cell"]
				else:
					log_lines.append("%s held; cavalry stopped before it." % BattleRules.unit_name(target_id, round_start))
				continue
			var formula := "%d base" % attempt["base_damage"]
			if attempt["defended"]:
				formula = "%d base - %d Defend = %d" % [attempt["base_damage"] + GameConfig.DEFEND_REDUCTION, GameConfig.DEFEND_REDUCTION, attempt["base_damage"]]
			formula += " x%d = %d" % [attempt["multiplier"], attempt["damage"]]
			var recipient := BattleRules.unit_name(target_id, round_start)
			if attempt["counter_damage"] > 0:
				formula += "; attacker takes %d counter" % attempt["counter_damage"]
			log_lines.append("%s -> %s (%s, %s): %s damage." % [
				BattleRules.unit_name(attempt["unit_id"], round_start),
				recipient,
				attempt["direction"],
				BattleRules.cell_name(attempt["cell"], _board_size),
				formula,
			])
			if attempt["counter_damage"] > 0:
				log_lines.append("Frontal cavalry clash: half of 2 = %d counter-damage to attacker." % attempt["counter_damage"])
			if destroyed and attempt["direction"] == "front":
				log_lines.append("%s defeated; cavalry halts in the cleared square." % recipient)
			elif destroyed:
				log_lines.append("%s defeated; cavalry continues its charge." % recipient)
			else:
				log_lines.append("%s survived; cavalry stops before it." % recipient)
			if not destroyed:
				continue
			if attempt["direction"] == "front":
				actual_moves[attempt["unit_id"]] = attempt["cell"]
				continue
			stopped.erase(attempt["unit_id"])
			progress[attempt["unit_id"]] += 1
			actual_moves[attempt["unit_id"]] = attempt["cell"]

	return actual_moves


func _add_firing_smoke(shooter_cell: Vector2i, target_cell: Vector2i) -> void:
	var line_of_fire := BattleRules.line_of_fire_cells(shooter_cell, target_cell)
	for index in range(mini(FIRING_SMOKE_SQUARES, line_of_fire.size())):
		_smoke_cells.append(line_of_fire[index])


# A penetrating shot keeps travelling past its primary target, hitting any other units on the line
# of fire within range and sight, up to its penetration limit. Each hit after the primary one does
# less damage (penetration_falloff per hit) and can still be reduced by Defend.
func _apply_penetrating_hits(
	attacker: Dictionary,
	primary_id: String,
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	base_damage: int,
	damage_by_target: Dictionary,
	damage_sources_by_target: Dictionary,
	line_cells: Array[Vector2i],
	log_lines: Array[String]
) -> void:
	var origin: Vector2i = attacker["pos"]
	var ray := Vector2(BattleRules.unit_by_id(_units, primary_id)["pos"] - origin).normalized()
	var candidates: Array = []
	for unit in _units:
		if unit["id"] == primary_id:
			continue
		var offset := Vector2(unit["pos"] - origin)
		var along := offset.dot(ray)
		if along <= 0.0 or absf(offset.x * ray.y - offset.y * ray.x) > 0.5:
			continue
		candidates.append({"unit": unit, "along": along})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["along"] < b["along"])
	var extra_hits := BattleRules.penetration_hits(attacker) - 1
	var hits := 0
	for candidate in candidates:
		if hits >= extra_hits:
			break
		var unit: Dictionary = candidate["unit"]
		var cell: Vector2i = unit["pos"]
		if BattleRules.projected_hp(unit, damage_by_target) <= 0:
			continue
		if not BattleRules.in_attack_range(attacker, origin, cell):
			continue
		if not BattleRules.has_line_of_sight(origin, cell, _terrain):
			continue
		if not BattleRules.is_in_field_of_fire(origin, cell, attacker["facing"]):
			continue
		hits += 1
		var unit_id: String = unit["id"]
		var order := BattleRules.order_for(unit, blue_orders, enemy_orders)
		var defended: bool = order.kind == BattleOrder.Kind.DEFEND and BattleRules.can_defend(unit)
		var damage := maxi(0, base_damage - BattleRules.penetration_falloff(attacker) * hits)
		if defended:
			damage = maxi(0, damage - GameConfig.DEFEND_REDUCTION)
		var crossed_line := _moved_through_line(unit_id, round_start, line_cells)
		if crossed_line:
			damage = floori(damage / 2.0)
		log_lines.append("%s's shot penetrates to %s at %s: %d dmg%s%s." % [
			BattleRules.unit_name(attacker["id"], round_start),
			BattleRules.unit_name(unit_id, round_start),
			BattleRules.cell_name(cell, _board_size),
			damage,
			" (Defend)" if defended else "",
			" (moved through the line of fire: half damage)" if crossed_line else "",
		])
		damage_by_target[unit_id] = int(damage_by_target.get(unit_id, 0)) + damage
		_add_damage_source(
			damage_sources_by_target, unit_id,
			"Penetrating shot from %s" % BattleRules.unit_name(attacker["id"], round_start), damage
		)


# The unit a ground shot hits: whoever stands on the square at round start, else the first unit the shot meets
# continuing along its line of fire (within attack range). Empty string when it reaches no unit.
func _ground_shot_victim_id(attacker: Dictionary, aim: Vector2i, round_start: Array[Dictionary]) -> String:
	var occupant := BattleRules.unit_at(round_start, aim)
	if not occupant.is_empty():
		return occupant["id"]
	var origin: Vector2i = attacker["pos"]
	var direction := aim - origin
	var steps := ceili(float(BattleRules.attack_range(attacker)) / float(maxi(absi(direction.x), absi(direction.y))))
	var far_end := origin + direction * maxi(steps, 1)
	var blocker := BattleRules.first_unit_on_attack_line(round_start, origin, far_end, attacker["id"], "")
	if blocker.is_empty() or not BattleRules.in_attack_range(attacker, origin, blocker["pos"]):
		return ""
	return blocker["id"]


# A shot at a square that holds no unit: it damages a breachable wall, otherwise it only leaves smoke.
func _fire_at_ground(attacker: Dictionary, aim: Vector2i, round_start: Array[Dictionary], log_lines: Array[String]) -> void:
	var origin: Vector2i = attacker["pos"]
	var attacker_name := BattleRules.unit_name(attacker["id"], round_start)
	if (
		not BattleRules.in_attack_range(attacker, origin, aim)
		or not BattleRules.is_in_field_of_fire(origin, aim, attacker["facing"])
		or not BattleRules.has_line_of_sight(origin, aim, _terrain)
	):
		log_lines.append("%s %s -> %s: out of range, arc or sight; no shot." % [
			attacker_name, BattleRules.cell_name(origin, _board_size), BattleRules.cell_name(aim, _board_size),
		])
		return
	if BattleRules.needs_reload(attacker):
		var shooter := BattleRules.unit_by_id(_units, attacker["id"])
		shooter["reload_left"] = BattleRules.reload_rounds(attacker)
		shooter["reloading"] = true
		_add_firing_smoke(origin, aim)
	var terrain_id := Terrain.type_at(_terrain, aim)
	if Terrain.max_hp(terrain_id) > 0 and UnitTypes.stat(attacker, "breaches_walls"):
		var damage := BattleRules.attack_damage(attacker)
		_wall_damage[aim] = int(_wall_damage.get(aim, 0)) + damage
		log_lines.append("%s %s -> wall at %s: %d dmg." % [attacker_name, BattleRules.cell_name(origin, _board_size), BattleRules.cell_name(aim, _board_size), damage])
	else:
		log_lines.append("%s %s -> empty square %s: no damage, smoke only." % [attacker_name, BattleRules.cell_name(origin, _board_size), BattleRules.cell_name(aim, _board_size)])


const NO_CELL := Vector2i(-1, -1)


# Overwatch: a ready ranged unit fires once at the nearest enemy that moved through its sight, range and arc
# this round ("nearest" measured from the watcher to the enemy's round-start square). Fired after all movement.
func _resolve_overwatch(
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	damage_by_target: Dictionary,
	damage_sources_by_target: Dictionary,
	log_lines: Array[String]
) -> void:
	for watcher in round_start:
		var order := BattleRules.order_for(watcher, blue_orders, enemy_orders)
		if order.kind != BattleOrder.Kind.OVERWATCH:
			continue
		var watcher_name := BattleRules.unit_name(watcher["id"], round_start)
		if BattleRules.is_reloading(watcher) or BattleRules.is_spiked(watcher):
			log_lines.append("%s cannot keep overwatch while reloading or spiked." % watcher_name)
			continue
		var watcher_position: Vector2i = watcher["pos"]
		var best_mover: Dictionary = {}
		var best_cell := NO_CELL
		var best_distance := 0
		for mover in round_start:
			if mover["team"] == watcher["team"]:
				continue
			var crossing := _first_overwatched_cell(watcher, mover)
			if crossing == NO_CELL:
				continue
			var distance := BattleRules.manhattan(watcher_position, mover["pos"])
			if best_mover.is_empty() or distance < best_distance:
				best_mover = mover
				best_cell = crossing
				best_distance = distance
		if best_mover.is_empty():
			log_lines.append("%s overwatch: no enemy crossed its sight." % watcher_name)
			continue

		var damage := BattleRules.attack_damage(watcher)
		var target_id: String = best_mover["id"]
		if BattleRules.needs_reload(watcher):
			var shooter := BattleRules.unit_by_id(_units, watcher["id"])
			shooter["reload_left"] = BattleRules.reload_rounds(watcher)
			shooter["reloading"] = true
		_add_firing_smoke(watcher_position, best_cell)
		damage_by_target[target_id] = int(damage_by_target.get(target_id, 0)) + damage
		_add_damage_source(
			damage_sources_by_target, target_id,
			"Overwatch from %s" % watcher_name, damage
		)
		log_lines.append("%s overwatch -> %s at %s: %d dmg." % [
			watcher_name,
			BattleRules.unit_name(target_id, round_start),
			BattleRules.cell_name(best_cell, _board_size),
			damage,
		])


# The first square on the mover's route this round that the watcher can target (range, arc and sight), or NO_CELL.
func _first_overwatched_cell(watcher: Dictionary, mover: Dictionary) -> Vector2i:
	var start: Vector2i = mover["pos"]
	var finish: Vector2i = BattleRules.unit_by_id(_units, mover["id"])["pos"]
	if start == finish:
		return NO_CELL
	var watcher_position: Vector2i = watcher["pos"]
	for cell in BattleRules.walk_path(start, finish, _terrain, _board_size):
		if cell == start or cell == watcher_position:
			continue
		if (
			BattleRules.in_attack_range(watcher, watcher_position, cell)
			and BattleRules.is_in_field_of_fire(watcher_position, cell, watcher["facing"])
			and BattleRules.has_line_of_sight(watcher_position, cell, _terrain)
		):
			return cell
	return NO_CELL


# True when the unit's walked route this round crossed one of the line-of-fire squares.
func _moved_through_line(unit_id: String, round_start: Array[Dictionary], line_cells: Array[Vector2i]) -> bool:
	var start: Vector2i = BattleRules.unit_by_id(round_start, unit_id)["pos"]
	var finish: Vector2i = BattleRules.unit_by_id(_units, unit_id)["pos"]
	if start == finish:
		return false
	for cell in BattleRules.walk_path(start, finish, _terrain, _board_size):
		if cell in line_cells:
			return true
	return false


func _apply_wall_damage(log_lines: Array[String]) -> void:
	for cell in _wall_damage:
		var max_hp := Terrain.max_hp(_terrain[cell])
		var remaining := int(_wall_hp.get(cell, max_hp)) - int(_wall_damage[cell])
		if remaining <= 0:
			_terrain.erase(cell)
			_wall_hp.erase(cell)
			log_lines.append("Wall at %s is destroyed." % BattleRules.cell_name(cell, _board_size))
		else:
			_wall_hp[cell] = remaining
			log_lines.append("Wall at %s has %d of %d HP left." % [BattleRules.cell_name(cell, _board_size), remaining, max_hp])


func _update_smoke() -> void:
	# Existing smoke ages first, so smoke created this round lasts through the next two resolutions.
	for cell in _terrain.keys():
		if _terrain[cell] == "smoke":
			_terrain[cell] = "smoke_fading"
		elif _terrain[cell] == "smoke_fading":
			_terrain.erase(cell)
	for cell in _smoke_cells:
		if not _terrain.has(cell) or _terrain[cell] in ["smoke", "smoke_fading"]:
			_terrain[cell] = "smoke"


func _add_damage_source(sources_by_target: Dictionary, target_id: String, source: String, damage: int) -> void:
	if damage <= 0:
		return
	if not sources_by_target.has(target_id):
		sources_by_target[target_id] = []
	sources_by_target[target_id].append("%s %d" % [source, damage])


func _collision_winner(contenders: Array, target: Vector2i, snapshot: Array[Dictionary]) -> String:
	var best_score := -INF
	var best_distance := INF
	var tied_ids: Array[String] = []
	for unit_id in contenders:
		var unit := BattleRules.unit_by_id(snapshot, unit_id)
		var distance := BattleRules.manhattan(unit["pos"], target)
		var score: float = float(unit["weight"]) + distance
		if score > best_score or (score == best_score and distance < best_distance):
			best_score = score
			best_distance = distance
			tied_ids = [unit_id]
		elif score == best_score and distance == best_distance:
			tied_ids.append(unit_id)
	return tied_ids[_rng.randi_range(0, tied_ids.size() - 1)]


func _adjacent_cell_toward_origin(
	target: Vector2i,
	origin: Vector2i,
	unit_id: String,
	reserved_destinations: Dictionary,
	assigned_destinations: Dictionary,
	damage_by_target: Dictionary
) -> Vector2i:
	var candidates: Array[Vector2i] = []
	if origin.x < target.x:
		candidates.append(Vector2i(target.x - 1, target.y))
	elif origin.x > target.x:
		candidates.append(Vector2i(target.x + 1, target.y))
	if origin.y < target.y:
		candidates.append(Vector2i(target.x, target.y - 1))
	elif origin.y > target.y:
		candidates.append(Vector2i(target.x, target.y + 1))

	for cell in candidates:
		if not BattleRules.is_inside_board(cell, _board_size):
			continue
		if Terrain.blocks_movement(_terrain, cell):
			continue
		if reserved_destinations.has(cell) or assigned_destinations.has(cell):
			continue
		if BattleRules.occupied_by_living_unit(_units, cell, unit_id, damage_by_target):
			continue
		return cell
	return Vector2i(-1, -1)
