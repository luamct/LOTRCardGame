class_name GameState
extends RefCounted

# The whole game as plain data. Only GameEngine mutates it.

enum Zone {
	NONE,
	# Per player
	DECK, HAND, DISCARD, PLAY_AREA, ENGAGED,
	# Shared
	ENCOUNTER_DECK, ENCOUNTER_DISCARD, STAGING_AREA, ACTIVE_LOCATION,
	VICTORY_DISPLAY, QUEST_DECK, QUEST, SET_ASIDE,
	# Attachments (on any card in play), face-down shadow cards, cards out of the game
	ATTACHED, SHADOW, REMOVED,
}

enum Phase { SETUP, RESOURCE, PLANNING, QUEST, TRAVEL, ENCOUNTER, COMBAT, REFRESH }

const PLAYER_ZONES: Array[Zone] = [Zone.DECK, Zone.HAND, Zone.DISCARD, Zone.PLAY_AREA, Zone.ENGAGED]
# Leaving these for any other zone resets the card (damage, tokens, modifiers)
const IN_PLAY_ZONES: Array[Zone] = [Zone.PLAY_AREA, Zone.ENGAGED, Zone.STAGING_AREA,
	Zone.ACTIVE_LOCATION, Zone.QUEST, Zone.ATTACHED, Zone.SHADOW]

enum Result { NONE, VICTORY, DEFEAT }

var players: Array[PlayerState] = []
var cards: Dictionary = {}
var zones: Dictionary = {}
var modifiers: Array[Modifier] = []
var rng := RandomNumberGenerator.new()
# Combat step, see CombatRules.step
var combat_step: StringName = &""
# The enemy a player attack is aimed at while its strength is counted, -1 otherwise
var attack_target: int = -1
# The effects of cards in play happening now, oldest first: {"id", "card", "track": the
# player whose step it is part of, or -1} (GameEngine.resolve_effect)
var resolving: Array[Dictionary] = []
var effects_begun: int = 0
var round_number: int = 0
var phase: Phase = Phase.SETUP
var first_player: int = 0
var next_card_id: int = 1
var result: Result = Result.NONE
var end_reason: String = ""

var game_over: bool:
	get: return result != Result.NONE

# The whole position as plain, ordered data. Two states are the same game when their
# snapshots are equal: replay checks, undo, and the network desync hash rely on it
func snapshot() -> Dictionary:
	var card_rows := {}
	var ids := cards.keys()
	ids.sort()
	for card_id in ids:
		var c: CardState = cards[card_id]
		card_rows[card_id] = [c.definition.name, c.owner, c.controller, c.zone, c.attached_to,
			c.exhausted, c.damage, c.resources, c.progress, c.committed, c.face_down, c.guarded_by,
			c.used_this_round.duplicate(), c.used_this_phase.duplicate()]
	var zone_rows := {}
	var keys := zones.keys()
	keys.sort()
	for key in keys:
		if not zones[key].is_empty():
			zone_rows[key] = zones[key].duplicate()
	return {
		"cards": card_rows,
		"zones": zone_rows,
		"modifiers": modifiers.map(func(m: Modifier): return [m.card_id, m.stat, m.amount, m.duration, m.source_id]),
		"players": players.map(func(p: PlayerState): return [p.threat, p.eliminated, p.used_this_phase.duplicate()]),
		"rng": [rng.seed, rng.state],
		"round": round_number,
		"phase": phase,
		"first_player": first_player,
		"combat_step": combat_step,
		"attack_target": attack_target,
		"resolving": resolving.duplicate(true),
		"next_card_id": next_card_id,
		"result": result,
		"end_reason": end_reason,
	}

func snapshot_hash() -> int:
	return var_to_str(snapshot()).hash()

func card(card_id: int) -> CardState:
	return cards[card_id]

# The ids in a zone, in order (index 0 is the top of a deck). The returned array
# is the zone itself: read it, but move cards only through GameEngine.
func zone(which: Zone, owner: int = -1) -> Array[int]:
	var key := zone_key(which, owner)
	if not zones.has(key):
		var ids: Array[int] = []
		zones[key] = ids
	return zones[key]

func zone_cards(which: Zone, owner: int = -1) -> Array[CardState]:
	var result: Array[CardState] = []
	for card_id in zone(which, owner):
		result.append(cards[card_id])
	return result

func zone_key(which: Zone, owner: int) -> String:
	if which in PLAYER_ZONES:
		assert(owner >= 0, "Zone %s needs a player" % Zone.keys()[which])
		return "%s:%d" % [Zone.keys()[which], owner]
	return Zone.keys()[which]

func active_location() -> CardState:
	var ids := zone(Zone.ACTIVE_LOCATION)
	return null if ids.is_empty() else cards[ids[0]]

func current_quest() -> CardState:
	var ids := zone(Zone.QUEST)
	return null if ids.is_empty() else cards[ids[0]]

func characters(owner: int) -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(zone_cards(Zone.PLAY_AREA, owner).filter(func(c: CardState): return c.is_character()))
	return result

func heroes(owner: int) -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(zone_cards(Zone.PLAY_AREA, owner).filter(func(c: CardState): return c.is_type("Hero")))
	return result

func engaged(owner: int) -> Array[CardState]:
	return zone_cards(Zone.ENGAGED, owner)

func attachments(card_id: int) -> Array[CardState]:
	var result_cards: Array[CardState] = []
	result_cards.assign(zone_cards(Zone.ATTACHED).filter(func(c: CardState): return c.attached_to == card_id))
	return result_cards

func shadow_cards(card_id: int) -> Array[CardState]:
	var result_cards: Array[CardState] = []
	result_cards.assign(zone_cards(Zone.SHADOW).filter(func(c: CardState): return c.attached_to == card_id))
	return result_cards

# Enemies in the staging area and engaged with any player
func enemies_in_play() -> Array[CardState]:
	var result_cards: Array[CardState] = []
	result_cards.assign(zone_cards(Zone.STAGING_AREA).filter(func(c: CardState): return c.is_type("Enemy")))
	for player in players:
		result_cards.append_array(zone_cards(Zone.ENGAGED, player.index))
	return result_cards

func all_characters() -> Array[CardState]:
	var result_cards: Array[CardState] = []
	for player in players:
		result_cards.append_array(characters(player.index))
	return result_cards

func all_heroes() -> Array[CardState]:
	var result_cards: Array[CardState] = []
	for player in players:
		result_cards.append_array(heroes(player.index))
	return result_cards

func active_players() -> Array[int]:
	var result_players: Array[int] = []
	for player in players:
		if not player.eliminated:
			result_players.append(player.index)
	return result_players

# Players still in the game, starting with the first player
func turn_order() -> Array[int]:
	var order: Array[int] = []
	for i in players.size():
		var index := (first_player + i) % players.size()
		if not players[index].eliminated:
			order.append(index)
	return order
