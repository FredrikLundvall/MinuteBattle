class_name BattleRenderer
extends RefCounted

# Draws the board, panels and overlays from BattleController state. It never mutates game state.
const BOARD_SIZE := GameConfig.BOARD_SIZE
const OBJECTIVE := GameConfig.OBJECTIVE
const OBJECTIVE_ROUNDS_TO_WIN := GameConfig.OBJECTIVE_ROUNDS_TO_WIN
const COMMAND_POINTS := GameConfig.COMMAND_POINTS
const ARMY_MORALE := GameConfig.ARMY_MORALE
const BOARD_ORIGIN := BattleLayout.BOARD_ORIGIN
const CELL_SIZE := BattleLayout.CELL_SIZE
const DRAW_CELL := BattleLayout.DRAW_CELL
const BOARD_SCALE := BattleLayout.BOARD_SCALE
const PANEL_OFFSET := BattleLayout.PANEL_OFFSET
const BATTLE_LOG_RECT := BattleLayout.BATTLE_LOG_RECT
const BATTLE_LOG_LINE_HEIGHT := BattleLayout.BATTLE_LOG_LINE_HEIGHT
const BATTLE_LOG_VISIBLE_LINES := BattleLayout.BATTLE_LOG_VISIBLE_LINES
const PLAYER_COLOR := Color(0.28, 0.68, 0.96)
const ENEMY_COLOR := Color(0.94, 0.39, 0.34)
const INK := Color(0.91, 0.91, 0.87)
const MUTED := Color(0.64, 0.67, 0.69)
const PANEL := Color(0.14, 0.16, 0.18)
const PANEL_EDGE := Color(0.28, 0.31, 0.33)

var _game: BattleController
var _board_space := false
# Per-cell flags are recomputed only when the hovered/selected unit, mode or board state changes.
var _hover_flags_signature := ""
var _hover_flags_cache: Dictionary = {}
var _mode_flags_signature := ""
var _mode_flags_cache: Dictionary = {}


func _init(game: BattleController) -> void:
	_game = game


func draw() -> void:
	var font := _game.get_theme_default_font()
	_game.draw_rect(Rect2(Vector2(0, 0), _game.size), Color(0.09, 0.10, 0.11))
	_text(font, Vector2(1074, 44), "MINUTE BATTLE", 26, INK)
	_text(font, Vector2(1076, 74), "Simultaneous orders | Round %d" % _game.round_number, 16, MUTED)
	_draw_board(font)
	_game.draw_set_transform(PANEL_OFFSET, 0.0, Vector2.ONE)
	_draw_panel(font)
	_game.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _game._menu_visible():
		_draw_unit_menu(font)
	if _game.show_rules:
		_draw_rules_overlay(font)
	if _game.game_over:
		_draw_battle_over(font)
	if _game.debug_input:
		var debug_mouse: Vector2 = _game.debug_mouse
		_game.draw_line(debug_mouse - Vector2(20, 0), debug_mouse + Vector2(20, 0), Color.YELLOW, 1.0)
		_game.draw_line(debug_mouse - Vector2(0, 20), debug_mouse + Vector2(0, 20), Color.YELLOW, 1.0)
		var info := "F3 debug | mouse %s | cell %s | control size %s pos %s | window %s | viewport %s" % [
			debug_mouse, _game._cell_from_position(debug_mouse), _game.size, _game.global_position,
			DisplayServer.window_get_size(), _game.get_viewport().get_visible_rect().size
		]
		_text(font, Vector2(20, 1070), info, 16, Color.YELLOW)


func _draw_unit_menu(font: Font) -> void:
	var rect: Rect2 = _game._menu_rect()
	_game.draw_rect(rect, PANEL)
	_game.draw_rect(rect, PANEL_EDGE, false, 2.0)
	for index in range(_game.menu_items.size()):
		var item: Dictionary = _game.menu_items[index]
		var item_rect: Rect2 = _game._menu_item_rect(index)
		var enabled: bool = item["enabled"]
		_game.draw_rect(item_rect, Color(0.23, 0.27, 0.29) if enabled else Color(0.15, 0.17, 0.18))
		_text(font, item_rect.position + Vector2(10, 20), str(item["label"]), 14, INK if enabled else Color(0.45, 0.48, 0.5))


