class_name TutorialLessons
extends RefCounted

# What the tutorial says, in order. The cards come in the order of
# assets/resources/openings/tutorial.tres, so the first round always goes the same way:
# every decision of it has one answer. In the second round the player chooses, and the
# lessons only comment. After it the game goes on with the first-time tips (FirstTips).
#
# tools/tutorial_run.gd plays all of it on the real table, and tests/ui/test_tutorial.gd
# checks the first round against the rules: numbers written here have to be true.

const GUIDED_ROUNDS := 2

# Where things are printed on a card, as fractions of its width and height
const COST := Vector2(0.187, 0.085)
const SPHERE := Vector2(0.1, 0.9)
const ENGAGEMENT := Vector2(0.184, 0.084)

static func all() -> Array[Lesson]:
	var lessons: Array[Lesson] = []
	lessons.append_array(_introduction())
	lessons.append_array(_first_round())
	lessons.append_array(_second_round())
	return lessons

static func _stat(type: String, stat_name: StringName) -> Vector2:
	var digit: Vector2 = Card.STAT_SPOTS[type][stat_name][0]
	# The symbol is printed right after the digit, except on the hit points
	return digit if stat_name == &"hit_points" else digit + Vector2(0.035, 0)

static func _introduction() -> Array[Lesson]:
	return [Lesson.new(&"welcome", {"event": &"setup_finished"}, [
		{"title": "Welcome to Mirkwood", "text": "You lead three heroes through the forest. Nobody plays against you: the game itself does, with the *encounter deck*.", "targets": ["encounter_deck"]},
		{"title": "How you win", "text": "This is your *quest*. Put 8 progress on it to finish this stage. Finish the last stage and you win.", "targets": ["quest"]},
		{"title": "How you lose", "text": "This is your *threat*: how much the Enemy has noticed you. It rises every round, and *at 50 you lose*. You also lose if all your heroes die.", "targets": ["threat"]},
		{"title": "Your heroes", "text": "They start on the table and do everything: they pay for your cards, quest, defend and attack. Let's read one.", "targets": ["heroes"]},
		{"title": "Willpower", "text": "How much a character adds to the *quest*. Éowyn's 4 is outstanding.", "picture": "Éowyn", "spot": _stat("Hero", &"willpower")},
		{"title": "Attack", "text": "The damage a character deals when *attacking* an enemy.", "picture": "Éowyn", "spot": _stat("Hero", &"attack")},
		{"title": "Defense", "text": "How much damage a character stops when *defending*.", "picture": "Éowyn", "spot": _stat("Hero", &"defense")},
		{"title": "Hit points", "text": "A character with this much damage is destroyed. Damage stays from one round to the next.", "picture": "Éowyn", "spot": _stat("Hero", &"hit_points")},
	])]

