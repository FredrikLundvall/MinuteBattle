extends Control

const BATTLE_RESOLUTION = preload("res://battle_resolution.gd")

# Board layout and core balance knobs. Keep BOARD_ORIGIN/CELL_SIZE in sync with the UI.
const BOARD_SIZE := GameConfig.BOARD_SIZE
# On-screen cell size used for input and layout.
const CELL_SIZE := 34
# Board drawing code is written for 56px cells and scaled down by BOARD_SCALE.
const DRAW_CELL := 56
const BOARD_SCALE := float(CELL_SIZE) / DRAW_CELL
const BOARD_ORIGIN := Vector2(20, 30)
# The control panel is laid out in 564-based coordinates and shifted right of the board.
const PANEL_OFFSET := Vector2(506, 90)
const MENU_WIDTH := 132
const MENU_ITEM_HEIGHT := 30
const MENU_RIGHT_LIMIT := 1060.0
const OBJECTIVE := GameConfig.OBJECTIVE
const OBJECTIVE_ROUNDS_TO_WIN := GameConfig.OBJECTIVE_ROUNDS_TO_WIN
var _board_space := false
var debug_input := false
var debug_mouse := Vector2.ZERO
# Combat tuning used throughout movement, attacks, and charge resolution.
const BATTLE_LOG_VISIBLE_LINES := 5
const BATTLE_LOG_LINE_HEIGHT := 22
const BATTLE_LOG_RECT := Rect2(576, 550, 560, 118)
const PLAYER_COLOR := Color(0.28, 0.68, 0.96)
const ENEMY_COLOR := Color(0.94, 0.39, 0.34)
const INK := Color(0.91, 0.91, 0.87)
const MUTED := Color(0.64, 0.67, 0.69)
const PANEL := Color(0.14, 0.16, 0.18)
const PANEL_EDGE := Color(0.28, 0.31, 0.33)

var units: Array[Dictionary] = []
var terrain: Dictionary = {}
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
var hover_flags_signature := ""
var hover_flags_cache: Dictionary = {}
var mode_flags_signature := ""
var mode_flags_cache: Dictionary = {}
var inspected_unit_id := ""
var action_mode := ""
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
const COMMAND_POINTS := GameConfig.COMMAND_POINTS
const ARMY_MORALE := GameConfig.ARMY_MORALE
var army_morale: Dictionary = {"player": ARMY_MORALE, "enemy": ARMY_MORALE}
var visible_cells: Dictionary = {}
var visible_enemy_ids: Dictionary = {}
# Deployment phase before round 1: Blue drags units inside its zone; Red units stay hidden.
var deploying := false
var drag_unit_id := ""
var drag_mouse := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_start_battle()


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


func _draw_unit_menu(font: Font) -> void:
	var rect := _menu_rect()
	draw_rect(rect, PANEL)
	draw_rect(rect, PANEL_EDGE, false, 2.0)
	for index in range(menu_items.size()):
		var item := menu_items[index]
		var item_rect := _menu_item_rect(index)
		var enabled: bool = item["enabled"]
		draw_rect(item_rect, Color(0.23, 0.27, 0.29) if enabled else Color(0.15, 0.17, 0.18))
		_text(font, item_rect.position + Vector2(10, 20), str(item["label"]), 14, INK if enabled else Color(0.45, 0.48, 0.5))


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
		if clicked.is_empty() or clicked["team"] != "enemy":
			status_text = "Choose an enemy unit to attack."
		else:
			var attacker := _unit_by_id(selected_unit_id)
			if attacker.is_empty():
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
		player_objective_rounds, enemy_objective_rounds, random, army_morale
	)
	units = result["units"]
	terrain = result["terrain"]
	army_morale = result["army_morale"]
	player_objective_rounds = result["player_objective_rounds"]
	enemy_objective_rounds = result["enemy_objective_rounds"]
	_refresh_visibility()
	if result["game_over"]:
		_end_game(result["winner"], result["result_reason"])
	var seen_after := visible_enemy_ids.duplicate()
	for line in _fogged_log_lines(str(result["log"]), seen_before, seen_after):
		battle_log.append("  " + line)
	_remember_enemy_actions(locked_enemy_orders, round_start_snapshot, seen_before, seen_after)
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


func _remember_enemy_actions(
	enemy_orders: Dictionary,
	snapshot: Array[Dictionary],
	seen_before: Dictionary,
	seen_after: Dictionary
) -> void:
	previous_enemy_defenders.clear()
	previous_enemy_attack_sources.clear()
	for unit_id in enemy_orders:
		# Orders of enemies that were never in sight this round stay secret.
		if not game_over and not seen_before.has(unit_id) and not seen_after.has(unit_id):
			continue
		var order := BattleRules.get_order(enemy_orders, unit_id)
		var enemy := _snapshot_unit_by_id(unit_id, snapshot)
		if order.kind == BattleOrder.Kind.DEFEND and not enemy.is_empty() and _unit_can_defend(enemy):
			previous_enemy_defenders[unit_id] = true
		elif order.kind == BattleOrder.Kind.ATTACK:
			var target_id := order.target_id
			if not previous_enemy_attack_sources.has(target_id):
				previous_enemy_attack_sources[target_id] = []
			previous_enemy_attack_sources[target_id].append(unit_id)


