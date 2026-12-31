class_name Decision
extends RefCounted

# A choice the engine needs from one player. The engine stops until it gets an
# answer through GameEngine.submit(). Who answers (UI, script, bot, network) is
# not the engine's business.
#
# Answers by type:
#   ACTION_WINDOW: one of `options`, e.g. {"type": "pass"} or {"type": "play", "card": 12}.
#                  A "play" answer may add {"payment": {hero_id: amount}}; without it the engine pays.
#   SELECT_CARDS:  an Array of card ids taken from `options`, between min_count and max_count long
#   CHOOSE_PLAYER: a player index taken from `options`
#   CHOOSE_OPTION: one of the strings in `options`
#
# `kind` names the question ("commit", "defend", "mulligan"...) so bots and the UI
# can treat it specially; `context` carries ids the UI may want to show (for
# example the attacking enemy).
#
# In a parallel step (GameEngine.in_parallel) several players have a decision open at
# once. Then another player's answer can change what this one may choose: `refresh`,
# when set, gives the options again, and the engine calls it after every answer
# (`version` counts the changes, for the UI to show them).

# The option of a CHOOSE_OPTION that turns down a response asked together with its choice
# (CardScript.response_choice); a SELECT_CARDS is turned down by choosing no card
const DECLINE := "Don't use"

enum Type { ACTION_WINDOW, SELECT_CARDS, CHOOSE_PLAYER, CHOOSE_OPTION }

var type: Type
var player: int
var prompt: String
var options: Array = []
var min_count: int = 0
var max_count: int = 0
var kind: StringName = &""
var context: Dictionary = {}
var on_answer: Callable
# The answer a table may give by itself, because it only helps the player and leaves
# nothing to choose (CardScript.only_helps), or because it turns down a response that
# would only hurt (Miner of the Iron Hills); null when the player has to decide
var automatic: Variant = null
# Counts the decisions opened in a game, so an answer sent over the network says which
# one it answers (GameEngine._open)
var id: int = -1
var refresh: Callable
var version: int = 0

func _init(decision_type: Type, decision_player: int, decision_prompt: String, decision_options: Array, callback: Callable) -> void:
	type = decision_type
	player = decision_player
	prompt = decision_prompt
	options = decision_options
	on_answer = callback
	max_count = decision_options.size()

# Returns the answer in canonical form (ints as ints), or null if it is not valid.
func normalize(answer: Variant) -> Variant:
	match type:
		Type.ACTION_WINDOW:
			if not answer is Dictionary:
				return null
			for option: Dictionary in options:
				if _same_action(option, answer):
					var result: Dictionary = option.duplicate()
					if answer.has("payment"):
						var payment := {}
						for hero_id in answer["payment"]:
							payment[int(hero_id)] = int(answer["payment"][hero_id])
						result["payment"] = payment
					return result
			return null

		Type.SELECT_CARDS:
			if not answer is Array:
				return null
			var ids: Array[int] = []
			for value in answer:
				var card_id := int(value)
				if card_id not in options or card_id in ids:
					return null
				ids.append(card_id)
			if ids.size() < min_count or ids.size() > max_count:
				return null
			return ids

		Type.CHOOSE_PLAYER:
			if not (answer is int or answer is float) or int(answer) not in options:
				return null
			return int(answer)

		Type.CHOOSE_OPTION:
			if not answer is String or answer not in options:
				return null
			return answer

	return null

# Whether choosing no card turns down the response the choice belongs to
func declines_response() -> bool:
	return type == Type.SELECT_CARDS and context.has("responders")

func _same_action(option: Dictionary, answer: Dictionary) -> bool:
	for key in option:
		if not answer.has(key):
			return false
		var a: Variant = answer[key]
		var b: Variant = option[key]
		if (a is float or a is int) and (b is float or b is int):
			if int(a) != int(b):
				return false
		elif str(a) != str(b):
			return false
	return true

func _to_string() -> String:
	return "Decision(%s, player %d, %s)" % [Type.keys()[type], player, prompt]
