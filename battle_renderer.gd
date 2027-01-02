class_name BattleRenderer
extends RefCounted

# Draws the board, panels and overlays from BattleController state. It never mutates game state.
const OBJECTIVE_ROUNDS_TO_WIN := GameConfig.OBJECTIVE_ROUNDS_TO_WIN
const ARMY_MORALE := GameConfig.ARMY_MORALE
const BOARD_ORIGIN := BattleLayout.BOARD_ORIGIN
const PANEL_OFFSET := BattleLayout.PANEL_OFFSET
const BATTLE_LOG_RECT := BattleLayout.BATTLE_LOG_RECT
const BATTLE_LOG_LINE_HEIGHT := BattleLayout.BATTLE_LOG_LINE_HEIGHT
const BATTLE_LOG_VISIBLE_LINES := BattleLayout.BATTLE_LOG_VISIBLE_LINES
const DISTANCE_MARKER_METRES := 10.0
const PLAYER_COLOR := Color(0.28, 0.68, 0.96)
const ENEMY_COLOR := Color(0.94, 0.39, 0.34)
const INK := Color(0.91, 0.91, 0.87)
const MUTED := Color(0.64, 0.67, 0.69)
const PANEL := Color(0.14, 0.16, 0.18)
const PANEL_EDGE := Color(0.28, 0.31, 0.33)
const CREAM := Color(0.96, 0.95, 0.87)
const DARK := Color(0.04, 0.06, 0.07, 0.9)

