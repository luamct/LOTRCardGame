class_name GameLog
extends RefCounted

# Turns engine events into lines of text, for the in-game log and for reading
# headless games. Events that are not worth a line give "".
#
# `viewer` is the player reading the log: a card drawn by someone else is not named.
# -1 reads everything (bot transcripts).

const PHASE_NAMES := ["Setup", "Resource", "Planning", "Quest", "Travel", "Encounter", "Combat", "Refresh"]

# The players' names, when the table has them (a network game); else "Player N"
static var player_names: Array = []

static func describe(state: GameState, event: Dictionary, viewer: int = -1) -> String:
	match event["type"]:
		&"round_started":
			return "—— Round %d ——" % event["round"]
		&"phase_started":
			return "%s phase" % PHASE_NAMES[event["phase"]]
		&"mulligan":
			return "%s takes a mulligan" % _player(event["player"])
		&"card_played":
			return "%s plays %s" % [_player(event["player"]), _name(state, event["card"])]
		&"card_attached":
			return "%s is attached to %s" % [_name(state, event["card"]), _name(state, event["host"])]
		&"card_activated":
			var by := ""
			if event.has("player") and event["player"] != state.card(event["card"]).controller:
				by = " (by %s)" % _player(event["player"])
			return "%s: %s%s" % [_name(state, event["card"]), event["action"], by]
		&"committed_changed":
			return "%s commits to the quest" % _name(state, event["card"]) if event["committed"] else ""
		&"encounter_revealed":
			return "Revealed: %s" % _name(state, event["card"])
		&"quest_resolved":
			return "Quest: %d willpower against %d threat" % [event["willpower"], event["threat"]]
		&"progress_changed":
			return "%s has %d progress" % [_name(state, event["card"]), event["progress"]]
		&"location_explored":
			return "%s is explored" % _name(state, event["card"])
		&"traveled":
			return "The players travel to %s" % _name(state, event["card"])
		&"stage_defeated":
			return "Stage %d defeated" % event["stage"]
		&"quest_flipped":
			var quest := state.card(event["card"])
			return "Quest stage %d: %s" % [(quest.definition as QuestCardData).stage, quest.definition.name]
		&"enemy_engaged":
			return "%s engages %s" % [_name(state, event["card"]), _player(event["player"])]
		&"shadow_revealed":
			return "Shadow card for %s: %s" % [_name(state, event["enemy"]), _name(state, event["card"])]
		&"enemy_attacks":
			return "%s attacks %s" % [_name(state, event["enemy"]), _player(event["player"])]
		&"attack_prevented":
			return "%s cannot attack" % _name(state, event["enemy"])
		&"defender_declared":
			return "%s defends" % _name(state, event["defender"])
		&"attack_resolved":
			if event["undefended"]:
				return "The attack is undefended and goes to %s" % _name(state, event["target"])
			return ""
		&"player_attack":
			var names: Array = event["attackers"].map(func(card_id: int): return _name(state, card_id))
			return "%s attack %s" % [", ".join(names), _name(state, event["enemy"])]
		&"damage_changed":
			if event["amount"] < 0:
				return "%s heals %d damage" % [_name(state, event["card"]), -event["amount"]]
			return "%s takes %d damage (%d total)" % [_name(state, event["card"]), event["amount"], event["damage"]]
		&"card_destroyed":
			return "%s is destroyed" % _name(state, event["card"])
		&"threat_changed":
			return "%s threat: %d" % [_player(event["player"]), event["threat"]]
		&"player_eliminated":
			return "%s is eliminated: %s" % [_player(event["player"]), event["reason"]]
		&"encounter_peeked":
			if viewer >= 0 and viewer != event["player"]:
				return "%s looks at the top of the encounter deck" % _player(event["player"])
			return "Top of the encounter deck: %s" % _name(state, event["card"])
		&"shadow_peeked":
			if viewer >= 0 and viewer != event["player"]:
				return "%s looks at a shadow card" % _player(event["player"])
			return "Shadow card looked at: %s" % _name(state, event["card"])
		&"draw_prevented":
			return "%s cannot draw cards" % _player(event["player"])
		&"first_player_changed":
			return "%s is now the first player" % _player(event["player"])
		&"card_moved":
			return _describe_move(state, event, viewer)
		&"log":
			return event["text"]
		&"game_over":
			var result := "Victory" if event["result"] == GameState.Result.VICTORY else "Defeat"
			return "%s! %s. Score: %d" % [result, event["reason"], event["score"]]
	return ""

static func _describe_move(state: GameState, event: Dictionary, viewer: int) -> String:
	var from: GameState.Zone = event["from"]
	var to: GameState.Zone = event["to"]
	var card_name := _name(state, event["card"])
	if from == GameState.Zone.DECK and to == GameState.Zone.HAND and state.phase != GameState.Phase.SETUP:
		if viewer >= 0 and event["controller"] != viewer:
			return "%s draws a card" % _player(event["owner"])
		return "%s draws %s" % [_player(event["owner"]), card_name]
	if from == GameState.Zone.HAND and to == GameState.Zone.DISCARD:
		return "%s discards %s" % [_player(event["owner"]), card_name]
	if from == GameState.Zone.DISCARD and to == GameState.Zone.HAND:
		return "%s returns to hand" % card_name
	if from == GameState.Zone.ENCOUNTER_DECK and to == GameState.Zone.STAGING_AREA and state.phase == GameState.Phase.SETUP:
		return "%s is added to the staging area" % card_name
	if from in GameState.IN_PLAY_ZONES and to == GameState.Zone.HAND:
		return "%s returns to its owner's hand" % card_name
	if from in GameState.IN_PLAY_ZONES and to == GameState.Zone.DECK:
		return "%s is shuffled into its owner's deck" % card_name
	if from == GameState.Zone.ATTACHED and to in [GameState.Zone.DISCARD, GameState.Zone.ENCOUNTER_DISCARD]:
		return "%s is discarded" % card_name
	return ""

static func _name(state: GameState, card_id: int) -> String:
	return state.card(card_id).definition.name

static func _player(index: int) -> String:
	if index < player_names.size():
		return str(player_names[index])
	return "Player %d" % (index + 1)
