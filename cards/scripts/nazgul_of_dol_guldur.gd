extends CardScript

# No attachments can be played on Nazgûl of Dol Guldur.

func prevents(_engine: GameEngine, card: CardState, what: StringName, target: Variant) -> bool:
	return what == &"receive_attachment" and target == card
