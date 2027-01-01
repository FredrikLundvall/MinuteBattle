extends SceneTree

const MainScript = preload("res://main.gd")
const Rules = preload("res://battle_rules.gd")
const Order = preload("res://battle_order.gd")
const Resolution = preload("res://battle_resolution.gd")
const EnemyAI = preload("res://enemy_ai.gd")

var failures := 0


func _initialize() -> void:
	_test_path_and_wall_legality()
	_test_shared_action_candidates()
	_test_typed_order_selection()
	_test_attack_interception_and_simultaneous_damage()
	_test_charge_overrun_resolution()
	_test_enemy_plan_is_independent_of_player_orders()
	_test_musketeers_and_pike_hedge()
	_test_morale_rout_fog_and_command()
	_test_cannon()
	_test_terrain_types_and_unit_data()
	_test_artillery_spiking_smoke_and_mobility()
	_test_ground_fire_walls_and_line_of_fire()
	_test_enemy_ground_fire_on_walls()
	_test_overwatch()
	if failures == 0:
		print("All prototype rule tests passed.")
	quit(1 if failures > 0 else 0)


func _test_path_and_wall_legality() -> void:
	var game = MainScript.new()
	var infantry := _unit("blue_inf", "player", "Pikemen", Vector2i(1, 1), Vector2i(1, 0))
	var units: Array[Dictionary] = [infantry]
	var walls := Terrain.of("wall", [Vector2i(2, 1)])
	game.units = units
	game.terrain = walls
	_assert_equal(
		Rules.movement_path(Vector2i(1, 1), Vector2i(3, 3)),
		[Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 3)],
		"movement route remains horizontal-first"
	)
	_assert_false(game._can_unit_move_to(infantry, Vector2i(3, 1), game.units), "detour around a wall counts toward movement range")
	_assert_true(game._can_unit_move_to(infantry, Vector2i(2, 2), game.units), "unit can walk around a wall within range")
	_assert_equal(
		Rules.walk_path(Vector2i(1, 1), Vector2i(2, 2), walls, 9),
		[Vector2i(1, 2), Vector2i(2, 2)],
		"walk path detours around the wall"
	)
	var mover := _unit("mover", "player", "Cavalry", Vector2i(10, 10), Vector2i(1, 0))
	var none: Dictionary = {}
	var mover_units: Array[Dictionary] = [mover]
	var full := Rules.movement_range(mover)
	_assert_true(Rules.can_move_to(mover, Vector2i(10 - full, 10), mover_units, none, 20), "normal move goes full range backward")
	_assert_false(Rules.can_move_to(mover, Vector2i(10 - full, 10), mover_units, none, 20, true), "half move is limited to half range")
	_assert_true(Rules.can_move_to(mover, Vector2i(10 - full / 2, 10), mover_units, none, 20, true), "half move reaches half range")
	_assert_equal(Rules.facing_after_move(mover, Vector2i(10 - full, 10), none, 20, true), Vector2i(1, 0), "half move keeps facing")
	_assert_equal(Rules.facing_after_move(mover, Vector2i(8, 9), none, 20, false), Vector2i(0, -1), "normal move faces the last step walked")
	_assert_equal(Rules.facing_after_move(mover, Vector2i(9, 10), none, 20, false), Vector2i(-1, 0), "normal backward move turns to face travel")
	_assert_false(game._can_unit_charge_to(
		_unit("red_cav", "enemy", "Cavalry", Vector2i(1, 1), Vector2i(1, 0)),
		Vector2i(3, 1)
	), "wall blocks a charge path")
	game.free()


func _test_shared_action_candidates() -> void:
	var blue := _unit("blue_inf", "player", "Pikemen", Vector2i(2, 2), Vector2i(1, 0))
	var enemy := _unit("red_inf", "enemy", "Pikemen", Vector2i(3, 2), Vector2i(-1, 0))
	var units: Array[Dictionary] = [blue, enemy]
	var actions := Rules.enumerate_unit_actions(blue, units, {}, 9)
	_assert_true(Vector2i(2, 3) in actions["move_cells"], "shared enumeration includes legal moves")
	_assert_equal(actions["attack_targets"].size(), 1, "shared enumeration includes an in-arc target")
	_assert_true(actions["can_defend"], "infantry can defend")
	var game = MainScript.new()
	game.units = units
	var preview := game._unit_action_preview(blue)
	_assert_true(preview[0].begins_with("Move ("), "unit inspector uses the shared candidate list")
	game.free()
	var cavalry := _unit("blue_cav", "player", "Cavalry", Vector2i(2, 2), Vector2i(1, 0))
	var cavalry_actions := Rules.enumerate_unit_actions(cavalry, [cavalry], {}, 9)
	_assert_false(cavalry_actions["can_defend"], "cavalry cannot defend")
	_assert_true(
		BattleOrder.Kind.ROTATE_180 in cavalry_actions["rotations"],
		"cavalry can rotate 180 degrees"
	)