# Removes or anonymises resolution log lines about Red units Blue never saw this round.
func _fogged_log_lines(log_text: String, seen_before: Dictionary, seen_after: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var hidden_names: Array[String] = []
	if not game_over:
		for unit in round_start_snapshot:
			if unit["team"] == "enemy" and not seen_before.has(unit["id"]) and not seen_after.has(unit["id"]):
				hidden_names.append("Red %s" % unit["kind"])
	for line in log_text.split("\n"):
		var mentions_hidden := false
		for hidden_name in hidden_names:
			if line.contains(hidden_name):
				mentions_hidden = true
		if not mentions_hidden:
			lines.append(line)
			continue
		var target_text := line.get_slice("|", 2)
		var target_hidden := false
		for hidden_name in hidden_names:
			if target_text.begins_with(hidden_name):
				target_hidden = true
		if target_hidden or not line.contains("Blue"):
			continue
		for hidden_name in hidden_names:
			line = line.replace(hidden_name, "an unseen Red unit")
		lines.append(line)
	return lines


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


func _add_damage_source(sources_by_target: Dictionary, target_id: String, source: String, damage: int) -> void:
	if damage <= 0:
		return
	if not sources_by_target.has(target_id):
		sources_by_target[target_id] = []
	sources_by_target[target_id].append("%s %d" % [source, damage])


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


func _occupied_by_living_unit(cell: Vector2i, except_id: String, damage_by_target: Dictionary) -> bool:
	return not _unit_at_projected(cell, except_id, damage_by_target).is_empty()


func _occupied_in_snapshot(cell: Vector2i, except_id: String, snapshot: Array[Dictionary]) -> bool:
	for unit in snapshot:
		if unit["id"] != except_id and unit["pos"] == cell:
			return true
	return false


func _collision_winner(contenders: Array, target: Vector2i, snapshot: Array[Dictionary]) -> String:
	var best_score := -INF
	var best_distance := INF
	var tied_ids: Array[String] = []
	for unit_id in contenders:
		var unit := _snapshot_unit_by_id(unit_id, snapshot)
		var distance := _manhattan(unit["pos"], target)
		var score: float = float(unit["weight"]) + distance
		if score > best_score or (score == best_score and distance < best_distance):
			best_score = score
			best_distance = distance
			tied_ids = [unit_id]
		elif score == best_score and distance == best_distance:
			tied_ids.append(unit_id)
	return tied_ids[random.randi_range(0, tied_ids.size() - 1)]


func _adjacent_cell_toward_origin(
	target: Vector2i,
	origin: Vector2i,
	unit_id: String,
	reserved_destinations: Dictionary,
	assigned_destinations: Dictionary,
	damage_by_target: Dictionary = {}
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
		if not _is_inside_board(cell):
			continue
		if Terrain.blocks_movement(terrain, cell):
			continue
		if reserved_destinations.has(cell) or assigned_destinations.has(cell):
			continue
		if _occupied_by_living_unit(cell, unit_id, damage_by_target):
			continue
		return cell
	return Vector2i(-1, -1)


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


func _movement_range(unit: Dictionary) -> int:
	# Adjust movement/charge/attack balance centrally by unit kind in these helpers.
	return BattleRules.movement_range(unit)




func _charge_range(unit: Dictionary) -> int:
	return BattleRules.charge_range(unit)


func _can_unit_charge_to(unit: Dictionary, destination: Vector2i) -> bool:
	return BattleRules.can_charge_to(unit, destination, terrain, BOARD_SIZE)




func _attack_range(unit: Dictionary) -> int:
	return BattleRules.attack_range(unit)


func _unit_can_defend(unit: Dictionary) -> bool:
	return BattleRules.can_defend(unit)


func _short_kind(unit: Dictionary) -> String:
	return str(UnitTypes.stat(unit, "short"))


func _kind_initial(unit: Dictionary) -> String:
	return str(UnitTypes.stat(unit, "glyph"))


func _can_attack_target(attacker: Dictionary, target: Dictionary) -> bool:
	return BattleRules.can_attack_target(attacker, target, terrain)


func _facing_alignment(origin: Vector2i, target: Vector2i, facing: Vector2i) -> float:
	var to_target := Vector2(target - origin)
	if to_target == Vector2.ZERO:
		return 1.0
	return Vector2(facing).normalized().dot(to_target.normalized())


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


func _planned_facing(unit: Dictionary) -> Vector2i:
	var order := _rotation_preview_order(unit)
	if order.kind == BattleOrder.Kind.ROTATE_180 and UnitTypes.has_action(unit, "rotate_180"):
		return -unit["facing"]
	if order.kind == BattleOrder.Kind.ROTATE_CW:
		return _rotate_facing_clockwise(unit["facing"])
	if order.kind == BattleOrder.Kind.ROTATE_CCW:
		return _rotate_facing_counterclockwise(unit["facing"])
	return unit["facing"]


func _rotation_preview_order(unit: Dictionary) -> BattleOrder:
	var order := BattleOrder.new()
	if unit["team"] == "player":
		order = BattleRules.get_order(player_orders, unit["id"])
	elif orders_locked or inspected_unit_id == unit["id"]:
		order = BattleRules.get_order(locked_enemy_orders, unit["id"])
	if order.kind in [
		BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180,
	]:
		return order
	return BattleOrder.new()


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


func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2(0, 0), size), Color(0.09, 0.10, 0.11))
	_text(font, Vector2(1074, 44), "MINUTE BATTLE", 26, INK)
	_text(font, Vector2(1076, 74), "Simultaneous orders | Round %d" % round_number, 16, MUTED)
	_draw_board(font)
	draw_set_transform(PANEL_OFFSET, 0.0, Vector2.ONE)
	_draw_panel(font)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _menu_visible():
		_draw_unit_menu(font)
	if show_rules:
		_draw_rules_overlay(font)
	if game_over:
		_draw_battle_over(font)
	if debug_input:
		draw_line(debug_mouse - Vector2(20, 0), debug_mouse + Vector2(20, 0), Color.YELLOW, 1.0)
		draw_line(debug_mouse - Vector2(0, 20), debug_mouse + Vector2(0, 20), Color.YELLOW, 1.0)
		var info := "F3 debug | mouse %s | cell %s | control size %s pos %s | window %s | viewport %s" % [
			debug_mouse, _cell_from_position(debug_mouse), size, global_position,
			DisplayServer.window_get_size(), get_viewport().get_visible_rect().size
		]
		_text(font, Vector2(20, 1070), info, 16, Color.YELLOW)