static func _first_round() -> Array[Lesson]:
	return [
		Lesson.new(&"resources", {"event": &"phase_started", "phase": GameState.Phase.PLANNING, "round": 1}, [
			{"title": "A new round", "text": "Every round starts the same way: each hero gets *1 resource*, and you draw *1 card*.", "targets": ["coins", "deck"]},
			{"title": "The phases", "text": "Then the round goes through these phases, left to right. Rest the mouse here at any time to see their names. We are in *Planning*, when you play cards.", "targets": ["track"]},
			{"title": "Spheres", "text": "Each hero belongs to a sphere, and their resources pay for cards of that sphere. Beravor's is *Lore*, in green.", "picture": "Beravor", "spot": SPHERE},
			{"title": "Cost", "text": "Henamarth Riversong is an ally, also green. He costs *1*, and Beravor has 1 resource.", "picture": "Henamarth Riversong", "spot": COST},
		]),
		Lesson.new(&"play_ally", {"decision": &"action_window", "step": &"planning", "round": 1}, [],
			{"text": "*Drag Henamarth Riversong* from your hand onto the table.", "targets": ["card:Henamarth Riversong"],
				"allow": {"play": "Henamarth Riversong"}, "why": "Later! Let's start by playing Henamarth Riversong."},
			func(engine: GameEngine, _moment): return engine.find_in_zone("Henamarth Riversong", GameState.Zone.HAND, 0) != null),
		Lesson.new(&"end_planning", {"decision": &"action_window", "step": &"planning", "round": 1}, [
			{"title": "Allies", "text": "Henamarth stays with you and helps every round. The coin is spent, but the ones you don't use *stay on your heroes* for the next rounds.", "targets": ["card:Henamarth Riversong", "coins"]},
			], {"text": "You are done for now. Press *PASS* to move on. The Space bar does it too.", "targets": ["button"],
				"allow": {"pass": true}, "why": "Not this round. Press PASS to move on to the quest."},
			func(engine: GameEngine, _moment): return engine.find_in_zone("Henamarth Riversong", GameState.Zone.PLAY_AREA, 0) != null),
		Lesson.new(&"commit", {"decision": &"commit", "round": 1}, [
			{"title": "The quest", "text": "This is the *staging area*, the dangers ahead. Each card there has a threat number: the spider's 2 and the road's 1 make *3*.", "targets": ["card:Forest Spider", "card:Old Forest Road"]},
			{"title": "Willpower against threat", "text": "Send characters with *more willpower* than that threat, and the difference becomes progress. With less, the difference is added to *your* threat.", "targets": ["heroes", "allies"]},
			{"title": "The hard choice", "text": "Whoever quests is *exhausted*: they turn sideways, and can't defend or attack this round. And after you choose, *one more encounter card* is revealed. This is the heart of the game."},
			], {"text": "Click *Éowyn*, *Théodred* and *Henamarth*, then *CONFIRM*. Beravor stays behind, to face the spider.",
				"targets": ["card:Éowyn", "card:Théodred", "card:Henamarth Riversong", "button"],
				"allow": {"cards": ["Éowyn", "Théodred", "Henamarth Riversong"]}, "why": "Send Éowyn, Théodred and Henamarth, and keep Beravor to defend."}),
		Lesson.new(&"theodred", {"decision": &"theodred", "round": 1}, [
			{"title": "Responses", "text": "Some cards say *Response*: something you may do right after the moment they describe. When Théodred quests, one of the heroes on the quest gets 1 resource.", "targets": ["stack"]},
			], {"text": "Give it to *Théodred* himself: he will need it next round.", "targets": ["card:Théodred"],
				"allow": {"cards": ["Théodred"]}, "why": "It's better on Théodred: you have a good card for him to pay for."}),
		Lesson.new(&"staging", {"event": &"card_moved", "to": GameState.Zone.STAGING_AREA, "phase": GameState.Phase.QUEST, "round": 1}, [
			{"title": "Staging", "text": "Here is the new encounter card: *Forest Gate*, a location with 2 threat. Now the staging area adds up to *5*.", "targets": ["event_card"]},
		]),
		Lesson.new(&"before_resolving", {"decision": &"action_window", "step": &"after_staging", "round": 1}, [
			{"title": "A last chance to act", "text": "Before the quest resolves the game stops here, in case you want to use an *Action*. The totals are in this box: your 6 willpower beats the 5 threat.", "targets": ["action"]},
			], {"text": "That's enough. Press *PASS*.", "targets": ["button"],
				"allow": {"pass": true}, "why": "You're already winning this one. Press PASS."}),
		Lesson.new(&"progress", {"event": &"progress_changed", "phase": GameState.Phase.QUEST, "round": 1}, [
			{"title": "Progress!", "text": "6 against 5: *1 progress* on the quest. It's a start.", "targets": ["quest"]},
		]),
		Lesson.new(&"travel", {"decision": &"travel", "round": 1}, [
			{"title": "Travel", "text": "Now you may travel to *one location*. It leaves the staging area, so its threat stops counting. In exchange, progress goes to it first, until it is *explored*."},
			], {"text": "Click *Old Forest Road* to travel there.", "targets": ["card:Old Forest Road"],
				"allow": {"cards": ["Old Forest Road"]}, "why": "Go to Old Forest Road this time: it helps you as you arrive."}),
		Lesson.new(&"ready", {"decision": &"ready_character", "round": 1}, [
			{"title": "A welcome rest", "text": "Old Forest Road *readies* one character: an exhausted one stands up again, as if they hadn't quested.", "targets": ["card:Old Forest Road"]},
			], {"text": "Ready *Théodred*, so he can fight.", "targets": ["card:Théodred"],
				"allow": {"cards": ["Théodred"]}, "why": "Théodred has the best attack of them. Ready him."}),
		Lesson.new(&"engagement", {"decision": &"optional_engage", "round": 1}, [
			{"title": "Encounter", "text": "The number at the top of an enemy is its *engagement cost*. When your threat reaches it, the enemy comes for you.", "picture": "Forest Spider", "spot": ENGAGEMENT},
			{"title": "It has seen you", "text": "Your threat is 27, and the spider needs only 25. With low threat, enemies like it would stay away.", "targets": ["threat", "card:Forest Spider"]},
			], {"text": "You could engage it by choice, but it's coming anyway. Press *NONE*.", "targets": ["button"],
				"allow": {"cards": []}, "why": "No need: it's coming by itself. Press NONE."}, Callable(), [&"enemy_waits"]),
		Lesson.new(&"shadows", {"decision": &"action_window", "step": &"after_shadows", "round": 1}, [
			{"title": "Combat", "text": "The spider is on you, and its text gives it +1 attack this round: *3* now, in green.", "targets": ["card:Forest Spider"]},
			{"title": "Shadow cards", "text": "Each attacking enemy also gets a card *face down*. It's turned up during the attack, and may make it worse.", "targets": ["card:Forest Spider"]},
			], {"text": "The game stops here in case you want to act before the attacks. Press *PASS*.", "targets": ["button"],
				"allow": {"pass": true}, "why": "Save your strength. Press PASS."}),
		Lesson.new(&"defend", {"decision": &"defend", "round": 1}, [
			{"title": "Defending", "text": "*One* ready character may defend, and is exhausted by it. They take the enemy's attack minus their defense. With no defender, a hero takes it *all*.", "targets": ["card:Forest Spider"]},
			], {"text": "Rest the mouse on *Beravor*: the box at the right tells how it would end. Then click to defend with her.", "targets": ["card:Beravor", "action"],
				"allow": {"cards": ["Beravor"]}, "why": "Beravor is the one to defend: 2 defense, and 4 hit points."}),
		Lesson.new(&"first_shadow", {"event": &"shadow_revealed", "round": 1}, [
			{"title": "The shadow card", "text": "Mountains of Mirkwood has *no shadow effect*. Lucky this time!", "targets": ["event_card"]},
		]),
		Lesson.new(&"attack", {"decision": &"attack_target", "round": 1}, [
			{"title": "Your turn to strike", "text": "3 attack against 2 defense: Beravor took *1 damage*. Now your ready characters may attack, together if there are several. Their attack minus the enemy's defense is the damage.", "targets": ["card:Beravor"]},
			], {"text": "Click the *Forest Spider*. Théodred is the only one ready, so he attacks.", "targets": ["card:Forest Spider"],
				"allow": {"cards": ["Forest Spider"]}, "why": "Click the Forest Spider to attack it."}),
		Lesson.new(&"refresh", {"event": &"phase_started", "phase": GameState.Phase.REFRESH, "round": 1}, [
			{"title": "It's still alive", "text": "The spider took 1 damage and has *3 hit points left*. It stays in front of you, and will attack again next round.", "targets": ["card:Forest Spider"]},
			{"title": "Refresh", "text": "At the end of the round everyone *readies*, and your threat goes up by *1*. Time is always against you.", "targets": ["threat", "heroes"]},
		]),
	]

