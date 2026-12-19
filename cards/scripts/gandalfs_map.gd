extends CardScript

# Guarded. Restricted.
# Action: Raise your threat by 2 to claim this objective when it is free of encounters.
# When claimed, attach Gandalf's Map to a hero you control. (Counts as an attachment. If
# detached, return Gandalf's Map to the staging area.)
# Attached hero cannot attack or defend.

func get_actions_for(engine: GameEngine, card: CardState, player: int) -> PackedStringArray:
	return Objectives.claim_actions(engine, card, player)

func activate_by(engine: GameEngine, card: CardState, _action: String, player: int) -> void:
	Objectives.claim(engine, card, player)

func discard_destination(_engine: GameEngine, card: CardState) -> int:
	return Objectives.back_to_staging(card)

func prevents(engine: GameEngine, card: CardState, what: StringName, target: Variant) -> bool:
	return (what == &"attack_with" or what == &"defend") and target != null and target == Objectives.host_of(engine, card)
