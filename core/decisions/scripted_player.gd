class_name ScriptedPlayer
extends RefCounted

# Answers decisions from a queue, and with a safe default when the queue is empty:
# pass in action windows, select nothing, choose the first player offered.

var answers: Array = []

func answer(decision: Decision) -> Variant:
	if not answers.is_empty():
		return answers.pop_front()
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			return {"type": "pass"}
		Decision.Type.SELECT_CARDS:
			return []
		Decision.Type.CHOOSE_PLAYER:
			return decision.options[0]
	return null