static func _second_round() -> Array[Lesson]:
	return [
		Lesson.new(&"your_round", {"event": &"phase_started", "phase": GameState.Phase.PLANNING, "round": 2}, [
			{"title": "This round is yours", "text": "From now on *you decide*, and I only comment. Each hero got 1 more coin, and Théodred already has 3. You also drew a card.", "targets": ["coins"]},
			{"title": "Changed your mind?", "text": "*Ctrl+Z* (*Cmd+Z* on a Mac) takes back your last choice, as many times as you want. Try things out."},
		]),
		Lesson.new(&"steward", {"decision": &"action_window", "step": &"planning", "round": 2}, [],
			{"text": "*Steward of Gondor* is an attachment: it goes on a hero and stays there. Théodred can pay for it. Drag it onto the table.", "targets": ["card:Steward of Gondor"]},
			func(engine: GameEngine, _moment):
				var steward := engine.find_in_zone("Steward of Gondor", GameState.Zone.HAND, 0)
				return steward != null and engine.can_play(0, steward)),
		Lesson.new(&"steward_host", {"decision": &"attach_target", "round": 2}, [],
			{"text": "Click the hero who gets it. The 2 resources it gives each round will only pay for that hero's sphere, or for neutral cards."},
			func(engine: GameEngine, moment): return _is_card(engine, moment.context.get("card", -1), "Steward of Gondor")),
		Lesson.new(&"steward_use", {"decision": &"action_window", "step": &"planning", "round": 2}, [
			{"title": "Actions", "text": "Cards with an *Action* are used by clicking them. They glow when you can.", "targets": ["card:Steward of Gondor"]},
			], {"text": "Click *Steward of Gondor*: it exhausts, and its hero gets 2 resources. Every round!", "targets": ["card:Steward of Gondor"]},
			func(engine: GameEngine, _moment): return _is_ready_in_play(engine, "Steward of Gondor")),
		Lesson.new(&"henamarth_use", {"decision": &"action_window", "step": &"planning", "round": 2}, [],
			{"text": "*Henamarth* has an Action too: click him to look at the next encounter card. He'd be exhausted, though, and not quest. When you're done with everything, press PASS.", "targets": ["card:Henamarth Riversong"]},
			func(engine: GameEngine, _moment): return _is_ready_in_play(engine, "Henamarth Riversong")),
		Lesson.new(&"finish_planning", {"decision": &"action_window", "step": &"planning", "round": 2}, [],
			{"text": "*Gandalf* is neutral: any hero's coins pay for him, but he leaves when the round ends. While dragging, a right click changes who pays. Keeping *1 coin on Éowyn* for A Test of Will is a good idea too. PASS when you're done."}),
		Lesson.new(&"second_commit", {"decision": &"commit", "round": 2}, [],
			{"text": "Who quests? The staging area has 2 threat, plus the card about to be revealed. Remember to leave someone ready to *defend*, and someone to *attack*.", "targets": ["card:Forest Gate"]},
			func(engine: GameEngine, _moment): return not engine.state.engaged(0).is_empty()),
		Lesson.new(&"second_commit_free", {"decision": &"commit", "round": 2}, [],
			{"text": "Who quests? The staging area has 2 threat, plus the card about to be revealed. No enemy is on you, but one may still appear.", "targets": ["card:Forest Gate"]},
			func(engine: GameEngine, _moment): return engine.state.engaged(0).is_empty()),
		Lesson.new(&"treachery", {"event": &"card_moved", "to": GameState.Zone.SET_ASIDE, "card": "The Necromancer's Reach", "round": 2}, [
			{"title": "A treachery", "text": "It happens at once and is gone. *The Necromancer's Reach* deals 1 damage to each exhausted character: the ones you sent questing. Henamarth has only 1 hit point.", "targets": ["event_card"]},
		], {}, Callable(), [&"treachery"]),
		Lesson.new(&"test_of_will", {"decision": &"response", "round": 2}, [],
			{"text": "*A Test of Will* is an event: played from your hand for its effect, then discarded. This one cancels the treachery, for 1 of Éowyn's coins."},
			func(_engine: GameEngine, moment): return moment.context.get("trigger", &"") == &"when_revealed"),
		Lesson.new(&"explored", {"event": &"location_explored", "round": 2}, [
			{"title": "Explored!", "text": "Old Forest Road got the 3 progress it needed and is out of the way. What is left goes to the quest, and you may travel again.", "targets": ["event_card"]},
		], {}, func(engine: GameEngine, moment): return _is_card(engine, moment["card"], "Old Forest Road"), [&"explored"]),
		Lesson.new(&"second_defense", {"decision": &"defend", "round": 2}, [
			{"title": "The spider again", "text": "Its attack is back to 2, but it has a new shadow card. Leaving an attack *undefended* is risky: many shadows are worse then.", "targets": ["card:Forest Spider"]},
		], {}, func(engine: GameEngine, moment): return _is_card(engine, moment.context.get("enemy", -1), "Forest Spider")),
		Lesson.new(&"second_shadow", {"event": &"shadow_revealed", "card": "Dol Guldur Orcs", "round": 2}, [
			{"title": "A shadow effect", "text": "As a shadow card, Dol Guldur Orcs gives the attacker *+1 attack*, or *+3* if nobody defended.", "targets": ["event_card"]},
		], {}, Callable(), [&"shadow_effect"]),
		Lesson.new(&"hasty_stroke", {"decision": &"response", "round": 2}, [],
			{"text": "*Hasty Stroke* cancels a shadow effect, for 1 of Éowyn's coins."},
			func(_engine: GameEngine, moment): return moment.context.get("trigger", &"") == &"shadow"),
		Lesson.new(&"farewell", {"event": &"phase_started", "phase": GameState.Phase.REFRESH, "round": 2}, [
			{"title": "You know the game", "text": "Every round is like these two: plan, quest, travel, meet the enemies, fight, refresh.", "targets": ["track"]},
			{"title": "The rest is up to you", "text": "The game goes on, and now anything can happen. When something new comes up I'll explain it, *once*. The T key turns those tips off. Good luck!"},
		]),
	]

static func _is_card(engine: GameEngine, card_id: int, card_name: String) -> bool:
	return card_id >= 0 and engine.state.card(card_id).definition.name == card_name

static func _is_ready_in_play(engine: GameEngine, card_name: String) -> bool:
	var card := engine.find_in_play(card_name)
	return card != null and not card.exhausted