func _test_typed_order_selection() -> void:
	var game = MainScript.new()
	var infantry := _unit("blue_inf", "player", "Pikemen", Vector2i(1, 1), Vector2i(0, -1))
	var units: Array[Dictionary] = [infantry]
	game.units = units
	game._handle_board_click(Vector2i(1, 1))
	_assert_equal(game.selected_unit_id, "blue_inf", "click selects a unit without raw-dictionary order casts")
	game.player_orders["blue_inf"] = Order.simple(Order.Kind.DEFEND)
	game._handle_board_click(Vector2i(1, 1))
	_assert_true(
		game.status_text.contains("order can be changed"),
		"selecting a unit with a typed pending order works"
	)
	game.free()


func _test_attack_interception_and_simultaneous_damage() -> void:
	var game = MainScript.new()
	var red_cavalry := _unit("red_cav", "enemy", "Musketeers", Vector2i(1, 1), Vector2i(1, 0))
	var red_interceptor := _unit("red_inf", "enemy", "Pikemen", Vector2i(2, 1), Vector2i(0, 1))
	var blue_target := _unit("blue_inf", "player", "Pikemen", Vector2i(4, 1), Vector2i(-1, 0))
	var live_units: Array[Dictionary] = [
		red_cavalry.duplicate(true), red_interceptor.duplicate(true), blue_target.duplicate(true),
	]
	game.units = live_units
	var snapshot: Array[Dictionary] = []
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	var result := _resolve_with(game, snapshot, {}, {"red_cav": Order.attack("blue_inf")})
	_assert_equal(game._unit_by_id("red_inf")["hp"], 2, "first unit on an attack line intercepts and takes damage")
	_assert_true("intercepted" in result["log"], "interception is recorded in the resolution log")
	game.free()

	game = MainScript.new()
	var blue_cavalry := _unit("blue_cav", "player", "Cavalry", Vector2i(2, 2), Vector2i(1, 0))
	red_cavalry = _unit("red_cav", "enemy", "Cavalry", Vector2i(3, 2), Vector2i(-1, 0))
	live_units = [blue_cavalry.duplicate(true), red_cavalry.duplicate(true)]
	game.units = live_units
	snapshot.clear()
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(
		game,
		snapshot,
		{"blue_cav": Order.attack("red_cav")},
		{"red_cav": Order.attack("blue_cav")}
	)
	_assert_equal(game._unit_by_id("blue_cav")["hp"], 2, "simultaneous attack damage applies to Blue")
	_assert_equal(game._unit_by_id("red_cav")["hp"], 2, "simultaneous attack damage applies to Red")
	game.free()

	game = MainScript.new()
	var shooter := _unit("blue_inf", "player", "Pikemen", Vector2i(1, 1), Vector2i(1, 0))
	var shielded := _unit("red_inf", "enemy", "Pikemen", Vector2i(3, 1), Vector2i(-1, 0))
	var walls := Terrain.of("wall", [Vector2i(2, 1)])
	live_units = [shooter.duplicate(true), shielded.duplicate(true)]
	game.units = live_units
	game.terrain = walls
	_assert_false(Rules.can_attack_target(shooter, shielded, walls), "wall removes the attack target")
	snapshot.clear()
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	result = _resolve_with(game, snapshot, {"blue_inf": Order.attack("red_inf")}, {})
	_assert_equal(game._unit_by_id("red_inf")["hp"], 4, "wall blocks attack damage")
	game.free()