func _draw_board(font: Font) -> void:
	var selected := _game._unit_by_id(_game.selected_unit_id)
	_begin_board_space()
	_refresh_hover_flag_cache()
	var hovered_unit := _game._unit_by_id(_game.hovered_unit_id)
	var labels: Array = []
	for y in range(BOARD_SIZE):
		for x in range(BOARD_SIZE):
			var cell := Vector2i(x, y)
			var rect := Rect2(BOARD_ORIGIN + Vector2(x, y) * DRAW_CELL, Vector2(DRAW_CELL, DRAW_CELL))
			var color := Color(0.21, 0.25, 0.25) if (x + y) % 2 == 0 else Color(0.17, 0.21, 0.21)
			if cell == OBJECTIVE:
				color = Color(0.49, 0.38, 0.18)
			if _game.deploying and GameConfig.in_deployment_zone("player", cell):
				color = color.lerp(PLAYER_COLOR, 0.22)
			elif _game.deploying and GameConfig.in_deployment_zone("enemy", cell):
				color = color.lerp(ENEMY_COLOR, 0.14)
			var mode_flags := _selected_mode_flags(selected, cell)
			if mode_flags["fire"]:
				color = color.lerp(Color(0.82, 0.16, 0.16), 0.48)
			if mode_flags["charge"]:
				color = Color(0.72, 0.38, 0.12, 0.85)
			if mode_flags["move"]:
				color = Color(0.24, 0.36, 0.31) if _game._cell_is_empty(cell) else Color(0.48, 0.28, 0.18)
			var hover_flags := _unit_action_cell_flags(hovered_unit, cell)
			if hover_flags["fire"]:
				color = color.lerp(Color(0.80, 0.20, 0.18), 0.34)
			if hover_flags["move"]:
				color = color.lerp(Color(0.18, 0.52, 0.82), 0.42)
			if hover_flags["charge"]:
				color = color.lerp(Color(1.0, 0.54, 0.12), 0.56)
			_game.draw_rect(rect, color)
			if not _game.game_over and not _game.visible_cells.has(cell):
				_game.draw_rect(rect, Color(0.02, 0.03, 0.05, 0.58))
			_game.draw_rect(rect, PANEL_EDGE, false, 1.0)
			if hover_flags["fire"]:
				_game.draw_rect(rect.grow(-2.0), Color(1.0, 0.40, 0.34, 0.95), false, 1.5)
				labels.append([rect.position + Vector2(4, 16), "F", 10, Color(1.0, 0.68, 0.62)])
			if hover_flags["move"]:
				_game.draw_rect(rect.grow(-5.0), Color(0.50, 0.78, 1.0, 0.95), false, 1.5)
				labels.append([rect.position + Vector2(22, 16), "H" if hover_flags["march"] else "M", 10, Color(0.68, 0.88, 1.0)])
			if hover_flags["charge"]:
				_game.draw_rect(rect.grow(-8.0), Color(1.0, 0.76, 0.34, 1.0), false, 2.0)
				labels.append([rect.position + Vector2(40, 16), "C", 10, Color(1.0, 0.84, 0.49)])
			if cell == OBJECTIVE:
				_game.draw_circle(rect.get_center(), 15.0, Color(0.85, 0.66, 0.27))
				_text(font, rect.get_center() + Vector2(-5, 6), "O", 16, Color(0.15, 0.15, 0.12))
			if x == 0:
				labels.append([Vector2(rect.position.x + 4, rect.position.y + 16), str(BOARD_SIZE - y), 11, MUTED])
			if y == BOARD_SIZE - 1:
				labels.append([Vector2(rect.position.x + 4, rect.position.y + DRAW_CELL - 4), BattleRules.column_name(x), 11, MUTED])

	# Labels are drawn after every cell so neighbouring cell fills cannot clip them.
	for label in labels:
		_text(font, label[0], label[1], label[2], label[3])

	_draw_terrain(font)
	for unit in _game.units:
		if _game._is_unit_hidden(unit) or unit["id"] == _game.drag_unit_id:
			continue
		var center: Vector2 = BOARD_ORIGIN + (Vector2(unit["pos"]) + Vector2(0.5, 0.5)) * DRAW_CELL
		var team_color: Color = PLAYER_COLOR if unit["team"] == "player" else ENEMY_COLOR
		var routing := BattleRules.is_routing(unit)
		if routing:
			team_color = team_color.lerp(Color(0.8, 0.8, 0.8), 0.6)
		_game.draw_circle(center, 22.0, team_color)
		_game.draw_arc(center, 25.0, 0.0, TAU, 36, Color(0.96, 0.95, 0.87), 2.0)
		if unit["id"] == _game.selected_unit_id:
			_game.draw_arc(center, 29.0, 0.0, TAU, 36, Color(1.0, 0.89, 0.38), 3.0)
		var initial := _kind_initial(unit)
		_text(font, center + Vector2(-6, 6), initial, 18, Color(0.08, 0.10, 0.12))
		_text(font, center + Vector2(-17, 38), "%d/%d%s%s" % [unit["hp"], UnitTypes.stat(unit, "hp"), " R%d" % BattleRules.reload_left(unit) if BattleRules.is_reloading(unit) else "", " N" if BattleRules.is_spiked(unit) else ""], 12, INK)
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
		if _game.action_mode == "attack" and unit["team"] == "enemy" and not selected.is_empty() and _game._can_attack_target(selected, unit):
			_game.draw_arc(center, 28.0, 0.0, TAU, 36, Color(1.0, 0.84, 0.42, 0.95), 3.0)

	_draw_order_markers(font)
	_end_board_space()
	if _game.deploying and not _game.drag_unit_id.is_empty():
		var dragged := _game._unit_by_id(_game.drag_unit_id)
		if not dragged.is_empty():
			_game.draw_circle(_game.drag_mouse, CELL_SIZE * 0.62, PLAYER_COLOR)
			_game.draw_arc(_game.drag_mouse, CELL_SIZE * 0.72, 0.0, TAU, 36, Color(0.96, 0.95, 0.87), 2.0)
			_text(font, _game.drag_mouse + Vector2(-6, 6), _kind_initial(dragged), 18, Color(0.08, 0.10, 0.12))
	_draw_unit_inspector(font)
	_game.draw_rect(_game._board_rect(), PANEL_EDGE, false, 2.0)


