class_name BattleController
extends Control

const BATTLE_RESOLUTION = preload("res://battle_resolution.gd")

# Board and balance knobs. Layout geometry lives in BattleLayout; colors and drawing live in BattleRenderer.
const BOARD_SIZE := GameConfig.BOARD_SIZE
const OBJECTIVE := GameConfig.OBJECTIVE
const OBJECTIVE_ROUNDS_TO_WIN := GameConfig.OBJECTIVE_ROUNDS_TO_WIN
const COMMAND_POINTS := GameConfig.COMMAND_POINTS
const ARMY_MORALE := GameConfig.ARMY_MORALE
const CELL_SIZE := BattleLayout.CELL_SIZE
const BOARD_ORIGIN := BattleLayout.BOARD_ORIGIN
const PANEL_OFFSET := BattleLayout.PANEL_OFFSET
const MENU_WIDTH := BattleLayout.MENU_WIDTH
const MENU_ITEM_HEIGHT := BattleLayout.MENU_ITEM_HEIGHT
const MENU_RIGHT_LIMIT := BattleLayout.MENU_RIGHT_LIMIT
const BATTLE_LOG_VISIBLE_LINES := BattleLayout.BATTLE_LOG_VISIBLE_LINES
const BATTLE_LOG_RECT := BattleLayout.BATTLE_LOG_RECT

var units: Array[Dictionary] = []
var terrain: Dictionary = {}
# Remaining HP of damaged walls, keyed by cell (missing cells are at full HP).
var wall_hp: Dictionary = {}
var player_orders: Dictionary = {}
var order_history: Array[Dictionary] = []
var locked_player_orders: Dictionary = {}
var locked_enemy_orders: Dictionary = {}
var round_start_snapshot: Array[Dictionary] = []
var previous_enemy_defenders: Dictionary = {}
var previous_enemy_attack_sources: Dictionary = {}
var battle_log: Array[String] = []
var battle_log_scroll := 0
var selected_unit_id := ""
var hovered_unit_id := ""
var inspected_unit_id := ""
var action_mode := ""
var debug_input := false
var debug_mouse := Vector2.ZERO
# Order menu opened by clicking a Blue unit: [{"id", "label", "enabled"}].
var menu_unit_id := ""
var menu_items: Array[Dictionary] = []
var status_text := "Select one of your units to give it an order."
var round_number := 1
var player_objective_rounds := 0
var enemy_objective_rounds := 0
var game_over := false
var orders_locked := false
var winner := ""
var result_reason := ""
var show_rules := false
var random := RandomNumberGenerator.new()
var army_morale: Dictionary = {"player": ARMY_MORALE, "enemy": ARMY_MORALE}
var visible_cells: Dictionary = {}
var visible_enemy_ids: Dictionary = {}
# Deployment phase before round 1: Blue drags units inside its zone; Red units stay hidden.
var deploying := false
var drag_unit_id := ""
var drag_mouse := Vector2.ZERO
var _renderer: BattleRenderer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_renderer = BattleRenderer.new(self)
	_start_battle()


func _draw() -> void:
	_renderer.draw()


func _start_battle() -> void:
	player_orders.clear()
	order_history.clear()
	locked_player_orders.clear()
	locked_enemy_orders.clear()
	round_start_snapshot.clear()
	previous_enemy_defenders.clear()
	previous_enemy_attack_sources.clear()
	battle_log.clear()
	battle_log_scroll = 0
	selected_unit_id = ""
	hovered_unit_id = ""
	inspected_unit_id = ""
	action_mode = ""
	show_rules = false
	status_text = "Select one of your units to give it an order."
	round_number = 1
	player_objective_rounds = 0
	enemy_objective_rounds = 0
	game_over = false
	orders_locked = false
	winner = ""
	result_reason = ""
	units = GameConfig.spawn_units()
	_generate_terrain()
	wall_hp.clear()
	EnemyAI.tactical_deployment(units, terrain, GameConfig.DEPLOYMENT_ZONES["enemy"], BOARD_SIZE, OBJECTIVE)
	army_morale = {"player": ARMY_MORALE, "enemy": ARMY_MORALE}
	deploying = true
	drag_unit_id = ""
	status_text = "Deployment: drag your blue units within the blue zone, then Start Battle."
	_refresh_visibility()
	_prepare_enemy_plan()
	queue_redraw()