func _draw_board(font: Font) -> void:
	var selected := _unit_by_id(selected_unit_id)
	_begin_board_space()
	_refresh_hover_flag_cache()
	var hovered_unit := _unit_by_id(hovered_unit_id)
	var labels: Array = []
	for y in range(BOARD_SIZE):
		for x in range(BOARD_SIZE):
			var cell := Vector2i(x, y)
			var rect := Rect2(BOARD_ORIGIN + Vector2(x, y) * DRAW_CELL, Vector2(DRAW_CELL, DRAW_CELL))
			var color := Color(0.21, 0.25, 0.25) if (x + y) % 2 == 0 else Color(0.17, 0.21, 0.21)
			if cell == OBJECTIVE:
				color = Color(0.49, 0.38, 0.18)
			if deploying and GameConfig.in_deployment_zone("player", cell):
				color = color.lerp(PLAYER_COLOR, 0.22)
			elif deploying and GameConfig.in_deployment_zone("enemy", cell):
				color = color.lerp(ENEMY_COLOR, 0.14)
			var mode_flags := _selected_mode_flags(selected, cell)
			if mode_flags["fire"]:
				color = color.lerp(Color(0.82, 0.16, 0.16), 0.48)
			if mode_flags["charge"]:
				color = Color(0.72, 0.38, 0.12, 0.85)
			if mode_flags["move"]:
				color = Color(0.24, 0.36, 0.31) if _cell_is_empty(cell) else Color(0.48, 0.28, 0.18)
			var hover_flags := _unit_action_cell_flags(hovered_unit, cell)
			if hover_flags["fire"]:
				color = color.lerp(Color(0.80, 0.20, 0.18), 0.34)
			if hover_flags["move"]:
				color = color.lerp(Color(0.18, 0.52, 0.82), 0.42)
			if hover_flags["charge"]:
				color = color.lerp(Color(1.0, 0.54, 0.12), 0.56)
			draw_rect(rect, color)
			if not game_over and not visible_cells.has(cell):
				draw_rect(rect, Color(0.02, 0.03, 0.05, 0.58))
			draw_rect(rect, PANEL_EDGE, false, 1.0)
			if hover_flags["fire"]:
				draw_rect(rect.grow(-2.0), Color(1.0, 0.40, 0.34, 0.95), false, 1.5)
				labels.append([rect.position + Vector2(4, 16), "F", 10, Color(1.0, 0.68, 0.62)])
			if hover_flags["move"]:
				draw_rect(rect.grow(-5.0), Color(0.50, 0.78, 1.0, 0.95), false, 1.5)
				labels.append([rect.position + Vector2(22, 16), "H" if hover_flags["march"] else "M", 10, Color(0.68, 0.88, 1.0)])
			if hover_flags["charge"]:
				draw_rect(rect.grow(-8.0), Color(1.0, 0.76, 0.34, 1.0), false, 2.0)
				labels.append([rect.position + Vector2(40, 16), "C", 10, Color(1.0, 0.84, 0.49)])
			if cell == OBJECTIVE:
				draw_circle(rect.get_center(), 15.0, Color(0.85, 0.66, 0.27))
				_text(font, rect.get_center() + Vector2(-5, 6), "O", 16, Color(0.15, 0.15, 0.12))
			if x == 0:
				labels.append([Vector2(rect.position.x + 4, rect.position.y + 16), str(BOARD_SIZE - y), 11, MUTED])
			if y == BOARD_SIZE - 1:
				labels.append([Vector2(rect.position.x + 4, rect.position.y + DRAW_CELL - 4), BattleRules.column_name(x), 11, MUTED])

	# Labels are drawn after every cell so neighbouring cell fills cannot clip them.
	for label in labels:
		_text(font, label[0], label[1], label[2], label[3])

	_draw_terrain(font)
	for unit in units:
		if _is_unit_hidden(unit) or unit["id"] == drag_unit_id:
			continue
		var center: Vector2 = BOARD_ORIGIN + (Vector2(unit["pos"]) + Vector2(0.5, 0.5)) * DRAW_CELL
		var team_color: Color = PLAYER_COLOR if unit["team"] == "player" else ENEMY_COLOR
		var routing := BattleRules.is_routing(unit)
		if routing:
			team_color = team_color.lerp(Color(0.8, 0.8, 0.8), 0.6)
		draw_circle(center, 22.0, team_color)
		draw_arc(center, 25.0, 0.0, TAU, 36, Color(0.96, 0.95, 0.87), 2.0)
		if unit["id"] == selected_unit_id:
			draw_arc(center, 29.0, 0.0, TAU, 36, Color(1.0, 0.89, 0.38), 3.0)
		var initial := _kind_initial(unit)
		_text(font, center + Vector2(-6, 6), initial, 18, Color(0.08, 0.10, 0.12))
		_text(font, center + Vector2(-17, 38), "%d/%d%s%s" % [unit["hp"], UnitTypes.stat(unit, "hp"), " R" if BattleRules.is_reloading(unit) else "", " N" if BattleRules.is_spiked(unit) else ""], 12, INK)
		_draw_morale_bar(center + Vector2(-20, 42), unit)
		if routing:
			_text(font, center + Vector2(-20, -30), "ROUT %d" % int(unit["routing"]), 11, Color(1.0, 0.86, 0.4))
		_draw_facing_indicator(center, _planned_facing(unit))
		var rotation_order := _rotation_preview_order(unit)
		if not rotation_order.is_empty():
			_draw_turning_arrow(center, unit["facing"], rotation_order.type_name(), team_color)
		if _unit_has_defend_shield(unit):
			_draw_shield_icon(center + Vector2(13, -15), Color(0.96, 0.95, 0.87))
		if _unit_has_attack_marker(unit):
			_draw_attack_icon(center + Vector2(-13, -15), Color(1.0, 0.66, 0.58, 0.85))
		if action_mode == "attack" and unit["team"] == "enemy" and not selected.is_empty() and _can_attack_target(selected, unit):
			draw_arc(center, 28.0, 0.0, TAU, 36, Color(1.0, 0.84, 0.42, 0.95), 3.0)

	_draw_order_markers(font)
	_end_board_space()
	if deploying and not drag_unit_id.is_empty():
		var dragged := _unit_by_id(drag_unit_id)
		if not dragged.is_empty():
			draw_circle(drag_mouse, CELL_SIZE * 0.62, PLAYER_COLOR)
			draw_arc(drag_mouse, CELL_SIZE * 0.72, 0.0, TAU, 36, Color(0.96, 0.95, 0.87), 2.0)
			_text(font, drag_mouse + Vector2(-6, 6), _kind_initial(dragged), 18, Color(0.08, 0.10, 0.12))
	_draw_unit_inspector(font)
	draw_rect(_board_rect(), PANEL_EDGE, false, 2.0)


func _draw_morale_bar(origin: Vector2, unit: Dictionary) -> void:
	var fraction := clampf(float(BattleRules.morale_of(unit)) / GameConfig.MAX_MORALE, 0.0, 1.0)
	var color := Color(0.4, 0.8, 0.4) if fraction > 0.6 else (Color(0.9, 0.8, 0.3) if fraction > 0.3 else Color(0.9, 0.35, 0.3))
	draw_rect(Rect2(origin, Vector2(40, 5)), Color(0.05, 0.06, 0.07))
	draw_rect(Rect2(origin, Vector2(40.0 * fraction, 5)), color)


func _draw_terrain(font: Font) -> void:
	for cell in terrain:
		var definition: Dictionary = Terrain.TYPES[terrain[cell]]
		var cell_rect := Rect2(BOARD_ORIGIN + Vector2(cell) * DRAW_CELL, Vector2(DRAW_CELL, DRAW_CELL))
		var tile_rect := cell_rect.grow(-5.0)
		draw_rect(tile_rect, definition["color"])
		draw_rect(tile_rect, definition["edge"], false, 2.0)
		_text(font, cell_rect.position + Vector2(22, 36), str(definition["glyph"]), 14, Color(0.91, 0.91, 0.87))


