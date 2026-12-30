extends TestCase

const PILE := Vector3(-6, 0, 0)

# A discard pile beside the deck, shuffled back into it: every card leaves at once
func test_a_discard_pile_going_back_to_the_deck_turns_over_as_one() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var table := Node3D.new()
	tree.root.add_child(table)
	table.add_child(Camera3D.new())
	var deck := Deck.new()
	table.add_child(deck)
	deck.set_count(20)
	var cards: Array[Card] = []
	for i in 6:
		var card := Card.create(i, CardDatabase.card_by_name("Gandalf"), null)
		table.add_child(card)
		card.zone = Card.Zone.DISCARD
		card.position = PILE + Vector3.UP * 0.02 * (i + 1)
		cards.append(card)
	for card in cards:
		deck.put(card)
	assert_true(deck.is_receiving())
	for step in 24:
		for card in cards:
			card._motion.custom_step(0.02)
		for i in cards.size():
			var card := cards[i]
			var up := card.basis.y.normalized()
			if i > 0:
				var between := card.position - cards[i - 1].position
				assert_true(absf(between.dot(up)) > 0.0199, "step %d: %d and %d apart by %f" % [step, i - 1, i, between.dot(up)])
			for side in [-2.5, 2.5]:
				var edge: float = (card.transform * Vector3(side, 0, 0)).y
				assert_true(edge > 0.0, "step %d: card %d goes into the table, %f" % [step, i, edge])
	table.free()