func _end_deployment() -> void:
	deploying = false
	drag_unit_id = ""
	status_text = "Select one of your units to give it an order."
	_refresh_visibility()
	# Red's plan must be made after Blue's final positions are known.
	_prepare_enemy_plan()
	queue_redraw()


func _drop_deployed_unit(unit_id: String, cell: Vector2i) -> void:
	var unit := _unit_by_id(unit_id)
	if unit.is_empty():
		return
	if not _is_inside_board(cell) or not GameConfig.in_deployment_zone(unit["team"], cell):
		status_text = "Units can only be deployed inside the blue zone."
	elif terrain.has(cell) and Terrain.blocks_movement(terrain, cell):
		status_text = "That square is blocked by terrain."
	elif cell != unit["pos"] and not _cell_is_empty(cell):
		status_text = "That square is occupied."
	else:
		unit["pos"] = cell
		status_text = "%s deployed to %s." % [unit["kind"], _cell_name(cell)]
	_refresh_visibility()


func _refresh_visibility() -> void:
	visible_cells = BattleRules.visible_cells(units, "player", terrain, BOARD_SIZE)
	visible_enemy_ids.clear()
	for unit in units:
		if unit["team"] == "enemy" and visible_cells.has(unit["pos"]):
			visible_enemy_ids[unit["id"]] = true


func _is_unit_hidden(unit: Dictionary) -> bool:
	if unit["team"] == "enemy" and deploying:
		return true
	return not game_over and unit["team"] == "enemy" and not visible_enemy_ids.has(unit["id"])


func _command_cap() -> int:
	var ready := 0
	for unit in units:
		if unit["team"] == "player" and not BattleRules.is_routing(unit):
			ready += 1
	return mini(COMMAND_POINTS, ready)


func _generate_terrain() -> void:
	# What and how much to place is configured in GameConfig.TERRAIN_GENERATION.
	terrain.clear()
	var protected_cells: Array[Vector2i] = [OBJECTIVE]
	for unit in units:
		protected_cells.append(unit["pos"])
	for spec in GameConfig.TERRAIN_GENERATION:
		var placed := 0
		var attempts := 0
		while placed < int(spec["segments"]) and attempts < 500:
			attempts += 1
			var length := random.randi_range(int(spec["min_length"]), int(spec["max_length"]))
			var start := Vector2i(random.randi_range(0, BOARD_SIZE - 1), random.randi_range(0, BOARD_SIZE - 1))
			var direction := Vector2i.RIGHT if random.randf() < 0.5 else Vector2i.DOWN
			var cells: Array[Vector2i] = []
			for offset in range(length):
				var cell := start + direction * offset
				if not _is_inside_board(cell) or _is_near_any(cell, terrain.keys()) or _is_near_any(cell, protected_cells):
					cells.clear()
					break
				cells.append(cell)
			if cells.is_empty():
				continue
			for cell in cells:
				terrain[cell] = spec["type"]
			placed += 1


func _is_near_any(cell: Vector2i, others: Array) -> bool:
	for other in others:
		if _manhattan(cell, other) <= 1:
			return true
	return false


