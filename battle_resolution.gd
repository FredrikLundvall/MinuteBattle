class_name BattleResolution
extends RefCounted

# Resolves one round of locked orders. The round runs as GameConfig.SUBSTEPS fixed steps: walkers advance
# along their routes, collisions and overwatch are checked each step, and then shots are settled using each
# target's exposure while it moved. Damage is accumulated and applied last, so units that are fatally hit
# still complete their locked movement.


static func resolve(
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	terrain: Array,
	objective: Vector2,
	objective_rounds_to_win: int,
	player_objective_rounds: int,
	enemy_objective_rounds: int,
	army_morale: Dictionary = {},
	wind: Vector2 = Vector2.ZERO
) -> Dictionary:
	var resolution := BattleResolution.new()
	return resolution._resolve(
		round_start, blue_orders, enemy_orders, terrain, objective,
		objective_rounds_to_win, player_objective_rounds, enemy_objective_rounds, army_morale, wind
	)


var _units: Array[Dictionary] = []
var _terrain: Array = []
var _blue_orders: Dictionary = {}
var _enemy_orders: Dictionary = {}
var _objective := Vector2.ZERO
var _log: Array[String] = []
# Damage and its explanations per unit id. Applied when the round ends.
var _damage: Dictionary = {}
var _damage_sources: Dictionary = {}
var _morale_loss: Dictionary = {}
var _pool_loss := {"player": 0, "enemy": 0}
var _spike_targets: Dictionary = {}
var _volley_shooters: Dictionary = {}
var _fired_overwatch: Dictionary = {}
# Walkers are units moving along a route: {"path", "index", "charge", "keep_facing", "done", "speed"}.
var _walkers: Dictionary = {}
# Each unit's position at the round start and after every sub-step.
var _history: Dictionary = {}
var _new_smoke: Array[Vector2] = []
# Wind velocity in metres per second; existing smoke drifts by this much over a round.
var _wind := Vector2.ZERO
var _wall_hits: Array[Dictionary] = []
# Wall pieces shorter than this are dropped when a hole splits a wall.
const MIN_WALL_PIECE := 2.0


