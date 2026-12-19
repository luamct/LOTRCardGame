extends CardScript

# During the encounter phase, players cannot optionally engage Goblin Sniper if there are
# other enemies in the staging area.

func prevents(engine: GameEngine, card: CardState, what: StringName, target: Variant) -> bool:
	if what != &"optional_engage" or target != card or card.zone != GameState.Zone.STAGING_AREA:
		return false
	return engine.encounter.staging_enemies().any(func(c: CardState): return c != card)