func _draw_morale_bar(origin: Vector2, unit: Dictionary) -> void:
	var fraction := clampf(float(BattleRules.morale_of(unit)) / GameConfig.MAX_MORALE, 0.0, 1.0)
	var color := Color(0.4, 0.8, 0.4) if fraction > 0.6 else (Color(0.9, 0.8, 0.3) if fraction > 0.3 else Color(0.9, 0.35, 0.3))
	_game.draw_rect(Rect2(origin, Vector2(40, 5)), Color(0.05, 0.06, 0.07))
	_game.draw_rect(Rect2(origin, Vector2(40.0 * fraction, 5)), color)


func _draw_terrain(font: Font) -> void:
	for cell in _game.terrain:
		var definition: Dictionary = Terrain.TYPES[_game.terrain[cell]]
		# Smoke on squares Blue cannot see would reveal where fire came from, so it stays hidden.
		if definition.get("hidden_in_fog", false) and not _game.game_over and not _game.visible_cells.has(cell):
			continue
		var cell_rect := Rect2(BOARD_ORIGIN + Vector2(cell) * DRAW_CELL, Vector2(DRAW_CELL, DRAW_CELL))
		var tile_rect := cell_rect.grow(-5.0)
		_game.draw_rect(tile_rect, definition["color"])
		_game.draw_rect(tile_rect, definition["edge"], false, 2.0)
		_text(font, cell_rect.position + Vector2(22, 36), str(definition["glyph"]), 14, Color(0.91, 0.91, 0.87))
		if Terrain.max_hp(_game.terrain[cell]) > 0:
			_text(font, cell_rect.position + Vector2(5, 52), "%d HP" % int(_game.wall_hp.get(cell, definition["hp"])), 11, INK)


func _cell_is_in_field_of_fire(unit: Dictionary, cell: Vector2i) -> bool:
	return (
		cell != unit["pos"]
		and BattleRules.in_attack_range(unit, unit["pos"], cell)
		and _game._is_in_field_of_fire(unit["pos"], cell, unit["facing"])
		and BattleRules.has_line_of_sight(unit["pos"], cell, _game.terrain)
	)


func _unit_has_defend_shield(unit: Dictionary) -> bool:
	if not _game._unit_can_defend(unit):
		return false
	if unit["team"] == "player":
		var order := BattleRules.get_order(_game.player_orders, unit["id"])
		return order.kind == BattleOrder.Kind.DEFEND
	if _game.orders_locked or _game.inspected_unit_id == unit["id"]:
		var order := BattleRules.get_order(_game.locked_enemy_orders, unit["id"])
		if unit["team"] == "player":
			order = BattleRules.get_order(_game.locked_player_orders, unit["id"])
		return order.kind == BattleOrder.Kind.DEFEND
	return _game.previous_enemy_defenders.has(unit["id"])


func _unit_has_attack_marker(unit: Dictionary) -> bool:
	if unit["team"] == "player":
		return _game.previous_enemy_attack_sources.has(unit["id"])
	return not _planned_attackers_for(unit["id"]).is_empty()


func _planned_attackers_for(target_id: String) -> Array[Dictionary]:
	var attackers: Array[Dictionary] = []
	for unit_id in _game.player_orders:
		var order := BattleRules.get_order(_game.player_orders, unit_id)
		if order.kind != BattleOrder.Kind.ATTACK or order.target_id != target_id:
			continue
		var attacker := _game._unit_by_id(unit_id)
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
	_game.draw_colored_polygon(outline, Color(0.08, 0.10, 0.12, 0.88))
	for index in range(outline.size()):
		_game.draw_line(outline[index], outline[(index + 1) % outline.size()], color, 1.5)


func _draw_facing_indicator(center: Vector2, facing: Vector2i) -> void:
	var direction := Vector2(facing)
	var tip := center + direction * 19.0
	var base := center + direction * 7.0
	var wing := direction.rotated(PI / 2.0) * 4.0
	_game.draw_line(base, tip, Color(0.04, 0.06, 0.07, 0.9), 4.0)
	_game.draw_line(base, tip, Color(1.0, 0.96, 0.78), 2.2)
	_game.draw_line(tip, tip - direction * 7.0 + wing, Color(0.04, 0.06, 0.07, 0.9), 4.0)
	_game.draw_line(tip, tip - direction * 7.0 - wing, Color(0.04, 0.06, 0.07, 0.9), 4.0)
	_game.draw_line(tip, tip - direction * 7.0 + wing, Color(1.0, 0.96, 0.78), 2.0)
	_game.draw_line(tip, tip - direction * 7.0 - wing, Color(1.0, 0.96, 0.78), 2.0)


