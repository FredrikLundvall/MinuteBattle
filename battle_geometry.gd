class_name BattleGeometry
extends RefCounted

# Continuous battlefield geometry in metres: shapes, sight, firing arcs, impact sides and routes.
# Pure functions with no scene dependencies, so the headless tests exercise them directly.


static func inside_board(point: Vector2, margin: float = 0.0) -> bool:
	return GameConfig.BOARD_RECT.grow(-margin).has_point(point)


static func point_name(point: Vector2) -> String:
	return "(%d, %d) m" % [roundi(point.x), roundi(point.y)]


static func facing_name(facing: float) -> String:
	var names := ["East", "South-East", "South", "South-West", "West", "North-West", "North", "North-East"]
	return names[posmod(roundi(wrapf(facing, 0.0, TAU) / (PI / 4.0)), 8)]


static func facing_toward(origin: Vector2, point: Vector2) -> float:
	return (point - origin).angle()


static func in_field_of_fire(origin: Vector2, facing: float, target: Vector2) -> bool:
	var offset := target - origin
	if offset.length_squared() < 0.000001:
		return false
	return absf(angle_difference(facing, offset.angle())) <= GameConfig.FIRING_HALF_ARC + 0.0001


# Which side of a target a charger hits. approach is the charger's position relative to the target.
static func impact_side(approach: Vector2, target_facing: float) -> String:
	var offset := absf(angle_difference(target_facing, approach.angle()))
	if offset <= PI / 4.0 + 0.0001:
		return "front"
	return "rear" if offset > 3.0 * PI / 4.0 else "side"


static func impact_multiplier(side: String) -> int:
	match side:
		"front":
			return 1
		"side":
			return 2
	return 3


static func segment_point_distance(a: Vector2, b: Vector2, point: Vector2) -> float:
	var direction := b - a
	var length_squared := direction.length_squared()
	var t := 0.0 if length_squared == 0.0 else clampf((point - a).dot(direction) / length_squared, 0.0, 1.0)
	return (a + direction * t).distance_to(point)


static func segments_cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var first := (b - a).cross(c - a) * (b - a).cross(d - a)
	var second := (d - c).cross(a - c) * (d - c).cross(b - c)
	return first < 0.0 and second < 0.0


static func segment_segment_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if segments_cross(a, b, c, d):
		return 0.0
	return minf(
		minf(segment_point_distance(a, b, c), segment_point_distance(a, b, d)),
		minf(segment_point_distance(c, d, a), segment_point_distance(c, d, b))
	)


