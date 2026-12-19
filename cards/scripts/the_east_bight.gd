extends CardScript

# When faced with the option to travel, the players must travel to The East Bight if
# there is no active location.

func must_travel_to(_engine: GameEngine, _card: CardState) -> bool:
	return true
