class_name PlayerState
extends RefCounted

var index: int
var threat: int = 0
var eliminated: bool = false
# Effects on the player that last until the end of the phase (Stand Together)
var used_this_phase: Dictionary = {}

func _init(player_index: int) -> void:
	index = player_index