# F11 or Alt+Enter toggles fullscreen; the 1180x760 layout scales to fit (stretch mode in project.godot).
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F3:
		debug_input = not debug_input
		queue_redraw()
		return
	if key.keycode == KEY_F11 or (key.keycode == KEY_ENTER and key.alt_pressed):
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN
		)
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if debug_input:
			debug_mouse = event.position
			queue_redraw()
		if deploying and not drag_unit_id.is_empty():
			drag_mouse = event.position
			queue_redraw()
			return
		var hovered_id := ""
		if _board_rect().has_point(event.position):
			var hovered_unit := _unit_at(_cell_from_position(event.position))
			if not hovered_unit.is_empty():
				hovered_id = hovered_unit["id"]
		if hovered_unit_id != hovered_id:
			hovered_unit_id = hovered_id
			queue_redraw()
		return
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not drag_unit_id.is_empty():
		_drop_deployed_unit(drag_unit_id, _cell_from_position(event.position) if _board_rect().has_point(event.position) else Vector2i(-1, -1))
		drag_unit_id = ""
		queue_redraw()
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	if deploying and event.button_index == MOUSE_BUTTON_LEFT and _board_rect().has_point(event.position):
		var grabbed := _unit_at(_cell_from_position(event.position))
		if not grabbed.is_empty() and grabbed["team"] == "player":
			drag_unit_id = grabbed["id"]
			drag_mouse = event.position
			status_text = "Drop %s inside the blue zone." % grabbed["kind"]
			queue_redraw()
			return
	if _battle_log_rect().has_point(event.position - PANEL_OFFSET):
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			battle_log_scroll = mini(battle_log_scroll + 1, maxi(0, battle_log.size() - BATTLE_LOG_VISIBLE_LINES))
			queue_redraw()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			battle_log_scroll = maxi(0, battle_log_scroll - 1)
			queue_redraw()
			return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		menu_unit_id = ""
		if _board_rect().has_point(event.position):
			var clicked_unit := _unit_at(_cell_from_position(event.position))
			if not clicked_unit.is_empty():
				inspected_unit_id = "" if inspected_unit_id == clicked_unit["id"] else clicked_unit["id"]
			else:
				inspected_unit_id = ""
		else:
			inspected_unit_id = ""
		queue_redraw()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	var click: Vector2 = event.position
	var panel_click: Vector2 = click - PANEL_OFFSET
	if show_rules:
		show_rules = false
		queue_redraw()
		return
	if _menu_visible():
		var menu_index := _menu_item_at(click)
		if menu_index >= 0:
			_activate_menu_item(menu_items[menu_index])
			queue_redraw()
			return
		menu_unit_id = ""
	if _board_rect().has_point(click):
		if not inspected_unit_id.is_empty():
			inspected_unit_id = ""
			queue_redraw()
	if orders_locked:
		if _button_rect("lock").has_point(panel_click):
			_resolve_locked_round()
		elif _button_rect("rules").has_point(panel_click):
			show_rules = true
		queue_redraw()
		return
	if game_over and _button_rect("restart").has_point(click):
		_start_battle()
	elif deploying and _button_rect("lock").has_point(panel_click):
		_end_deployment()
	elif _button_rect("lock").has_point(panel_click):
		_lock_and_resolve()
	elif _button_rect("undo").has_point(panel_click):
		_undo_last_order()
	elif _button_rect("replan").has_point(panel_click):
		_clear_plan()
	elif _button_rect("rules").has_point(panel_click):
		show_rules = not show_rules
	elif _board_rect().has_point(click):
		_handle_board_click(_cell_from_position(click))
	queue_redraw()


func _choose_mode(mode: String) -> void:
	if game_over or orders_locked:
		return
	var unit := _unit_by_id(selected_unit_id)
	if unit.is_empty() or unit["team"] != "player":
		status_text = "Select one of your units on the board first."
		return
	if not UnitTypes.has_action(unit, mode):
		action_mode = ""
		status_text = "%s cannot do that." % UnitTypes.stat(unit, "label")
		return
	action_mode = mode
	status_text = str(UnitActions.ACTIONS[mode]["hint"])


# Actions with no target (defend, rotations) become the unit's order straight away.
func _assign_instant(action_id: String) -> void:
	if game_over or orders_locked:
		return
	var unit := _unit_by_id(selected_unit_id)
	if unit.is_empty() or unit["team"] != "player":
		status_text = "Select one of your units first."
		return
	if not UnitTypes.has_action(unit, action_id):
		status_text = "%s cannot do that." % UnitTypes.stat(unit, "label")
		return
	var action: Dictionary = UnitActions.ACTIONS[action_id]
	if not _set_player_order(selected_unit_id, BattleOrder.simple(action["order"])):
		return
	action_mode = ""
	status_text = "%s %s" % [unit["kind"], action["hint"]]


func _unit_menu_blocked_reason(unit: Dictionary) -> String:
	if BattleRules.is_routing(unit):
		return "That unit is routing and cannot take orders."
	if not player_orders.has(unit["id"]) and player_orders.size() >= _command_cap():
		return "No command points left. Change or clear an existing order."
	return ""