func _cell_is_in_field_of_fire(unit: Dictionary, cell: Vector2i) -> bool:
	return (
		cell != unit["pos"]
		and BattleRules.in_attack_range(unit, unit["pos"], cell)
		and _is_in_field_of_fire(unit["pos"], cell, unit["facing"])
		and BattleRules.has_line_of_sight(unit["pos"], cell, terrain)
	)


func _unit_has_defend_shield(unit: Dictionary) -> bool:
	if not _unit_can_defend(unit):
		return false
	if unit["team"] == "player":
		var order := BattleRules.get_order(player_orders, unit["id"])
		return order.kind == BattleOrder.Kind.DEFEND
	if orders_locked or inspected_unit_id == unit["id"]:
		var order := BattleRules.get_order(locked_enemy_orders, unit["id"])
		if unit["team"] == "player":
			order = BattleRules.get_order(locked_player_orders, unit["id"])
		return order.kind == BattleOrder.Kind.DEFEND
	return previous_enemy_defenders.has(unit["id"])


func _unit_has_attack_marker(unit: Dictionary) -> bool:
	if unit["team"] == "player":
		return previous_enemy_attack_sources.has(unit["id"])
	return not _planned_attackers_for(unit["id"]).is_empty()


func _planned_attackers_for(target_id: String) -> Array[Dictionary]:
	var attackers: Array[Dictionary] = []
	for unit_id in player_orders:
		var order := BattleRules.get_order(player_orders, unit_id)
		if order.kind != BattleOrder.Kind.ATTACK or order.target_id != target_id:
			continue
		var attacker := _unit_by_id(unit_id)
		if not attacker.is_empty():
			attackers.append(attacker)
	return attackers


func _draw_shield_icon(center: Vector2, color: Color) -> void:
	var outline := PackedVector2Array([
		center + Vector2(-6, -7),
		center + Vector2(6, -7),
		center + Vector2(5, 2),
		center + Vector2(0, 8),
		center + Vector2(-5, 2),
	])
	draw_colored_polygon(outline, Color(0.08, 0.10, 0.12, 0.88))
	for index in range(outline.size()):
		draw_line(outline[index], outline[(index + 1) % outline.size()], color, 1.5)


func _draw_facing_indicator(center: Vector2, facing: Vector2i) -> void:
	var direction := Vector2(facing)
	var tip := center + direction * 19.0
	var base := center + direction * 7.0
	var wing := direction.rotated(PI / 2.0) * 4.0
	draw_line(base, tip, Color(0.04, 0.06, 0.07, 0.9), 4.0)
	draw_line(base, tip, Color(1.0, 0.96, 0.78), 2.2)
	draw_line(tip, tip - direction * 7.0 + wing, Color(0.04, 0.06, 0.07, 0.9), 4.0)
	draw_line(tip, tip - direction * 7.0 - wing, Color(0.04, 0.06, 0.07, 0.9), 4.0)
	draw_line(tip, tip - direction * 7.0 + wing, Color(1.0, 0.96, 0.78), 2.0)
	draw_line(tip, tip - direction * 7.0 - wing, Color(1.0, 0.96, 0.78), 2.0)


func _draw_turning_arrow(center: Vector2, facing: Vector2i, order_type: String, color: Color) -> void:
	var sweep := PI / 2.0 if order_type == "rotate_cw" or order_type == "rotate_180" else -PI / 2.0
	if order_type == "rotate_180":
		sweep = PI
	var start_angle := Vector2(facing).angle()
	var end_angle := start_angle + sweep
	draw_arc(center, 31.0, start_angle, end_angle, 24, color, 2.5, true)
	var start_point := center + Vector2(cos(start_angle), sin(start_angle)) * 31.0
	draw_circle(start_point, 3.0, color)
	var tip := center + Vector2(cos(end_angle), sin(end_angle)) * 31.0
	var turn_direction := 1.0 if sweep > 0.0 else -1.0
	var tangent := Vector2(-sin(end_angle), cos(end_angle)) * turn_direction
	var wing := tangent.rotated(PI / 2.0) * 4.0
	draw_line(tip, tip - tangent * 8.0 + wing, color, 2.5)
	draw_line(tip, tip - tangent * 8.0 - wing, color, 2.5)


func _draw_attack_icon(center: Vector2, color: Color) -> void:
	draw_circle(center, 8.0, Color(0.18, 0.08, 0.08, 0.82))
	draw_line(center + Vector2(-4, 4), center + Vector2(4, -4), color, 2.0)
	draw_line(center + Vector2(-4, -4), center + Vector2(4, 4), color, 2.0)
	draw_line(center + Vector2(-6, 2), center + Vector2(-2, 6), color, 1.5)
	draw_line(center + Vector2(2, 6), center + Vector2(6, 2), color, 1.5)


func _draw_order_markers(font: Font) -> void:
	_draw_attack_markers(font)
	_draw_move_markers(font)


func _draw_unit_inspector(font: Font) -> void:
	var inspected := _unit_by_id(inspected_unit_id)
	if inspected.is_empty() or _is_unit_hidden(inspected):
		return

	var rect := _unit_inspector_rect()
	var side_name := "BLUE" if inspected["team"] == "player" else "RED"
	var side_color: Color = PLAYER_COLOR if inspected["team"] == "player" else ENEMY_COLOR
	draw_rect(rect, Color(0.07, 0.09, 0.10, 0.96))
	draw_rect(rect, side_color, false, 2.0)
	_text(font, rect.position + Vector2(10, 17), "%s %s - ACTION OPTIONS   Morale %d%s" % [
		side_name, inspected["kind"].to_upper(), BattleRules.morale_of(inspected),
		"  ROUTING" if BattleRules.is_routing(inspected) else "",
	], 12, side_color)

	var lines := _unit_action_preview(inspected)
	var line_y := rect.position.y + 31.0
	for line in lines:
		_text(font, Vector2(rect.position.x + 10, line_y), line, 10, INK)
		line_y += 12.0


func _unit_inspector_rect() -> Rect2:
	# Sits under the orders panel so the board can use the full screen height.
	return Rect2(PANEL_OFFSET + Vector2(564, 750), Vector2(586, 120))


func _refresh_hover_flag_cache() -> void:
	# Per-cell flags are recomputed only when the hovered/selected unit, mode or board state changes.
	var state := "%d|%s|%s" % [round_number, str(units), str(terrain)]
	var signature := "%s|%s" % [hovered_unit_id, state]
	if signature != hover_flags_signature:
		hover_flags_signature = signature
		hover_flags_cache.clear()
	var mode_signature := "%s|%s|%s" % [selected_unit_id, action_mode, state]
	if mode_signature != mode_flags_signature:
		mode_flags_signature = mode_signature
		mode_flags_cache.clear()


