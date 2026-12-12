extends CardScript

# While Enchanted Stream is the active location, players cannot draw cards.

func prevents(_engine: GameEngine, card: CardState, what: StringName, _target: Variant) -> bool:
	return what == &"draw" and card.zone == GameState.Zone.ACTIVE_LOCATION