# Builds the order list for a unit: only actions its type allows, disabled when not possible right now.
func _build_unit_menu(unit: Dictionary) -> Array[Dictionary]:
	var blocked_reason := _unit_menu_blocked_reason(unit)
	var items: Array[Dictionary] = []
	for action_id in UnitTypes.stat(unit, "actions"):
		var reason := blocked_reason
		if reason.is_empty():
			reason = UnitActions.unavailable_reason(
				action_id, unit, units, terrain, BOARD_SIZE, _can_attack_visible_target
			)
		items.append({
			"id": action_id, "label": UnitActions.ACTIONS[action_id]["label"],
			"enabled": reason.is_empty(), "reason": reason,
		})
	return items


func _can_attack_visible_target(attacker: Dictionary, target: Dictionary) -> bool:
	return not _is_unit_hidden(target) and _can_attack_target(attacker, target)


func _open_unit_menu(unit: Dictionary) -> void:
	menu_unit_id = unit["id"]
	menu_items = _build_unit_menu(unit)


func _menu_visible() -> bool:
	return (
		not menu_unit_id.is_empty() and menu_unit_id == selected_unit_id
		and not orders_locked and not game_over and not show_rules
		and not _unit_by_id(menu_unit_id).is_empty()
	)


func _menu_rect() -> Rect2:
	var unit := _unit_by_id(menu_unit_id)
	var center := BOARD_ORIGIN + (Vector2(unit["pos"]) + Vector2(0.5, 0.5)) * CELL_SIZE
	var menu_size := Vector2(MENU_WIDTH, menu_items.size() * MENU_ITEM_HEIGHT + 8)
	var x := center.x + CELL_SIZE * 0.6
	if x + menu_size.x > MENU_RIGHT_LIMIT:
		x = center.x - CELL_SIZE * 0.6 - menu_size.x
	var y := clampf(center.y - menu_size.y / 2.0, BOARD_ORIGIN.y, 1070.0 - menu_size.y)
	return Rect2(Vector2(x, y), menu_size)


func _menu_item_rect(index: int) -> Rect2:
	return Rect2(_menu_rect().position + Vector2(4, 4 + index * MENU_ITEM_HEIGHT), Vector2(MENU_WIDTH - 8, MENU_ITEM_HEIGHT - 2))


func _menu_item_at(point: Vector2) -> int:
	for index in range(menu_items.size()):
		if _menu_item_rect(index).has_point(point):
			return index
	return -1


func _activate_menu_item(item: Dictionary) -> void:
	if not item["enabled"]:
		status_text = str(item["reason"])
		return
	menu_unit_id = ""
	if UnitActions.ACTIONS[item["id"]]["targeting"] == "none":
		_assign_instant(item["id"])
	else:
		_choose_mode(item["id"])


func _set_player_order(unit_id: String, order: BattleOrder) -> bool:
	if orders_locked:
		return false
	if order.is_empty():
		return false
	var unit := _unit_by_id(unit_id)
	if not unit.is_empty() and BattleRules.is_routing(unit):
		status_text = "That unit is routing and cannot take orders."
		return false
	if not player_orders.has(unit_id) and player_orders.size() >= _command_cap():
		status_text = "No command points left. Change or clear an existing order."
		return false
	order_history.append(BattleRules.copy_orders(player_orders))
	player_orders[unit_id] = order.duplicate_order()
	return true


func _undo_last_order() -> void:
	if game_over or orders_locked or order_history.is_empty():
		status_text = "There is no planning action to undo."
		return
	player_orders = order_history.pop_back()
	selected_unit_id = ""
	action_mode = ""
	status_text = "Undid the last order. Review the plan before locking."
	queue_redraw()


func _clear_plan() -> void:
	if game_over or orders_locked or player_orders.is_empty():
		status_text = "There are no orders to clear."
		return
	order_history.append(BattleRules.copy_orders(player_orders))
	player_orders.clear()
	selected_unit_id = ""
	action_mode = ""
	status_text = "Plan cleared. Choose orders again or undo to restore it."
	queue_redraw()