func _test_charge_overrun_resolution() -> void:
	var game = MainScript.new()
	var charger := _unit("red_cav", "enemy", "Cavalry", Vector2i(4, 1), Vector2i(0, 1))
	var victim := _unit("blue_inf", "player", "Pikemen", Vector2i(4, 2), Vector2i(0, 1))
	var reserve := _unit("blue_cav", "player", "Cavalry", Vector2i(0, 8), Vector2i(0, -1))
	var live_units: Array[Dictionary] = [
		charger.duplicate(true), victim.duplicate(true), reserve.duplicate(true),
	]
	game.units = live_units
	var snapshot: Array[Dictionary] = []
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {}, {"red_cav": Order.charge_to(Vector2i(4, 3))})
	_assert_true(game._unit_by_id("blue_inf").is_empty(), "rear charge defeats the infantry blocker")
	_assert_equal(game._unit_by_id("red_cav")["pos"], Vector2i(4, 3), "cavalry overruns the cleared blocker cell")
	game.free()


func _test_enemy_plan_is_independent_of_player_orders() -> void:
	var game = MainScript.new()
	var snapshot: Array[Dictionary] = [
		_unit("blue_inf", "player", "Pikemen", Vector2i(4, 6), Vector2i(0, -1)),
		_unit("blue_cav", "player", "Cavalry", Vector2i(6, 6), Vector2i(0, -1)),
		_unit("red_inf", "enemy", "Pikemen", Vector2i(4, 2), Vector2i(0, 1)),
		_unit("red_cav", "enemy", "Cavalry", Vector2i(6, 2), Vector2i(0, 1)),
	]
	game.random.seed = 7123
	var first := game._generate_enemy_orders(snapshot)
	game.player_orders = {"blue_inf": Order.attack("red_inf")}
	game.random.seed = 7123
	var second := game._generate_enemy_orders(snapshot)
	_assert_equal(_order_signatures(first), _order_signatures(second), "Red plan depends only on round-start state")
	game.free()


func _test_cannon() -> void:
	var cannon := _unit("blue_can", "player", "Cannon", Vector2i(1, 4), Vector2i(1, 0))
	var walls: Dictionary = {}
	var far := _unit("red_far", "enemy", "Pikemen", Vector2i(21, 4), Vector2i(-1, 0))
	var near := _unit("red_near", "enemy", "Pikemen", Vector2i(3, 4), Vector2i(-1, 0))
	var mid := _unit("red_mid", "enemy", "Pikemen", Vector2i(5, 4), Vector2i(-1, 0))
	_assert_true(Rules.can_attack_target(cannon, far, walls), "cannon reaches 20 squares")
	_assert_false(Rules.can_attack_target(cannon, near, walls), "cannon cannot hit targets closer than 3 squares")
	_assert_false(Rules.can_defend(cannon), "cannons cannot defend")
	var game = MainScript.new()
	var live_units: Array[Dictionary] = [cannon.duplicate(true), mid.duplicate(true)]
	game.units = live_units
	var snapshot: Array[Dictionary] = []
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_can": Order.attack("red_mid")}, {})
	_assert_true(game._unit_by_id("red_mid").is_empty(), "cannon shot deals 5 and destroys a 4 HP target")
	_assert_true(Rules.is_reloading(game._unit_by_id("blue_can")), "cannons reload after firing")
	game.free()

	game = MainScript.new()
	var sturdy := _unit("red_far", "enemy", "Pikemen", Vector2i(21, 4), Vector2i(-1, 0))
	sturdy["hp"] = 30
	var live_reload: Array[Dictionary] = [cannon.duplicate(true), sturdy]
	game.units = live_reload
	for round_index in range(5):
		snapshot.clear()
		for unit in game.units:
			snapshot.append(unit.duplicate(true))
		_resolve_with(game, snapshot, {"blue_can": Order.attack("red_far")}, {})
	_assert_equal(game._unit_by_id("red_far")["hp"], 20, "cannon fires in round 1 and again after a 3-round reload")
	game.free()

	game = MainScript.new()
	var line_cannon := _unit("blue_can", "player", "Cannon", Vector2i(1, 4), Vector2i(1, 0))
	var first_in_line := _unit("red_mid", "enemy", "Pikemen", Vector2i(5, 4), Vector2i(-1, 0))
	var second_in_line := _unit("red_second", "enemy", "Pikemen", Vector2i(9, 4), Vector2i(-1, 0))
	var third_in_line := _unit("red_third", "enemy", "Pikemen", Vector2i(13, 4), Vector2i(-1, 0))
	var fourth_in_line := _unit("red_fourth", "enemy", "Pikemen", Vector2i(17, 4), Vector2i(-1, 0))
	for target in [first_in_line, second_in_line, third_in_line, fourth_in_line]:
		target["hp"] = 30
	var live_line: Array[Dictionary] = [line_cannon, first_in_line, second_in_line, third_in_line, fourth_in_line]
	game.units = live_line
	snapshot.clear()
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_can": Order.attack("red_mid")}, {})
	_assert_equal(game._unit_by_id("red_mid")["hp"], 25, "penetrating shot deals full damage to the primary target")
	_assert_equal(game._unit_by_id("red_second")["hp"], 26, "penetrating shot deals 1 less damage to the next unit")
	_assert_equal(game._unit_by_id("red_third")["hp"], 27, "penetrating shot deals 2 less damage to the third unit")
	_assert_equal(game._unit_by_id("red_fourth")["hp"], 30, "penetrating shot stops after three hits")
	game.free()