func _selected_mode_flags(selected: Dictionary, cell: Vector2i) -> Dictionary:
	if selected.is_empty() or action_mode == "":
		return {"fire": false, "charge": false, "move": false}
	if mode_flags_cache.has(cell):
		return mode_flags_cache[cell]
	var flags := {
		"fire": action_mode == "attack" and _cell_is_in_field_of_fire(selected, cell),
		"charge": action_mode == "charge" and _can_unit_charge_to(selected, cell),
		"move": action_mode in ["move", "half_move"] and _can_unit_move_to(selected, cell, units, action_mode == "half_move"),
	}
	mode_flags_cache[cell] = flags
	return flags


func _unit_action_cell_flags(unit: Dictionary, cell: Vector2i) -> Dictionary:
	if unit.is_empty():
		return {"move": false, "march": false, "fire": false, "charge": false}
	if hover_flags_cache.has(cell):
		return hover_flags_cache[cell]
	var flags := {
		"move": _can_unit_move_to(unit, cell, units),
		"march": _can_unit_move_to(unit, cell, units, true),
		"fire": _cell_is_in_field_of_fire(unit, cell),
		"charge": _can_unit_charge_to(unit, cell),
	}
	hover_flags_cache[cell] = flags
	return flags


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
		lines.append("Fire: %s" % ("SPIKED - cannot fire" if BattleRules.is_spiked(unit) else "RELOADING - cannot fire this round" if BattleRules.is_reloading(unit) else "loaded; range %d-%d, %d damage%s" % [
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


func _draw_attack_markers(font: Font) -> void:
	if orders_locked:
		for attacker_id in locked_enemy_orders:
			var order := BattleRules.get_order(locked_enemy_orders, attacker_id)
			if order.kind != BattleOrder.Kind.ATTACK:
				continue
			var target := _unit_by_id(order.target_id)
			var attacker := _unit_by_id(attacker_id)
			if not target.is_empty() and not attacker.is_empty() and not _is_unit_hidden(attacker):
				_draw_attack_link(font, attacker, target)
	else:
		if not inspected_unit_id.is_empty():
			var inspected_unit := _unit_by_id(inspected_unit_id)
			var inspected_order := BattleOrder.new()
			if not inspected_unit.is_empty() and inspected_unit["team"] == "enemy":
				inspected_order = BattleRules.get_order(locked_enemy_orders, inspected_unit_id)
			if inspected_order.kind == BattleOrder.Kind.ATTACK:
				var inspected_target := _unit_by_id(inspected_order.target_id)
				var inspected_attacker := _unit_by_id(inspected_unit_id)
				if not inspected_target.is_empty() and not inspected_attacker.is_empty():
					_draw_attack_link(font, inspected_attacker, inspected_target)

	for target_id in player_orders:
		var order := BattleRules.get_order(player_orders, target_id)
		if order.kind != BattleOrder.Kind.ATTACK:
			continue
		var target := _unit_by_id(order.target_id)
		var attacker := _unit_by_id(target_id)
		if target.is_empty() or attacker.is_empty():
			continue

		_draw_attack_link(font, attacker, target)


func _draw_attack_link(font: Font, attacker: Dictionary, target: Dictionary) -> void:
	# Same look as the hover "F" (field of fire) squares, along the line of fire up to the target.
	var origin: Vector2i = attacker["pos"]
	var destination: Vector2i = target["pos"]
	var start := Vector2(origin) + Vector2(0.5, 0.5)
	var end := Vector2(destination) + Vector2(0.5, 0.5)
	var cells: Array[Vector2i] = []
	for i in range(1, 65):
		var point := start.lerp(end, float(i) / 64.0)
		var cell := Vector2i(floori(point.x), floori(point.y))
		if cell != origin and cell not in cells:
			cells.append(cell)
	for cell in cells:
		_draw_action_cell_overlay(font, cell, "fire")


func _draw_action_cell_overlay(font: Font, cell: Vector2i, kind: String) -> void:
	var rect := Rect2(BOARD_ORIGIN + Vector2(cell) * DRAW_CELL, Vector2(DRAW_CELL, DRAW_CELL))
	if kind == "charge":
		draw_rect(rect, Color(1.0, 0.54, 0.12, 0.45))
		draw_rect(rect.grow(-8.0), Color(1.0, 0.76, 0.34, 1.0), false, 2.0)
		_text(font, rect.position + Vector2(DRAW_CELL - 13, 38), "C", 10, Color(1.0, 0.84, 0.49))
	else:
		draw_rect(rect, Color(0.80, 0.20, 0.18, 0.4))
		draw_rect(rect.grow(-2.0), Color(1.0, 0.40, 0.34, 0.95), false, 1.5)
		_text(font, rect.position + Vector2(DRAW_CELL - 13, 13), "F", 10, Color(1.0, 0.68, 0.62))


func _draw_move_markers(font: Font) -> void:
	for unit in units:
		var is_enemy: bool = unit["team"] == "enemy"
		if is_enemy and _is_unit_hidden(unit):
			continue
		if is_enemy and not orders_locked and inspected_unit_id != unit["id"]:
			continue
			continue
		var orders := locked_enemy_orders if is_enemy else player_orders
		var unit_id: String = unit["id"]
		var order := BattleRules.get_order(orders, unit_id)
		if order.kind not in [BattleOrder.Kind.MOVE, BattleOrder.Kind.CHARGE]:
			continue

		var origin: Vector2 = BOARD_ORIGIN + (Vector2(unit["pos"]) + Vector2(0.5, 0.5)) * DRAW_CELL
		var destination: Vector2i = order.target
		var target: Vector2 = BOARD_ORIGIN + (Vector2(destination) + Vector2(0.5, 0.5)) * DRAW_CELL
		var is_charge: bool = order.kind == BattleOrder.Kind.CHARGE
		var marker_color := Color(1.0, 0.52, 0.14, 0.9) if is_charge else (
			Color(ENEMY_COLOR, 0.9) if is_enemy else Color(PLAYER_COLOR, 0.8)
		)
		var path := _order_path(unit, order)
		if is_charge:
			var preview := _charge_preview(unit, destination)
			for encounter in preview["encounters"]:
				var encounter_center: Vector2 = BOARD_ORIGIN + (
					Vector2(encounter["cell"]) + Vector2(0.5, 0.5)
				) * DRAW_CELL
				draw_arc(encounter_center, 26.0, 0.0, TAU, 36, Color(1.0, 0.28, 0.22), 3.0)
		var previous_center := origin
		for index in range(path.size()):
			var cell_center: Vector2 = BOARD_ORIGIN + (Vector2(path[index]) + Vector2(0.5, 0.5)) * DRAW_CELL
			var path_rect := Rect2(
				BOARD_ORIGIN + Vector2(path[index]) * DRAW_CELL + Vector2(4, 4),
				Vector2(DRAW_CELL - 8, DRAW_CELL - 8)
			)
			var path_fill := Color(1.0, 0.64, 0.22, 0.2) if is_charge else (
				Color(ENEMY_COLOR, 0.16) if is_enemy else Color(PLAYER_COLOR, 0.14)
			)
			var path_edge := Color(1.0, 0.70, 0.29, 0.95) if is_charge else marker_color
			draw_rect(path_rect, path_fill)
			draw_rect(path_rect, path_edge, false, 2.0 if is_charge else 1.0)
			draw_line(previous_center, cell_center, marker_color, 3.0 if is_charge else 2.0)
			if not is_charge:
				draw_circle(cell_center, 3.0, Color(1.0, 0.83, 0.8) if is_enemy else Color(0.78, 0.9, 1.0))
			var step_color := Color(1.0, 0.93, 0.69) if is_charge else (
				Color(1.0, 0.9, 0.88) if is_enemy else Color(0.85, 0.94, 1.0)
			)
			_text(font, path_rect.position + Vector2(4, 14), str(index + 1), 11, step_color)
			previous_center = cell_center
		draw_circle(target, 22.0, Color(marker_color, 0.35))
		draw_arc(target, 26.0 if is_charge else 24.0, 0.0, TAU, 36, marker_color, 3.0 if is_charge else 1.5)
		var initial := _kind_initial(unit)
		var marker_text := "R!" if is_charge and is_enemy else ("!" if is_charge else ("R" if is_enemy else initial))
		_text(font, target + Vector2(-8, 6), marker_text, 16 if is_charge else 18, Color(1.0, 0.88, 0.56) if is_charge else Color(0.95, 0.98, 1.0, 0.9))


func _draw_charge_preview(font: Font) -> void:
	var charge_unit: Dictionary = {}
	var charge_order := BattleOrder.new()
	for unit_id in player_orders:
		var order := BattleRules.get_order(player_orders, unit_id)
		if order.kind == BattleOrder.Kind.CHARGE:
			charge_unit = _unit_by_id(unit_id)
			charge_order = order
			break
	_text(font, Vector2(588, 450), "CHARGE PREVIEW  |  approximate; simultaneous movement may change it", 13, MUTED)
	if charge_unit.is_empty():
		_text(font, Vector2(588, 466), "Assign a Charge order to preview its path, targets and stop point.", 12, INK)
		return
	var preview := _charge_preview(charge_unit, charge_order.target)
	var path: Array[Vector2i] = preview["path"]
	var path_names := PackedStringArray()
	path_names.append(_cell_name(charge_unit["pos"]))
	for cell in path:
		path_names.append(_cell_name(cell))
	_text(font, Vector2(588, 466), "Path: %s" % " -> ".join(path_names), 12, INK)
	var encounters: Array[Dictionary] = preview["encounters"]
	var hit_summary := "No blocker; reaches destination."
	if not encounters.is_empty():
		var first: Dictionary = encounters[0]
		hit_summary = "%s %s: %d dmg (%s%s)." % [
			first["team_name"], first["kind"], first["damage"],
			first["direction"], " x%d" % first["multiplier"] if first["multiplier"] > 1 else "",
		]
		if encounters.size() > 1:
			hit_summary += " Then %d more target(s)." % (encounters.size() - 1)
	var stop_cell: Vector2i = preview["stopping_cell"]
	_text(font, Vector2(588, 482), "Expected: %s Stop at %s." % [hit_summary, _cell_name(stop_cell)], 12, INK)
	var uncertainty := "Survivors stop; defeated flank/rear blockers are passed."
	if preview["defend_unknown"]:
		uncertainty = "Enemy Defend unknown; assumes none. " + uncertainty
	_text(font, Vector2(588, 498), uncertainty, 11, MUTED)


func _charge_preview(charger: Dictionary, destination: Vector2i) -> Dictionary:
	var path := _movement_path(charger["pos"], destination)
	var encounters: Array[Dictionary] = []
	var projected_damage: Dictionary = {}
	var stopping_cell: Vector2i = destination
	var defend_unknown := false
	for index in range(path.size()):
		var cell: Vector2i = path[index]
		var blocker := _unit_at_projected(cell, charger["id"], projected_damage)
		if blocker.is_empty():
			stopping_cell = cell
			continue
		var previous_cell: Vector2i = charger["pos"] if index == 0 else path[index - 1]
		if blocker["team"] == charger["team"]:
			stopping_cell = previous_cell
			break
		var approach: Vector2i = previous_cell - cell
		var alignment: int = approach.x * blocker["facing"].x + approach.y * blocker["facing"].y
		var direction := "front" if alignment > 0 else ("side" if alignment == 0 else "rear")
		var multiplier := 1 if direction == "front" else (2 if direction == "side" else 3)
		var defender_order := BattleOrder.new()
		if blocker["team"] == "player":
			defender_order = BattleRules.get_order(player_orders, blocker["id"])
		elif orders_locked:
			defender_order = BattleRules.get_order(locked_enemy_orders, blocker["id"])
		var defended: bool = defender_order.kind == BattleOrder.Kind.DEFEND and _unit_can_defend(blocker)
		if blocker["team"] == "enemy" and not orders_locked and _unit_can_defend(blocker):
			defend_unknown = true
		var base_damage := 1 if defended else 2
		var damage := base_damage * multiplier
		if direction == "front" and defended:
			projected_damage[charger["id"]] = int(projected_damage.get(charger["id"], 0)) + damage
			stopping_cell = previous_cell
		else:
			projected_damage[blocker["id"]] = int(projected_damage.get(blocker["id"], 0)) + damage
			var defeated := _projected_hp(blocker, projected_damage) <= 0
			stopping_cell = cell if defeated else previous_cell
		encounters.append({
			"cell": cell,
			"team_name": "Red" if blocker["team"] == "enemy" else "Blue",
			"kind": blocker["kind"],
			"direction": direction,
			"multiplier": multiplier,
			"damage": damage,
		})
		if direction == "front" or _projected_hp(blocker, projected_damage) > 0:
			break
	return {
		"path": path,
		"encounters": encounters,
		"stopping_cell": stopping_cell,
		"defend_unknown": defend_unknown,
	}


func _draw_rules_overlay(font: Font) -> void:
	var rect := Rect2(86, 128, 1040, 600)
	draw_rect(rect, Color(0.07, 0.09, 0.10, 0.97))
	draw_rect(rect, Color(0.71, 0.76, 0.73), false, 2.0)
	_text(font, Vector2(126, 174), "QUICK RULES", 25, INK)
	_text(font, Vector2(126, 218), "SIMULTANEOUS ORDERS", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 244), "Scale: 1 square = 10 m, 1 round = 15 s. Click a unit for its order menu. Lock Blue's plan, inspect Red's plan, then resolve. Walls and water block movement; walls and forest block sight and fire.", 15, INK)
	_text(font, Vector2(126, 281), "FACING AND FIRE", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 307), "The arrow is facing. Attacks need range and a 45-degree arc on either side. Move turns toward", 15, INK)
	_text(font, Vector2(126, 330), "the destination; a flank march covers half range and keeps facing; a normal move faces the last step. Rotate to aim without moving.", 15, INK)
	_text(font, Vector2(126, 367), "CAVALRY", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 393), "Charge range is 3/4 of Move (6 squares now) and must stay in the forward firing arc.", 15, INK)
	_text(font, Vector2(126, 416), "A charge follows its marked path. Front hits deal normal damage; side hits x2; rear hits x3.", 15, INK)
	_text(font, Vector2(126, 439), "Only flank/rear kills let cavalry pass. Pikemen's front Defend (hedge) reflects charge damage.", 15, INK)
	_text(font, Vector2(126, 458), "MUSKETEERS (S) range 10, volley a front charge for 2. HEAVY CANNON (A) range 3-20, 3 damage, cannot move. LIGHT GUN (L) moves 2, range 2-6.", 15, INK)
	_text(font, Vector2(126, 476), "DAMAGE AND PLANNING", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 502), "Attacks deal 2; Pikemen Defend (hedge) reduces it by 1. Damage sources are grouped by unit in the log.", 15, INK)
	_text(font, Vector2(126, 525), "Undo restores the previous planning state; Replan clears all blue orders. Neither rewinds a resolved round.", 15, INK)
	_text(font, Vector2(126, 548), "Artillery reloads a round after firing and leaves smoke (blocks sight 2 rounds). Cavalry hitting an adjacent cannon spikes it (N).", 15, INK)
	_text(font, Vector2(126, 562), "MORALE, FOG AND COMMAND", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 588), "Units lose 10 morale per HP lost (20 side / 40 rear charge hit), recover 10 when unhurt. At 0 they rout.", 15, INK)
	_text(font, Vector2(126, 611), "Routed units flee home for 2 rounds, ignore orders, die if hit, rally at 30; nearby friends lose 15 morale.", 15, INK)
	_text(font, Vector2(126, 634), "Army morale (30): HP lost, routs and defeats drain it; holding the objective drains the foe 2/round. 0 loses.", 15, INK)
	_text(font, Vector2(126, 657), "Fog: you only see enemies within 20 squares and clear sight. Command: only 2 units can get orders each round.", 15, INK)
	_text(font, Vector2(126, 696), "Click anywhere to close this panel.", 14, MUTED)