func _handle_board_click(cell: Vector2i) -> void:
	if game_over or orders_locked or deploying:
		return
	var clicked := _unit_at(cell)
	var selected_for_move := _unit_by_id(selected_unit_id)
	var targeting_occupied_with_cavalry: bool = (
		action_mode in ["move", "half_move", "charge"]
		and not selected_for_move.is_empty()
		and UnitTypes.stat(selected_for_move, "can_overrun")
		and not clicked.is_empty()
		and clicked["id"] != selected_unit_id
	)
	if not clicked.is_empty() and clicked["team"] == "player" and not targeting_occupied_with_cavalry:
		selected_unit_id = clicked["id"]
		action_mode = ""
		_open_unit_menu(clicked)
		var existing := BattleRules.get_order(player_orders, selected_unit_id)
		if existing.is_empty():
			status_text = "%s selected. Pick an order from its menu." % clicked["kind"]
		else:
			status_text = "%s selected. Its order can be changed until you lock." % clicked["kind"]
		return

	if action_mode in ["move", "half_move"]:
		var keep_facing: bool = action_mode == "half_move"
		var selected := _unit_by_id(selected_unit_id)
		if selected.is_empty():
			status_text = "Select one of your units first."
		elif not _is_inside_board(cell) or cell == selected["pos"]:
			status_text = "Choose another cell on the board."
		elif not _can_unit_move_to(selected, cell, units, keep_facing):
			if BattleRules.walk_path(selected["pos"], cell, terrain, BOARD_SIZE).is_empty():
				status_text = "Terrain blocks every route to that cell."
			elif BattleRules.walk_path(selected["pos"], cell, terrain, BOARD_SIZE).size() > BattleRules.movement_range_for(selected, keep_facing):
				status_text = "That cell is outside this unit's movement range (walking around obstacles counts)."
			else:
				status_text = "Choose an empty cell; cavalry can target occupied squares."
		elif _set_player_order(selected_unit_id, BattleOrder.move_to(cell, keep_facing)):
			status_text = "%s will %s to %s." % [selected["kind"], "flank-march" if keep_facing else "move", _cell_name(cell)]
			action_mode = ""
	elif action_mode == "attack":
		var attacker := _unit_by_id(selected_unit_id)
		if clicked.is_empty() and not attacker.is_empty() and _is_inside_board(cell) and BattleRules.can_fire_at_cell(attacker, cell, units, terrain, BOARD_SIZE):
			if _set_player_order(selected_unit_id, BattleOrder.attack_cell(cell)):
				status_text = "%s will fire at %s." % [attacker["kind"], _cell_name(cell)]
				action_mode = ""
		elif clicked.is_empty() or clicked["team"] != "enemy":
			status_text = "Choose an enemy unit, or an empty square in range and arc to fire at."
		elif attacker.is_empty():
			status_text = "That enemy is outside this unit's attack range."
		elif not _can_attack_target(attacker, clicked):
			if not BattleRules.in_attack_range(attacker, attacker["pos"], clicked["pos"]):
				status_text = "That enemy is outside this unit's attack range."
			elif not BattleRules.has_line_of_sight(attacker["pos"], clicked["pos"], terrain):
				status_text = "Terrain blocks the line of fire to that enemy."
			else:
				status_text = "That enemy is outside the 45-degree field of fire. Move to turn toward it."
		elif _set_player_order(selected_unit_id, BattleOrder.attack(clicked["id"])):
			status_text = "%s will attack %s." % [attacker["kind"], clicked["kind"]]
			action_mode = ""
	elif action_mode == "charge":
		var charger := _unit_by_id(selected_unit_id)
		if charger.is_empty() or not BattleRules.can_charge(charger):
			status_text = "Only cavalry can charge."
		elif not _can_unit_charge_to(charger, cell):
			status_text = "Choose a charge destination within range and the 45-degree field of fire."
		elif _set_player_order(selected_unit_id, BattleOrder.charge_to(cell)):
			status_text = "Cavalry will charge toward %s." % _cell_name(cell)
			action_mode = ""
	else:
		status_text = "Select one of your units, then choose an order."


func _lock_and_resolve() -> void:
	if game_over or orders_locked:
		return
	locked_player_orders = BattleRules.copy_orders(player_orders)
	_record_round_orders(round_start_snapshot, locked_player_orders, locked_enemy_orders)
	orders_locked = true
	action_mode = ""
	selected_unit_id = ""
	status_text = "Both plans are locked. Review them, then choose Resolve Round."
	queue_redraw()


