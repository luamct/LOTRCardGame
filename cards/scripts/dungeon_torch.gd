extends CardScript

# Guarded. Restricted.
# Action: Raise your threat by 2 to claim this objective when it is free of encounters.
# When claimed, attach Dungeon Torch to a hero you control. (Counts as an attachment. If
# detached, return Dungeon Torch to the staging area.)
# Forced: At the end of each round, raise attached hero's controller's threat by 2.

func get_actions_for(engine: GameEngine, card: CardState, player: int) -> PackedStringArray:
	return Objectives.claim_actions(engine, card, player)

func activate_by(engine: GameEngine, card: CardState, _action: String, player: int) -> void:
	Objectives.claim(engine, card, player)

func discard_destination(_engine: GameEngine, card: CardState) -> int:
	return Objectives.back_to_staging(card)

func end_of_round(engine: GameEngine, card: CardState) -> void:
	var host := Objectives.host_of(engine, card)
	if host != null:
		engine.raise_threat(host.controller, 2)
