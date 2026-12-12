class_name Encounter
extends RefCounted

# Helpers shared by encounter card scripts.

# The player chooses `count` of their ready characters and exhausts them
static func exhaust_characters(engine: GameEngine, player: int, count: int, source_name: String) -> void:
	var ready := engine.ready_characters(player)
	var prompt := "%s: choose %d character(s) to exhaust" % [source_name, count]
	engine.select_cards(player, &"exhaust", prompt, ready, count, count, func(chosen: Array):
		for character: CardState in chosen:
			engine.exhaust(character)
	)