func _test_musketeers_and_pike_hedge() -> void:
	var musket := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var target := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	var walls: Dictionary = {}
	_assert_true(Rules.can_attack_target(musket, target, walls), "musketeers shoot 5 squares")
	_assert_false(Rules.can_defend(musket), "musketeers cannot defend")
	var game = MainScript.new()
	var live_units: Array[Dictionary] = [musket.duplicate(true), target.duplicate(true)]
	game.units = live_units
	var snapshot: Array[Dictionary] = []
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_musk": Order.attack("red_pike")}, {})
	_assert_equal(game._unit_by_id("red_pike")["hp"], 2, "musket shot deals 2")
	_assert_true(Rules.is_reloading(game._unit_by_id("blue_musk")), "musketeers reload after firing")
	snapshot.clear()
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_musk": Order.attack("red_pike")}, {})
	_assert_equal(game._unit_by_id("red_pike")["hp"], 2, "reloading musketeers cannot fire")
	_assert_false(Rules.is_reloading(game._unit_by_id("blue_musk")), "reload finishes after one round")
	game.free()

	game = MainScript.new()
	var shooter := _unit("blue_musk", "player", "Musketeers", Vector2i(4, 2), Vector2i(0, -1))
	var charger := _unit("red_cav", "enemy", "Cavalry", Vector2i(4, 0), Vector2i(0, 1))
	var live2: Array[Dictionary] = [shooter.duplicate(true), charger.duplicate(true)]
	game.units = live2
	snapshot.clear()
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {}, {"red_cav": Order.charge_to(Vector2i(4, 2))})
	_assert_equal(game._unit_by_id("red_cav")["hp"], 2, "loaded musketeers volley a front charge")
	_assert_true(Rules.is_reloading(game._unit_by_id("blue_musk")), "volley requires a reload")
	game.free()

	game = MainScript.new()
	var pikes := _unit("blue_pike", "player", "Pikemen", Vector2i(4, 2), Vector2i(0, -1))
	var cavalry := _unit("red_cav", "enemy", "Cavalry", Vector2i(4, 0), Vector2i(0, 1))
	var live3: Array[Dictionary] = [pikes.duplicate(true), cavalry.duplicate(true)]
	game.units = live3
	snapshot.clear()
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_pike": Order.simple(Order.Kind.DEFEND)}, {"red_cav": Order.charge_to(Vector2i(4, 2))})
	_assert_equal(game._unit_by_id("blue_pike")["hp"], 4, "pike hedge stops a front charge")
	_assert_equal(game._unit_by_id("red_cav")["hp"], 3, "pike hedge hurts the charger")
	game.free()