func _draw_panel(font: Font) -> void:
	draw_rect(Rect2(564, 22, 586, 710), PANEL)
	draw_rect(Rect2(564, 22, 586, 710), PANEL_EDGE, false, 2.0)
	_text(font, Vector2(588, 58), "ORDERS", 20, INK)
	_text(font, Vector2(588, 88), "Lock to reveal Red's plan; resolve both sides together.", 14, MUTED)
	_text(font, Vector2(800, 58), "COMMAND POINTS %s" % _command_points_text(), 16, Color(0.91, 0.84, 0.62))
	_draw_army_morale(font)
	_text(font, Vector2(588, 146), status_text, 15, Color(0.91, 0.84, 0.62))

	_draw_button(font, "lock", "START BATTLE" if deploying else ("RESOLVE ROUND" if orders_locked else "LOCK PLANS"), orders_locked or deploying)
	_draw_button(font, "undo", "UNDO", false, deploying or orders_locked or order_history.is_empty())
	_draw_button(font, "replan", "REPLAN", false, deploying or orders_locked or player_orders.is_empty())
	_draw_button(font, "rules", "RULES", show_rules)
	var selected := _unit_by_id(selected_unit_id)
	if selected.is_empty():
		_text(font, Vector2(588, 286), "Select a blue unit on the board.", 15, MUTED)
	else:
		_text(font, Vector2(588, 286), "Selected: %s  |  HP %d/%d  |  Morale %d  |  Weight %d" % [selected["kind"], selected["hp"], UnitTypes.stat(selected, "hp"), BattleRules.morale_of(selected), selected["weight"]], 16, PLAYER_COLOR)
		var movement_summary := "Move %d/march %d" % [
			_movement_range(selected), floori(_movement_range(selected) / 2.0),
		]
		if BattleRules.can_charge(selected):
			movement_summary += " | Charge %d" % _charge_range(selected)
		_text(font, Vector2(588, 312), "%s | Range %d | Facing %s" % [
			movement_summary, _attack_range(selected), _facing_name(_planned_facing(selected)),
		], 14, MUTED)

	_text(font, Vector2(588, 350), "BLUE PLAN", 14, PLAYER_COLOR)
	_text(font, Vector2(858, 350), "RED PLAN", 14, ENEMY_COLOR)
	var order_y := 370
	for unit in units:
		if unit["team"] != "player":
			continue
		var order := BattleRules.get_order(player_orders, unit["id"])
		_text(font, Vector2(588, order_y), "%s: %s" % [
			_short_kind(unit),
			_order_description(order, unit),
		], 12, INK)
		order_y += 16
	order_y = 370
	if orders_locked:
		for unit in units:
			if unit["team"] != "enemy":
				continue
			var order := BattleRules.get_order(locked_enemy_orders, unit["id"])
			_text(font, Vector2(858, order_y), "%s: %s" % [
				_short_kind(unit),
				"Out of sight" if _is_unit_hidden(unit) else _order_description(order, unit),
			], 12, INK)
			order_y += 16
	else:
		_text(font, Vector2(858, 382), "AI plan hidden", 13, MUTED)
		_text(font, Vector2(858, 402), "until plans lock.", 13, MUTED)

	_draw_charge_preview(font)
	_text(font, Vector2(588, 518), _objective_countdown_text(), 14, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(588, 543), "BATTLE LOG  |  Wheel to review all rounds", 14, MUTED)
	_draw_battle_log(font)
	_text(font, Vector2(588, 704), "F = attack line  |  M = move range  |  H = also in Flank march range  |  C = charge route", 13, MUTED)


