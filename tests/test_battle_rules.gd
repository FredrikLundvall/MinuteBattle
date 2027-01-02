extends SceneTree

# Headless rule tests for the continuous battlefield. Run with:
#   godot --headless --path . --script res://tests/test_battle_rules.gd

const Resolution = preload("res://battle_resolution.gd")
const EnemyAI = preload("res://enemy_ai.gd")

var failures := 0


func _initialize() -> void:
	_test_route_around_wall()
	_test_charge_blocked_by_wall()
	_test_firing_arc_edges()
	_test_units_cannot_overlap()
	_test_shot_is_intercepted_by_first_unit()
	_test_rear_charge_overruns_destroyed_unit()
	_test_front_charge_stops_at_contact()
	_test_pike_defend_reflects_charge()
	_test_penetrating_cannon_shot()
	_test_overwatch_fires_during_movement()
	_test_free_rotation_turns_to_any_angle()
	_test_forest_blocks_sight_from_depth()
	_test_mud_doubles_route_cost_without_blocking()
	_test_smoke_ages_and_clears()
	_test_smoke_drifts_with_wind()
	_test_overlapping_wall_damage_opens_hole()
	_test_units_pass_through_wall_gap()
	_test_red_plan_depends_only_on_snapshot()
	print("Battle rule tests finished with %d failure(s)." % failures)
	quit(1 if failures > 0 else 0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _unit(id: String, team: String, kind: String, pos: Vector2, facing: float) -> Dictionary:
	return {
		"id": id,
		"team": team,
		"kind": kind,
		"weight": UnitTypes.kind_stat(kind, "weight"),
		"pos": pos,
		"facing": facing,
		"hp": UnitTypes.kind_stat(kind, "hp"),
	}


func _resolve(units: Array[Dictionary], blue: Dictionary, red: Dictionary, terrain: Array) -> Dictionary:
	return Resolution.resolve(units, blue, red, terrain, GameConfig.OBJECTIVE_POS, 4, 0, 0, {})


func _test_route_around_wall() -> void:
	var terrain: Array = [Terrain.make_wall(Vector2(150, 100), Vector2(150, 200))]
	var start := Vector2(120, 150)
	var goal := Vector2(180, 150)
	_check(not BattleGeometry.path_clear(start, goal, terrain), "a straight route through a wall is blocked")
	var route := BattleGeometry.walk_path(start, goal, terrain)
	_check(not route.is_empty(), "a route exists around the wall")
	_check(
		BattleGeometry.path_length(start, route) > start.distance_to(goal) + 20.0,
		"the detour is longer than the straight line"
	)
	var previous := start
	var clear := true
	for point in route:
		clear = clear and BattleGeometry.path_clear(previous, point, terrain)
		previous = point
	_check(clear, "every leg of the route keeps clear of the wall")


func _test_charge_blocked_by_wall() -> void:
	var cavalry := _unit("b_cav", "player", "Cavalry", Vector2(100, 150), 0.0)
	var walled: Array = [Terrain.make_wall(Vector2(130, 120), Vector2(130, 180))]
	_check(not BattleActions.can_charge_to(cavalry, Vector2(150, 150), walled), "a wall across the charge line blocks it")
	_check(BattleActions.can_charge_to(cavalry, Vector2(150, 150), []), "the same charge is legal without the wall")


func _test_firing_arc_edges() -> void:
	var origin := Vector2(100, 100)
	var inside := origin + Vector2.from_angle(deg_to_rad(44.0)) * 50.0
	var outside := origin + Vector2.from_angle(deg_to_rad(46.0)) * 50.0
	_check(BattleGeometry.in_field_of_fire(origin, 0.0, inside), "a target 44 degrees off the facing is in the arc")
	_check(not BattleGeometry.in_field_of_fire(origin, 0.0, outside), "a target 46 degrees off the facing is outside the arc")
	_check(BattleGeometry.in_field_of_fire(origin, PI, origin + Vector2.from_angle(PI - 0.3) * 50.0), "the arc wraps around -PI/PI")


func _test_units_cannot_overlap() -> void:
	var units: Array[Dictionary] = [_unit("a", "player", "Pikemen", Vector2(100, 100), 0.0)]
	_check(BattleUnitState.occupied(units, Vector2(105, 100), ""), "a centre 5 m away overlaps a 4.5 m unit")
	_check(not BattleUnitState.occupied(units, Vector2(110, 100), ""), "a centre 10 m away does not overlap")


func _test_shot_is_intercepted_by_first_unit() -> void:
	var units: Array[Dictionary] = [
		_unit("b_musk", "player", "Musketeers", Vector2(50, 100), 0.0),
		_unit("r_pike", "enemy", "Pikemen", Vector2(150, 100), PI),
		_unit("r_cav", "enemy", "Cavalry", Vector2(100, 100), PI),
	]
	var result := _resolve(units, {"b_musk": BattleOrder.attack("r_pike")}, {}, [])
	_check(BattleRules.unit_by_id(result["units"], "r_cav")["hp"] == 2, "the first unit on the line takes the shot")
	_check(BattleRules.unit_by_id(result["units"], "r_pike")["hp"] == 4, "the intended target is spared by the interception")
	_check("intercepted" in result["log"], "interception is logged")


func _test_rear_charge_overruns_destroyed_unit() -> void:
	var units: Array[Dictionary] = [
		_unit("b_cav", "player", "Cavalry", Vector2(100, 100), 0.0),
		_unit("r_pike", "enemy", "Pikemen", Vector2(120, 100), 0.0),
	]
	var result := _resolve(units, {"b_cav": BattleOrder.charge_to(Vector2(150, 100))}, {}, [])
	_check(BattleRules.unit_by_id(result["units"], "r_pike").is_empty(), "a rear charge (x3) destroys the pikemen")
	var charger := BattleRules.unit_by_id(result["units"], "b_cav")
	_check(charger["pos"].distance_to(Vector2(150, 100)) < 0.5, "the cavalry carries on to its destination after the overrun")


func _test_front_charge_stops_at_contact() -> void:
	var units: Array[Dictionary] = [
		_unit("b_cav", "player", "Cavalry", Vector2(100, 100), 0.0),
		_unit("r_pike", "enemy", "Pikemen", Vector2(120, 100), PI),
	]
	var result := _resolve(units, {"b_cav": BattleOrder.charge_to(Vector2(150, 100))}, {}, [])
	var pike := BattleRules.unit_by_id(result["units"], "r_pike")
	_check(pike["hp"] == 2, "a front charge deals x1 damage")
	var charger := BattleRules.unit_by_id(result["units"], "b_cav")
	_check(absf(charger["pos"].x - 111.0) < 1.0, "a surviving front target stops the cavalry touching it")


func _test_pike_defend_reflects_charge() -> void:
	var units: Array[Dictionary] = [
		_unit("b_cav", "player", "Cavalry", Vector2(100, 100), 0.0),
		_unit("r_pike", "enemy", "Pikemen", Vector2(120, 100), PI),
	]
	var result := _resolve(units, {"b_cav": BattleOrder.charge_to(Vector2(150, 100))}, {"r_pike": BattleOrder.simple(BattleOrder.Kind.DEFEND)}, [])
	_check(BattleRules.unit_by_id(result["units"], "r_pike")["hp"] == 4, "Defend reflects a front charge away from the pikemen")
	_check(BattleRules.unit_by_id(result["units"], "b_cav")["hp"] == 3, "the reflected damage (1) lands on the charger")


func _test_penetrating_cannon_shot() -> void:
	var units: Array[Dictionary] = [
		_unit("b_can", "player", "Cannon", Vector2(100, 100), 0.0),
		_unit("r1", "enemy", "Pikemen", Vector2(150, 100), PI),
		_unit("r2", "enemy", "Pikemen", Vector2(160, 100), PI),
		_unit("r3", "enemy", "Pikemen", Vector2(170, 100), PI),
		_unit("r4", "enemy", "Pikemen", Vector2(180, 100), PI),
	]
	var result := _resolve(units, {"b_can": BattleOrder.attack("r1")}, {}, [])
	_check(BattleRules.unit_by_id(result["units"], "r1").is_empty(), "the primary target takes the full 5 damage")
	_check(BattleRules.unit_by_id(result["units"], "r2").is_empty(), "the second unit takes 4 and is destroyed")
	_check(BattleRules.unit_by_id(result["units"], "r3")["hp"] == 1, "the third unit takes 3")
	_check(BattleRules.unit_by_id(result["units"], "r4")["hp"] == 4, "penetration stops after three units")


func _test_free_rotation_turns_to_any_angle() -> void:
	var units: Array[Dictionary] = [
		_unit("b_cav", "player", "Cavalry", Vector2(100, 100), 0.0),
	]
	var result := _resolve(units, {"b_cav": BattleOrder.rotate_to(2.0)}, {}, [])
	_check(is_equal_approx(BattleRules.unit_by_id(result["units"], "b_cav")["facing"], 2.0), "a rotate order turns the unit to the chosen angle in one round")
	_check(BattleRules.unit_by_id(result["units"], "b_cav")["pos"].is_equal_approx(Vector2(100, 100)), "rotating does not move the unit")


func _test_overwatch_fires_during_movement() -> void:
	var units: Array[Dictionary] = [
		_unit("r_musk", "enemy", "Musketeers", Vector2(150, 100), PI / 2.0),
		_unit("b_pike", "player", "Pikemen", Vector2(150, 180), -PI / 2.0),
	]
	var result := _resolve(
		units,
		{"b_pike": BattleOrder.move_to(Vector2(150, 150))},
		{"r_musk": BattleOrder.simple(BattleOrder.Kind.OVERWATCH)},
		[]
	)
	_check(BattleRules.unit_by_id(result["units"], "b_pike")["hp"] == 2, "overwatch shoots the enemy as it enters the sight and range")
	_check("overwatch" in result["log"], "the overwatch shot is logged")


func _test_mud_doubles_route_cost_without_blocking() -> void:
	var mud: Array = [Terrain.make_area("mud", Rect2(100, 100, 50, 50))]
	var start := Vector2(50, 125)
	var goal := Vector2(200, 125)
	var route: Array[Vector2] = BattleGeometry.walk_path(start, goal, mud)
	_check(not route.is_empty(), "mud does not block movement")
	_check(is_equal_approx(BattleGeometry.path_length(start, route, mud), 200.0), "mud stretch costs double")

func _test_forest_blocks_sight_from_depth() -> void:
	var forest: Array = [Terrain.make_area("forest", Rect2(100, 100, 60, 60))]
	_check(BattleGeometry.sight_blocked(Vector2(80, 130), Vector2(190, 130), forest), "forest blocks sight to a target 30 m inside it")
	_check(not BattleGeometry.sight_blocked(Vector2(95, 130), Vector2(190, 130), forest), "a viewer within 10 m of the forest edge can see through it")


func _test_smoke_ages_and_clears() -> void:
	var units: Array[Dictionary] = [
		_unit("b_musk", "player", "Musketeers", Vector2(100, 100), 0.0),
		_unit("r_pike", "enemy", "Pikemen", Vector2(150, 100), PI),
	]
	var first := _resolve(units, {"b_musk": BattleOrder.attack("r_pike")}, {}, [])
	var smoke := _smoke_features(first["terrain"])
	_check(smoke.size() == 3, "a shot leaves smoke at 10, 20 and 30 m along its line")
	_check(not smoke.is_empty() and smoke[0]["rounds_left"] == GameConfig.SMOKE_ROUNDS, "new smoke lasts two rounds")
	var second := _resolve(first["units"], {}, {}, first["terrain"])
	smoke = _smoke_features(second["terrain"])
	_check(not smoke.is_empty() and smoke[0]["rounds_left"] == 1, "smoke thins after one round")
	var third := _resolve(second["units"], {}, {}, second["terrain"])
	_check(_smoke_features(third["terrain"]).is_empty(), "smoke clears after two rounds")


func _test_smoke_drifts_with_wind() -> void:
	var units: Array[Dictionary] = [_unit("b_pike", "player", "Pikemen", Vector2(20, 280), 0.0)]
	var wind := Vector2(0.5, 0.0)
	var terrain: Array = [Terrain.make_smoke(Vector2(50, 50), GameConfig.SMOKE_ROUNDS)]
	var result := Resolution.resolve(units, {}, {}, terrain, GameConfig.OBJECTIVE_POS, 4, 0, 0, {}, wind)
	var smoke := _smoke_features(result["terrain"])
	var expected := Vector2(50, 50) + wind * GameConfig.ROUND_SECONDS
	_check(smoke.size() == 1 and smoke[0]["center"].is_equal_approx(expected), "smoke drifts with the wind each round")


func _test_overlapping_wall_damage_opens_hole() -> void:
	var wall := Terrain.make_wall(Vector2(100, 100), Vector2(200, 100))
	var units: Array[Dictionary] = [
		_unit("b_can1", "player", "Cannon", Vector2(140, 40), PI / 2.0),
		_unit("b_can2", "player", "Cannon", Vector2(150, 40), PI / 2.0),
		_unit("b_can3", "player", "Cannon", Vector2(160, 40), PI / 2.0),
	]
	var aim := Vector2(150, 100)
	var single := _resolve(units, {"b_can1": BattleOrder.attack_point(aim)}, {}, [wall])
	var single_walls := _wall_features(single["terrain"])
	_check(single_walls.size() == 1, "one cannon shot leaves the wall whole")
	_check(not single_walls.is_empty() and Terrain.wall_remaining_hp(single_walls[0]) == 10, "one cannon shot leaves the wall at 10 HP")
	var volley := _resolve(units, {
		"b_can1": BattleOrder.attack_point(aim),
		"b_can2": BattleOrder.attack_point(aim),
		"b_can3": BattleOrder.attack_point(aim),
	}, {}, [wall])
	var pieces := _wall_features(volley["terrain"])
	_check(pieces.size() == 2, "three overlapping weakened circles (15 damage) open a hole in the wall")
	if pieces.size() == 2:
		_check(pieces[0]["b"].x < 150.0 - GameConfig.WALL_HOLE_RADIUS + 0.5 or pieces[1]["b"].x < 150.0 - GameConfig.WALL_HOLE_RADIUS + 0.5, "a piece stops at the hole's left edge")
		_check(pieces[0]["a"].x > 150.0 + GameConfig.WALL_HOLE_RADIUS - 0.5 or pieces[1]["a"].x > 150.0 + GameConfig.WALL_HOLE_RADIUS - 0.5, "a piece starts at the hole's right edge")


func _wall_features(terrain: Array) -> Array:
	var walls: Array = []
	for feature in terrain:
		if feature["type"] == "wall":
			walls.append(feature)
	return walls


func _test_units_pass_through_wall_gap() -> void:
	var terrain: Array = [
		Terrain.make_wall(Vector2(100, 100), Vector2(143, 100)),
		Terrain.make_wall(Vector2(157, 100), Vector2(200, 100)),
	]
	_check(BattleGeometry.path_clear(Vector2(150, 80), Vector2(150, 120), terrain), "a half-size unit passes straight through a 14 m gap")
	_check(not BattleGeometry.path_clear(Vector2(100, 80), Vector2(100, 120), [Terrain.make_wall(Vector2(100, 100), Vector2(200, 100))]), "a solid wall still blocks")


func _smoke_features(terrain: Array) -> Array:
	var smoke: Array = []
	for feature in terrain:
		if feature["type"] == "smoke":
			smoke.append(feature)
	return smoke


# Red's plan is a pure function of the round-start snapshot and its random stream.
func _test_red_plan_depends_only_on_snapshot() -> void:
	var snapshot: Array[Dictionary] = [
		_unit("r_pike", "enemy", "Pikemen", Vector2(150, 60), PI / 2.0),
		_unit("r_cav", "enemy", "Cavalry", Vector2(100, 40), PI / 2.0),
		_unit("b_pike", "player", "Pikemen", Vector2(150, 140), -PI / 2.0),
	]
	var first := _plan(snapshot, 7)
	var second := _plan(snapshot, 7)
	_check(first == second, "the same snapshot and seed give the same Red plan")


func _plan(snapshot: Array[Dictionary], seed_value: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var orders := EnemyAI.generate_orders(snapshot, {
		"terrain": [], "objective": GameConfig.OBJECTIVE_POS, "command_points": GameConfig.COMMAND_POINTS, "rng": rng,
	})
	var parts: Array[String] = []
	for unit_id in orders:
		var order: BattleOrder = orders[unit_id]
		parts.append("%s:%d:%s:%s" % [unit_id, order.kind, order.target, order.target_id])
	parts.sort()
	return ";".join(parts)