func _resolve_locked_round() -> void:
	if game_over or not orders_locked:
		return
	var seen_before := visible_enemy_ids.duplicate()
	var result: Dictionary = BATTLE_RESOLUTION.resolve(
		round_start_snapshot, locked_player_orders, locked_enemy_orders,
		terrain, BOARD_SIZE, OBJECTIVE, OBJECTIVE_ROUNDS_TO_WIN,
		player_objective_rounds, enemy_objective_rounds, random, army_morale, wall_hp
	)
	units = result["units"]
	terrain = result["terrain"]
	wall_hp = result["wall_hp"]
	army_morale = result["army_morale"]
	player_objective_rounds = result["player_objective_rounds"]
	enemy_objective_rounds = result["enemy_objective_rounds"]
	_refresh_visibility()
	if result["game_over"]:
		_end_game(result["winner"], result["result_reason"])
	var seen_after := visible_enemy_ids.duplicate()
	for line in BattleRoundLog.fogged_log_lines(str(result["log"]), round_start_snapshot, seen_before, seen_after, game_over):
		battle_log.append("  " + line)
	var memory := BattleRoundLog.remember_enemy_actions(locked_enemy_orders, round_start_snapshot, seen_before, seen_after, game_over)
	previous_enemy_defenders = memory["defenders"]
	previous_enemy_attack_sources = memory["attack_sources"]
	battle_log_scroll = 0
	player_orders.clear()
	order_history.clear()
	locked_player_orders.clear()
	locked_enemy_orders.clear()
	round_start_snapshot.clear()
	orders_locked = false
	selected_unit_id = ""
	action_mode = ""
	if not game_over:
		round_number += 1
		status_text = "Round %d: you have 2 command points for orders." % round_number
		_prepare_enemy_plan()
	queue_redraw()


func _prepare_enemy_plan() -> void:
	# Freeze the whole round before Blue orders are read; AI must use only this snapshot.
	round_start_snapshot.clear()
	for unit in units:
		round_start_snapshot.append(unit.duplicate(true))
	locked_enemy_orders = _generate_enemy_orders(round_start_snapshot)


func _record_round_orders(round_start: Array[Dictionary], blue_orders: Dictionary, red_orders: Dictionary) -> void:
	battle_log.append("ROUND %d - ORDERS" % round_number)
	for unit in round_start:
		var order := BattleRules.order_for(unit, blue_orders, red_orders)
		var description := _order_description(order, unit)
		if _is_unit_hidden(unit):
			battle_log.append("  %s: out of sight" % _unit_name(unit["id"], round_start))
			continue
		battle_log.append("  %s at %s: %s" % [
			_unit_name(unit["id"], round_start),
			_cell_name(unit["pos"]),
			description,
		])


func _generate_enemy_orders(round_start: Array[Dictionary]) -> Dictionary:
	return EnemyAI.generate_orders(round_start, {
		"terrain": terrain, "board_size": BOARD_SIZE, "objective": OBJECTIVE,
		"command_points": COMMAND_POINTS, "rng": random,
	})


# Moves follow the shortest walkable route around walls; charges use the straight route.
func _order_path(unit: Dictionary, order: BattleOrder) -> Array[Vector2i]:
	if order.kind == BattleOrder.Kind.MOVE:
		return BattleRules.walk_path(unit["pos"], order.target, terrain, BOARD_SIZE)
	return BattleRules.movement_path(unit["pos"], order.target)


func _movement_path(origin: Vector2i, destination: Vector2i) -> Array[Vector2i]:
	return BattleRules.movement_path(origin, destination)


func _projected_hp(unit: Dictionary, damage_by_target: Dictionary) -> int:
	if unit.is_empty():
		return 0
	return int(unit["hp"]) - int(damage_by_target.get(unit["id"], 0))


func _unit_at_projected(cell: Vector2i, except_id: String, damage_by_target: Dictionary) -> Dictionary:
	for unit in units:
		if unit["id"] == except_id or unit["pos"] != cell:
			continue
		if _projected_hp(unit, damage_by_target) > 0:
			return unit
	return {}


func _unit_at(cell: Vector2i) -> Dictionary:
	for unit in units:
		if unit["pos"] == cell and not _is_unit_hidden(unit):
			return unit
	return {}