func _draw_army_morale(font: Font) -> void:
	var x := 588.0
	for side in ["player", "enemy"]:
		var value := int(army_morale[side])
		var color: Color = PLAYER_COLOR if side == "player" else ENEMY_COLOR
		_text(font, Vector2(x, 110), "%s ARMY %d" % ["BLUE" if side == "player" else "RED", value], 13, color)
		draw_rect(Rect2(x + 98, 99, 150, 10), Color(0.05, 0.06, 0.07))
		draw_rect(Rect2(x + 98, 99, 150.0 * clampf(float(value) / ARMY_MORALE, 0.0, 1.0), 10), color)
		x += 276.0


func _draw_battle_log(font: Font) -> void:
	draw_rect(_battle_log_rect(), Color(0.10, 0.12, 0.13))
	draw_rect(_battle_log_rect(), PANEL_EDGE, false, 1.0)
	var end_index := maxi(0, battle_log.size() - battle_log_scroll)
	var start_index := maxi(0, end_index - BATTLE_LOG_VISIBLE_LINES)
	for line_index in range(start_index, end_index):
		var visible_index := line_index - start_index
		var entry: String = battle_log[line_index]
		var normalized_entry := entry.strip_edges()
		var color := Color(0.91, 0.84, 0.62) if normalized_entry.begins_with("ROUND ") else INK
		var line_y := 568 + visible_index * BATTLE_LOG_LINE_HEIGHT
		if normalized_entry.begins_with("DAMAGE_SUMMARY|"):
			var fields := normalized_entry.split("|", true, 2)
			color = PLAYER_COLOR if fields.size() > 1 and fields[1] == "player" else ENEMY_COLOR
			_text(font, Vector2(586, line_y), fields[2] if fields.size() > 2 else entry, 12, color)
		else:
			if "damage." in entry or "counter-damage" in entry:
				color = Color(1.0, 0.68, 0.34)
			_text(font, Vector2(586, line_y), entry, 12, color)

	var max_scroll := maxi(0, battle_log.size() - BATTLE_LOG_VISIBLE_LINES)
	if max_scroll > 0:
		var track := Rect2(BATTLE_LOG_RECT.end.x - 12, BATTLE_LOG_RECT.position.y + 4, 7, BATTLE_LOG_RECT.size.y - 8)
		draw_rect(track, Color(0.20, 0.23, 0.24))
		var thumb_height := maxf(18.0, track.size.y * float(BATTLE_LOG_VISIBLE_LINES) / float(battle_log.size()))
		var scroll_progress := float(battle_log_scroll) / float(max_scroll)
		var thumb_y := track.position.y + (track.size.y - thumb_height) * (1.0 - scroll_progress)
		draw_rect(Rect2(track.position.x, thumb_y, track.size.x, thumb_height), Color(0.56, 0.62, 0.63))