var _game: BattleController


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
		var info := "F3 debug | mouse %s | metres %s | window %s" % [
			debug_mouse, _game._point_from_position(debug_mouse), DisplayServer.window_get_size(),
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


# Wind arrow in the board corner, drawn over fog; it points where smoke drifts.
func _draw_wind(font: Font) -> void:
	var speed := _game.wind.length()
	var direction := _game.wind.normalized()
	var start := BOARD_ORIGIN + Vector2(40, 40)
	var length := 40.0
	var tip := start + direction * length
	var side := direction.orthogonal()
	var head := PackedVector2Array([tip, tip - direction * 10.0 + side * 6.0, tip - direction * 10.0 - side * 6.0])
	_game.draw_line(start, tip - direction * 8.0, Color(0.08, 0.10, 0.12), 4.0)
	_game.draw_line(start, tip - direction * 8.0, INK, 2.0)
	_game.draw_colored_polygon(head, INK)
	_text(font, BOARD_ORIGIN + Vector2(10, 82), "Wind %.1f m/s" % speed, 13, INK)


func _draw_board(font: Font) -> void:
	var selected := _game._unit_by_id(_game.selected_unit_id)
	var hovered := _game._unit_by_id(_game.hovered_unit_id)
	var board := BattleLayout.board_rect()
	_game.draw_rect(board, Color(0.19, 0.23, 0.23))
	if _game.deploying:
		_game.draw_rect(_zone_rect("player"), Color(PLAYER_COLOR, 0.18))
		_game.draw_rect(_zone_rect("enemy"), Color(ENEMY_COLOR, 0.12))
	for step in range(1, 6):
		var offset := BattleLayout.metres_to_px(50.0 * step)
		_game.draw_line(BOARD_ORIGIN + Vector2(offset, 0), BOARD_ORIGIN + Vector2(offset, BattleLayout.BOARD_PX), Color(0.25, 0.29, 0.29), 1.0)
		_game.draw_line(BOARD_ORIGIN + Vector2(0, offset), BOARD_ORIGIN + Vector2(BattleLayout.BOARD_PX, offset), Color(0.25, 0.29, 0.29), 1.0)

	var objective_center := BattleLayout.to_screen(GameConfig.OBJECTIVE_POS)
	var objective_radius := BattleLayout.metres_to_px(GameConfig.OBJECTIVE_RADIUS)
	_game.draw_circle(objective_center, objective_radius, Color(0.49, 0.38, 0.18, 0.9))
	_game.draw_arc(objective_center, objective_radius, 0.0, TAU, 48, Color(0.85, 0.66, 0.27), 2.0)
	_text(font, objective_center + Vector2(-5, 6), "O", 16, Color(0.15, 0.15, 0.12))

	_draw_reach(hovered, 0.5)
	_draw_reach(selected, 1.0)
	_draw_terrain(font)
	_draw_fog()
	_draw_wind(font)
	_draw_order_markers(font)

	for unit in _game.units:
		if _game._is_unit_hidden(unit) or unit["id"] == _game.drag_unit_id:
			continue
		_draw_unit(font, unit, selected)

	if _game.deploying and not _game.drag_unit_id.is_empty():
		var dragged := _game._unit_by_id(_game.drag_unit_id)
		if not dragged.is_empty():
			_game.draw_circle(_game.drag_mouse, BattleLayout.metres_to_px(GameConfig.UNIT_RADIUS) + 4.0, PLAYER_COLOR)
			_text(font, _game.drag_mouse + Vector2(-6, 6), _kind_initial(dragged), 18, Color(0.08, 0.10, 0.12))
	_draw_unit_inspector(font)
	_game.draw_rect(board, PANEL_EDGE, false, 2.0)


func _draw_fog() -> void:
	if _game.game_over or _game.fog_texture == null:
		return
	_game.draw_texture_rect(_game.fog_texture, BattleLayout.board_rect(), false)


func _zone_rect(team: String) -> Rect2:
	var zone: Rect2 = GameConfig.DEPLOYMENT_ZONES[team]
	return Rect2(BattleLayout.to_screen(zone.position), zone.size * BattleLayout.PX_PER_METRE)


# Reach circles and the firing sector of a unit, drawn with strength in 0-1.
func _draw_reach(unit: Dictionary, strength: float) -> void:
	if unit.is_empty() or _game._is_unit_hidden(unit):
		return
	var center := BattleLayout.to_screen(unit["pos"])
	var move := BattleRules.movement_range(unit)
	if move > 0.0:
		_game.draw_arc(center, BattleLayout.metres_to_px(move), 0.0, TAU, 72, Color(0.5, 0.8, 1.0, 0.6 * strength), 1.5)
		_game.draw_arc(center, BattleLayout.metres_to_px(move * 0.5), 0.0, TAU, 48, Color(0.6, 0.9, 1.0, 0.4 * strength), 1.0)
	if BattleRules.can_charge(unit):
		_game.draw_arc(center, BattleLayout.metres_to_px(BattleRules.charge_range(unit)), 0.0, TAU, 72, Color(1.0, 0.6, 0.2, 0.6 * strength), 1.5)
	var reach := minf(BattleRules.attack_range(unit), 200.0)
	_draw_sector(center, unit["facing"], BattleLayout.metres_to_px(reach), Color(0.9, 0.25, 0.2, 0.16 * strength))


func _draw_sector(center: Vector2, facing: float, radius: float, color: Color) -> void:
	var points := PackedVector2Array([center])
	for step in range(13):
		var angle := facing - GameConfig.FIRING_HALF_ARC + 2.0 * GameConfig.FIRING_HALF_ARC * step / 12.0
		points.append(center + Vector2.from_angle(angle) * radius)
	_game.draw_colored_polygon(points, color)
	_game.draw_polyline(points, Color(color, minf(color.a * 3.0, 1.0)), 1.0)


func _draw_unit(font: Font, unit: Dictionary, selected: Dictionary) -> void:
	var center := BattleLayout.to_screen(unit["pos"])
	var radius := maxf(BattleLayout.metres_to_px(GameConfig.UNIT_RADIUS), 10.0)
	var team_color: Color = PLAYER_COLOR if unit["team"] == "player" else ENEMY_COLOR
	var routing := BattleRules.is_routing(unit)
	if routing:
		team_color = team_color.lerp(Color(0.8, 0.8, 0.8), 0.6)
	_game.draw_circle(center, radius, team_color)
	_game.draw_arc(center, radius + 2.0, 0.0, TAU, 32, CREAM, 2.0)
	if unit["id"] == _game.selected_unit_id:
		_game.draw_arc(center, radius + 6.0, 0.0, TAU, 32, Color(1.0, 0.89, 0.38), 3.0)
	_text(font, center + Vector2(-6, 6), _kind_initial(unit), 14, Color(0.08, 0.10, 0.12))
	var label := "%d/%d%s%s" % [
		unit["hp"], UnitTypes.stat(unit, "hp"),
		" R%d" % BattleRules.reload_left(unit) if BattleRules.is_reloading(unit) else "",
		" N" if BattleRules.is_spiked(unit) else "",
	]
	_text(font, center + Vector2(-18, radius + 13), label, 11, INK)
	_draw_morale_bar(center + Vector2(-20, radius + 17), unit)
	if routing:
		_text(font, center + Vector2(-20, -radius - 6), "ROUT %d" % int(unit["routing"]), 11, Color(1.0, 0.86, 0.4))
	_draw_facing(center, radius, _planned_facing(unit), team_color)
	var rotation_order := _rotation_preview_order(unit)
	if not rotation_order.is_empty():
		_draw_turning_arrow(center, radius, unit["facing"], rotation_order.facing, team_color)
	if _unit_has_defend_shield(unit):
		_draw_shield_icon(center + Vector2(radius, -radius), CREAM)
	if _unit_has_attack_marker(unit):
		_draw_attack_icon(center + Vector2(-radius, -radius), Color(1.0, 0.66, 0.58, 0.85))
	if _unit_has_overwatch(unit):
		_draw_overwatch_icon(center + Vector2(radius, radius), Color(0.62, 0.82, 1.0, 0.95))
	if _game.action_mode == "attack" and unit["team"] == "enemy" and not selected.is_empty() and BattleRules.can_attack_target(selected, unit, _game.terrain):
		_game.draw_arc(center, radius + 10.0, 0.0, TAU, 32, Color(1.0, 0.84, 0.42, 0.95), 3.0)


func _draw_morale_bar(origin: Vector2, unit: Dictionary) -> void:
	var fraction := clampf(float(BattleRules.morale_of(unit)) / GameConfig.MAX_MORALE, 0.0, 1.0)
	var color := Color(0.4, 0.8, 0.4) if fraction > 0.6 else (Color(0.9, 0.8, 0.3) if fraction > 0.3 else Color(0.9, 0.35, 0.3))
	_game.draw_rect(Rect2(origin, Vector2(40, 5)), Color(0.05, 0.06, 0.07))
	_game.draw_rect(Rect2(origin, Vector2(40.0 * fraction, 5)), color)


func _draw_terrain(font: Font) -> void:
	for feature in _game.terrain:
		var definition: Dictionary = Terrain.TYPES[feature["type"]]
		match feature["type"]:
			"wall":
				var a := BattleLayout.to_screen(feature["a"])
				var b := BattleLayout.to_screen(feature["b"])
				var width := BattleLayout.metres_to_px(GameConfig.WALL_THICKNESS)
				_game.draw_line(a, b, definition["color"], width)
				_game.draw_line(a, b, definition["edge"], 2.0)
				for spot in feature["damage_spots"]:
					_game.draw_circle(BattleLayout.to_screen(spot["center"]), BattleLayout.metres_to_px(GameConfig.WALL_DAMAGE_RADIUS), Color(0.9, 0.45, 0.15, 0.35))
				_text(font, (a + b) * 0.5 + Vector2(-10, -12), "%d HP" % Terrain.wall_remaining_hp(feature), 11, INK)
			"forest", "water", "mud":
				var rect := Rect2(BattleLayout.to_screen(feature["rect"].position), feature["rect"].size * BattleLayout.PX_PER_METRE)
				_game.draw_rect(rect, definition["color"])
				_game.draw_rect(rect, definition["edge"], false, 2.0)
				_text(font, rect.position + Vector2(8, 18), str(definition["glyph"]) + " " + str(definition["label"]), 12, INK)
			"smoke":
				# Smoke that Blue cannot see would reveal where fire came from, so it stays hidden.
				var center := BattleLayout.to_screen(feature["center"])
				if not _game.game_over and not _smoke_visible(feature["center"]):
					continue
				var fade := 0.55 if int(feature["rounds_left"]) > 1 else 0.3
				_game.draw_circle(center, BattleLayout.metres_to_px(GameConfig.SMOKE_RADIUS), Color(definition["color"], fade))
				_game.draw_arc(center, BattleLayout.metres_to_px(GameConfig.SMOKE_RADIUS), 0.0, TAU, 32, definition["edge"], 1.0)


# Smoke blocks sight to its own centre, so Blue sees it if it can see just past the smoke's edge.
func _smoke_visible(center: Vector2) -> bool:
	for unit in _game.units:
		if unit["team"] != "player":
			continue
		var unit_pos: Vector2 = unit["pos"]
		var edge := center + (unit_pos - center).normalized() * (GameConfig.SMOKE_RADIUS + 1.0)
		if BattleVisibility.can_see(unit_pos, unit["facing"], edge, _game.terrain):
			return true
	return false


# Facing shown as an arrow from the token's edge.
func _draw_facing(center: Vector2, radius: float, facing: float, _team_color: Color) -> void:
	var direction := Vector2.from_angle(facing)
	var base := center + direction * radius * 0.6
	var tip := center + direction * (radius + 9.0)
	var back := tip - direction * 6.0
	var side := direction.orthogonal() * 4.0
	_game.draw_line(base, tip, DARK, 4.0)
	_game.draw_line(base, tip, CREAM, 2.2)
	_game.draw_line(tip, back + side, CREAM, 2.0)
	_game.draw_line(tip, back - side, CREAM, 2.0)


func _draw_turning_arrow(center: Vector2, radius: float, facing: float, target_facing: float, color: Color) -> void:
	var sweep := angle_difference(facing, target_facing)
	var arc_radius := radius + 8.0
	_game.draw_arc(center, arc_radius, facing, facing + sweep, 24, color, 2.5, true)
	var tip := center + Vector2.from_angle(facing + sweep) * arc_radius
	var tangent := Vector2.from_angle(facing + sweep + PI / 2.0 * signf(sweep))
	_game.draw_line(tip, tip - tangent * 7.0 + tangent.orthogonal() * 4.0, color, 2.5)
	_game.draw_line(tip, tip - tangent * 7.0 - tangent.orthogonal() * 4.0, color, 2.5)


func _draw_overwatch_icon(center: Vector2, color: Color) -> void:
	_game.draw_circle(center, 8.0, Color(0.06, 0.10, 0.16, 0.88))
	_game.draw_arc(center, 5.5, PI * 0.15, PI * 0.85, 12, color, 1.5)
	_game.draw_arc(center + Vector2(0, -0.5), 5.5, PI * 1.15, PI * 1.85, 12, color, 1.5)
	_game.draw_circle(center, 1.8, color)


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


func _draw_attack_icon(center: Vector2, color: Color) -> void:
	_game.draw_circle(center, 8.0, Color(0.18, 0.08, 0.08, 0.82))
	_game.draw_line(center + Vector2(-4, 4), center + Vector2(4, -4), color, 2.0)
	_game.draw_line(center + Vector2(-4, -4), center + Vector2(4, 4), color, 2.0)


func _unit_has_defend_shield(unit: Dictionary) -> bool:
	if not BattleRules.can_defend(unit):
		return false
	if unit["team"] == "player":
		return BattleRules.get_order(_game.player_orders, unit["id"]).kind == BattleOrder.Kind.DEFEND
	if _game.orders_locked or _game.inspected_unit_id == unit["id"]:
		return BattleRules.get_order(_game.locked_enemy_orders, unit["id"]).kind == BattleOrder.Kind.DEFEND
	return _game.previous_enemy_defenders.has(unit["id"])


func _unit_has_overwatch(unit: Dictionary) -> bool:
	if unit["team"] == "player":
		return BattleRules.get_order(_game.player_orders, unit["id"]).kind == BattleOrder.Kind.OVERWATCH
	if _game.orders_locked or _game.inspected_unit_id == unit["id"]:
		return BattleRules.get_order(_game.locked_enemy_orders, unit["id"]).kind == BattleOrder.Kind.OVERWATCH
	return false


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
	var line_y := rect.position.y + 31.0
	for line in _game._unit_action_preview(inspected):
		_text(font, Vector2(rect.position.x + 10, line_y), line, 10, INK)
		line_y += 12.0


func _unit_inspector_rect() -> Rect2:
	# Sits under the orders panel so the board can use the full screen height.
	return Rect2(PANEL_OFFSET + Vector2(564, 750), Vector2(586, 120))


# Attack lines from each locked, planned or inspected attacker to its target or aim point.
func _draw_attack_markers(font: Font) -> void:
	if _game.orders_locked:
		for attacker_id in _game.locked_enemy_orders:
			var order := BattleRules.get_order(_game.locked_enemy_orders, attacker_id)
			var attacker := _game._unit_by_id(attacker_id)
			if order.kind == BattleOrder.Kind.ATTACK and not attacker.is_empty() and not _game._is_unit_hidden(attacker):
				_draw_attack_link(font, attacker, _attack_point(order))
	elif not _game.inspected_unit_id.is_empty():
		var inspected_unit := _game._unit_by_id(_game.inspected_unit_id)
		if not inspected_unit.is_empty() and inspected_unit["team"] == "enemy":
			var inspected_order := BattleRules.get_order(_game.locked_enemy_orders, _game.inspected_unit_id)
			if inspected_order.kind == BattleOrder.Kind.ATTACK:
				_draw_attack_link(font, inspected_unit, _attack_point(inspected_order))

	for attacker_id in _game.player_orders:
		var order := BattleRules.get_order(_game.player_orders, attacker_id)
		var attacker := _game._unit_by_id(attacker_id)
		if order.kind == BattleOrder.Kind.ATTACK and not attacker.is_empty():
			_draw_attack_link(font, attacker, _attack_point(order))


func _attack_point(order: BattleOrder) -> Vector2:
	if order.is_ground_attack():
		return order.target
	var target := _game._unit_by_id(order.target_id)
	return target["pos"] if not target.is_empty() else Vector2.INF


func _draw_attack_link(font: Font, attacker: Dictionary, point: Vector2) -> void:
	if point == Vector2.INF:
		return
	var from := BattleLayout.to_screen(attacker["pos"])
	var to := BattleLayout.to_screen(point)
	_game.draw_line(from, to, Color(1.0, 0.40, 0.34, 0.85), 2.0)
	_game.draw_arc(to, 10.0, 0.0, TAU, 20, Color(1.0, 0.40, 0.34, 0.95), 1.5)
	var midpoint := (from + to) * 0.5
	_text(font, midpoint + Vector2(4, -4), "F", 11, Color(1.0, 0.68, 0.62))


# Blue and Red planned moves and charges, with a distance marker every 10 m along the route.
func _draw_move_markers(font: Font) -> void:
	for unit in _game.units:
		var is_enemy: bool = unit["team"] == "enemy"
		if is_enemy and _game._is_unit_hidden(unit):
			continue
		if is_enemy and not _game.orders_locked and _game.inspected_unit_id != unit["id"]:
			continue
		var orders: Dictionary = _game.locked_enemy_orders if is_enemy else _game.player_orders
		var order := BattleRules.get_order(orders, unit["id"])
		if order.kind not in [BattleOrder.Kind.MOVE, BattleOrder.Kind.CHARGE]:
			continue
		var is_charge: bool = order.kind == BattleOrder.Kind.CHARGE
		var marker_color := Color(1.0, 0.52, 0.14, 0.9) if is_charge else (
			Color(ENEMY_COLOR, 0.9) if is_enemy else Color(PLAYER_COLOR, 0.8)
		)
		var route := _game._order_path(unit, order)
		var previous: Vector2 = unit["pos"]
		var travelled := 0.0
		var next_marker := DISTANCE_MARKER_METRES
		for point in route:
			var segment := previous.distance_to(point)
			_game.draw_line(BattleLayout.to_screen(previous), BattleLayout.to_screen(point), marker_color, 3.0 if is_charge else 2.0)
			while segment > 0.0 and next_marker <= travelled + segment:
				var marker: Vector2 = previous.lerp(point, (next_marker - travelled) / segment)
				var screen := BattleLayout.to_screen(marker)
				_game.draw_circle(screen, 3.0, marker_color)
				_text(font, screen + Vector2(4, -4), "%d m" % roundi(next_marker), 10, INK)
				next_marker += DISTANCE_MARKER_METRES
			travelled += segment
			previous = point
		if is_charge and not route.is_empty():
			var end := BattleLayout.to_screen(route[route.size() - 1])
			var preview := _game._charge_preview(unit, order.target)
			for encounter in preview["encounters"]:
				_game.draw_arc(BattleLayout.to_screen(encounter["unit"]["pos"]), BattleLayout.metres_to_px(GameConfig.UNIT_RADIUS) + 5.0, 0.0, TAU, 24, Color(1.0, 0.28, 0.22), 3.0)
			_game.draw_arc(end, 10.0, 0.0, TAU, 24, marker_color, 2.0)
			_text(font, end + Vector2(-5, 5), "!" if not is_enemy else "R!", 14, Color(1.0, 0.88, 0.56))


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
	var preview := _game._charge_preview(charge_unit, charge_order.target)
	var encounters: Array = preview["encounters"]
	var hit_summary := "No blocker; reaches destination."
	if not encounters.is_empty():
		var first: Dictionary = encounters[0]
		hit_summary = "%s %s: %d dmg (%s%s)." % [
			first["team_name"], first["kind"], first["damage"],
			first["direction"], " x%d" % first["multiplier"] if first["multiplier"] > 1 else "",
		]
		if encounters.size() > 1:
			hit_summary += " Then %d more target(s)." % (encounters.size() - 1)
	_text(font, Vector2(588, 466), "Route: %s -> %s" % [
		BattleGeometry.point_name(charge_unit["pos"]), BattleGeometry.point_name(charge_order.target),
	], 12, INK)
	_text(font, Vector2(588, 482), "Expected: %s Stop at %s." % [hit_summary, BattleGeometry.point_name(preview["stopping_point"])], 12, INK)
	var uncertainty := "Survivors stop; defeated flank/rear blockers are passed."
	if preview["defend_unknown"]:
		uncertainty = "Enemy Defend unknown; assumes none. " + uncertainty
	_text(font, Vector2(588, 498), uncertainty, 11, MUTED)


func _draw_rules_overlay(font: Font) -> void:
	var rect := Rect2(86, 128, 1040, 600)
	_game.draw_rect(rect, Color(0.07, 0.09, 0.10, 0.97))
	_game.draw_rect(rect, Color(0.71, 0.76, 0.73), false, 2.0)
	_text(font, Vector2(126, 174), "QUICK RULES", 25, INK)
	_text(font, Vector2(126, 218), "SIMULTANEOUS ORDERS", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 244), "Scale: the battlefield is 300 x 300 m, 1 round = 15 s. Click a unit for its order menu. Lock Blue's plan, inspect Red's plan, then resolve.", 15, INK)
	_text(font, Vector2(126, 267), "Units are 9 m discs and cannot overlap. Walls and water block movement and charges; walls and forest block sight.", 15, INK)
	_text(font, Vector2(126, 303), "FACING AND FIRE", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 329), "The arrow is facing. Attacks need range and a 90-degree arc (45 either side). Moves face the direction walked;", 15, INK)
	_text(font, Vector2(126, 352), "a flank march covers half range and keeps facing. Rotate turns to any angle, in place (also in deployment: click a unit, choose Rotate, then click a spot).", 15, INK)
	_text(font, Vector2(126, 389), "CAVALRY", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 415), "Charge range is 3/4 of Move (60 m) and must stay in the forward firing arc. Impacts: front x1, side x2, rear x3.", 15, INK)
	_text(font, Vector2(126, 438), "Only flank or rear kills let cavalry carry on. Pikemen's front Defend (hedge) reflects charge damage.", 15, INK)
	_text(font, Vector2(126, 461), "MUSKETEERS (S) range 100 m, volley a front charge for 2. HEAVY CANNON (A) range 30-200 m, cannot move. LIGHT GUN (L) moves 20 m, range 20-110 m.", 15, INK)
	_text(font, Vector2(126, 484), "DAMAGE AND PLANNING", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 510), "Attacks deal 2; Pikemen Defend (hedge) reduces it by 1. Shots reaching a unit mid-move are cut down by how long it was exposed.", 15, INK)
	_text(font, Vector2(126, 533), "A shot hits the first unit on its line. Cannons penetrate up to 3 units and cannons reload 3 rounds after firing. Smoke blocks sight for 2 rounds.", 15, INK)
	_text(font, Vector2(126, 556), "MORALE, FOG AND COMMAND", 16, Color(0.91, 0.84, 0.62))
	_text(font, Vector2(126, 582), "Units lose 10 morale per HP lost (20 side / 40 rear charge hit), recover 10 when unhurt. At 0 they rout.", 15, INK)
	_text(font, Vector2(126, 605), "Routed units flee home for 2 rounds, ignore orders, die if hit, rally at 30; nearby friends lose 15 morale.", 15, INK)
	_text(font, Vector2(126, 628), "Army morale (30): HP lost, routs and defeats drain it; holding the objective drains the foe 2/round. 0 loses.", 15, INK)
	_text(font, Vector2(126, 651), "Fog: you see enemies within 190 m in a 180-degree cone ahead, with clear sight. Command: only 4 units can get orders each round.", 15, INK)
	_text(font, Vector2(126, 696), "Click anywhere to close this panel.", 14, MUTED)


