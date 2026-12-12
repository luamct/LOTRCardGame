class_name Modifier
extends RefCounted

# A temporary or lasting change to a card's stat. Stats are always computed as
# printed value + active modifiers; nothing writes the result back.

enum Duration { END_OF_PHASE, END_OF_ROUND, WHILE_IN_PLAY }

var card_id: int
var stat: StringName
var amount: int
var duration: Duration
var source_id: int

func _init(target_id: int, modified_stat: StringName, value: int, modifier_duration: Duration, source: int = -1) -> void:
	card_id = target_id
	stat = modified_stat
	amount = value
	duration = modifier_duration
	source_id = source
