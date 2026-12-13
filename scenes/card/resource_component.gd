class_name ResourceComponent
extends Node3D

# Resource chips beside a card. The component is top level and follows only the
# card's position, so the chips stay put when the card exhausts and turns.

@export var resource_token_scene: PackedScene

var resource_tokens: Array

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
		var resource_token: RigidBody3D = resource_token_scene.instantiate()
		resource_token.rotation.x += 90
		resource_token.position.z += 4.5
		resource_token.position.y += 2
		resource_tokens.append(resource_token)
		add_child(resource_token)
	while resource_tokens.size() > amount:
		resource_tokens.pop_back().queue_free()