func _resolve(
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	enemy_orders: Dictionary,
	terrain: Array,
	objective: Vector2,
	objective_rounds_to_win: int,
	player_objective_rounds: int,
	enemy_objective_rounds: int,
	army_morale: Dictionary,
	wind: Vector2
) -> Dictionary:
	_units = BattleRules.copy_units(round_start)
	_terrain = terrain.duplicate(true)
	_wind = wind
	_objective = objective
	_blue_orders = _orders_with_flight(round_start, blue_orders)
	_enemy_orders = _orders_with_flight(round_start, enemy_orders)
	_apply_reload_countdown()
	_apply_rotations(round_start)
	_plan_walkers(round_start)
	_simulate_round()
	_log_moves(round_start)
	_resolve_shots(round_start)
	_apply_damage(round_start)
	_apply_wall_damage()
	_resolve_morale(round_start)

	var next_player_rounds := player_objective_rounds
	var next_enemy_rounds := enemy_objective_rounds
	var controller := _objective_controller()
	if controller == "player":
		next_player_rounds += 1
		next_enemy_rounds = 0
		_pool_loss["enemy"] += GameConfig.ARMY_OBJECTIVE_DRAIN
	elif controller == "enemy":
		next_enemy_rounds += 1
		next_player_rounds = 0
		_pool_loss["player"] += GameConfig.ARMY_OBJECTIVE_DRAIN
	else:
		next_player_rounds = 0
		next_enemy_rounds = 0

	var pools_enabled := not army_morale.is_empty()
	var next_army_morale: Dictionary = {}
	if pools_enabled:
		next_army_morale = {
			"player": int(army_morale["player"]) - int(_pool_loss["player"]),
			"enemy": int(army_morale["enemy"]) - int(_pool_loss["enemy"]),
		}
		_log.append("Army morale: Blue %d, Red %d." % [
			maxi(next_army_morale["player"], 0), maxi(next_army_morale["enemy"], 0),
		])

	if controller.is_empty():
		_log.append("Objective at %s is uncontrolled." % BattleGeometry.point_name(_objective))
	else:
		var hold_count := next_player_rounds if controller == "player" else next_enemy_rounds
		_log.append("%s controls the objective at %s (%d/%d rounds)." % [
			"Blue" if controller == "player" else "Red",
			BattleGeometry.point_name(_objective),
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
		result_reason = "the objective was held for %d rounds" % objective_rounds_to_win
	elif next_enemy_rounds >= objective_rounds_to_win:
		game_over = true
		winner = "Enemy"
		result_reason = "the objective was held for %d rounds" % objective_rounds_to_win
	elif pools_enabled and (next_army_morale["player"] <= 0 or next_army_morale["enemy"] <= 0):
		game_over = true
		var blue_left: int = next_army_morale["player"]
		var red_left: int = next_army_morale["enemy"]
		var blue_wins := blue_left > red_left or (
			blue_left == red_left and BattleRules.total_hp(_units, "player") >= BattleRules.total_hp(_units, "enemy")
		)
		winner = "Player" if blue_wins else "Enemy"
		result_reason = "the %s army's morale collapsed" % ("Red" if winner == "Player" else "Blue")

	if _log.is_empty():
		_log.append("No units moved or attacked.")
	if game_over:
		_log.append("%s wins - %s." % [winner, result_reason])

	_age_smoke()

	return {
		"units": _units,
		"terrain": _terrain,
		"log": "\n".join(_log),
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
		var destination := BattleRules.flee_destination(unit, round_start, _terrain)
		result[unit["id"]] = BattleOrder.move_to(destination) if not destination.is_equal_approx(unit["pos"]) else BattleOrder.new()
	return result


# Reloading units count down before anything fires, so a shot fired this round sets a full reload.
func _apply_reload_countdown() -> void:
	for unit in _units:
		unit["reload_left"] = maxi(BattleRules.reload_left(unit) - 1, 0)
		unit["reloading"] = BattleRules.reload_left(unit) > 0


func _apply_rotations(round_start: Array[Dictionary]) -> void:
	for unit in round_start:
		var order := BattleRules.order_for(unit, _blue_orders, _enemy_orders)
		if order.kind != BattleOrder.Kind.ROTATE:
			continue
		var rotating := BattleRules.unit_by_id(_units, unit["id"])
		rotating["facing"] = order.facing
		_log.append("%s at %s turned to %s." % [
			BattleRules.unit_name(unit["id"], _units),
			BattleGeometry.point_name(rotating["pos"]),
			BattleGeometry.facing_name(rotating["facing"]),
		])


func _plan_walkers(round_start: Array[Dictionary]) -> void:
	_walkers.clear()
	for unit in round_start:
		var order := BattleRules.order_for(unit, _blue_orders, _enemy_orders)
		if order.kind == BattleOrder.Kind.MOVE and BattleRules.can_move_to(unit, order.target, round_start, _terrain, order.keep_facing):
			_add_walker(unit, BattleRules.walk_path(unit["pos"], order.target, _terrain), false, order.keep_facing)
		elif order.kind == BattleOrder.Kind.CHARGE and BattleRules.can_charge_to(unit, order.target, _terrain):
			var straight: Array[Vector2] = [order.target]
			_add_walker(unit, straight, true, false)


func _add_walker(unit: Dictionary, path: Array[Vector2], charge: bool, keep_facing: bool) -> void:
	_walkers[unit["id"]] = {
		"path": path,
		"index": 0,
		"charge": charge,
		"keep_facing": keep_facing,
		"done": false,
		"speed": BattleRules.movement_range(unit) / GameConfig.ROUND_SECONDS,
	}


func _simulate_round() -> void:
	var step_seconds := GameConfig.ROUND_SECONDS / GameConfig.SUBSTEPS
	for unit in _units:
		_history[unit["id"]] = [unit["pos"]]
	for _step in range(GameConfig.SUBSTEPS):
		var before := _snapshot_states()
		var speeds := _advance_walkers(step_seconds)
		_resolve_collisions(before, speeds)
		_check_overwatch()
		for unit in _units:
			_history[unit["id"]].append(unit["pos"])


func _snapshot_states() -> Dictionary:
	var states := {}
	for unit in _units:
		var walker: Dictionary = _walkers.get(unit["id"], {})
		states[unit["id"]] = {"pos": unit["pos"], "index": int(walker.get("index", -1))}
	return states


# Moves every active walker along its route by its speed for one step, and turns normal movers to face
# their direction of travel. Returns the speed achieved by each unit this step.
func _advance_walkers(step_seconds: float) -> Dictionary:
	var speeds := {}
	for unit_id in _walkers:
		var walker: Dictionary = _walkers[unit_id]
		if walker["done"]:
			continue
		var unit := BattleRules.unit_by_id(_units, unit_id)
		if BattleRules.projected_hp(unit, _damage) <= 0:
			walker["done"] = true
			continue
		var path: Array[Vector2] = walker["path"]
		var start: Vector2 = unit["pos"]
		var remaining: float = float(walker["speed"]) * step_seconds * BattleGeometry.movement_factor_at(start, _terrain)
		while remaining > 0.0 and walker["index"] < path.size():
			var next_point: Vector2 = path[walker["index"]]
			var to_next: Vector2 = next_point - unit["pos"]
			var distance := to_next.length()
			if distance <= remaining:
				unit["pos"] = next_point
				remaining -= distance
				walker["index"] += 1
			else:
				unit["pos"] += to_next / distance * remaining
				remaining = 0.0
		var moved: Vector2 = unit["pos"] - start
		speeds[unit_id] = moved.length() / step_seconds
		if moved.length_squared() > 0.0 and not walker["keep_facing"]:
			unit["facing"] = moved.angle()
		if walker["index"] >= path.size():
			walker["done"] = true
	return speeds


func _resolve_collisions(before: Dictionary, speeds: Dictionary) -> void:
	var ids: Array[String] = []
	for unit in _units:
		if BattleRules.projected_hp(unit, _damage) > 0:
			ids.append(unit["id"])
	for first in range(ids.size()):
		for second in range(first + 1, ids.size()):
			var a := BattleRules.unit_by_id(_units, ids[first])
			var b := BattleRules.unit_by_id(_units, ids[second])
			if BattleRules.projected_hp(a, _damage) <= 0 or BattleRules.projected_hp(b, _damage) <= 0:
				continue
			if a["pos"].distance_to(b["pos"]) >= 2.0 * GameConfig.UNIT_RADIUS:
				continue
			_collide(a, b, before, speeds)


func _collide(a: Dictionary, b: Dictionary, before: Dictionary, speeds: Dictionary) -> void:
	var a_charging := _is_charging(a)
	var b_charging := _is_charging(b)
	var hostile: bool = a["team"] != b["team"]
	if hostile and a_charging and b_charging:
		_charge_impact(a, b, true)
		_charge_impact(b, a, true)
		return
	if hostile and a_charging:
		_charge_impact(a, b, false)
		return
	if hostile and b_charging:
		_charge_impact(b, a, false)
		return
	if a_charging or b_charging:
		var charger := a if a_charging else b
		var blocker := b if a_charging else a
		_log.append("%s was blocked by friendly %s; its charge ends." % [
			BattleRules.unit_name(charger["id"], _units), BattleRules.unit_name(blocker["id"], _units),
		])
		_halt(charger)
		_place_at_contact(charger, blocker)
		return

	var a_momentum: float = float(a["weight"]) + float(speeds.get(a["id"], 0.0))
	var b_momentum: float = float(b["weight"]) + float(speeds.get(b["id"], 0.0))
	if absf(a_momentum - b_momentum) < 0.0001:
		_restore(a, before)
		_restore(b, before)
		return
	var winner := a if a_momentum > b_momentum else b
	var loser := b if winner["id"] == a["id"] else a
	var normal: Vector2 = loser["pos"] - winner["pos"]
	normal = normal.normalized() if normal.length_squared() > 0.0 else Vector2.RIGHT
	var shoved: Vector2 = winner["pos"] + normal * 2.0 * GameConfig.UNIT_RADIUS
	if not BattleGeometry.position_clear(shoved, _terrain) or BattleUnitState.occupied(_units, shoved, loser["id"]):
		_restore(a, before)
		_restore(b, before)
		return
	loser["pos"] = shoved
	_halt(loser)
	_log.append("%s shoves %s aside." % [
		BattleRules.unit_name(winner["id"], _units), BattleRules.unit_name(loser["id"], _units),
	])


func _restore(unit: Dictionary, before: Dictionary) -> void:
	var state: Dictionary = before[unit["id"]]
	unit["pos"] = state["pos"]
	if _walkers.has(unit["id"]):
		_walkers[unit["id"]]["index"] = state["index"]


func _is_charging(unit: Dictionary) -> bool:
	return _walkers.has(unit["id"]) and bool(_walkers[unit["id"]]["charge"]) and not bool(_walkers[unit["id"]]["done"])


func _halt(unit: Dictionary) -> void:
	if _walkers.has(unit["id"]):
		_walkers[unit["id"]]["done"] = true


# Puts a halted charger just touching its target, on the side it came from.
func _place_at_contact(charger: Dictionary, target: Dictionary) -> void:
	var offset: Vector2 = charger["pos"] - target["pos"]
	var direction := offset.normalized() if offset.length_squared() > 0.0 else Vector2.LEFT
	charger["pos"] = target["pos"] + direction * 2.0 * GameConfig.UNIT_RADIUS


# A cavalry charge hits a unit: side sets damage multiplier, defenders may volley or reflect, and the charger
# either halts at contact or (when it destroys a flank or rear target) carries on along its route.
func _charge_impact(charger: Dictionary, target: Dictionary, reciprocal: bool) -> void:
	var target_order := BattleRules.order_for(target, _blue_orders, _enemy_orders)
	var side := BattleGeometry.impact_side(charger["pos"] - target["pos"], target["facing"])
	var multiplier := BattleGeometry.impact_multiplier(side)
	var defended := target_order.kind == BattleOrder.Kind.DEFEND and BattleRules.can_defend(target)
	var base := int(UnitTypes.stat(charger, "charge_damage"))
	if defended:
		base = maxi(base - GameConfig.DEFEND_REDUCTION, 1)
	var damage := base * multiplier
	var charger_name := BattleRules.unit_name(charger["id"], _units)
	var target_name := BattleRules.unit_name(target["id"], _units)

	if (
		side == "front" and UnitTypes.stat(target, "volley") and not BattleRules.is_reloading(target)
		and target_order.kind != BattleOrder.Kind.ATTACK and not _volley_shooters.has(target["id"])
	):
		_volley_shooters[target["id"]] = true
		target["reload_left"] = BattleRules.reload_rounds(target)
		target["reloading"] = true
		_add_firing_smoke(target["pos"], charger["pos"])
		var volley := int(UnitTypes.stat(target, "volley_damage"))
		_add_damage(charger["id"], volley, "Musket volley")
		_log.append("%s fires a defensive volley at the charging %s: %d damage; it must reload." % [
			target_name, charger_name, volley,
		])

	var reflected := defended and side == "front"
	var victim_id: String = charger["id"] if reflected else target["id"]
	_add_damage(victim_id, damage, "Reflected front charge" if reflected else "Charge %s x%d" % [side, multiplier])
	if not reflected and side != "front":
		_morale_loss[target["id"]] = int(_morale_loss.get(target["id"], 0)) + (
			GameConfig.FLANK_MORALE_HIT if side == "side" else GameConfig.REAR_MORALE_HIT
		)
	var counter := 0
	if not reciprocal and side == "front" and not defended and UnitTypes.stat(target, "counter_charge"):
		counter = floori(damage / 2.0)
		_add_damage(charger["id"], counter, "Front cavalry counter")
	var line := "%s -> %s (%s): %d base x%d = %d damage" % [charger_name, target_name, side, base, multiplier, damage]
	if defended:
		line += " (Defend)"
	if counter > 0:
		line += "; charger takes %d counter" % counter
	_log.append(line + ".")

	if reflected:
		_log.append("%s reflects the charge; the cavalry is stopped." % target_name)
	if reflected or side == "front" or reciprocal or BattleRules.projected_hp(target, _damage) > 0:
		_halt(charger)
		_place_at_contact(charger, target)
	else:
		_log.append("%s defeated; cavalry continues its charge." % target_name)


func _check_overwatch() -> void:
	for watcher in _units:
		var watcher_id: String = watcher["id"]
		if _fired_overwatch.has(watcher_id):
			continue
		if BattleRules.order_for(watcher, _blue_orders, _enemy_orders).kind != BattleOrder.Kind.OVERWATCH:
			continue
		if BattleRules.is_reloading(watcher) or BattleRules.is_spiked(watcher) or BattleRules.projected_hp(watcher, _damage) <= 0:
			continue
		var best: Dictionary = {}
		var best_distance := INF
		for mover in _units:
			if mover["team"] == watcher["team"] or BattleRules.projected_hp(mover, _damage) <= 0:
				continue
			var history: Array = _history[mover["id"]]
			if mover["pos"].is_equal_approx(history[history.size() - 1]):
				continue
			if not BattleRules.in_attack_range(watcher, watcher["pos"], mover["pos"]):
				continue
			if not BattleRules.in_field_of_fire(watcher["pos"], watcher["facing"], mover["pos"]):
				continue
			if BattleRules.sight_blocked(watcher["pos"], mover["pos"], _terrain):
				continue
			var distance: float = watcher["pos"].distance_to(mover["pos"])
			if distance < best_distance:
				best_distance = distance
				best = mover
		if best.is_empty():
			continue
		_fired_overwatch[watcher_id] = true
		_fire_weapon(watcher, best["pos"])
		_add_damage(best["id"], BattleRules.attack_damage(watcher), "Overwatch from %s" % BattleRules.unit_name(watcher_id, _units))
		_log.append("%s overwatch -> %s at %s: %d dmg." % [
			BattleRules.unit_name(watcher_id, _units),
			BattleRules.unit_name(best["id"], _units),
			BattleGeometry.point_name(best["pos"]),
			BattleRules.attack_damage(watcher),
		])


func _resolve_shots(round_start: Array[Dictionary]) -> void:
	for attacker in round_start:
		var order := BattleRules.order_for(attacker, _blue_orders, _enemy_orders)
		if order.kind != BattleOrder.Kind.ATTACK:
			continue
		var shooter := BattleRules.unit_by_id(_units, attacker["id"])
		if BattleRules.is_reloading(shooter):
			_log.append("%s is reloading and cannot fire." % BattleRules.unit_name(attacker["id"], _units))
			continue
		if BattleRules.is_spiked(shooter):
			_log.append("%s is spiked and cannot fire." % BattleRules.unit_name(attacker["id"], _units))
			continue
		if order.is_ground_attack():
			_resolve_ground_shot(shooter, order.target, round_start)
		else:
			_resolve_unit_shot(shooter, order.target_id)


func _resolve_unit_shot(shooter: Dictionary, target_id: String) -> void:
	var target := BattleRules.unit_by_id(_units, target_id)
	if target.is_empty() or target["team"] == shooter["team"]:
		return
	var shooter_name := BattleRules.unit_name(shooter["id"], _units)
	var header := "%s %s -> %s %s facing %s" % [
		shooter_name, BattleGeometry.point_name(shooter["pos"]),
		BattleRules.unit_name(target_id, _units), BattleGeometry.point_name(target["pos"]),
		BattleGeometry.facing_name(shooter["facing"]),
	]
	if not BattleRules.in_attack_range(shooter, shooter["pos"], target["pos"]):
		_log.append(header + ": out of range, 0 dmg.")
		return
	if not BattleRules.in_field_of_fire(shooter["pos"], shooter["facing"], target["pos"]):
		_log.append(header + ": outside the 90 degree field of fire, 0 dmg.")
		return
	if BattleRules.sight_blocked(shooter["pos"], target["pos"], _terrain):
		_log.append(header + ": terrain blocks the attack, 0 dmg.")
		return

	var hits: Array[Dictionary] = []
	var intercepted := false
	if BattleRules.penetration_hits(shooter) > 1:
		hits = _penetrating_hits(shooter, target)
	else:
		var blockers := BattleRules.units_on_segment(_units, shooter["pos"], target["pos"], [shooter["id"], target["id"]], _damage)
		if blockers.is_empty():
			hits.append(target)
		else:
			hits.append(blockers[0]["unit"])
			intercepted = true
			_log.append("%s's attack on %s was intercepted by %s at %s." % [
				shooter_name,
				BattleRules.unit_name(target_id, _units),
				BattleRules.unit_name(hits[0]["id"], _units),
				BattleGeometry.point_name(hits[0]["pos"]),
			])
	_fire_weapon(shooter, target["pos"])

	for index in range(hits.size()):
		var hit: Dictionary = hits[index]
		var damage := BattleRules.attack_damage(shooter)
		if index > 0:
			damage = maxi(0, damage - BattleRules.penetration_falloff(shooter) * index)
		var hit_order := BattleRules.order_for(hit, _blue_orders, _enemy_orders)
		var defended := hit_order.kind == BattleOrder.Kind.DEFEND and BattleRules.can_defend(hit)
		if defended:
			damage = maxi(0, damage - GameConfig.DEFEND_REDUCTION)
		var note := ""
		if _moved_through_line(hit["id"], shooter["pos"], target["pos"]):
			damage = floori(damage / 2.0)
			note = " (crossed the line of fire: half damage)"
		elif not BattleRules.in_field_of_fire(shooter["pos"], shooter["facing"], hit["pos"]):
			var exposure := _exposure(hit["id"], shooter)
			damage = floori(damage * (0.5 + 0.5 * exposure))
			note = " (left the field of fire: %d%% of its movement inside it)" % roundi(exposure * 100.0)
		if defended:
			note += " (Defend)"
		var source := "Penetrating shot from %s" % shooter_name if index > 0 else "Attack from %s" % shooter_name
		_add_damage(hit["id"], damage, source)
		_log.append("%s -> %s: %d dmg%s." % [shooter_name, BattleRules.unit_name(hit["id"], _units), damage, note])
		if index == 0 and not intercepted and UnitTypes.stat(shooter, "spikes") and UnitTypes.stat(hit, "spikeable"):
			_spike_targets[hit["id"]] = true


# A penetrating shot keeps going along its line, hitting up to its penetration limit of living units in range and sight.
func _penetrating_hits(shooter: Dictionary, target: Dictionary) -> Array[Dictionary]:
	var direction: Vector2 = (target["pos"] - shooter["pos"]).normalized()
	var far: Vector2 = shooter["pos"] + direction * BattleRules.attack_range(shooter)
	var hits: Array[Dictionary] = []
	for entry in BattleRules.units_on_segment(_units, shooter["pos"], far, [shooter["id"]], _damage):
		if hits.size() >= BattleRules.penetration_hits(shooter):
			break
		var unit: Dictionary = entry["unit"]
		if not BattleRules.in_attack_range(shooter, shooter["pos"], unit["pos"]):
			continue
		if not BattleRules.in_field_of_fire(shooter["pos"], shooter["facing"], unit["pos"]):
			continue
		if BattleRules.sight_blocked(shooter["pos"], unit["pos"], _terrain):
			continue
		hits.append(unit)
	if hits.is_empty():
		hits.append(target)
	return hits


# A shot at a point hits the unit standing there (or the first unit beyond it in range along the line).
# Otherwise it damages a breachable wall at that point, or only leaves smoke.
func _resolve_ground_shot(shooter: Dictionary, aim: Vector2, round_start: Array[Dictionary]) -> void:
	var occupant := BattleUnitState.unit_at(round_start, aim)
	if occupant.is_empty() and not aim.is_equal_approx(shooter["pos"]):
		var far: Vector2 = shooter["pos"] + (aim - shooter["pos"]).normalized() * BattleRules.attack_range(shooter)
		for entry in BattleRules.units_on_segment(_units, shooter["pos"], far, [shooter["id"]], _damage):
			var candidate: Dictionary = entry["unit"]
			if BattleRules.in_attack_range(shooter, shooter["pos"], candidate["pos"]):
				occupant = candidate
				break
	if not occupant.is_empty():
		_resolve_unit_shot(shooter, occupant["id"])
		return

	var shooter_name := BattleRules.unit_name(shooter["id"], _units)
	var header := "%s %s -> %s" % [shooter_name, BattleGeometry.point_name(shooter["pos"]), BattleGeometry.point_name(aim)]
	var feature := BattleGeometry.feature_at(aim, _terrain)
	var on_wall: bool = feature >= 0 and _terrain[feature]["type"] == "wall"
	if (
		not BattleRules.in_attack_range(shooter, shooter["pos"], aim)
		or not BattleRules.in_field_of_fire(shooter["pos"], shooter["facing"], aim)
		or BattleRules.sight_blocked(shooter["pos"], aim, _terrain, feature if on_wall else -1)
	):
		_log.append(header + ": out of range, arc or sight; no shot.")
		return
	_fire_weapon(shooter, aim)
	if on_wall and UnitTypes.stat(shooter, "breaches_walls"):
		_wall_hits.append({"feature": feature, "point": aim, "damage": BattleRules.attack_damage(shooter)})
		_log.append("%s: %d dmg to the wall." % [header, BattleRules.attack_damage(shooter)])
	else:
		_log.append("%s: open ground, smoke only." % header)


# Reloading ranged units lock their weapon and leave smoke along the line of fire.
func _fire_weapon(shooter: Dictionary, aim: Vector2) -> void:
	if not BattleRules.needs_reload(shooter):
		return
	shooter["reload_left"] = BattleRules.reload_rounds(shooter)
	shooter["reloading"] = true
	_add_firing_smoke(shooter["pos"], aim)


# True when the target's route this round passed through the shot's line of fire.
func _moved_through_line(unit_id: String, origin: Vector2, aim: Vector2) -> bool:
	var history: Array = _history[unit_id]
	var final_position: Vector2 = history[history.size() - 1]
	for index in range(history.size() - 1):
		var sample: Vector2 = history[index]
		if sample.distance_to(final_position) < 0.01:
			continue
		if BattleGeometry.segment_point_distance(origin, aim, sample) <= GameConfig.UNIT_RADIUS:
			return true
	return false


# Fraction of the target's moving sub-steps spent inside the shooter's firing arc and range.
func _exposure(unit_id: String, shooter: Dictionary) -> float:
	var history: Array = _history[unit_id]
	var moving := 0
	var exposed := 0
	for index in range(1, history.size()):
		var previous: Vector2 = history[index - 1]
		var current: Vector2 = history[index]
		if current.is_equal_approx(previous):
			continue
		moving += 1
		if BattleRules.in_field_of_fire(shooter["pos"], shooter["facing"], current) and BattleRules.in_attack_range(shooter, shooter["pos"], current):
			exposed += 1
	return 0.0 if moving == 0 else float(exposed) / moving


func _add_firing_smoke(from: Vector2, to: Vector2) -> void:
	var direction := (to - from).normalized()
	var distance := from.distance_to(to)
	for spawn_distance in GameConfig.SMOKE_SPAWN_DISTANCES:
		if spawn_distance < distance:
			_new_smoke.append(from + direction * spawn_distance)


func _add_damage(unit_id: String, amount: int, source: String) -> void:
	if amount <= 0:
		return
	_damage[unit_id] = int(_damage.get(unit_id, 0)) + amount
	if not _damage_sources.has(unit_id):
		_damage_sources[unit_id] = []
	_damage_sources[unit_id].append("%s %d" % [source, amount])


func _log_moves(round_start: Array[Dictionary]) -> void:
	for unit in round_start:
		var moved := BattleRules.unit_by_id(_units, unit["id"])
		if moved["pos"].distance_to(unit["pos"]) < 0.01:
			continue
		_log.append("%s moved from %s to %s facing %s." % [
			BattleRules.unit_name(unit["id"], _units),
			BattleGeometry.point_name(unit["pos"]),
			BattleGeometry.point_name(moved["pos"]),
			BattleGeometry.facing_name(moved["facing"]),
		])


func _apply_damage(round_start: Array[Dictionary]) -> void:
	var eliminated: Array[String] = []
	for target_id in _damage:
		var damaged := BattleRules.unit_by_id(_units, target_id)
		var damage: int = _damage[target_id]
		var hp_lost := clampi(damage, 0, int(damaged["hp"]))
		damaged["hp"] = int(damaged["hp"]) - damage
		_pool_loss[damaged["team"]] += hp_lost
		_morale_loss[target_id] = int(_morale_loss.get(target_id, 0)) + hp_lost * GameConfig.MORALE_PER_HP
		var terms: Array = _damage_sources.get(target_id, [])
		var shown := ""
		for term in terms:
			shown += ("" if shown.is_empty() else " + ") + str(term)
		if shown.is_empty():
			shown = "No damage"
		var original := BattleRules.unit_by_id(round_start, target_id)
		_log.append("DAMAGE_SUMMARY|%s|%s %s at %s: %s = %d total; %d HP left." % [
			damaged["team"],
			"Blue" if damaged["team"] == "player" else "Red",
			damaged["kind"],
			BattleGeometry.point_name(original["pos"]),
			shown,
			damage,
			maxi(int(damaged["hp"]), 0),
		])
		if int(damaged["hp"]) <= 0:
			eliminated.append(target_id)
		elif BattleRules.is_routing(damaged) and damage > 0:
			eliminated.append(target_id)
			_log.append("%s was caught while routing and shattered." % BattleRules.unit_name(target_id, round_start))
	for unit_id in eliminated:
		var original := BattleRules.unit_by_id(round_start, unit_id)
		_pool_loss[original["team"]] += GameConfig.ARMY_DEFEAT_LOSS
		_log.append("%s was defeated at %s." % [
			BattleRules.unit_name(unit_id, round_start), BattleGeometry.point_name(original["pos"]),
		])
		BattleRules.remove_unit(_units, unit_id)
	# A spike lands at the end of the round, so the cannon still gets its shot in this resolution.
	for unit_id in _spike_targets:
		var spiked_unit := BattleRules.unit_by_id(_units, unit_id)
		if spiked_unit.is_empty():
			continue
		spiked_unit["spiked"] = true
		_log.append("%s is spiked by cavalry and can no longer fire." % BattleRules.unit_name(unit_id, round_start))


# Each breaching hit weakens a circle of the wall around its impact point. Where overlapping circles reach
# the wall's HP, the wall is split at that point and a hole opens.
func _apply_wall_damage() -> void:
	for hit in _wall_hits:
		var wall: Dictionary = _terrain[hit["feature"]]
		var center := _closest_point_on_wall(wall, hit["point"])
		wall["damage_spots"].append({"center": center, "damage": hit["damage"]})
		_log.append("Wall at %s weakened by %d; %d HP left." % [
			BattleGeometry.point_name(center), hit["damage"], Terrain.wall_remaining_hp(wall),
		])
	var rebuilt: Array = []
	for feature in _terrain:
		if feature["type"] == "wall":
			rebuilt.append_array(_split_at_holes(feature))
		else:
			rebuilt.append(feature)
	_terrain = rebuilt


func _split_at_holes(wall: Dictionary) -> Array:
	var hole := _hole_center(wall)
	if hole == Vector2.INF:
		return [wall]
	var a: Vector2 = wall["a"]
	var b: Vector2 = wall["b"]
	var direction := (b - a).normalized()
	var length := a.distance_to(b)
	var along := (hole - a).dot(direction)
	var start := along - GameConfig.WALL_HOLE_RADIUS
	var end := along + GameConfig.WALL_HOLE_RADIUS
	_log.append("Wall at %s is breached: a hole opens." % BattleGeometry.point_name(hole))
	var pieces: Array = []
	if start >= MIN_WALL_PIECE:
		pieces.append(_wall_piece(a, a + direction * start, wall))
	if length - end >= MIN_WALL_PIECE:
		pieces.append(_wall_piece(a + direction * end, b, wall))
	var result: Array = []
	for piece in pieces:
		result.append_array(_split_at_holes(piece))
	return result


# The centre of a weakening circle whose overlaps reach the wall's HP, or Vector2.INF.
func _hole_center(wall: Dictionary) -> Vector2:
	for spot in wall["damage_spots"]:
		if Terrain.wall_damage_at(wall, spot["center"]) >= int(Terrain.TYPES["wall"]["hp"]):
			return spot["center"]
	return Vector2.INF


# A wall piece from one point to another, keeping the weakening circles that touch it.
func _wall_piece(from: Vector2, to: Vector2, wall: Dictionary) -> Dictionary:
	var spots: Array = []
	for spot in wall["damage_spots"]:
		if BattleGeometry.segment_point_distance(from, to, spot["center"]) < 0.01:
			spots.append(spot)
	return {"type": "wall", "a": from, "b": to, "damage_spots": spots}


func _closest_point_on_wall(wall: Dictionary, point: Vector2) -> Vector2:
	var a: Vector2 = wall["a"]
	var b: Vector2 = wall["b"]
	var length_squared := (b - a).length_squared()
	var t := 0.0 if length_squared == 0.0 else clampf((point - a).dot(b - a) / length_squared, 0.0, 1.0)
	return a.lerp(b, t)


# Applies this round's morale changes: damage/charge hits, quiet-round recovery, routs, rallies.
func _resolve_morale(round_start: Array[Dictionary]) -> void:
	var newly_routed: Array[String] = []
	for unit in _units:
		var unit_id: String = unit["id"]
		var was_routing := BattleRules.is_routing(unit)
		var loss := int(_morale_loss.get(unit_id, 0))
		if loss > 0:
			unit["morale"] = maxi(BattleRules.morale_of(unit) - loss, 0)
		elif not was_routing:
			unit["morale"] = mini(BattleRules.morale_of(unit) + GameConfig.MORALE_RECOVERY, GameConfig.MAX_MORALE)
		if was_routing:
			unit["routing"] = int(unit["routing"]) - 1
			if int(unit["routing"]) <= 0:
				unit["routing"] = 0
				unit["morale"] = GameConfig.RALLY_MORALE
				_log.append("%s rallies with %d morale and can take orders again." % [
					BattleRules.unit_name(unit_id, round_start), GameConfig.RALLY_MORALE,
				])
		elif BattleRules.morale_of(unit) <= 0:
			_start_rout(unit, round_start)
			newly_routed.append(unit_id)

	# A rout shakes nearby friends, which can chain into further routs.
	while not newly_routed.is_empty():
		var routed := BattleRules.unit_by_id(_units, newly_routed.pop_front())
		for unit in _units:
			if (
				unit["team"] != routed["team"] or unit["id"] == routed["id"]
				or BattleRules.is_routing(unit)
				or unit["pos"].distance_to(routed["pos"]) > GameConfig.ROUT_NEIGHBOUR_RANGE
			):
				continue
			unit["morale"] = maxi(BattleRules.morale_of(unit) - GameConfig.ROUT_NEIGHBOUR_HIT, 0)
			_log.append("%s is shaken by the rout of %s (morale %d)." % [
				BattleRules.unit_name(unit["id"], round_start),
				BattleRules.unit_name(routed["id"], round_start),
				BattleRules.morale_of(unit),
			])
			if BattleRules.morale_of(unit) <= 0:
				_start_rout(unit, round_start)
				newly_routed.append(unit["id"])


func _start_rout(unit: Dictionary, round_start: Array[Dictionary]) -> void:
	unit["routing"] = GameConfig.ROUT_ROUNDS
	_pool_loss[unit["team"]] += GameConfig.ARMY_ROUT_LOSS
	_log.append("%s breaks and routs toward its home edge!" % BattleRules.unit_name(unit["id"], round_start))


# The side with non-routing units on the objective, if the other side has none.
func _objective_controller() -> String:
	var player_units := 0
	var enemy_units := 0
	for unit in _units:
		if BattleRules.is_routing(unit) or unit["pos"].distance_to(_objective) > GameConfig.OBJECTIVE_RADIUS:
			continue
		if unit["team"] == "player":
			player_units += 1
		else:
			enemy_units += 1
	if player_units > 0 and enemy_units == 0:
		return "player"
	if enemy_units > 0 and player_units == 0:
		return "enemy"
	return ""


# Existing smoke ages and drifts with the wind first, so smoke created this round lasts through the next two resolutions.
func _age_smoke() -> void:
	var kept: Array = []
	for feature in _terrain:
		if feature["type"] == "smoke":
			feature["center"] = feature["center"] + _wind * GameConfig.ROUND_SECONDS
			feature["rounds_left"] = int(feature["rounds_left"]) - 1
			if int(feature["rounds_left"]) <= 0:
				continue
		kept.append(feature)
	for center in _new_smoke:
		kept.append(Terrain.make_smoke(center, GameConfig.SMOKE_ROUNDS))
	_terrain = kept
