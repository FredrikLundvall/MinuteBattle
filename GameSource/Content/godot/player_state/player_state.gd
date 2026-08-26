class_name PlayerState extends Node

@export var army_resource: int
@export var camp_resource: int
@export var reinforcement_speed: int
@export var gold_resource: int

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta: float) -> void:
	pass

func tick_one_phase() -> void:
	var current_reinforcement_speed = min(army_resource, reinforcement_speed)
	camp_resource = camp_resource + current_reinforcement_speed
	army_resource = army_resource - current_reinforcement_speed
