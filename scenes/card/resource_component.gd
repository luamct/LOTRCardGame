class_name ResourceComponent
extends Node3D

# Resource chips beside a card. The component is top level and follows only the
# card's position, so the chips stay put when the card exhausts and turns.

@export var resource_token_scene: PackedScene

var resource_tokens: Array

# Coins lie side by side in rows of ROW_SIZE below the card, so the count reads at a
# glance from the camera (a stack would look like a single coin from above)
const ROW_SIZE := 5
const SPACING := 1.05
const FIRST_Z := 4.35
const DROP_HEIGHT := 0.3

func _ready():
	top_level = true
	_follow()

func _process(_delta):
	_follow()

func _follow():
	var target: Vector3 = get_parent().global_position
	if not global_position.is_equal_approx(target):
		global_position = target

func set_resources(amount: int):
	while resource_tokens.size() < amount:
		var index := resource_tokens.size()
		var resource_token: RigidBody3D = resource_token_scene.instantiate()
		resource_token.position = Vector3(
			(index % ROW_SIZE - (ROW_SIZE - 1) / 2.0) * SPACING,
			DROP_HEIGHT,
			FIRST_Z + (index / ROW_SIZE) * SPACING)
		resource_token.rotation.y = index * 0.7
		resource_tokens.append(resource_token)
		add_child(resource_token)
	while resource_tokens.size() > amount:
		resource_tokens.pop_back().queue_free()
