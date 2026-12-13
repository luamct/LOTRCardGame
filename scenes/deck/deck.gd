class_name Deck
extends Node3D

# A face-down stack of card nodes. Order and contents are the engine's business.

func add_card(card: Card):
	card.stop_motion()
	if card.get_parent():
		card.reparent(self, false)
	else:
		add_child(card)
	card.position = Vector3.ZERO
	card.rotation_degrees = Vector3(0, card.rotation_at_rest, 180)
