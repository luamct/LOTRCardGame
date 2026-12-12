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
}

enum Phase { SETUP, RESOURCE, PLANNING, QUEST, TRAVEL, ENCOUNTER, COMBAT, REFRESH }

const PLAYER_ZONES: Array[Zone] = [Zone.DECK, Zone.HAND, Zone.DISCARD, Zone.PLAY_AREA, Zone.ENGAGED]

var players: Array[PlayerState] = []
var cards: Dictionary = {}
var zones: Dictionary = {}
var modifiers: Array[Modifier] = []
var rng := RandomNumberGenerator.new()
var round_number: int = 0
var phase: Phase = Phase.SETUP
var first_player: int = 0
var next_card_id: int = 1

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

func turn_order() -> Array[int]:
	var order: Array[int] = []
	for i in players.size():
		order.append((first_player + i) % players.size())
	return order
