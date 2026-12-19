extends CardScript

# Response: Exhaust Eleanor to cancel the "when revealed" effects of a treachery card
# just revealed by the encounter deck. Then, discard that card, and replace it with the
# next card from the encounter deck.

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"when_revealed" and not card.exhausted and context["card"].is_type("Treachery")

func respond(engine: GameEngine, card: CardState, context: Dictionary) -> void:
	var treachery: CardState = context["card"]
	engine.exhaust(card)
	context["cancelled"] = true
	engine.discard(treachery)
	engine.later(engine.quest.reveal_encounter_card)