func _test_morale_rout_fog_and_command() -> void:
	var no_walls: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var pool := {"player": 30, "enemy": 30}

	# A shaky unit that loses HP breaks, and the army pool pays for the hit and the rout.
	var shooter := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var shaky := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	shaky["morale"] = 15
	var start: Array[Dictionary] = [shooter, shaky]
	var result: Dictionary = Resolution.resolve(start, {"blue_musk": Order.attack("red_pike")}, {}, no_walls, 9, Vector2i(4, 4), 5, 0, 0, rng, pool)
	var broken := Rules.unit_by_id(result["units"], "red_pike")
	_assert_true(Rules.is_routing(broken), "unit at zero morale routs")
	_assert_equal(result["army_morale"]["enemy"], 30 - 2 - GameConfig.ARMY_ROUT_LOSS, "army pool pays for HP and rout")

	# A routing unit flees toward its home edge and ignores its orders.
	var runner := _unit("red_pike", "enemy", "Pikemen", Vector2i(4, 4), Vector2i(0, 1))
	runner["routing"] = 2
	runner["morale"] = 0
	start = [runner, _unit("blue_pike", "player", "Pikemen", Vector2i(0, 8), Vector2i(0, -1))]
	result = Resolution.resolve(start, {}, {"red_pike": Order.move_to(Vector2i(4, 6))}, no_walls, 9, Vector2i(4, 4), 5, 0, 0, rng, pool)
	_assert_equal(Rules.unit_by_id(result["units"], "red_pike")["pos"], Vector2i(4, 1), "routing unit flees up instead of obeying")

	# It rallies once the rout timer ends.
	runner["routing"] = 1
	start = [runner, _unit("blue_pike", "player", "Pikemen", Vector2i(0, 8), Vector2i(0, -1))]
	result = Resolution.resolve(start, {}, {}, no_walls, 9, Vector2i(4, 4), 5, 0, 0, rng, pool)
	var rallied := Rules.unit_by_id(result["units"], "red_pike")
	_assert_false(Rules.is_routing(rallied), "unit rallies after its rout")
	_assert_equal(Rules.morale_of(rallied), GameConfig.RALLY_MORALE, "rallied units return at rally morale")

	# A routing unit that is hit is destroyed even with HP left.
	var cornered := _unit("red_pike", "enemy", "Pikemen", Vector2i(4, 0), Vector2i(0, 1))
	cornered["routing"] = 2
	cornered["morale"] = 0
	var gunner := _unit("blue_musk", "player", "Musketeers", Vector2i(4, 3), Vector2i(0, -1))
	start = [cornered, gunner]
	result = Resolution.resolve(start, {"blue_musk": Order.attack("red_pike")}, {}, no_walls, 9, Vector2i(4, 4), 5, 0, 0, rng, pool)
	_assert_true(Rules.unit_by_id(result["units"], "red_pike").is_empty(), "hit routing units shatter")

	# An exhausted army pool ends the battle.
	var weak_pool := {"player": 30, "enemy": 1}
	start = [shooter, _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0)), _unit("red_far", "enemy", "Pikemen", Vector2i(8, 8), Vector2i(0, -1))]
	result = Resolution.resolve(start, {"blue_musk": Order.attack("red_pike")}, {}, no_walls, 9, Vector2i(4, 4), 5, 0, 0, rng, weak_pool)
	_assert_true(result["game_over"] and result["winner"] == "Player", "army morale collapse decides the battle")

	# Command points: only the highest-priority orders survive.
	var orders := {"a": Order.simple(Order.Kind.DEFEND), "b": Order.attack("x"), "c": Order.simple(Order.Kind.ROTATE_CW)}
	var limited := Rules.limit_orders(orders, 2, rng)
	_assert_equal(limited.size(), 2, "command points cap the number of orders")
	_assert_true(limited.has("b"), "attack outranks rotating")

	# Walls block sight even inside vision range.
	var watcher := _unit("blue_pike", "player", "Pikemen", Vector2i(2, 4), Vector2i(1, 0))
	var hidden := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	var all_units: Array[Dictionary] = [watcher, hidden]
	_assert_true(Rules.visible_enemy_ids(all_units, "player", no_walls, 9).has("red_pike"), "enemy in range is seen")
	var wall := Terrain.of("wall", [Vector2i(4, 4)])
	_assert_false(Rules.visible_enemy_ids(all_units, "player", wall, 9).has("red_pike"), "a wall hides the enemy behind it")


func _test_terrain_types_and_unit_data() -> void:
	var forest := Terrain.of("forest", [Vector2i(4, 4)])
	var water := Terrain.of("water", [Vector2i(4, 4)])
	var watcher := _unit("blue_pike", "player", "Pikemen", Vector2i(2, 4), Vector2i(1, 0))
	var far := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	var all_units: Array[Dictionary] = [watcher, far]
	_assert_false(Rules.visible_enemy_ids(all_units, "player", forest, 9).has("red_pike"), "forest blocks sight")
	_assert_true(Rules.visible_enemy_ids(all_units, "player", water, 9).has("red_pike"), "water does not block sight")
	_assert_true(Rules.can_move_to(watcher, Vector2i(4, 4), all_units, forest, 9), "forest does not block movement")
	_assert_false(Rules.can_move_to(watcher, Vector2i(4, 4), all_units, water, 9), "water blocks movement")
	var cavalry := _unit("blue_cav", "player", "Cavalry", Vector2i(2, 2), Vector2i(1, 0))
	_assert_equal(Rules.movement_range(cavalry), UnitTypes.kind_stat("Cavalry", "move"), "ranges come from unit_types.gd")
	_assert_true(Rules.allows_order(cavalry, Order.Kind.ROTATE_180), "cavalry may rotate 180")
	_assert_false(Rules.allows_order(watcher, Order.Kind.CHARGE), "pikemen may not charge")