func _unit_by_id(unit_id: String) -> Dictionary:
	for unit in units:
		if unit["id"] == unit_id:
			return unit
	return {}


func _snapshot_unit_by_id(unit_id: String, snapshot: Array[Dictionary]) -> Dictionary:
	for unit in snapshot:
		if unit["id"] == unit_id:
			return unit
	return {}


func _unit_name(unit_id: String, snapshot: Array[Dictionary]) -> String:
	var unit := _snapshot_unit_by_id(unit_id, snapshot)
	if unit.is_empty():
		return unit_id
	return "%s %s" % ["Blue" if unit["team"] == "player" else "Red", unit["kind"]]


func _end_game(victorious_team: String, reason: String) -> void:
	game_over = true
	winner = victorious_team
	result_reason = reason
	status_text = "%s wins - %s." % [winner, reason]


# Adjust movement/charge/attack balance centrally by unit kind in the BattleRules helpers.
func _movement_range(unit: Dictionary) -> int:
	return BattleRules.movement_range(unit)


func _charge_range(unit: Dictionary) -> int:
	return BattleRules.charge_range(unit)


func _can_unit_charge_to(unit: Dictionary, destination: Vector2i) -> bool:
	return BattleRules.can_charge_to(unit, destination, terrain, BOARD_SIZE)


func _attack_range(unit: Dictionary) -> int:
	return BattleRules.attack_range(unit)


func _unit_can_defend(unit: Dictionary) -> bool:
	return BattleRules.can_defend(unit)


func _can_attack_target(attacker: Dictionary, target: Dictionary) -> bool:
	return BattleRules.can_attack_target(attacker, target, terrain)


func _is_in_field_of_fire(origin: Vector2i, target: Vector2i, facing: Vector2i) -> bool:
	return BattleRules.is_in_field_of_fire(origin, target, facing)


func _facing_name(facing: Vector2i) -> String:
	if facing == Vector2i(0, -1):
		return "North"
	if facing == Vector2i(0, 1):
		return "South"
	if facing == Vector2i(-1, 0):
		return "West"
	if facing == Vector2i(1, 0):
		return "East"
	return "North"


func _rotate_facing_clockwise(facing: Vector2i) -> Vector2i:
	return Vector2i(-facing.y, facing.x)


func _rotate_facing_counterclockwise(facing: Vector2i) -> Vector2i:
	return Vector2i(facing.y, -facing.x)


func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return BattleRules.manhattan(a, b)


func _is_inside_board(cell: Vector2i) -> bool:
	return BattleRules.is_inside_board(cell, BOARD_SIZE)


func _cell_is_empty(cell: Vector2i) -> bool:
	return _unit_at(cell).is_empty()


func _can_unit_move_to(unit: Dictionary, cell: Vector2i, occupancy_snapshot: Array[Dictionary], keep_facing: bool = false) -> bool:
	return BattleRules.can_move_to(
		unit, cell, occupancy_snapshot, terrain, BOARD_SIZE, keep_facing
	)


func _cell_from_position(mouse_position: Vector2) -> Vector2i:
	return Vector2i(
		int((mouse_position.x - BOARD_ORIGIN.x) / CELL_SIZE),
		int((mouse_position.y - BOARD_ORIGIN.y) / CELL_SIZE)
	)


func _board_rect() -> Rect2:
	return Rect2(BOARD_ORIGIN, Vector2(BOARD_SIZE * CELL_SIZE, BOARD_SIZE * CELL_SIZE))


func _cell_name(cell: Vector2i) -> String:
	return "%s%d" % [BattleRules.column_name(cell.x), BOARD_SIZE - cell.y]


func _button_rect(button_name: String) -> Rect2:
	# One row: lock/resolve, undo, replan, rules. Unit orders live in the click-a-unit menu.
	match button_name:
		"lock":
			return Rect2(574, 174, 150, 42)
		"undo":
			return Rect2(732, 174, 78, 42)
		"replan":
			return Rect2(818, 174, 90, 42)
		"rules":
			return Rect2(916, 174, 82, 42)
		"restart":
			return Rect2(410, 580, 240, 48)
	return Rect2()


func _battle_log_rect() -> Rect2:
	return BATTLE_LOG_RECT


