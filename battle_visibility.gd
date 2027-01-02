class_name BattleVisibility
extends RefCounted

const FOG_COLOR := Color(0.02, 0.03, 0.04, 0.7)


# A viewer sees a point within VISION_RANGE and inside its VISION_HALF_ARC cone around its facing,
# unless sight-blocking terrain hides it.
static func can_see(viewer: Vector2, facing: float, point: Vector2, terrain: Array) -> bool:
	if viewer.distance_to(point) > GameConfig.VISION_RANGE:
		return false
	if viewer.distance_squared_to(point) > 0.0001:
		var bearing := (point - viewer).angle()
		if absf(angle_difference(facing, bearing)) > GameConfig.VISION_HALF_ARC + 0.0001:
			return false
	return not BattleGeometry.sight_blocked(viewer, point, terrain)


static func team_sees_point(units: Array, team: String, point: Vector2, terrain: Array) -> bool:
	for unit in units:
		if unit["team"] == team and can_see(unit["pos"], unit["facing"], point, terrain):
			return true
	return false


# Row-major grid of FOG_CELL_SIZE cells: 1 where the team sees the cell centre, 0 otherwise.
static func visible_cells(units: Array, team: String, terrain: Array) -> PackedByteArray:
	var columns := fog_columns()
	var viewers: Array = []
	for unit in units:
		if unit["team"] == team:
			viewers.append(unit)
	var cells := PackedByteArray()
	cells.resize(columns * columns)
	for row in range(columns):
		for column in range(columns):
			var centre := Vector2((column + 0.5) * GameConfig.FOG_CELL_SIZE, (row + 0.5) * GameConfig.FOG_CELL_SIZE)
			for viewer in viewers:
				if can_see(viewer["pos"], viewer["facing"], centre, terrain):
					cells[row * columns + column] = 1
					break
	return cells


static func fog_columns() -> int:
	return int(ceil(GameConfig.BOARD_SIZE.x / GameConfig.FOG_CELL_SIZE))


# Fog overlay texture: one pixel per visibility cell, dark where the team cannot see.
# The renderer stretches it over the board with linear filtering for soft edges.
static func fog_texture(units: Array, team: String, terrain: Array) -> ImageTexture:
	var columns := fog_columns()
	var cells := visible_cells(units, team, terrain)
	var hidden := PackedFloat32Array()
	hidden.resize(columns * columns)
	for index in range(columns * columns):
		hidden[index] = 1.0 - float(cells[index])
	var image := Image.create_empty(columns, columns, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	for row in range(columns):
		for column in range(columns):
			var strength := _box_blur_at(hidden, columns, column, row)
			if strength > 0.0:
				image.set_pixel(column, row, Color(FOG_COLOR, FOG_COLOR.a * strength))
	return ImageTexture.create_from_image(image)


# Average of the 3x3 neighbourhood, clamped at the board edges.
static func _box_blur_at(values: PackedFloat32Array, columns: int, column: int, row: int) -> float:
	var total := 0.0
	var count := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var x := column + dx
			var y := row + dy
			if x >= 0 and x < columns and y >= 0 and y < columns:
				total += values[y * columns + x]
				count += 1
	return total / float(count)


# IDs of the opposing units the given team can currently see.
static func visible_enemy_ids(units: Array, team: String, terrain: Array) -> Dictionary:
	var ids: Dictionary = {}
	for unit in units:
		if unit["team"] != team and team_sees_point(units, team, unit["pos"], terrain):
			ids[unit["id"]] = true
	return ids
