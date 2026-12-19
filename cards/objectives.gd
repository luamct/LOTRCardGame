class_name Objectives
extends RefCounted

# Objectives in the staging area that players claim: "Action: Raise your threat by 2 to
# claim this objective when it is free of encounters. When claimed, attach it to a hero
# you control. (Counts as an attachment. If detached, return it to the staging area.)"
# Guarded objectives are free once the encounter card revealed to guard them leaves play
# (QuestRules.is_guarded).

const CLAIM := "Claim (raise your threat by 2)"

static func claim_actions(engine: GameEngine, card: CardState, player: int) -> PackedStringArray:
	if card.zone != GameState.Zone.STAGING_AREA or engine.quest.is_guarded(card) or engine.state.heroes(player).is_empty():
		return PackedStringArray()
	return PackedStringArray([CLAIM])

static func claim(engine: GameEngine, card: CardState, player: int) -> void:
	engine.raise_threat(player, 2)
	engine.select_cards(player, &"claim", "Attach %s to a hero you control" % card.definition.name, engine.state.heroes(player), 1, 1, func(chosen: Array):
		engine.attach(card, chosen[0], player))

static func back_to_staging(card: CardState) -> int:
	return GameState.Zone.STAGING_AREA if card.zone == GameState.Zone.ATTACHED else -1

static func host_of(engine: GameEngine, card: CardState) -> CardState:
	return engine.state.card(card.attached_to) if card.zone == GameState.Zone.ATTACHED else null
