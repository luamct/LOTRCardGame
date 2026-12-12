class_name ScriptedPlayer
extends RefCounted

# Answers decisions from a queue, and with a safe default when the queue is empty:
# pass in action windows, select as few cards as allowed, choose the first option.

var answers: Array = []

func answer(decision: Decision) -> Variant:
	if not answers.is_empty():
		return answers.pop_front()
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			return {"type": "pass"}
		Decision.Type.SELECT_CARDS:
			return decision.options.slice(0, decision.min_count)
		Decision.Type.CHOOSE_PLAYER, Decision.Type.CHOOSE_OPTION:
			return decision.options[0]
	return null