func _draw_turning_arrow(center: Vector2, facing: Vector2i, order_type: String, color: Color) -> void:
	var sweep := PI / 2.0 if order_type == "rotate_cw" or order_type == "rotate_180" else -PI / 2.0
	if order_type == "rotate_180":
		sweep = PI
	var start_angle := Vector2(facing).angle()
	var end_angle := start_angle + sweep
	_game.draw_arc(center, 31.0, start_angle, end_angle, 24, color, 2.5, true)
	var start_point := center + Vector2(cos(start_angle), sin(start_angle)) * 31.0
	_game.draw_circle(start_point, 3.0, color)
	var tip := center + Vector2(cos(end_angle), sin(end_angle)) * 31.0
	var turn_direction := 1.0 if sweep > 0.0 else -1.0
	var tangent := Vector2(-sin(end_angle), cos(end_angle)) * turn_direction
	var wing := tangent.rotated(PI / 2.0) * 4.0
	_game.draw_line(tip, tip - tangent * 8.0 + wing, color, 2.5)
	_game.draw_line(tip, tip - tangent * 8.0 - wing, color, 2.5)


func _draw_attack_icon(center: Vector2, color: Color) -> void:
	_game.draw_circle(center, 8.0, Color(0.18, 0.08, 0.08, 0.82))
	_game.draw_line(center + Vector2(-4, 4), center + Vector2(4, -4), color, 2.0)
	_game.draw_line(center + Vector2(-4, -4), center + Vector2(4, 4), color, 2.0)
	_game.draw_line(center + Vector2(-6, 2), center + Vector2(-2, 6), color, 1.5)
	_game.draw_line(center + Vector2(2, 6), center + Vector2(6, 2), color, 1.5)


func _draw_order_markers(font: Font) -> void:
	_draw_attack_markers(font)
	_draw_move_markers(font)


func _draw_unit_inspector(font: Font) -> void:
	var inspected := _game._unit_by_id(_game.inspected_unit_id)
	if inspected.is_empty() or _game._is_unit_hidden(inspected):
		return

	var rect := _unit_inspector_rect()
	var side_name := "BLUE" if inspected["team"] == "player" else "RED"
	var side_color: Color = PLAYER_COLOR if inspected["team"] == "player" else ENEMY_COLOR
	_game.draw_rect(rect, Color(0.07, 0.09, 0.10, 0.96))
	_game.draw_rect(rect, side_color, false, 2.0)
	_text(font, rect.position + Vector2(10, 17), "%s %s - ACTION OPTIONS   Morale %d%s" % [
		side_name, inspected["kind"].to_upper(), BattleRules.morale_of(inspected),
		"  ROUTING" if BattleRules.is_routing(inspected) else "",
	], 12, side_color)

	var lines: PackedStringArray = _game._unit_action_preview(inspected)
	var line_y := rect.position.y + 31.0
	for line in lines:
		_text(font, Vector2(rect.position.x + 10, line_y), line, 10, INK)
		line_y += 12.0


func _unit_inspector_rect() -> Rect2:
	# Sits under the orders panel so the board can use the full screen height.
	return Rect2(PANEL_OFFSET + Vector2(564, 750), Vector2(586, 120))


func _refresh_hover_flag_cache() -> void:
	var state := "%d|%s|%s" % [_game.round_number, str(_game.units), str(_game.terrain)]
	var signature := "%s|%s" % [_game.hovered_unit_id, state]
	if signature != _hover_flags_signature:
		_hover_flags_signature = signature
		_hover_flags_cache.clear()
	var mode_signature := "%s|%s|%s" % [_game.selected_unit_id, _game.action_mode, state]
	if mode_signature != _mode_flags_signature:
		_mode_flags_signature = mode_signature
		_mode_flags_cache.clear()


func _selected_mode_flags(selected: Dictionary, cell: Vector2i) -> Dictionary:
	if selected.is_empty() or _game.action_mode == "":
		return {"fire": false, "charge": false, "move": false}
	if _mode_flags_cache.has(cell):
		return _mode_flags_cache[cell]
	var flags := {
		"fire": _game.action_mode == "attack" and _cell_is_in_field_of_fire(selected, cell),
		"charge": _game.action_mode == "charge" and _game._can_unit_charge_to(selected, cell),
		"move": _game.action_mode in ["move", "half_move"] and _game._can_unit_move_to(selected, cell, _game.units, _game.action_mode == "half_move"),
	}
	_mode_flags_cache[cell] = flags
	return flags


