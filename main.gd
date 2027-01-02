class_name BattleController
extends Control

const BATTLE_RESOLUTION = preload("res://battle_resolution.gd")

# Board and balance knobs. Layout geometry lives in BattleLayout; colors and drawing live in BattleRenderer.
const OBJECTIVE_POS := GameConfig.OBJECTIVE_POS
const OBJECTIVE_ROUNDS_TO_WIN := GameConfig.OBJECTIVE_ROUNDS_TO_WIN
const COMMAND_POINTS := GameConfig.COMMAND_POINTS
const ARMY_MORALE := GameConfig.ARMY_MORALE
const BOARD_ORIGIN := BattleLayout.BOARD_ORIGIN
const PANEL_OFFSET := BattleLayout.PANEL_OFFSET
const MENU_WIDTH := BattleLayout.MENU_WIDTH
const MENU_ITEM_HEIGHT := BattleLayout.MENU_ITEM_HEIGHT
const MENU_RIGHT_LIMIT := BattleLayout.MENU_RIGHT_LIMIT
const BATTLE_LOG_VISIBLE_LINES := BattleLayout.BATTLE_LOG_VISIBLE_LINES
const BATTLE_LOG_RECT := BattleLayout.BATTLE_LOG_RECT
# Clicks within this distance of a unit's centre select it.
const CLICK_RADIUS := 7.0

var units: Array[Dictionary] = []
var terrain: Array = []
var player_orders: Dictionary = {}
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
# Wind velocity in metres per second, rolled at the start of each battle.
var wind := Vector2.ZERO
var visible_enemy_ids: Dictionary = {}
# Blue's cached fog overlay (see BattleVisibility.fog_texture), rebuilt in _refresh_visibility().
var fog_texture: ImageTexture = null
# Deployment phase before round 1: Blue drags units inside its zone; Red units stay hidden.
var deploying := false
var drag_unit_id := ""
var drag_mouse := Vector2.ZERO
var drag_press := Vector2.ZERO
# A press and release closer than this during deployment counts as a click (selects the unit) rather than a drag.
const DEPLOY_CLICK_DISTANCE := 6.0
var _renderer: BattleRenderer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_renderer = BattleRenderer.new(self)
	_start_battle()


func _draw() -> void:
	_renderer.draw()


func _start_battle() -> void:
	player_orders.clear()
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
	round_number = 1
	player_objective_rounds = 0
	enemy_objective_rounds = 0
	game_over = false
	orders_locked = false
	winner = ""
	result_reason = ""
	units = GameConfig.spawn_units()
	_generate_terrain()
	_roll_wind()
	EnemyAI.tactical_deployment(units, terrain, GameConfig.DEPLOYMENT_ZONES["enemy"], OBJECTIVE_POS)
	army_morale = {"player": ARMY_MORALE, "enemy": ARMY_MORALE}
	deploying = true
	drag_unit_id = ""
	status_text = "Deployment: drag your blue units within the blue zone, click one and choose Rotate to turn it, then Start Battle."
	_refresh_visibility()
	_prepare_enemy_plan()
	queue_redraw()


# Re-rolls the terrain during deployment only; units keep their deployed positions.
func _new_location() -> void:
	_generate_terrain()
	_roll_wind()
	_prepare_enemy_plan()
	status_text = "New location generated. Deploy your units, then Start Battle."
	_refresh_visibility()
	queue_redraw()


func _end_deployment() -> void:
	deploying = false
	drag_unit_id = ""
	status_text = "Select one of your units to give it an order."
	_refresh_visibility()
	# Red's plan must be made after Blue's final positions are known.
	_prepare_enemy_plan()
	queue_redraw()


func _drop_deployed_unit(unit_id: String, point: Vector2) -> void:
	var unit := _unit_by_id(unit_id)
	if unit.is_empty():
		return
	if not BattleGeometry.inside_board(point, GameConfig.UNIT_RADIUS) or not GameConfig.in_deployment_zone(unit["team"], point):
		status_text = "Units can only be deployed inside the blue zone."
	elif not BattleGeometry.position_clear(point, terrain):
		status_text = "That spot is blocked by terrain."
	elif BattleUnitState.occupied(units, point, unit["id"]):
		status_text = "That spot is occupied."
	else:
		unit["pos"] = point
		status_text = "%s deployed to %s." % [unit["kind"], BattleGeometry.point_name(point)]
	_refresh_visibility()


