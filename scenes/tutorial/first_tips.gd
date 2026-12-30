class_name FirstTips
extends RefCounted

# The first-time tips: what a new player meets in a solo game, explained once, the first
# time it comes up. Which ones were seen, and whether they are on (the T key), is kept on
# disk with the other settings.

static var settings_path := TableSounds.SETTINGS_PATH
static var enabled := true:
	get:
		_read()
		return enabled
static var _seen: Array = []
static var _read_already := false

static func all() -> Array[Lesson]:
	return [
		Lesson.new(&"surge", {"event": &"encounter_revealed"}, [
			{"title": "Surge", "text": "A card with *Surge* brings company: another encounter card is revealed after it."},
			], {}, _has_keyword.bind("surge")),
		Lesson.new(&"doomed", {"event": &"encounter_revealed"}, [
			{"title": "Doomed", "text": "*Doomed* raises the threat of every player by its number, as soon as the card is revealed.", "targets": ["threat"]},
			], {}, _has_keyword.bind("doomed")),
		Lesson.new(&"treachery", {"event": &"card_moved", "to": GameState.Zone.SET_ASIDE}, [
			{"title": "Treachery", "text": "A *treachery* is not a danger that stays: what it says happens now, and then it's discarded.", "targets": ["event_card"]},
			], {}, func(engine: GameEngine, event): return engine.state.card(event["card"]).is_type("Treachery")),
		Lesson.new(&"quest_failed", {"event": &"quest_resolved"}, [
			{"title": "The quest failed", "text": "There was more threat in the staging area than willpower on the quest. The difference is added to *your threat*.", "targets": ["threat"]},
			], {}, func(_engine: GameEngine, event): return event["threat"] > event["willpower"]),
		Lesson.new(&"explored", {"event": &"location_explored"}, [
			{"title": "Explored", "text": "The active location got all the progress it needed and is out of the way. What is left goes to the quest, and you may travel again.", "targets": ["event_card"]},
		]),
		Lesson.new(&"stage", {"event": &"stage_defeated"}, [
			{"title": "Stage complete", "text": "On to the next part of the quest. Click the quest card at any time to see the stages.", "targets": ["quest"]},
		]),
		Lesson.new(&"no_travel", {"event": &"phase_started", "phase": GameState.Phase.TRAVEL}, [
			{"title": "Still on the way", "text": "While there is an *active location* you can't travel to another. Explore it first, with progress from the quest."},
			], {}, func(engine: GameEngine, _event):
				return engine.state.active_location() != null and engine.state.zone_cards(GameState.Zone.STAGING_AREA).any(func(card: CardState): return card.is_type("Location"))),
		Lesson.new(&"enemy_waits", {"event": &"phase_started", "phase": GameState.Phase.COMBAT}, [
			{"title": "Waiting in the shadows", "text": "An enemy whose *engagement cost* is above your threat doesn't come for you. It stays in the staging area, and its threat keeps counting against your quest.", "targets": ["staging"]},
			], {}, func(engine: GameEngine, _event): return not engine.encounter.staging_enemies().is_empty()),
		Lesson.new(&"shadow_effect", {"event": &"shadow_revealed"}, [
			{"title": "A shadow effect", "text": "This shadow card has an effect, below the line with the skull. It changes this attack, and then the card is discarded.", "targets": ["event_card"]},
			], {}, func(engine: GameEngine, event): return engine.state.card(event["card"]).definition.shadow != ""),
		Lesson.new(&"ally_lost", {"event": &"card_destroyed"}, [
			{"title": "An ally falls", "text": "Destroyed allies go to your discard pile. Losing one is often better than letting a hero die."},
			], {}, func(engine: GameEngine, event): return engine.state.card(event["card"]).is_type("Ally")),
		Lesson.new(&"hero_lost", {"event": &"card_destroyed"}, [
			{"title": "A hero falls", "text": "Without that hero you get one resource less each round, and may be unable to pay for cards of that *sphere*. If the last hero dies, you lose."},
			], {}, func(engine: GameEngine, event): return engine.state.card(event["card"]).is_type("Hero")),
		Lesson.new(&"high_threat", {"event": &"threat_changed", "player": 0}, [
			{"title": "Watch your threat", "text": "You passed *40*, and at *50* you lose. Few enemies ignore you now. Finish the quest soon, or look for cards that lower your threat.", "targets": ["threat"]},
			], {}, func(_engine: GameEngine, event): return event["threat"] >= 40 and event["threat"] < GameEngine.MAX_THREAT),
		Lesson.new(&"victory_points", {"event": &"card_moved", "to": GameState.Zone.VICTORY_DISPLAY}, [
			{"title": "Victory points", "text": "This card is worth *victory points*. It's set aside, and improves your score at the end."},
		]),
		Lesson.new(&"condition", {"event": &"card_attached"}, [
			{"title": "A condition", "text": "This one is not on your side: it's a *condition*, attached to your character for as long as its text says.", "targets": ["event_card"]},
			], {}, func(engine: GameEngine, event): return engine.state.card(event["card"]).definition.type == "Treachery"),
	]

static func _has_keyword(engine: GameEngine, event, keyword: String) -> bool:
	return engine.state.card(event["card"]).definition.has_keyword(keyword)

# ---------------------------------------------------------------- Kept on disk

static func was_seen(id: StringName) -> bool:
	_read()
	return String(id) in _seen

static func mark_seen(id: StringName) -> void:
	if not was_seen(id):
		_seen.append(String(id))
		_write()

static func set_enabled(on: bool) -> void:
	_read()
	enabled = on
	_write()

static func forget_what_was_read() -> void:
	_read_already = false
	_seen = []
	enabled = true

static func _read() -> void:
	if _read_already:
		return
	_read_already = true
	var settings := ConfigFile.new()
	if settings.load(settings_path) == OK:
		enabled = settings.get_value("tips", "on", true)
		_seen = settings.get_value("tips", "seen", [])

static func _write() -> void:
	var settings := ConfigFile.new()
	settings.load(settings_path)
	settings.set_value("tips", "on", enabled)
	settings.set_value("tips", "seen", _seen)
	settings.save(settings_path)