func _unit_action_cell_flags(unit: Dictionary, cell: Vector2i) -> Dictionary:
	if unit.is_empty():
		return {"move": false, "march": false, "fire": false, "charge": false}
	if _hover_flags_cache.has(cell):
		return _hover_flags_cache[cell]
	var flags := {
		"move": _game._can_unit_move_to(unit, cell, _game.units),
		"march": _game._can_unit_move_to(unit, cell, _game.units, true),
		"fire": _cell_is_in_field_of_fire(unit, cell),
		"charge": _game._can_unit_charge_to(unit, cell),
	}
	_hover_flags_cache[cell] = flags
	return flags


func _draw_attack_markers(font: Font) -> void:
	if _game.orders_locked:
		for attacker_id in _game.locked_enemy_orders:
			var order := BattleRules.get_order(_game.locked_enemy_orders, attacker_id)
			if order.kind != BattleOrder.Kind.ATTACK:
				continue
			var target := _attack_destination(order)
			var attacker := _game._unit_by_id(attacker_id)
			if not target.is_empty() and not attacker.is_empty() and not _game._is_unit_hidden(attacker):
				_draw_attack_link(font, attacker, target)
	else:
		if not _game.inspected_unit_id.is_empty():
			var inspected_unit := _game._unit_by_id(_game.inspected_unit_id)
			var inspected_order := BattleOrder.new()
			if not inspected_unit.is_empty() and inspected_unit["team"] == "enemy":
				inspected_order = BattleRules.get_order(_game.locked_enemy_orders, _game.inspected_unit_id)
			if inspected_order.kind == BattleOrder.Kind.ATTACK:
				var inspected_target := _attack_destination(inspected_order)
				var inspected_attacker := _game._unit_by_id(_game.inspected_unit_id)
				if not inspected_target.is_empty() and not inspected_attacker.is_empty():
					_draw_attack_link(font, inspected_attacker, inspected_target)

	for target_id in _game.player_orders:
		var order := BattleRules.get_order(_game.player_orders, target_id)
		if order.kind != BattleOrder.Kind.ATTACK:
			continue
		var target := _attack_destination(order)
		var attacker := _game._unit_by_id(target_id)
		if target.is_empty() or attacker.is_empty():
			continue

		_draw_attack_link(font, attacker, target)


# The attack's destination as a unit, or a bare {"pos"} for a shot at a square; empty when unknown.
func _attack_destination(order: BattleOrder) -> Dictionary:
	if order.is_ground_attack():
		return {"pos": order.target}
	return _game._unit_by_id(order.target_id)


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
		_game.draw_rect(rect, Color(1.0, 0.54, 0.12, 0.45))
		_game.draw_rect(rect.grow(-8.0), Color(1.0, 0.76, 0.34, 1.0), false, 2.0)
		_text(font, rect.position + Vector2(DRAW_CELL - 13, 38), "C", 10, Color(1.0, 0.84, 0.49))
	else:
		_game.draw_rect(rect, Color(0.80, 0.20, 0.18, 0.4))
		_game.draw_rect(rect.grow(-2.0), Color(1.0, 0.40, 0.34, 0.95), false, 1.5)
		_text(font, rect.position + Vector2(DRAW_CELL - 13, 13), "F", 10, Color(1.0, 0.68, 0.62))


func _draw_move_markers(font: Font) -> void:
	for unit in _game.units:
		var is_enemy: bool = unit["team"] == "enemy"
		if is_enemy and _game._is_unit_hidden(unit):
			continue
		if is_enemy and not _game.orders_locked and _game.inspected_unit_id != unit["id"]:
			continue
		var orders: Dictionary = _game.locked_enemy_orders if is_enemy else _game.player_orders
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
		var path := _game._order_path(unit, order)
		if is_charge:
			var preview := _charge_preview(unit, destination)
			for encounter in preview["encounters"]:
				var encounter_center: Vector2 = BOARD_ORIGIN + (
					Vector2(encounter["cell"]) + Vector2(0.5, 0.5)
				) * DRAW_CELL
				_game.draw_arc(encounter_center, 26.0, 0.0, TAU, 36, Color(1.0, 0.28, 0.22), 3.0)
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
			_game.draw_rect(path_rect, path_fill)
			_game.draw_rect(path_rect, path_edge, false, 2.0 if is_charge else 1.0)
			_game.draw_line(previous_center, cell_center, marker_color, 3.0 if is_charge else 2.0)
			if not is_charge:
				_game.draw_circle(cell_center, 3.0, Color(1.0, 0.83, 0.8) if is_enemy else Color(0.78, 0.9, 1.0))
			var step_color := Color(1.0, 0.93, 0.69) if is_charge else (
				Color(1.0, 0.9, 0.88) if is_enemy else Color(0.85, 0.94, 1.0)
			)
			_text(font, path_rect.position + Vector2(4, 14), str(index + 1), 11, step_color)
			previous_center = cell_center
		_game.draw_circle(target, 22.0, Color(marker_color, 0.35))
		_game.draw_arc(target, 26.0 if is_charge else 24.0, 0.0, TAU, 36, marker_color, 3.0 if is_charge else 1.5)
		var initial := _kind_initial(unit)
		var marker_text := "R!" if is_charge and is_enemy else ("!" if is_charge else ("R" if is_enemy else initial))
		_text(font, target + Vector2(-8, 6), marker_text, 16 if is_charge else 18, Color(1.0, 0.88, 0.56) if is_charge else Color(0.95, 0.98, 1.0, 0.9))


