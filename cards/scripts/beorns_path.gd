extends CardScript

# Players cannot defeat this stage while Ungoliant's Spawn is in play. If players
# defeat this stage, they have won the game.

func prevents(engine: GameEngine, card: CardState, what: StringName, target: Variant) -> bool:
	return what == &"defeat_stage" and target == card and engine.find_in_play("Ungoliant's Spawn") != null

func after_card_left_play(engine: GameEngine, card: CardState, gone: CardState) -> void:
	if card == engine.state.current_quest() and gone.definition.name == "Ungoliant's Spawn":
		engine.quest.check_stage_defeated()