func _select_deployed_unit(unit_id: String) -> void:
	var unit := _unit_by_id(unit_id)
	if unit.is_empty():
		return
	selected_unit_id = unit_id
	action_mode = ""
	_open_unit_menu(unit)
	status_text = "%s selected. Choose Rotate, then click a spot to face it." % unit["kind"]


func _turn_deployed_unit_towards(unit_id: String, point: Vector2) -> void:
	var unit := _unit_by_id(unit_id)
	if unit.is_empty() or point.distance_to(unit["pos"]) < 1.0:
		status_text = "Click a spot away from the unit to face it."
		return
	unit["facing"] = BattleGeometry.facing_toward(unit["pos"], point)
	_refresh_visibility()
	status_text = "%s turned to %s." % [unit["kind"], BattleGeometry.facing_name(unit["facing"])]


func _refresh_visibility() -> void:
	visible_enemy_ids = BattleVisibility.visible_enemy_ids(units, "player", terrain)
	fog_texture = BattleVisibility.fog_texture(units, "player", terrain)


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


# Features are placed at random in GameConfig.TERRAIN_GENERATION order, kept clear of the objective,
# the starting units and each other.
func _roll_wind() -> void:
	var direction := Vector2.from_angle(random.randf() * TAU)
	var speed := lerpf(GameConfig.WIND_MIN_SPEED, GameConfig.WIND_MAX_SPEED, random.randf())
	wind = direction * speed


func _generate_terrain() -> void:
	terrain.clear()
	for spec in GameConfig.TERRAIN_GENERATION:
		var placed := 0
		var attempts := 0
		while placed < int(spec["count"]) and attempts < 500:
			attempts += 1
			var feature := _random_feature(spec)
			if _feature_fits(feature):
				terrain.append(feature)
				placed += 1


func _random_feature(spec: Dictionary) -> Dictionary:
	var margin := 20.0
	if spec["type"] == "wall":
		var length := random.randf_range(float(spec["min_length"]), float(spec["max_length"]))
		var centre := Vector2(
			random.randf_range(margin, GameConfig.BOARD_SIZE.x - margin),
			random.randf_range(margin, GameConfig.BOARD_SIZE.y - margin)
		)
		var direction := Vector2.from_angle(random.randf_range(0.0, PI))
		return Terrain.make_wall(centre - direction * length * 0.5, centre + direction * length * 0.5)
	var size_vector := Vector2(
		random.randf_range(float(spec["min_size"]), float(spec["max_size"])),
		random.randf_range(float(spec["min_size"]), float(spec["max_size"]))
	)
	var origin := Vector2(
		random.randf_range(margin, GameConfig.BOARD_SIZE.x - margin - size_vector.x),
		random.randf_range(margin, GameConfig.BOARD_SIZE.y - margin - size_vector.y)
	)
	return Terrain.make_area(spec["type"], Rect2(origin, size_vector))


func _feature_fits(feature: Dictionary) -> bool:
	var bounds := _feature_bounds(feature)
	if not GameConfig.BOARD_RECT.grow(-10.0).encloses(bounds):
		return false
	if bounds.grow(20.0).has_point(OBJECTIVE_POS):
		return false
	for unit in units:
		if bounds.grow(20.0).has_point(unit["pos"]):
			return false
	for other in terrain:
		if bounds.grow(10.0).intersects(_feature_bounds(other)):
			return false
	return true


func _feature_bounds(feature: Dictionary) -> Rect2:
	if feature["type"] == "wall":
		var a: Vector2 = feature["a"]
		var b: Vector2 = feature["b"]
		var low := Vector2(minf(a.x, b.x), minf(a.y, b.y))
		var high := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
		return Rect2(low, high - low).grow(GameConfig.WALL_THICKNESS * 0.5)
	return feature["rect"]