func _draw_charge_preview(font: Font) -> void:
	var charge_unit: Dictionary = {}
	var charge_order := BattleOrder.new()
	for unit_id in _game.player_orders:
		var order := BattleRules.get_order(_game.player_orders, unit_id)
		if order.kind == BattleOrder.Kind.CHARGE:
			charge_unit = _game._unit_by_id(unit_id)
			charge_order = order
			break
	_text(font, Vector2(588, 450), "CHARGE PREVIEW  |  approximate; simultaneous movement may change it", 13, MUTED)
	if charge_unit.is_empty():
		_text(font, Vector2(588, 466), "Assign a Charge order to preview its path, targets and stop point.", 12, INK)
		return
	var preview := _charge_preview(charge_unit, charge_order.target)
	var path: Array[Vector2i] = preview["path"]
	var path_names := PackedStringArray()
	path_names.append(_game._cell_name(charge_unit["pos"]))
	for cell in path:
		path_names.append(_game._cell_name(cell))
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
	_text(font, Vector2(588, 482), "Expected: %s Stop at %s." % [hit_summary, _game._cell_name(stop_cell)], 12, INK)
	var uncertainty := "Survivors stop; defeated flank/rear blockers are passed."
	if preview["defend_unknown"]:
		uncertainty = "Enemy Defend unknown; assumes none. " + uncertainty
	_text(font, Vector2(588, 498), uncertainty, 11, MUTED)


func _charge_preview(charger: Dictionary, destination: Vector2i) -> Dictionary:
	var path: Array[Vector2i] = _game._movement_path(charger["pos"], destination)
	var encounters: Array[Dictionary] = []
	var projected_damage: Dictionary = {}
	var stopping_cell: Vector2i = destination
	var defend_unknown := false
	for index in range(path.size()):
		var cell: Vector2i = path[index]
		var blocker := _game._unit_at_projected(cell, charger["id"], projected_damage)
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
			defender_order = BattleRules.get_order(_game.player_orders, blocker["id"])
		elif _game.orders_locked:
			defender_order = BattleRules.get_order(_game.locked_enemy_orders, blocker["id"])
		var defended: bool = defender_order.kind == BattleOrder.Kind.DEFEND and _game._unit_can_defend(blocker)
		if blocker["team"] == "enemy" and not _game.orders_locked and _game._unit_can_defend(blocker):
			defend_unknown = true
		var base_damage := 1 if defended else 2
		var damage := base_damage * multiplier
		if direction == "front" and defended:
			projected_damage[charger["id"]] = int(projected_damage.get(charger["id"], 0)) + damage
			stopping_cell = previous_cell
		else:
			projected_damage[blocker["id"]] = int(projected_damage.get(blocker["id"], 0)) + damage
			var defeated := _game._projected_hp(blocker, projected_damage) <= 0
			stopping_cell = cell if defeated else previous_cell
		encounters.append({
			"cell": cell,
			"team_name": "Red" if blocker["team"] == "enemy" else "Blue",
			"kind": blocker["kind"],
			"direction": direction,
			"multiplier": multiplier,
			"damage": damage,
		})
		if direction == "front" or _game._projected_hp(blocker, projected_damage) > 0:
			break
	return {
		"path": path,
		"encounters": encounters,
		"stopping_cell": stopping_cell,
		"defend_unknown": defend_unknown,
	}


func _draw_rules_overlay(font: Font) -> void:
	var rect := Rect2(86, 128, 1040, 600)
	_game.draw_rect(rect, Color(0.07, 0.09, 0.10, 0.97))
	_game.draw_rect(rect, Color(0.71, 0.76, 0.73), false, 2.0)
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
	_text(font, Vector2(126, 525), "Replan clears all blue orders. It does not rewind a resolved round.", 15, INK)
	_text(font, Vector2(126, 548), "Cannon reloads 3 rounds after firing, and its shots penetrate up to 3 units. Artillery leaves smoke (blocks sight 2 rounds). Cavalry hitting an adjacent cannon spikes it (N).", 15, INK)
	_text(font, Vector2(126, 562), "MORALE, FOG AND COMMAND", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 588), "Units lose 10 morale per HP lost (20 side / 40 rear charge hit), recover 10 when unhurt. At 0 they rout.", 15, INK)
	_text(font, Vector2(126, 611), "Routed units flee home for 2 rounds, ignore orders, die if hit, rally at 30; nearby friends lose 15 morale.", 15, INK)
	_text(font, Vector2(126, 634), "Army morale (30): HP lost, routs and defeats drain it; holding the objective drains the foe 2/round. 0 loses.", 15, INK)
	_text(font, Vector2(126, 657), "Fog: you only see enemies within 20 squares and clear sight. Command: only 2 units can get orders each round.", 15, INK)
	_text(font, Vector2(126, 696), "Click anywhere to close this panel.", 14, MUTED)


