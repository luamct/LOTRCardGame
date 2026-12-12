class_name CardScript
extends RefCounted

# Base class for card text. One script per card with non-trivial text lives in
# cards/scripts/<card_name>.gd (see CardScripts.file_name()). Override only the
# hooks the card uses.

# Quest cards: side A setup instructions
func setup(_engine: GameEngine, _card: CardState) -> void:
	pass

# Names of the Action abilities the card can use right now; empty if none
func get_actions(_engine: GameEngine, _card: CardState) -> PackedStringArray:
	return PackedStringArray()

func activate(_engine: GameEngine, _card: CardState, _action: String) -> void:
	pass