# F11 or Alt+Enter toggles fullscreen; the layout scales to fit (stretch mode in project.godot).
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
			var hovered_unit := _unit_at(_point_from_position(event.position))
			if not hovered_unit.is_empty():
				hovered_id = hovered_unit["id"]
		if hovered_unit_id != hovered_id:
			hovered_unit_id = hovered_id
			queue_redraw()
		return
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not drag_unit_id.is_empty():
		var released_id := drag_unit_id
		drag_unit_id = ""
		if event.position.distance_to(drag_press) < DEPLOY_CLICK_DISTANCE:
			_select_deployed_unit(released_id)
		else:
			var drop := _point_from_position(event.position) if _board_rect().has_point(event.position) else Vector2(-1000.0, -1000.0)
			_drop_deployed_unit(released_id, drop)
		queue_redraw()
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	if deploying and event.button_index == MOUSE_BUTTON_LEFT:
		var menu_index := _menu_item_at(event.position) if _menu_visible() else -1
		if menu_index >= 0:
			_activate_menu_item(menu_items[menu_index])
			queue_redraw()
			return
		if _board_rect().has_point(event.position):
			menu_unit_id = ""
			if action_mode == "rotate":
				_turn_deployed_unit_towards(selected_unit_id, _point_from_position(event.position))
				action_mode = ""
				queue_redraw()
				return
			var grabbed := _unit_at(_point_from_position(event.position))
			if not grabbed.is_empty() and grabbed["team"] == "player":
				drag_unit_id = grabbed["id"]
				drag_press = event.position
				drag_mouse = event.position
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
		var clicked_unit := _unit_at(_point_from_position(event.position)) if _board_rect().has_point(event.position) else {}
		if not clicked_unit.is_empty():
			inspected_unit_id = "" if inspected_unit_id == clicked_unit["id"] else clicked_unit["id"]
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
	if _board_rect().has_point(click) and not inspected_unit_id.is_empty():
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
	elif deploying and _button_rect("new_location").has_point(panel_click):
		_new_location()
	elif deploying and _button_rect("lock").has_point(panel_click):
		_end_deployment()
	elif _button_rect("lock").has_point(panel_click):
		_lock_and_resolve()
	elif _button_rect("replan").has_point(panel_click):
		_clear_plan()
	elif _button_rect("rules").has_point(panel_click):
		show_rules = not show_rules
	elif _board_rect().has_point(click):
		_handle_board_click(_point_from_position(click))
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
		if deploying and action_id != "rotate":
			continue
		var reason := blocked_reason
		if action_id == "hold" and not player_orders.has(unit["id"]):
			reason = "This unit has no order to hold."
		elif reason.is_empty():
			reason = UnitActions.unavailable_reason(action_id, unit, units, terrain, _can_attack_visible_target)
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
	var center := BattleLayout.to_screen(unit["pos"])
	var menu_size := Vector2(MENU_WIDTH, menu_items.size() * MENU_ITEM_HEIGHT + 8)
	var x := center.x + 14.0
	if x + menu_size.x > MENU_RIGHT_LIMIT:
		x = center.x - 14.0 - menu_size.x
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
	if item["id"] == "hold":
		_hold_selected_unit()
	elif UnitActions.ACTIONS[item["id"]]["targeting"] == "none":
		_assign_instant(item["id"])
	else:
		_choose_mode(item["id"])


# Removes the selected unit's order (if any), freeing its command point.
func _hold_selected_unit() -> void:
	if game_over or orders_locked or not player_orders.has(selected_unit_id):
		return
	player_orders.erase(selected_unit_id)
	action_mode = ""
	status_text = "Order removed. The command point is free for another unit."
	queue_redraw()


func _set_player_order(unit_id: String, order: BattleOrder) -> bool:
	if orders_locked or order.is_empty():
		return false
	var unit := _unit_by_id(unit_id)
	if not unit.is_empty() and BattleRules.is_routing(unit):
		status_text = "That unit is routing and cannot take orders."
		return false
	if not player_orders.has(unit_id) and player_orders.size() >= _command_cap():
		status_text = "No command points left. Change or clear an existing order."
		return false
	player_orders[unit_id] = order.duplicate_order()
	return true


func _clear_plan() -> void:
	if game_over or orders_locked or player_orders.is_empty():
		status_text = "There are no orders to clear."
		return
	player_orders.clear()
	selected_unit_id = ""
	action_mode = ""
	status_text = "Plan cleared. Choose orders again."
	queue_redraw()