func _unit_action_preview(unit: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var actions := BattleRules.enumerate_unit_actions(
		unit, units, terrain, BOARD_SIZE
	)
	var move_cells: Array[Vector2i] = actions["move_cells"]
	var charge_cells: Array[Vector2i] = actions["charge_cells"]
	var attack_targets: Array[String] = []
	for target in actions["attack_targets"]:
		attack_targets.append("%s %s" % [target["kind"], _cell_name(target["pos"])])

	lines.append("Move (%d): %s" % [move_cells.size(), _format_cell_examples(move_cells)])
	lines.append("Attack: %s" % (
		", ".join(attack_targets) if not attack_targets.is_empty() else "no targets in range and facing arc"
	))
	if BattleRules.can_charge(unit):
		lines.append("Charge (%d): %s" % [charge_cells.size(), _format_cell_examples(charge_cells)])
	lines.append("Turn: 90 CW / CCW%s" % (" / 180" if UnitTypes.has_action(unit, "rotate_180") else ""))
	lines.append("Defend: %s" % ("available" if actions["can_defend"] else "unavailable"))
	if BattleRules.needs_reload(unit):
		lines.append("Fire: %s" % ("SPIKED - cannot fire" if BattleRules.is_spiked(unit) else "RELOADING - %d round(s) left, cannot fire" % BattleRules.reload_left(unit) if BattleRules.is_reloading(unit) else "loaded; range %d-%d, %d damage%s" % [
			BattleRules.min_attack_range(unit), BattleRules.attack_range(unit), BattleRules.attack_damage(unit),
			"; volleys at a front charge" if UnitTypes.stat(unit, "volley") else "",
		]))
	var planned_order := BattleOrder.new()
	if unit["team"] == "player":
		planned_order = BattleRules.get_order(
			locked_player_orders if orders_locked else player_orders, unit["id"]
		)
		lines.append("Your order: %s" % _order_description(planned_order, unit))
	else:
		planned_order = BattleRules.get_order(locked_enemy_orders, unit["id"])
		lines.append("Locked Red order: %s" % _order_description(planned_order, unit))
	if planned_order.kind in [BattleOrder.Kind.MOVE, BattleOrder.Kind.CHARGE]:
		var path_names := PackedStringArray()
		path_names.append(_cell_name(unit["pos"]))
		for cell in _order_path(unit, planned_order):
			path_names.append(_cell_name(cell))
		lines.append("Planned route: %s" % " -> ".join(path_names))
	return lines


func _format_cell_examples(cells: Array[Vector2i]) -> String:
	if cells.is_empty():
		return "no legal destinations"
	var examples := PackedStringArray()
	var limit := mini(cells.size(), 4)
	for index in range(limit):
		examples.append(_cell_name(cells[index]))
	if cells.size() > limit:
		examples.append("+%d" % (cells.size() - limit))
	return ", ".join(examples)


func _order_description(order: BattleOrder, unit: Dictionary) -> String:
	if BattleRules.is_routing(unit):
		return "Routing - flees"
	match order.kind:
		BattleOrder.Kind.MOVE:
			return "%s to %s" % ["Flank march" if order.keep_facing else "Move", _cell_name(order.target)]
		BattleOrder.Kind.ATTACK:
			if order.is_ground_attack():
				return "Fire at %s" % _cell_name(order.target)
			var target := _unit_by_id(order.target_id)
			return "Attack %s at %s" % [
				target["kind"] if not target.is_empty() else "target",
				_cell_name(target["pos"]) if not target.is_empty() else "unknown",
			]
		BattleOrder.Kind.DEFEND:
			return "Defend"
		BattleOrder.Kind.ROTATE_CW:
			return "Rotate CW -> %s" % _facing_name(_rotate_facing_clockwise(unit["facing"]))
		BattleOrder.Kind.ROTATE_CCW:
			return "Rotate CCW -> %s" % _facing_name(_rotate_facing_counterclockwise(unit["facing"]))
		BattleOrder.Kind.ROTATE_180:
			return "Rotate 180 -> %s" % _facing_name(-unit["facing"])
		BattleOrder.Kind.CHARGE:
			return "Charge to %s" % _cell_name(order.target)
	return "Hold (no order)"
