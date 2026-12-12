class_name PlayerState
extends RefCounted

var index: int
var threat: int = 0

func _init(player_index: int) -> void:
	index = player_index