func _draw_battle_over(font: Font) -> void:
	draw_rect(_board_rect(), Color(0.04, 0.05, 0.06, 0.84))
	var panel_rect := Rect2(310, 410, 440, 260)
	draw_rect(panel_rect, PANEL)
	draw_rect(panel_rect, PANEL_EDGE, false, 2.0)
	_draw_centered_text(font, 530, 457, "BATTLE OVER", 17, MUTED)
	var victory_label := "BLUE VICTORY" if winner == "Player" else "RED VICTORY"
	var victory_color := PLAYER_COLOR if winner == "Player" else ENEMY_COLOR
	_draw_centered_text(font, 530, 499, victory_label, 25, victory_color)
	_draw_centered_text(font, 530, 537, result_reason, 15, INK)
	_draw_button(font, "restart", "NEW BATTLE", false)


func _draw_centered_text(font: Font, center_x: float, y: float, value: String, font_size: int, color: Color) -> void:
	var text_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_text(font, Vector2(center_x - text_width / 2.0, y), value, font_size, color)


func _draw_button(font: Font, button_name: String, label: String, active: bool, disabled: bool = false) -> void:
	var rect := _button_rect(button_name)
	var fill := Color(0.27, 0.39, 0.40) if active else Color(0.23, 0.27, 0.29)
	var outline := Color(0.44, 0.66, 0.63) if active else PANEL_EDGE
	if disabled:
		fill = Color(0.18, 0.20, 0.21)
		outline = Color(0.23, 0.25, 0.26)
	draw_rect(rect, fill)
	draw_rect(rect, outline, false, 1.0)
	var text_color := MUTED if disabled else INK
	var text_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_text(font, rect.position + Vector2((rect.size.x - text_width) / 2.0, 27), label, 14, text_color)


# Board-space drawing is scaled geometrically; text is re-placed unscaled so it stays legible.
func _begin_board_space() -> void:
	draw_set_transform(BOARD_ORIGIN * (1.0 - BOARD_SCALE), 0.0, Vector2(BOARD_SCALE, BOARD_SCALE))
	_board_space = true


func _end_board_space() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_board_space = false


func _text(font: Font, draw_position: Vector2, value: String, font_size: int, color: Color) -> void:
	if _board_space:
		var screen_position := BOARD_ORIGIN * (1.0 - BOARD_SCALE) + draw_position * BOARD_SCALE
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_string(font, screen_position, value, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(7, roundi(font_size * BOARD_SCALE * 1.8)), color)
		_begin_board_space()
		return
	draw_string(font, draw_position, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _order_description(order: BattleOrder, unit: Dictionary) -> String:
	if BattleRules.is_routing(unit):
		return "Routing - flees"
	match order.kind:
		BattleOrder.Kind.MOVE:
			return "%s to %s" % ["Flank march" if order.keep_facing else "Move", _cell_name(order.target)]
		BattleOrder.Kind.ATTACK:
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


func _command_points_text() -> String:
	return "%d/%d" % [player_orders.size(), _command_cap()]


func _objective_countdown_text() -> String:
	if game_over:
		if player_objective_rounds >= OBJECTIVE_ROUNDS_TO_WIN:
			return "Blue wins: held the objective for 5 rounds."
		if enemy_objective_rounds >= OBJECTIVE_ROUNDS_TO_WIN:
			return "Red wins: held the objective for 5 rounds."
		return "Battle finished."
	if player_objective_rounds > 0:
		var remaining := OBJECTIVE_ROUNDS_TO_WIN - player_objective_rounds
		return "Blue holds objective - %d round%s until victory." % [remaining, "" if remaining == 1 else "s"]
	if enemy_objective_rounds > 0:
		var remaining := OBJECTIVE_ROUNDS_TO_WIN - enemy_objective_rounds
		return "Red holds objective - %d round%s until victory." % [remaining, "" if remaining == 1 else "s"]
	return "Objective uncontrolled - hold it for 5 rounds to win."