func _draw_panel(font: Font) -> void:
	_game.draw_rect(Rect2(564, 22, 586, 710), PANEL)
	_game.draw_rect(Rect2(564, 22, 586, 710), PANEL_EDGE, false, 2.0)
	_text(font, Vector2(588, 58), "ORDERS", 20, INK)
	_text(font, Vector2(588, 88), "Lock to reveal Red's plan; resolve both sides together.", 14, MUTED)
	_text(font, Vector2(800, 58), "COMMAND POINTS %s" % _command_points_text(), 16, Color(0.91, 0.84, 0.62))
	_draw_army_morale(font)
	_text(font, Vector2(588, 146), _game.status_text, 15, Color(0.91, 0.84, 0.62))

	if _game.deploying:
		_draw_button(font, "new_location", "NEW LOCATION", false)
	_draw_button(font, "lock", "START BATTLE" if _game.deploying else ("RESOLVE ROUND" if _game.orders_locked else "LOCK PLANS"), _game.orders_locked or _game.deploying)
	_draw_button(font, "replan", "REPLAN", false, _game.deploying or _game.orders_locked or _game.player_orders.is_empty())
	_draw_button(font, "rules", "RULES", _game.show_rules)
	var selected := _game._unit_by_id(_game.selected_unit_id)
	if selected.is_empty():
		_text(font, Vector2(588, 286), "Select a blue unit on the board.", 15, MUTED)
	else:
		_text(font, Vector2(588, 286), "Selected: %s  |  HP %d/%d  |  Morale %d  |  Weight %d" % [
			selected["kind"], selected["hp"], UnitTypes.stat(selected, "hp"), BattleRules.morale_of(selected), selected["weight"],
		], 16, PLAYER_COLOR)
		var movement_summary := "Move %.0f m / march %.0f m" % [BattleRules.movement_range(selected), BattleRules.movement_range(selected) * 0.5]
		if BattleRules.can_charge(selected):
			movement_summary += " | Charge %.0f m" % BattleRules.charge_range(selected)
		_text(font, Vector2(588, 312), "%s | Range %.0f m | Facing %s" % [
			movement_summary, BattleRules.attack_range(selected), BattleGeometry.facing_name(_planned_facing(selected)),
		], 14, MUTED)

	_text(font, Vector2(588, 350), "BLUE PLAN", 14, PLAYER_COLOR)
	_text(font, Vector2(858, 350), "RED PLAN", 14, ENEMY_COLOR)
	var order_y := 370
	for unit in _game.units:
		if unit["team"] != "player":
			continue
		var order := BattleRules.get_order(_game.player_orders, unit["id"])
		_text(font, Vector2(588, order_y), "%s: %s" % [_short_kind(unit), _game._order_description(order, unit)], 12, INK)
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
	_text(font, Vector2(588, 704), "F = attack line  |  M = move range  |  H = march range  |  C = charge route  |  dots = 10 m", 13, MUTED)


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
			if "damage" in entry or "counter" in entry:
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
	_game.draw_rect(BattleLayout.board_rect(), Color(0.04, 0.05, 0.06, 0.84))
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
			return "Blue wins: held the objective for %d rounds." % OBJECTIVE_ROUNDS_TO_WIN
		if _game.enemy_objective_rounds >= OBJECTIVE_ROUNDS_TO_WIN:
			return "Red wins: held the objective for %d rounds." % OBJECTIVE_ROUNDS_TO_WIN
		return "Battle finished."
	if _game.player_objective_rounds > 0:
		var remaining := OBJECTIVE_ROUNDS_TO_WIN - _game.player_objective_rounds
		return "Blue holds objective - %d round%s until victory." % [remaining, "" if remaining == 1 else "s"]
	if _game.enemy_objective_rounds > 0:
		var remaining := OBJECTIVE_ROUNDS_TO_WIN - _game.enemy_objective_rounds
		return "Red holds objective - %d round%s until victory." % [remaining, "" if remaining == 1 else "s"]
	return "Objective uncontrolled - hold it for %d rounds to win." % OBJECTIVE_ROUNDS_TO_WIN


func _short_kind(unit: Dictionary) -> String:
	return str(UnitTypes.stat(unit, "short"))


func _kind_initial(unit: Dictionary) -> String:
	return str(UnitTypes.stat(unit, "glyph"))


func _planned_facing(unit: Dictionary) -> float:
	var order := _rotation_preview_order(unit)
	if order.is_empty():
		return unit["facing"]
	return order.facing


func _rotation_preview_order(unit: Dictionary) -> BattleOrder:
	var order := BattleOrder.new()
	if unit["team"] == "player":
		order = BattleRules.get_order(_game.player_orders, unit["id"])
	elif _game.orders_locked or _game.inspected_unit_id == unit["id"]:
		order = BattleRules.get_order(_game.locked_enemy_orders, unit["id"])
	if order.kind == BattleOrder.Kind.ROTATE:
		return order
	return BattleOrder.new()


func _text(font: Font, draw_position: Vector2, value: String, font_size: int, color: Color) -> void:
	_game.draw_string(font, draw_position, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
