class_name ResourceComponent
extends Node

@export var resource_token_scene: PackedScene

var resource_tokens: Array

func set_resources(amount: int):
	while resource_tokens.size() < amount:
		var resource_token: RigidBody3D = resource_token_scene.instantiate()
		resource_token.rotation.x += 90
		resource_token.position.z += 4.5
		resource_token.position.y += 2
		resource_tokens.append(resource_token)
		get_parent().add_child(resource_token)
	while resource_tokens.size() > amount:
		resource_tokens.pop_back().queue_free()