static func segment_hits_rect(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	if rect.has_point(a) or rect.has_point(b):
		return true
	var corners: Array[Vector2] = [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	for index in range(4):
		if segments_cross(a, b, corners[index], corners[(index + 1) % 4]):
			return true
	return false


# Distance from a point to the nearest edge of a rectangle (to the rectangle itself when outside).
static func rect_edge_distance(point: Vector2, rect: Rect2) -> float:
	if rect.has_point(point):
		return minf(
			minf(point.x - rect.position.x, rect.end.x - point.x),
			minf(point.y - rect.position.y, rect.end.y - point.y)
		)
	var dx := maxf(maxf(rect.position.x - point.x, 0.0), point.x - rect.end.x)
	var dy := maxf(maxf(rect.position.y - point.y, 0.0), point.y - rect.end.y)
	return Vector2(dx, dy).length()


# Parameter t in [0, 1] where segment a-b first enters a circle, or -1 when it never does.
static func segment_circle_entry(a: Vector2, b: Vector2, center: Vector2, radius: float) -> float:
	var offset := a - center
	if offset.length() <= radius:
		return 0.0
	var direction := b - a
	var quadratic_a := direction.dot(direction)
	if quadratic_a == 0.0:
		return -1.0
	var quadratic_b := 2.0 * offset.dot(direction)
	var quadratic_c := offset.dot(offset) - radius * radius
	var discriminant := quadratic_b * quadratic_b - 4.0 * quadratic_a * quadratic_c
	if discriminant < 0.0:
		return -1.0
	var t := (-quadratic_b - sqrt(discriminant)) / (2.0 * quadratic_a)
	return t if t >= 0.0 and t <= 1.0 else -1.0


# True when terrain blocks the sight line from origin to target. ignore is a feature index to skip
# (the wall a ground shot is aimed at).
static func sight_blocked(origin: Vector2, target: Vector2, terrain: Array, ignore: int = -1) -> bool:
	for index in range(terrain.size()):
		if index == ignore:
			continue
		var feature: Dictionary = terrain[index]
		match feature["type"]:
			"wall":
				if segment_segment_distance(origin, target, feature["a"], feature["b"]) <= GameConfig.WALL_THICKNESS * 0.5:
					return true
			"forest":
				var rect: Rect2 = feature["rect"]
				if (
					segment_hits_rect(origin, target, rect)
					and rect_edge_distance(origin, rect) > GameConfig.FOREST_EDGE_SIGHT
					and rect_edge_distance(target, rect) > GameConfig.FOREST_EDGE_SIGHT
				):
					return true
			"smoke":
				if segment_point_distance(origin, target, feature["center"]) <= GameConfig.SMOKE_RADIUS:
					return true
	return false


# Index of the wall, forest, water or smoke feature covering a point, or -1.
static func feature_at(point: Vector2, terrain: Array) -> int:
	for index in range(terrain.size()):
		var feature: Dictionary = terrain[index]
		match feature["type"]:
			"wall":
				if segment_point_distance(feature["a"], feature["b"], point) <= GameConfig.WALL_THICKNESS * 0.5:
					return index
			"forest", "water", "mud":
				if feature["rect"].has_point(point):
					return index
			"smoke":
				if point.distance_to(feature["center"]) <= GameConfig.SMOKE_RADIUS:
					return index
	return -1


# A unit centred here stays clear of every wall and water body.
static func position_clear(point: Vector2, terrain: Array) -> bool:
	if not inside_board(point, GameConfig.UNIT_TERRAIN_RADIUS):
		return false
	var clearance := GameConfig.UNIT_TERRAIN_RADIUS + GameConfig.WALL_THICKNESS * 0.5
	for feature in terrain:
		match feature["type"]:
			"wall":
				if segment_point_distance(feature["a"], feature["b"], point) < clearance:
					return false
			"water":
				if feature["rect"].grow(GameConfig.UNIT_TERRAIN_RADIUS).has_point(point):
					return false
	return true


# A straight move or charge from origin to destination that a unit's footprint can sweep without hitting terrain.
static func path_clear(origin: Vector2, destination: Vector2, terrain: Array) -> bool:
	if not inside_board(destination, GameConfig.UNIT_TERRAIN_RADIUS):
		return false
	var clearance := GameConfig.UNIT_TERRAIN_RADIUS + GameConfig.WALL_THICKNESS * 0.5
	for feature in terrain:
		match feature["type"]:
			"wall":
				if segment_segment_distance(origin, destination, feature["a"], feature["b"]) < clearance:
					return false
			"water":
				if segment_hits_rect(origin, destination, feature["rect"].grow(GameConfig.UNIT_TERRAIN_RADIUS)):
					return false
	return true


# Shortest route from origin to destination around terrain, as the points to walk through (origin excluded,
# destination included). Empty when the destination is blocked or unreachable. Uses a visibility graph whose
# nodes sit just outside each obstacle's footprint.
static func walk_path(origin: Vector2, destination: Vector2, terrain: Array) -> Array[Vector2]:
	var route: Array[Vector2] = []
	if origin.is_equal_approx(destination) or not position_clear(destination, terrain):
		return route
	if path_clear(origin, destination, terrain):
		route.append(destination)
		return route
	var nodes: Array[Vector2] = [origin, destination]
	for feature in terrain:
		for corner in _avoidance_points(feature):
			if position_clear(corner, terrain):
				nodes.append(corner)
	var count := nodes.size()
	var cost: Array[float] = []
	var previous: Array[int] = []
	var done: Array[bool] = []
	for index in range(count):
		cost.append(INF)
		previous.append(-1)
		done.append(false)
	cost[0] = 0.0
	while true:
		var current := -1
		for index in range(count):
			if not done[index] and cost[index] < INF and (current == -1 or cost[index] < cost[current]):
				current = index
		if current == -1 or current == 1:
			break
		done[current] = true
		for other in range(count):
			if done[other]:
				continue
			var next_cost: float = cost[current] + nodes[current].distance_to(nodes[other])
			if next_cost < cost[other] and path_clear(nodes[current], nodes[other], terrain):
				cost[other] = next_cost
				previous[other] = current
	if cost[1] == INF:
		return route
	var index := 1
	while index != 0:
		route.push_front(nodes[index])
		index = previous[index]
	return route


static func movement_factor_at(point: Vector2, terrain: Array) -> float:
	for feature in terrain:
		if feature["type"] == "mud" and feature["rect"].has_point(point):
			return GameConfig.MUD_SPEED_FACTOR
	return 1.0


# Movement cost of a route in metres: distance walked, with each stretch in mud counting extra
# (divided by the mud speed factor). Sampled every metre along each leg.
static func path_length(origin: Vector2, route: Array[Vector2], terrain: Array = []) -> float:
	var total := 0.0
	var last := origin
	for point in route:
		var leg := last.distance_to(point)
		var samples := maxi(1, ceili(leg))
		for sample in range(samples):
			var midpoint := last.lerp(point, (sample + 0.5) / samples)
			total += (leg / samples) / movement_factor_at(midpoint, terrain)
		last = point
	return total


static func _avoidance_points(feature: Dictionary) -> Array[Vector2]:
	var points: Array[Vector2] = []
	match feature["type"]:
		"wall":
			var radius := GameConfig.UNIT_TERRAIN_RADIUS + GameConfig.WALL_THICKNESS * 0.5 + 1.0
			for end: Vector2 in [feature["a"], feature["b"]]:
				for step in range(8):
					points.append(end + Vector2.from_angle(TAU * step / 8.0) * radius)
		"water":
			var grown: Rect2 = feature["rect"].grow(GameConfig.UNIT_TERRAIN_RADIUS + 1.0)
			points.append(grown.position)
			points.append(Vector2(grown.end.x, grown.position.y))
			points.append(grown.end)
			points.append(Vector2(grown.position.x, grown.end.y))
	return points