func _test_artillery_spiking_smoke_and_mobility() -> void:
	var no_walls: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var pool := {"player": 30, "enemy": 30}

	# Heavy cannons cannot move; light guns can.
	var heavy := _unit("red_can", "enemy", "Cannon", Vector2i(4, 4), Vector2i(0, 1))
	var light := _unit("blue_gun", "player", "LightGun", Vector2i(4, 6), Vector2i(0, -1))
	var nobody: Array[Dictionary] = []
	_assert_false(Rules.can_move_to(heavy, Vector2i(4, 5), nobody, no_walls, 9), "heavy cannon cannot move")
	_assert_true(Rules.can_move_to(light, Vector2i(4, 4), nobody, no_walls, 9), "light gun moves two squares")

	# A cavalry attack that lands on an adjacent cannon spikes it for the rest of the battle.
	var cavalry := _unit("blue_cav", "player", "Cavalry", Vector2i(4, 5), Vector2i(0, -1))
	var cannon := _unit("red_can", "enemy", "Cannon", Vector2i(4, 4), Vector2i(0, 1))
	var spike_round: Dictionary = Resolution.resolve([cavalry, cannon], {"blue_cav": Order.attack("red_can")}, {}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_true(Rules.is_spiked(Rules.unit_by_id(spike_round["units"], "red_can")), "cavalry attack spikes an adjacent cannon")

	# A spiked cannon cannot fire in later rounds.
	var victim := _unit("blue_pike", "player", "Pikemen", Vector2i(4, 9), Vector2i(0, -1))
	var next_round: Array[Dictionary] = spike_round["units"]
	next_round.append(victim)
	var shot: Dictionary = Resolution.resolve(next_round, {}, {"red_can": Order.attack("blue_pike")}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(Rules.unit_by_id(shot["units"], "blue_pike")["hp"], 4, "spiked cannon cannot fire")

	# Firing leaves smoke on the shooter's square; it blocks sight for two rounds, then clears.
	var musket := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var target := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	var fired: Dictionary = Resolution.resolve([musket, target], {"blue_musk": Order.attack("red_pike")}, {}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	var smoke_terrain: Dictionary = fired["terrain"]
	_assert_false(smoke_terrain.has(Vector2i(1, 4)), "smoke is not placed on the firing unit's square")
	_assert_equal(smoke_terrain.get(Vector2i(2, 4)), "smoke", "smoke fills the first square of the line of fire")
	_assert_equal(smoke_terrain.get(Vector2i(4, 4)), "smoke", "smoke fills the third square of the line of fire")
	_assert_false(smoke_terrain.has(Vector2i(5, 4)), "smoke stops after three squares of the line of fire")
	_assert_false(Rules.has_line_of_sight(Vector2i(0, 4), Vector2i(5, 4), smoke_terrain), "smoke blocks line of sight")
	var quiet_units: Array[Dictionary] = fired["units"]
	var aged: Dictionary = Resolution.resolve(quiet_units, {}, {}, smoke_terrain, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(aged["terrain"].get(Vector2i(2, 4)), "smoke_fading", "smoke thins after one round")
	var thinned_units: Array[Dictionary] = aged["units"]
	var cleared: Dictionary = Resolution.resolve(thinned_units, {}, {}, aged["terrain"], 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_false(cleared["terrain"].has(Vector2i(2, 4)), "smoke clears after two rounds")


func _test_ground_fire_walls_and_line_of_fire() -> void:
	var no_walls: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var pool := {"player": 30, "enemy": 30}
	var nobody: Array[Dictionary] = []
	var wall := Terrain.of("wall", [Vector2i(6, 4)])

	# Ranged units fire at empty squares; only breaching units may target walls; melee units cannot fire at squares.
	var musket := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var cannon := _unit("blue_can", "player", "Cannon", Vector2i(1, 4), Vector2i(1, 0))
	var pike := _unit("blue_pike", "player", "Pikemen", Vector2i(1, 4), Vector2i(1, 0))
	_assert_true(Rules.can_fire_at_cell(musket, Vector2i(5, 4), nobody, no_walls, 9), "musketeers can fire at an empty square in range")
	_assert_false(Rules.can_fire_at_cell(musket, Vector2i(6, 4), nobody, wall, 9), "musketeers cannot target a wall")
	_assert_true(Rules.can_fire_at_cell(cannon, Vector2i(6, 4), nobody, wall, 9), "cannons can target a wall")
	var light_gun := _unit("blue_gun", "player", "LightGun", Vector2i(1, 4), Vector2i(1, 0))
	_assert_true(Rules.can_fire_at_cell(light_gun, Vector2i(6, 4), nobody, wall, 9), "light guns can target a wall")
	_assert_false(Rules.can_fire_at_cell(pike, Vector2i(2, 4), nobody, no_walls, 9), "melee units cannot fire at squares")
	var occupied := _unit("red_pike", "enemy", "Pikemen", Vector2i(5, 4), Vector2i(-1, 0))
	var occupied_units: Array[Dictionary] = [occupied]
	_assert_false(Rules.can_fire_at_cell(musket, Vector2i(5, 4), occupied_units, no_walls, 9), "a square with a unit is attacked as a unit")

	# A cannon shot at a wall takes 5 HP; a damaged wall at 5 HP falls to one shot and opens the square.
	var shot: Dictionary = Resolution.resolve([cannon.duplicate(true)], {"blue_can": Order.attack_cell(Vector2i(6, 4))}, {}, wall, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(shot["terrain"].get(Vector2i(6, 4)), "wall", "a 15 HP wall survives one cannon shot")
	_assert_equal(shot["wall_hp"].get(Vector2i(6, 4)), 10, "cannon shot leaves the wall at 10 HP")
	var breached: Dictionary = Resolution.resolve([cannon.duplicate(true)], {"blue_can": Order.attack_cell(Vector2i(6, 4))}, {}, wall, 9, Vector2i(0, 0), 5, 0, 0, rng, pool, {Vector2i(6, 4): 5})
	_assert_false(breached["terrain"].has(Vector2i(6, 4)), "a wall at 5 HP is destroyed by a cannon shot")
	_assert_false(breached["wall_hp"].has(Vector2i(6, 4)), "a destroyed wall drops its HP entry")

	# A shot at an empty square leaves smoke and hits nothing.
	var fired: Dictionary = Resolution.resolve([musket.duplicate(true)], {"blue_musk": Order.attack_cell(Vector2i(5, 4))}, {}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(fired["terrain"].get(Vector2i(2, 4)), "smoke", "a shot at an empty square still leaves smoke on the line of fire")
	var beyond_musket := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var beyond_pike := _unit("red_pike", "enemy", "Pikemen", Vector2i(5, 4), Vector2i(-1, 0))
	var beyond: Dictionary = Resolution.resolve([beyond_musket, beyond_pike], {"blue_musk": Order.attack_cell(Vector2i(3, 4))}, {}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(Rules.unit_by_id(beyond["units"], "red_pike")["hp"], 2, "a shot at an empty square continues along its line and hits a unit beyond")

	# A target that walks through the line of fire takes half damage (musket 2 -> 1).
	var line_musket := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var walker := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	var walked: Dictionary = Resolution.resolve([line_musket, walker], {"blue_musk": Order.attack("red_pike")}, {"red_pike": Order.move_to(Vector2i(4, 4))}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(Rules.unit_by_id(walked["units"], "red_pike")["hp"], 3, "a unit that moves through the line of fire takes half damage")
	var still_musket := _unit("blue_musk", "player", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var still_pike := _unit("red_pike", "enemy", "Pikemen", Vector2i(6, 4), Vector2i(-1, 0))
	var held: Dictionary = Resolution.resolve([still_musket, still_pike], {"blue_musk": Order.attack("red_pike")}, {}, no_walls, 9, Vector2i(0, 0), 5, 0, 0, rng, pool)
	_assert_equal(Rules.unit_by_id(held["units"], "red_pike")["hp"], 2, "a unit that stays put takes full damage")


func _test_enemy_ground_fire_on_walls() -> void:
	var wall := Terrain.of("wall", [Vector2i(6, 4)])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var context := {"terrain": wall, "board_size": 9, "objective": Vector2i(4, 4), "command_points": 4, "rng": rng}
	var red_cannon := _unit("red_can", "enemy", "Cannon", Vector2i(1, 4), Vector2i(1, 0))
	var cannon_round: Array[Dictionary] = [red_cannon]
	var cannon_orders: Dictionary = EnemyAI.generate_orders(cannon_round, context)
	var cannon_order: BattleOrder = cannon_orders.get("red_can", BattleOrder.new())
	_assert_true(cannon_order.is_ground_attack() and cannon_order.target == Vector2i(6, 4), "enemy cannon shoots a wall in its firing arc")
	var red_musket := _unit("red_musk", "enemy", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var musket_round: Array[Dictionary] = [red_musket]
	var musket_orders: Dictionary = EnemyAI.generate_orders(musket_round, context)
	var musket_order: BattleOrder = musket_orders.get("red_musk", BattleOrder.new())
	_assert_false(musket_order.is_ground_attack(), "enemy musketeers do not shoot walls")

	var red_watcher := _unit("red_musk_ow", "enemy", "Musketeers", Vector2i(1, 4), Vector2i(1, 0))
	var blue_flank := _unit("blue_flank", "player", "Pikemen", Vector2i(1, 8), Vector2i(0, -1))
	var watch_round: Array[Dictionary] = [red_watcher, blue_flank]
	var watch_orders: Dictionary = EnemyAI.generate_orders(watch_round, context)
	var watch_order: BattleOrder = watch_orders.get("red_musk_ow", BattleOrder.new())
	_assert_true(watch_order.kind == BattleOrder.Kind.OVERWATCH, "enemy musketeers hold overwatch on a Blue unit outside their firing arc")


func _order_signatures(orders: Dictionary) -> Dictionary:
	var signatures := {}
	for unit_id in orders:
		var order = orders[unit_id]
		if not order is Dictionary:
			signatures[unit_id] = [order.type_name(), order.target, order.target_id]
		else:
			signatures[unit_id] = [order.get("type", ""), order.get("target"), order.get("target_id", "")]
	return signatures


func _resolve_with(
	game,
	round_start: Array[Dictionary],
	blue_orders: Dictionary,
	red_orders: Dictionary
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	var result: Dictionary = Resolution.resolve(
		round_start, blue_orders, red_orders, game.terrain,
		9, Vector2i(4, 4), 5, game.player_objective_rounds,
		game.enemy_objective_rounds, rng
	)
	game.units = result["units"]
	game.player_objective_rounds = result["player_objective_rounds"]
	game.enemy_objective_rounds = result["enemy_objective_rounds"]
	return result


func _unit(id: String, team: String, kind: String, pos: Vector2i, facing: Vector2i) -> Dictionary:
	return {"id": id, "team": team, "kind": kind, "pos": pos, "facing": facing, "hp": 4, "weight": 2}


func _test_overwatch() -> void:
	var game = MainScript.new()
	var musket := _unit("blue_musk", "player", "Musketeers", Vector2i(4, 7), Vector2i(0, -1))
	var advancing := _unit("red_pike", "enemy", "Pikemen", Vector2i(4, 0), Vector2i(0, 1))
	var live_units: Array[Dictionary] = [musket.duplicate(true), advancing.duplicate(true)]
	game.units = live_units
	var snapshot: Array[Dictionary] = []
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_musk": Order.simple(Order.Kind.OVERWATCH)}, {"red_pike": Order.move_to(Vector2i(4, 3))})
	_assert_equal(game._unit_by_id("red_pike")["hp"], 2, "overwatch musketeers fire at an enemy that moves into their sight")
	_assert_true(Rules.is_reloading(game._unit_by_id("blue_musk")), "overwatch shot starts a reload")

	game = MainScript.new()
	var reloading_musket := musket.duplicate(true)
	reloading_musket["reloading"] = true
	reloading_musket["reload_left"] = 1
	var reloading_units: Array[Dictionary] = [reloading_musket, advancing.duplicate(true)]
	game.units = reloading_units
	snapshot = []
	for unit in game.units:
		snapshot.append(unit.duplicate(true))
	_resolve_with(game, snapshot, {"blue_musk": Order.simple(Order.Kind.OVERWATCH)}, {"red_pike": Order.move_to(Vector2i(4, 3))})
	_assert_equal(game._unit_by_id("red_pike")["hp"], 4, "reloading overwatch units do not fire")
	game.free()


func _assert_true(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error("FAIL: " + message)


func _assert_false(condition: bool, message: String) -> void:
	_assert_true(not condition, message)


func _assert_equal(actual: Variant, expected: Variant, message: String) -> void:
	if actual == expected:
		return
	failures += 1
	push_error("FAIL: %s (expected %s, got %s)" % [message, expected, actual])
