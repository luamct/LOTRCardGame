extends CardScript

# Surge.
# Shadow: Wolf Rider attacks the defending player. That player may declare 1 character as
# a defender. Deal Wolf Rider its own Shadow card. After combat, return Wolf Rider to the
# top of the encounter deck.

func shadow(engine: GameEngine, card: CardState, attack: Dictionary) -> void:
	var player: int = attack["player"]
	card.attached_to = -1
	card.face_down = false
	engine.move_card(card, GameState.Zone.ENGAGED, false, player)
	engine.at_end_of_phase(func():
		if card.zone in GameState.IN_PLAY_ZONES:
			engine.move_card(card, GameState.Zone.ENCOUNTER_DECK, true))
	engine.later(engine.combat.extra_attack.bind(card, player))
