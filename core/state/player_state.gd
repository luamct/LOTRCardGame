class_name PlayerState
extends RefCounted

var index: int
var threat: int = 0
var eliminated: bool = false

func _init(player_index: int) -> void:
	index = player_index