func _handle_board_click(point: Vector2) -> void:
	if game_over or orders_locked or deploying:
		return
	var clicked := _unit_at(point, CLICK_RADIUS)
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
		elif not BattleGeometry.inside_board(point) or point.is_equal_approx(selected["pos"]):
			status_text = "Choose another spot on the board."
		elif not _can_unit_move_to(selected, point, units, keep_facing):
			var route := BattleRules.walk_path(selected["pos"], point, terrain)
			if route.is_empty():
				status_text = "Terrain blocks every route to that spot."
			elif BattleRules.path_length(selected["pos"], route, terrain) > BattleRules.movement_range_for(selected, keep_facing):
				status_text = "That spot is outside this unit's movement range (walking around obstacles counts)."
			else:
				status_text = "Choose an open spot; cavalry can target occupied spots."
		elif _set_player_order(selected_unit_id, BattleOrder.move_to(point, keep_facing)):
			status_text = "%s will %s to %s." % [selected["kind"], "flank-march" if keep_facing else "move", BattleGeometry.point_name(point)]
			action_mode = ""
	elif action_mode == "rotate":
		var turner := _unit_by_id(selected_unit_id)
		if turner.is_empty():
			action_mode = ""
		elif point.distance_to(turner["pos"]) < 1.0:
			status_text = "Click a spot away from the unit to face it."
		elif _set_player_order(selected_unit_id, BattleOrder.rotate_to(BattleGeometry.facing_toward(turner["pos"], point))):
			status_text = "%s will turn to face %s." % [turner["kind"], BattleGeometry.facing_name(BattleGeometry.facing_toward(turner["pos"], point))]
			action_mode = ""
	elif action_mode == "attack":
		var attacker := _unit_by_id(selected_unit_id)
		if clicked.is_empty() and not attacker.is_empty() and BattleRules.can_fire_at_point(attacker, point, units, terrain):
			if _set_player_order(selected_unit_id, BattleOrder.attack_point(point)):
				status_text = "%s will fire at %s." % [attacker["kind"], BattleGeometry.point_name(point)]
				action_mode = ""
		elif clicked.is_empty() or clicked["team"] != "enemy":
			status_text = "Choose an enemy unit, or open ground in range and arc to fire at."
		elif attacker.is_empty():
			status_text = "That enemy is outside this unit's attack range."
		elif not _can_attack_target(attacker, clicked):
			if not BattleRules.in_attack_range(attacker, attacker["pos"], clicked["pos"]):
				status_text = "That enemy is outside this unit's attack range."
			elif BattleRules.sight_blocked(attacker["pos"], clicked["pos"], terrain):
				status_text = "Terrain blocks the line of fire to that enemy."
			else:
				status_text = "That enemy is outside the 90 degree field of fire. Turn toward it."
		elif _set_player_order(selected_unit_id, BattleOrder.attack(clicked["id"])):
			status_text = "%s will attack %s." % [attacker["kind"], clicked["kind"]]
			action_mode = ""
	elif action_mode == "charge":
		var charger := _unit_by_id(selected_unit_id)
		if charger.is_empty() or not BattleRules.can_charge(charger):
			status_text = "Only cavalry can charge."
		elif not _can_unit_charge_to(charger, point):
			status_text = "Choose a charge destination within range and the 90 degree field of fire."
		elif _set_player_order(selected_unit_id, BattleOrder.charge_to(point)):
			status_text = "Cavalry will charge toward %s." % BattleGeometry.point_name(point)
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
		terrain, OBJECTIVE_POS, OBJECTIVE_ROUNDS_TO_WIN,
		player_objective_rounds, enemy_objective_rounds, army_morale, wind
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
	for line in BattleRoundLog.fogged_log_lines(str(result["log"]), round_start_snapshot, seen_before, seen_after, game_over):
		battle_log.append("  " + line)
	var memory := BattleRoundLog.remember_enemy_actions(locked_enemy_orders, round_start_snapshot, seen_before, seen_after, game_over)
	previous_enemy_defenders = memory["defenders"]
	previous_enemy_attack_sources = memory["attack_sources"]
	battle_log_scroll = 0
	player_orders.clear()
	locked_player_orders.clear()
	locked_enemy_orders.clear()
	round_start_snapshot.clear()
	orders_locked = false
	selected_unit_id = ""
	action_mode = ""
	if not game_over:
		round_number += 1
		status_text = "Round %d: you have %d command points for orders." % [round_number, COMMAND_POINTS]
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
		if _is_unit_hidden(unit):
			battle_log.append("  %s: out of sight" % BattleRules.unit_name(unit["id"], round_start))
			continue
		battle_log.append("  %s at %s: %s" % [
			BattleRules.unit_name(unit["id"], round_start),
			BattleGeometry.point_name(unit["pos"]),
			_order_description(order, unit),
		])


