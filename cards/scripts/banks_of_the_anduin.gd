extends CardScript

# Forced: If Banks of the Anduin leaves play, return it to the top of the encounter deck
# instead of placing it in the discard pile.

func discard_destination(_engine: GameEngine, card: CardState) -> int:
	return GameState.Zone.ENCOUNTER_DECK if card.zone in GameState.IN_PLAY_ZONES else -1