func _draw_panel(font: Font) -> void:
	_game.draw_rect(Rect2(564, 22, 586, 710), PANEL)
	_game.draw_rect(Rect2(564, 22, 586, 710), PANEL_EDGE, false, 2.0)
	_text(font, Vector2(588, 58), "ORDERS", 20, INK)
	_text(font, Vector2(588, 88), "Lock to reveal Red's plan; resolve both sides together.", 14, MUTED)
	_text(font, Vector2(800, 58), "COMMAND POINTS %s" % _command_points_text(), 16, Color(0.91, 0.84, 0.62))
	_draw_army_morale(font)
	_text(font, Vector2(588, 146), _game.status_text, 15, Color(0.91, 0.84, 0.62))

	_draw_button(font, "lock", "START BATTLE" if _game.deploying else ("RESOLVE ROUND" if _game.orders_locked else "LOCK PLANS"), _game.orders_locked or _game.deploying)
	_draw_button(font, "replan", "REPLAN", false, _game.deploying or _game.orders_locked or _game.player_orders.is_empty())
	_draw_button(font, "rules", "RULES", _game.show_rules)
	var selected := _game._unit_by_id(_game.selected_unit_id)
	if selected.is_empty():
		_text(font, Vector2(588, 286), "Select a blue unit on the board.", 15, MUTED)
	else:
		_text(font, Vector2(588, 286), "Selected: %s  |  HP %d/%d  |  Morale %d  |  Weight %d" % [selected["kind"], selected["hp"], UnitTypes.stat(selected, "hp"), BattleRules.morale_of(selected), selected["weight"]], 16, PLAYER_COLOR)
		var movement_summary := "Move %d/march %d" % [
			_game._movement_range(selected), floori(_game._movement_range(selected) / 2.0),
		]
		if BattleRules.can_charge(selected):
			movement_summary += " | Charge %d" % _game._charge_range(selected)
		_text(font, Vector2(588, 312), "%s | Range %d | Facing %s" % [
			movement_summary, _game._attack_range(selected), _game._facing_name(_planned_facing(selected)),
		], 14, MUTED)

	_text(font, Vector2(588, 350), "BLUE PLAN", 14, PLAYER_COLOR)
	_text(font, Vector2(858, 350), "RED PLAN", 14, ENEMY_COLOR)
	var order_y := 370
	for unit in _game.units:
		if unit["team"] != "player":
			continue
		var order := BattleRules.get_order(_game.player_orders, unit["id"])
		_text(font, Vector2(588, order_y), "%s: %s" % [
			_short_kind(unit),
			_game._order_description(order, unit),
		], 12, INK)
		order_y += 16
	order_y = 370
	if _game.orders_locked:
		for unit in _game.units:
			if unit["team"] != "enemy":
				continue
			var order := BattleRules.get_order(_game.locked_enemy_orders, unit["id"])
			_text(font, Vector2(858, order_y), "%s: %s" % [
				_short_kind(unit),
				"Out of sight" if _game._is_unit_hidden(unit) else _game._order_description(order, unit),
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
		var value := int(_game.army_morale[side])
		var color: Color = PLAYER_COLOR if side == "player" else ENEMY_COLOR
		_text(font, Vector2(x, 110), "%s ARMY %d" % ["BLUE" if side == "player" else "RED", value], 13, color)
		_game.draw_rect(Rect2(x + 98, 99, 150, 10), Color(0.05, 0.06, 0.07))
		_game.draw_rect(Rect2(x + 98, 99, 150.0 * clampf(float(value) / ARMY_MORALE, 0.0, 1.0), 10), color)
		x += 276.0


func _draw_battle_log(font: Font) -> void:
	var log_rect: Rect2 = _game._battle_log_rect()
	_game.draw_rect(log_rect, Color(0.10, 0.12, 0.13))
	_game.draw_rect(log_rect, PANEL_EDGE, false, 1.0)
	var battle_log: Array[String] = _game.battle_log
	var end_index := maxi(0, battle_log.size() - _game.battle_log_scroll)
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
		_game.draw_rect(track, Color(0.20, 0.23, 0.24))
		var thumb_height := maxf(18.0, track.size.y * float(BATTLE_LOG_VISIBLE_LINES) / float(battle_log.size()))
		var scroll_progress := float(_game.battle_log_scroll) / float(max_scroll)
		var thumb_y := track.position.y + (track.size.y - thumb_height) * (1.0 - scroll_progress)
		_game.draw_rect(Rect2(track.position.x, thumb_y, track.size.x, thumb_height), Color(0.56, 0.62, 0.63))


func _draw_battle_over(font: Font) -> void:
	_game.draw_rect(_game._board_rect(), Color(0.04, 0.05, 0.06, 0.84))
	var panel_rect := Rect2(310, 410, 440, 260)
	_game.draw_rect(panel_rect, PANEL)
	_game.draw_rect(panel_rect, PANEL_EDGE, false, 2.0)
	_draw_centered_text(font, 530, 457, "BATTLE OVER", 17, MUTED)
	var victory_label := "BLUE VICTORY" if _game.winner == "Player" else "RED VICTORY"
	var victory_color := PLAYER_COLOR if _game.winner == "Player" else ENEMY_COLOR
	_draw_centered_text(font, 530, 499, victory_label, 25, victory_color)
	_draw_centered_text(font, 530, 537, _game.result_reason, 15, INK)
	_draw_button(font, "restart", "NEW BATTLE", false)


func _draw_centered_text(font: Font, center_x: float, y: float, value: String, font_size: int, color: Color) -> void:
	var text_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_text(font, Vector2(center_x - text_width / 2.0, y), value, font_size, color)


func _draw_button(font: Font, button_name: String, label: String, active: bool, disabled: bool = false) -> void:
	var rect: Rect2 = _game._button_rect(button_name)
	var fill := Color(0.27, 0.39, 0.40) if active else Color(0.23, 0.27, 0.29)
	var outline := Color(0.44, 0.66, 0.63) if active else PANEL_EDGE
	if disabled:
		fill = Color(0.18, 0.20, 0.21)
		outline = Color(0.23, 0.25, 0.26)
	_game.draw_rect(rect, fill)
	_game.draw_rect(rect, outline, false, 1.0)
	var text_color := MUTED if disabled else INK
	var text_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_text(font, rect.position + Vector2((rect.size.x - text_width) / 2.0, 27), label, 14, text_color)


func _command_points_text() -> String:
	return "%d/%d" % [_game.player_orders.size(), _game._command_cap()]


func _objective_countdown_text() -> String:
	if _game.game_over:
		if _game.player_objective_rounds >= OBJECTIVE_ROUNDS_TO_WIN:
			return "Blue wins: held the objective for 5 rounds."
		if _game.enemy_objective_rounds >= OBJECTIVE_ROUNDS_TO_WIN:
			return "Red wins: held the objective for 5 rounds."
		return "Battle finished."
	if _game.player_objective_rounds > 0:
		var remaining := OBJECTIVE_ROUNDS_TO_WIN - _game.player_objective_rounds
		return "Blue holds objective - %d round%s until victory." % [remaining, "" if remaining == 1 else "s"]
	if _game.enemy_objective_rounds > 0:
		var remaining := OBJECTIVE_ROUNDS_TO_WIN - _game.enemy_objective_rounds
		return "Red holds objective - %d round%s until victory." % [remaining, "" if remaining == 1 else "s"]
	return "Objective uncontrolled - hold it for 5 rounds to win."


func _short_kind(unit: Dictionary) -> String:
	return str(UnitTypes.stat(unit, "short"))


func _kind_initial(unit: Dictionary) -> String:
	return str(UnitTypes.stat(unit, "glyph"))


func _planned_facing(unit: Dictionary) -> Vector2i:
	var order := _rotation_preview_order(unit)
	if order.kind == BattleOrder.Kind.ROTATE_180 and UnitTypes.has_action(unit, "rotate_180"):
		return -unit["facing"]
	if order.kind == BattleOrder.Kind.ROTATE_CW:
		return _game._rotate_facing_clockwise(unit["facing"])
	if order.kind == BattleOrder.Kind.ROTATE_CCW:
		return _game._rotate_facing_counterclockwise(unit["facing"])
	return unit["facing"]


func _rotation_preview_order(unit: Dictionary) -> BattleOrder:
	var order := BattleOrder.new()
	if unit["team"] == "player":
		order = BattleRules.get_order(_game.player_orders, unit["id"])
	elif _game.orders_locked or _game.inspected_unit_id == unit["id"]:
		order = BattleRules.get_order(_game.locked_enemy_orders, unit["id"])
	if order.kind in [
		BattleOrder.Kind.ROTATE_CW, BattleOrder.Kind.ROTATE_CCW, BattleOrder.Kind.ROTATE_180,
	]:
		return order
	return BattleOrder.new()


# Board-space drawing is scaled geometrically; text is re-placed unscaled so it stays legible.
func _begin_board_space() -> void:
	_game.draw_set_transform(BOARD_ORIGIN * (1.0 - BOARD_SCALE), 0.0, Vector2(BOARD_SCALE, BOARD_SCALE))
	_board_space = true


func _end_board_space() -> void:
	_game.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_board_space = false


func _text(font: Font, draw_position: Vector2, value: String, font_size: int, color: Color) -> void:
	if _board_space:
		var screen_position := BOARD_ORIGIN * (1.0 - BOARD_SCALE) + draw_position * BOARD_SCALE
		_game.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_game.draw_string(font, screen_position, value, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(7, roundi(font_size * BOARD_SCALE * 1.8)), color)
		_begin_board_space()
		return
	_game.draw_string(font, draw_position, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