func _generate_enemy_orders(round_start: Array[Dictionary]) -> Dictionary:
	return EnemyAI.generate_orders(round_start, {
		"terrain": terrain, "objective": OBJECTIVE_POS,
		"command_points": COMMAND_POINTS, "rng": random,
	})


# Moves follow the shortest walkable route around terrain; charges run straight.
func _order_path(unit: Dictionary, order: BattleOrder) -> Array[Vector2]:
	if order.kind == BattleOrder.Kind.MOVE:
		return BattleRules.walk_path(unit["pos"], order.target, terrain)
	var straight: Array[Vector2] = [order.target]
	return straight


func _unit_at(point: Vector2, radius: float = GameConfig.UNIT_RADIUS) -> Dictionary:
	for unit in units:
		if unit["pos"].distance_to(point) <= radius and not _is_unit_hidden(unit):
			return unit
	return {}


func _unit_by_id(unit_id: String) -> Dictionary:
	return BattleRules.unit_by_id(units, unit_id)


func _end_game(victorious_team: String, reason: String) -> void:
	game_over = true
	winner = victorious_team
	result_reason = reason
	status_text = "%s wins - %s." % [winner, reason]


func _can_unit_charge_to(unit: Dictionary, destination: Vector2) -> bool:
	return BattleRules.can_charge_to(unit, destination, terrain)


func _can_attack_target(attacker: Dictionary, target: Dictionary) -> bool:
	return BattleRules.can_attack_target(attacker, target, terrain)


func _can_unit_move_to(unit: Dictionary, point: Vector2, occupancy_snapshot: Array, keep_facing: bool = false) -> bool:
	return BattleRules.can_move_to(unit, point, occupancy_snapshot, terrain, keep_facing)


# Where a charge would end against a target: the first blocker on the straight route, or the destination.
# Friendly blockers stop it; enemies stop it unless the impact destroys them from the flank or rear.
func _charge_preview(charger: Dictionary, destination: Vector2) -> Dictionary:
	var encounters: Array[Dictionary] = []
	var charger_pos: Vector2 = charger["pos"]
	var direction: Vector2 = (destination - charger_pos).normalized()
	var stop := destination
	var defend_unknown := false
	for entry in BattleRules.units_on_segment(units, charger_pos, destination, [charger["id"]], {}):
		var blocker: Dictionary = entry["unit"]
		var blocker_pos: Vector2 = blocker["pos"]
		var contact: Vector2 = blocker_pos - direction * 2.0 * GameConfig.UNIT_RADIUS
		if blocker["team"] == charger["team"]:
			stop = contact
			break
		var side := BattleGeometry.impact_side(-direction, blocker["facing"])
		var multiplier := BattleGeometry.impact_multiplier(side)
		var defender_order := BattleOrder.new()
		if blocker["team"] == "player":
			defender_order = BattleRules.get_order(player_orders, blocker["id"])
		elif orders_locked:
			defender_order = BattleRules.get_order(locked_enemy_orders, blocker["id"])
		elif BattleRules.can_defend(blocker):
			defend_unknown = true
		var defended := defender_order.kind == BattleOrder.Kind.DEFEND and BattleRules.can_defend(blocker)
		var base := int(UnitTypes.stat(charger, "charge_damage"))
		if defended:
			base = maxi(base - GameConfig.DEFEND_REDUCTION, 1)
		var damage := base * multiplier
		encounters.append({
			"unit": blocker,
			"team_name": "Red" if blocker["team"] == "enemy" else "Blue",
			"kind": blocker["kind"],
			"direction": side,
			"multiplier": multiplier,
			"damage": damage,
		})
		stop = contact
		if side == "front" or damage < int(blocker["hp"]):
			break
	return {
		"path": [destination],
		"encounters": encounters,
		"stopping_point": stop,
		"defend_unknown": defend_unknown,
	}


func _point_from_position(mouse_position: Vector2) -> Vector2:
	return BattleLayout.to_world(mouse_position)


func _board_rect() -> Rect2:
	return BattleLayout.board_rect()


