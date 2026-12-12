class_name Attachments
extends RefCounted

# Helpers shared by attachment scripts.

static func is_restricted(card: CardState) -> bool:
	return card.definition.has_keyword("restricted") or card.definition.text.contains("Restricted.")

# Heroes in play with fewer than 2 restricted attachments
static func heroes_with_restricted_room(engine: GameEngine) -> Array[CardState]:
	var result: Array[CardState] = []
	for hero in engine.state.all_heroes():
		var restricted := engine.state.attachments(hero.id).filter(func(c: CardState): return is_restricted(c))
		if restricted.size() < 2:
			result.append(hero)
	return result
