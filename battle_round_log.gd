class_name BattleRoundLog
extends RefCounted

# Pure helpers for what Blue may learn from a resolved round. They take the fog state explicitly.


# Removes or anonymises resolution log lines about Red units Blue never saw this round.
static func fogged_log_lines(
	log_text: String,
	round_start: Array[Dictionary],
	seen_before: Dictionary,
	seen_after: Dictionary,
	reveal_all: bool
) -> Array[String]:
	var lines: Array[String] = []
	var hidden_names: Array[String] = []
	if not reveal_all:
		for unit in round_start:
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


# Returns {"defenders": {id: true}, "attack_sources": {target_id: [attacker_id]}} for Blue's memory of Red.
static func remember_enemy_actions(
	enemy_orders: Dictionary,
	snapshot: Array[Dictionary],
	seen_before: Dictionary,
	seen_after: Dictionary,
	reveal_all: bool
) -> Dictionary:
	var defenders: Dictionary = {}
	var attack_sources: Dictionary = {}
	for unit_id in enemy_orders:
		# Orders of enemies that were never in sight this round stay secret.
		if not reveal_all and not seen_before.has(unit_id) and not seen_after.has(unit_id):
			continue
		var order := BattleRules.get_order(enemy_orders, unit_id)
		var enemy := _snapshot_unit(unit_id, snapshot)
		if order.kind == BattleOrder.Kind.DEFEND and not enemy.is_empty() and BattleRules.can_defend(enemy):
			defenders[unit_id] = true
		elif order.kind == BattleOrder.Kind.ATTACK and not order.is_ground_attack():
			var target_id := order.target_id
			if not attack_sources.has(target_id):
				attack_sources[target_id] = []
			attack_sources[target_id].append(unit_id)
	return {"defenders": defenders, "attack_sources": attack_sources}


static func _snapshot_unit(unit_id: String, snapshot: Array[Dictionary]) -> Dictionary:
	for unit in snapshot:
		if unit["id"] == unit_id:
			return unit
	return {}