func _button_rect(button_name: String) -> Rect2:
	# One row: lock/resolve, replan, rules. Unit orders live in the click-a-unit menu.
	match button_name:
		"lock":
			return Rect2(574, 174, 150, 42)
		"replan":
			return Rect2(732, 174, 90, 42)
		"rules":
			return Rect2(830, 174, 82, 42)
		"restart":
			return Rect2(410, 580, 240, 48)
		"new_location":
			return Rect2(574, 222, 180, 42)
	return Rect2()


func _battle_log_rect() -> Rect2:
	return BATTLE_LOG_RECT


func _unit_action_preview(unit: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var actions := BattleRules.enumerate_unit_actions(unit, units, terrain)
	var move_cells: Array[Vector2] = actions["move_cells"]
	var charge_cells: Array[Vector2] = actions["charge_cells"]
	var attack_targets: Array[String] = []
	for target in actions["attack_targets"]:
		attack_targets.append("%s %s" % [target["kind"], BattleGeometry.point_name(target["pos"])])

	lines.append("Move (%d): %s" % [move_cells.size(), _format_point_examples(move_cells)])
	lines.append("Attack: %s" % (
		", ".join(attack_targets) if not attack_targets.is_empty() else "no targets in range and firing arc"
	))
	if BattleRules.can_charge(unit):
		lines.append("Charge (%d): %s" % [charge_cells.size(), _format_point_examples(charge_cells)])
	lines.append("Turn: any angle (click a spot to face it)")
	lines.append("Defend: %s" % ("available" if actions["can_defend"] else "unavailable"))
	if BattleRules.needs_reload(unit):
		lines.append("Fire: %s" % ("SPIKED - cannot fire" if BattleRules.is_spiked(unit) else "RELOADING - %d round(s) left, cannot fire" % BattleRules.reload_left(unit) if BattleRules.is_reloading(unit) else "loaded; range %d-%d m, %d damage%s" % [
			BattleRules.min_attack_range(unit), BattleRules.attack_range(unit), BattleRules.attack_damage(unit),
			"; volleys at a front charge" if UnitTypes.stat(unit, "volley") else "",
		]))
	var planned_order := BattleOrder.new()
	if unit["team"] == "player":
		planned_order = BattleRules.get_order(locked_player_orders if orders_locked else player_orders, unit["id"])
		lines.append("Your order: %s" % _order_description(planned_order, unit))
	else:
		planned_order = BattleRules.get_order(locked_enemy_orders, unit["id"])
		lines.append("Locked Red order: %s" % _order_description(planned_order, unit))
	if planned_order.kind in [BattleOrder.Kind.MOVE, BattleOrder.Kind.CHARGE]:
		var route := _order_path(unit, planned_order)
		var path_names := PackedStringArray()
		path_names.append(BattleGeometry.point_name(unit["pos"]))
		for point in route:
			path_names.append(BattleGeometry.point_name(point))
		lines.append("Planned route: %s" % " -> ".join(path_names))
	return lines


func _format_point_examples(points: Array[Vector2]) -> String:
	if points.is_empty():
		return "no legal destinations"
	var examples := PackedStringArray()
	var limit := mini(points.size(), 3)
	for index in range(limit):
		examples.append(BattleGeometry.point_name(points[index]))
	if points.size() > limit:
		examples.append("+%d more" % (points.size() - limit))
	return ", ".join(examples)


func _order_description(order: BattleOrder, unit: Dictionary) -> String:
	if BattleRules.is_routing(unit):
		return "Routing - flees"
	match order.kind:
		BattleOrder.Kind.MOVE:
			return "%s to %s" % ["Flank march" if order.keep_facing else "Move", BattleGeometry.point_name(order.target)]
		BattleOrder.Kind.ATTACK:
			if order.is_ground_attack():
				return "Fire at %s" % BattleGeometry.point_name(order.target)
			var target := _unit_by_id(order.target_id)
			return "Attack %s at %s" % [
				target["kind"] if not target.is_empty() else "target",
				BattleGeometry.point_name(target["pos"]) if not target.is_empty() else "unknown",
			]
		BattleOrder.Kind.DEFEND:
			return "Defend"
		BattleOrder.Kind.OVERWATCH:
			return "Overwatch"
		BattleOrder.Kind.ROTATE:
			return "Rotate -> %s" % BattleGeometry.facing_name(order.facing)
		BattleOrder.Kind.CHARGE:
			return "Charge to %s" % BattleGeometry.point_name(order.target)
	return "Hold (no order)"
