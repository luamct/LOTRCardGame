class_name TutorialLessons
extends RefCounted

# What the tutorial says, in order. The cards come in the order of
# assets/resources/openings/tutorial.tres, so the two rounds always go the same way:
# every decision has one answer. Travel is left out of the first (a task with "skip").
# After them the game goes on by itself, with the first-time tips (FirstTips).
#
# tools/tutorial_run.gd plays all of it on the real table, and tests/ui/test_tutorial.gd
# checks the rounds against the rules: numbers written here have to be true.

const GUIDED_ROUNDS := 2

# Where things are printed on a card, as fractions of its width and height, measured on
# the scans of the cards shown here: the number with its symbol, or its whole medallion
const WILLPOWER := Rect2(0.128, 0.171, 0.13, 0.06)
const ATTACK := Rect2(0.128, 0.247, 0.13, 0.06)
const DEFENSE := Rect2(0.128, 0.326, 0.13, 0.066)
const HIT_POINTS := Rect2(0.112, 0.456, 0.16, 0.114)
const COST := Rect2(0.116, 0.028, 0.155, 0.146)
const SPHERE := Rect2(0.04, 0.875, 0.15, 0.11)
# What kind of card it is, at the bottom: of the players' and of the encounter deck's
const TYPE := Rect2(0.3, 0.918, 0.4, 0.06)
const ENCOUNTER_TYPE := Rect2(0.3, 0.906, 0.4, 0.06)
# The attachment's label is printed a little higher
const ATTACHMENT_TYPE := Rect2(0.3, 0.909, 0.4, 0.06)
# From the line with the skull down, which moves with the text above it
const SPIDER_SHADOW := Rect2(0.07, 0.757, 0.87, 0.138)
const ORCS_SHADOW := Rect2(0.07, 0.779, 0.87, 0.123)
const ENGAGEMENT := Rect2(0.11, 0.046, 0.15, 0.08)

static func all() -> Array[Lesson]:
	var lessons: Array[Lesson] = []
	lessons.append_array(_introduction())
	lessons.append_array(_first_round())
	lessons.append_array(_second_round())
	return lessons

static func _introduction() -> Array[Lesson]:
	return [Lesson.new(&"welcome", {"event": &"setup_finished"}, [
		{"title": "Welcome to Mirkwood", "text": "You lead 3 heroes through the forest. The *encounter deck* is your enemy.", "targets": ["encounter_deck"]},
		{"title": "How you win", "text": "This is your *quest*. Put 8 progress on it to finish this stage. Finish the last stage and you win.", "targets": ["quest"]},
		{"title": "How you lose", "text": "This is your *threat*: how much the Enemy has noticed you. It rises every round, and *at 50 you lose*.", "targets": ["threat"]},
		{"title": "Your heroes", "text": "They start on the table and do everything: they pay for your cards, quest, defend and attack. You also lose if all your heroes die.", "targets": ["heroes"]},
		{"title": "Willpower", "text": "How much a character adds to the *quest*. Éowyn's 4 is outstanding.", "picture": "Éowyn", "spot": WILLPOWER},
		{"title": "Attack", "text": "The damage a character deals when *attacking* an enemy.", "picture": "Éowyn", "spot": ATTACK},
		{"title": "Defense", "text": "How much damage a character stops when *defending*.", "picture": "Éowyn", "spot": DEFENSE},
		{"title": "Hit points", "text": "A character with this much damage is destroyed. Damage stays from one round to the next.", "picture": "Éowyn", "spot": HIT_POINTS},
	])]

static func _first_round() -> Array[Lesson]:
	return [
		Lesson.new(&"resources", {"event": &"phase_started", "phase": GameState.Phase.PLANNING, "round": 1}, [
			{"title": "A new round", "text": "Every round starts the same way: each hero gets *1 resource*, and you draw *1 card*.", "targets": ["coins", "deck"]},
			{"title": "The phases", "text": "Then the round goes through each phase. We start at *Planning*, when you play cards.", "targets": ["track"]},
			{"title": "Allies", "text": "The bottom of a card tells its type. An *ally* is one more character: he quests, defends and attacks like a hero. Allies are played only in *Planning*.", "picture": "Henamarth Riversong", "spot": TYPE},
			{"title": "Cost", "text": "Henamarth costs *1* resource.", "picture": "Henamarth Riversong", "spot": COST},
			{"title": "Spheres", "text": "And it has to come from a hero of his sphere. Beravor's is *Lore*, in green like him, and she has 1.", "picture": "Beravor", "spot": SPHERE},
		]),
		Lesson.new(&"play_ally", {"decision": &"action_window", "step": &"planning", "round": 1}, [],
			{"text": "*Drag Henamarth Riversong* from your hand onto the table.", "targets": ["card:Henamarth Riversong"],
				"allow": {"play": "Henamarth Riversong"}, "why": "Later! Let's start by playing Henamarth Riversong."},
			func(engine: GameEngine, _moment): return engine.find_in_zone("Henamarth Riversong", GameState.Zone.HAND, 0) != null),
		Lesson.new(&"end_planning", {"decision": &"action_window", "step": &"planning", "round": 1}, [
			{"title": "He's with you", "text": "Henamarth stays on the table and helps every round. *Unspent coins* stay for the next rounds.", "targets": ["card:Henamarth Riversong", "coins"]},
			{"title": "Attachments", "text": "You hold two more types of card. An *attachment* goes on a character and stays there, making them better. Like allies, it's played only in *Planning*.", "picture": "Steward of Gondor", "spot": ATTACHMENT_TYPE},
			{"title": "Events", "text": "An *event* does what it says once, and is discarded. It isn't tied to Planning, its text tells when: *Action*, whenever the game lets you act, or *Response*, right after what it describes.", "picture": "A Test of Will", "spot": TYPE},
			], {"text": "You can't pay for more this round. Press *PASS* to move on. The Space bar does it too.", "targets": ["button"],
				"allow": {"pass": true}, "why": "Not this round. Press PASS to move on to the quest."},
			func(engine: GameEngine, _moment): return engine.find_in_zone("Henamarth Riversong", GameState.Zone.PLAY_AREA, 0) != null),
		Lesson.new(&"commit", {"decision": &"commit", "round": 1}, [
			{"title": "The quest", "text": "This is the *staging area*, the dangers ahead. Each card there has a threat number: the spider's 2 and the road's 1 make *3*.", "targets": ["card:Forest Spider", "card:Old Forest Road"]},
			{"title": "Willpower against threat", "text": "Send characters to advance on the *quest* by exceeding the current threat.",
				"outcomes": [
					{"more": "Willpower", "less": "Threat", "then": "Progress on the quest", "good": true},
					{"more": "Threat", "less": "Willpower", "then": "Your threat increases", "good": false},
				], "targets": ["heroes", "allies", "card:Forest Spider", "card:Old Forest Road"]},
			{"title": "The hard choice", "text": "But beware, after you commit your heroes, *one more encounter card* is revealed per player. This is the heart of the game."},
			], {"text": "Click *Éowyn* and *Henamarth*, then *CONFIRM*. Beravor and Théodred stay behind, to face the spider.",
				"targets": ["card:Éowyn", "card:Henamarth Riversong", "button"],
				"allow": {"cards": ["Éowyn", "Henamarth Riversong"]}, "why": "Send Éowyn and Henamarth: keep Beravor to defend and Théodred to attack."}),
		Lesson.new(&"encounter_cards", {"event": &"encounter_revealed", "round": 1}, [
			{"title": "The encounter deck", "text": "Now its top card is *revealed*. It can be one of three types.", "targets": ["encounter_deck"]},
			{"title": "Enemies", "text": "An *enemy* waits in the staging area, adding its threat, until it comes to fight you.", "picture": "Forest Spider", "spot": ENCOUNTER_TYPE},
			{"title": "Locations", "text": "A *location* also stays there adding its threat, until you travel to it.", "picture": "Old Forest Road", "spot": ENCOUNTER_TYPE},
			{"title": "Treacheries", "text": "A *treachery* doesn't stay: what it says happens at once, and it's discarded. Let's see what comes...", "picture": "The Necromancer's Reach", "spot": ENCOUNTER_TYPE},
		]),
		Lesson.new(&"staging", {"event": &"card_moved", "to": GameState.Zone.STAGING_AREA, "phase": GameState.Phase.QUEST, "round": 1}, [
			{"title": "Staging", "text": "A location: another *Old Forest Road*, with 1 threat. Now the staging area adds up to *4*.", "targets": ["event_card"]},
		]),
		Lesson.new(&"progress", {"event": &"progress_changed", "phase": GameState.Phase.QUEST, "round": 1}, [
			{"title": "Progress!", "text": "5 against 4: *1 progress* on the quest. It's a start.", "targets": ["quest"]},
		]),
		Lesson.new(&"travel_later", {"event": &"phase_started", "phase": GameState.Phase.TRAVEL, "round": 1}, [
			{"title": "Travel, later", "text": "This is the *Travel* phase. We'll skip it for now and see it next round. On to the *Encounter* phase.", "targets": ["track"]},
		]),
		Lesson.new(&"no_travel_yet", {"decision": &"travel", "round": 1}, [], {"text": "", "skip": []}),
		Lesson.new(&"engagement", {"decision": &"optional_engage", "round": 1}, [
			{"title": "Encounter", "text": "The number at the top of an enemy is its *engagement cost*. When your threat reaches it, the enemy comes for you.", "picture": "Forest Spider", "spot": ENGAGEMENT},
			{"title": "It has seen you", "text": "Your threat is 27, and the spider needs only 25. With low threat, enemies like it would stay away.", "targets": ["threat", "card:Forest Spider"]},
			], {"text": "You could engage it by choice, but it's coming anyway. Press *NONE*.", "targets": ["button"],
				"allow": {"cards": []}, "why": "No need: it's coming by itself. Press NONE."}, Callable(), [&"enemy_waits"]),
		Lesson.new(&"shadows", {"decision": &"action_window", "step": &"after_shadows", "round": 1}, [
			{"title": "Combat", "text": "The spider is on you, and its text gives it +1 attack this round: *3* now, in green.", "targets": ["card:Forest Spider"]},
			{"title": "Shadow cards", "text": "Each attacking enemy also gets a card from the encounter deck, *face down*. It's turned up during the attack, and may make it worse.", "targets": ["shadows"]},
			{"title": "The shadow section", "text": "They are the same encounter cards. Many have this second part, below the line with the skull: the *shadow effect*. It counts only when the card is dealt as a shadow, and then the rest of the card doesn't.", "picture": "Forest Spider", "spot": SPIDER_SHADOW},
			], {"text": "The game stops here in case you want to act before the attacks. Press *PASS*.", "targets": ["button"],
				"allow": {"pass": true}, "why": "Save your strength. Press PASS."}),
		Lesson.new(&"defend", {"decision": &"defend", "round": 1}, [
			{"title": "Exhausted", "text": "Éowyn and Henamarth turned sideways to quest: they are *exhausted*, and can't defend or attack this round. That's the trade-off: whoever goes on the quest isn't here to fight.", "targets": ["card:Éowyn", "card:Henamarth Riversong"]},
			{"title": "Defending", "text": "You may *exhaust* a character to defend it. They take the enemy's attack minus their defense. With no defender, a hero takes it *all*, but we'll see why that's very risky.", "targets": ["card:Forest Spider"]},
			], {"text": "Rest the mouse on *Beravor*: the box at the right tells how it would end. Then click to defend with her.", "targets": ["card:Beravor", "action"],
				"allow": {"cards": ["Beravor"]}, "why": "Beravor is the one to defend: 2 defense, and 4 hit points."}),
		Lesson.new(&"first_shadow", {"event": &"shadow_revealed", "round": 1}, [
			{"title": "The shadow is turned up", "text": "*Dol Guldur Orcs*, an enemy, but here only its shadow effect matters: *+1 attack* for the spider. With no defender it would be +3!", "picture": "Dol Guldur Orcs", "spot": ORCS_SHADOW},
		], {}, Callable(), [&"shadow_effect"]),
		Lesson.new(&"attack", {"decision": &"attack_target", "round": 1}, [
			{"title": "Your turn to strike", "text": "3 attack, +1 from the shadow, against 2 defense: Beravor took *2 damage*. Now your ready characters may attack, together if there are several. Their attack minus the enemy's defense is the damage.", "targets": ["card:Beravor"]},
			], {"text": "Click the *Forest Spider*.", "targets": ["card:Forest Spider"],
				"allow": {"cards": ["Forest Spider"]}, "why": "Click the Forest Spider to attack it."}),
		Lesson.new(&"first_attacker", {"decision": &"attackers", "round": 1}, [],
			{"text": "Now choose who attacks it. *Théodred* is the only one ready: click him.", "targets": ["card:Théodred"],
				"allow": {"cards": ["Théodred"]}, "why": "Théodred is the one ready to attack: click him."}),
		Lesson.new(&"refresh", {"event": &"phase_started", "phase": GameState.Phase.REFRESH, "round": 1}, [
			{"title": "It's still alive", "text": "The spider took 1 damage and has *3 hit points left*. It stays in front of you, and will attack again next round.", "targets": ["card:Forest Spider"]},
			{"title": "Refresh", "text": "At the end of the round everyone *readies*, and your threat goes up by *1*. Time is always against you.", "targets": ["threat", "heroes"]},
		]),
	]

# The second round shows what the first left out: attachments, actions, responses, events,
# a treachery and travel. Everything in it leads to the spider's end
static func _second_round() -> Array[Lesson]:
	return [
		Lesson.new(&"second_round", {"event": &"phase_started", "phase": GameState.Phase.PLANNING, "round": 2}, [
			{"title": "Round 2", "text": "One more coin for each hero: Théodred and Éowyn have *2* now. Time for some attachments. This round the spider goes down.", "targets": ["coins"]},
		]),
		Lesson.new(&"steward", {"decision": &"action_window", "step": &"planning", "round": 2}, [],
			{"text": "Drag *Steward of Gondor* onto the table. Théodred pays for it with his 2 Leadership resources.", "targets": ["card:Steward of Gondor"],
				"allow": {"play": "Steward of Gondor"}, "why": "First, Steward of Gondor: it pays for the rest."},
			func(engine: GameEngine, _moment): return engine.find_in_zone("Steward of Gondor", GameState.Zone.HAND, 0) != null),
		Lesson.new(&"steward_host", {"decision": &"attach_target", "round": 2}, [],
			{"text": "Now choose who gets it. Click *Éowyn*: you hold good cards of her sphere, *Spirit*, in blue.", "targets": ["card:Éowyn"],
				"allow": {"cards": ["Éowyn"]}, "why": "Give it to Éowyn: the cards you want to play now are Spirit, like her."},
			func(engine: GameEngine, moment): return _is_card(engine, moment.context.get("card", -1), "Steward of Gondor")),
		Lesson.new(&"steward_use", {"decision": &"action_window", "step": &"planning", "round": 2}, [
			{"title": "Actions", "text": "Cards on the table with an *Action* are used by clicking them, whenever the game lets you act. They glow when you can.", "targets": ["card:Steward of Gondor"]},
			], {"text": "Click *Steward of Gondor*: it exhausts, and Éowyn gets 2 resources. You can do it every round!", "targets": ["card:Steward of Gondor"],
				"allow": {"activate": "Steward of Gondor"}, "why": "Click Steward of Gondor, under Éowyn, to get 2 resources."},
			func(engine: GameEngine, _moment): return _is_ready_in_play(engine, "Steward of Gondor")),
		Lesson.new(&"courage", {"decision": &"action_window", "step": &"planning", "round": 2}, [],
			{"text": "Éowyn has 4 resources. Spend 2: drag *Unexpected Courage* onto the table.", "targets": ["card:Unexpected Courage"],
				"allow": {"play": "Unexpected Courage"}, "why": "Play Unexpected Courage: it'll win the fight."},
			func(engine: GameEngine, _moment): return engine.find_in_zone("Unexpected Courage", GameState.Zone.HAND, 0) != null),
		Lesson.new(&"courage_host", {"decision": &"attach_target", "round": 2}, [],
			{"text": "It can ready its hero once a round. Click *Beravor*: she'll defend *and* attack.", "targets": ["card:Beravor"],
				"allow": {"cards": ["Beravor"]}, "why": "Give it to Beravor, who will defend and then attack."},
			func(engine: GameEngine, moment): return _is_card(engine, moment.context.get("card", -1), "Unexpected Courage")),
		Lesson.new(&"second_pass", {"decision": &"action_window", "step": &"planning", "round": 2}, [],
			{"text": "Éowyn keeps 2 resources. It's wise to save some for the events in your hand. Press *PASS*.", "targets": ["button"],
				"allow": {"pass": true}, "why": "Save the rest: you'll need it soon. Press PASS."}),
		Lesson.new(&"second_commit", {"decision": &"commit", "round": 2}, [
			{"title": "The quest again", "text": "The spider is with you now, so it's out of the staging area: only the two roads are left, with *2* threat. Plus the card about to be revealed.", "targets": ["staging"]},
			], {"text": "Click *Éowyn*, *Théodred* and *Henamarth*, then *CONFIRM*. Beravor stays to defend.",
				"targets": ["card:Éowyn", "card:Théodred", "card:Henamarth Riversong", "button"],
				"allow": {"cards": ["Éowyn", "Théodred", "Henamarth Riversong"]}, "why": "Send Éowyn, Théodred and Henamarth, and keep Beravor to defend."}),
		Lesson.new(&"theodred", {"decision": &"theodred", "round": 2}, [
			{"title": "Responses", "text": "Some cards say *Response*: something you may do right after the moment they describe. When Théodred quests, one of the heroes on the quest gets 1 resource.", "targets": ["stack"]},
			], {"text": "Give it to *Théodred* himself, who spent all of his.", "targets": ["card:Théodred"],
				"allow": {"cards": ["Théodred"]}, "why": "Éowyn has enough. Give it to Théodred."}),
		Lesson.new(&"treachery", {"event": &"card_moved", "to": GameState.Zone.SET_ASIDE, "card": "The Necromancer's Reach", "round": 2}, [
			{"title": "A treachery!", "text": "*The Necromancer's Reach* deals 1 damage to each exhausted character: all those you sent questing. Henamarth has only 1 hit point.", "targets": ["event_card"]},
		], {}, Callable(), [&"treachery"]),
		Lesson.new(&"test_of_will", {"decision": &"response", "round": 2}, [
			{"title": "Not today", "text": "This is the moment *A Test of Will* waits for. It's an event with a *Response*: it cancels what a card does when it's revealed, for 1 of Éowyn's resources.", "targets": ["stack"]},
			], {"text": "Cards that can respond glow. Click *A Test of Will* in your hand to play it.", "targets": ["card:A Test of Will"],
				"allow": {"respond": "A Test of Will"}, "why": "Click A Test of Will, or Henamarth dies."},
			func(_engine: GameEngine, moment): return moment.context.get("trigger", &"") == &"when_revealed"),
		Lesson.new(&"second_resolving", {"decision": &"action_window", "step": &"after_staging", "round": 2}, [],
			{"text": "Cancelled, and everyone is fine. 6 willpower against 2 threat: press *PASS*.", "targets": ["button"],
				"allow": {"pass": true}, "why": "You're winning this one. Press PASS."}),
		Lesson.new(&"second_progress", {"event": &"progress_changed", "phase": GameState.Phase.QUEST, "round": 2}, [
			{"title": "Great progress", "text": "*4 more*: the quest has 5 of the 8 it needs.", "targets": ["quest"]},
		]),
		Lesson.new(&"travel", {"decision": &"travel", "round": 2}, [
			{"title": "Travel", "text": "Now you may travel to *one location*. It leaves the staging area, so its threat stops counting. In exchange, progress goes to it first, until it is *explored*. Until then, you can't travel to another.", "targets": ["card:Old Forest Road"]},
			], {"text": "Click an *Old Forest Road* to travel there.", "targets": ["card:Old Forest Road"],
				"allow": {"cards": ["Old Forest Road"]}, "why": "Travel to Old Forest Road: it helps you as you arrive."}, Callable(), [&"no_travel"]),
		Lesson.new(&"ready", {"decision": &"ready_character", "round": 2}, [
			{"title": "A welcome rest", "text": "Old Forest Road *readies* one character: an exhausted one stands up again, as if they hadn't quested.", "targets": ["active_location"]},
			], {"text": "Ready *Théodred*, so he can fight.", "targets": ["card:Théodred"],
				"allow": {"cards": ["Théodred"]}, "why": "Théodred has the best attack of them. Ready him."}),
		Lesson.new(&"second_shadows", {"decision": &"action_window", "step": &"after_shadows", "round": 2}, [
			{"title": "The spider again", "text": "Its attack is back to *2*, the same as Beravor's defense. But it has a new shadow card.", "targets": ["card:Forest Spider", "shadows"]},
			], {"text": "Nothing to do before the attack. Press *PASS*.", "targets": ["button"],
				"allow": {"pass": true}, "why": "Keep Unexpected Courage for after the attack. Press PASS."}),
		Lesson.new(&"second_defense", {"decision": &"defend", "round": 2}, [],
			{"text": "Defend with *Beravor* again.", "targets": ["card:Beravor"],
				"allow": {"cards": ["Beravor"]}, "why": "Beravor defends better, and she can get ready again."}),
		Lesson.new(&"second_shadow", {"event": &"shadow_revealed", "round": 2}, [
			{"title": "No shadow this time", "text": "*Mountains of Mirkwood* has no shadow section, so nothing happens. You never know until it's turned up.", "targets": ["event_card"]},
		]),
		Lesson.new(&"courage_use", {"decision": &"action_window", "step": &"after_enemy_attacks", "round": 2}, [
			{"title": "Between the attacks", "text": "No damage! Beravor is exhausted for having defended, but your attack comes next, and here you may act.", "targets": ["card:Beravor"]},
			], {"text": "Click *Unexpected Courage*, under Beravor, to ready her.", "targets": ["card:Unexpected Courage"],
				"allow": {"activate": "Unexpected Courage"}, "why": "Click Unexpected Courage, under Beravor, to ready her."},
			func(engine: GameEngine, _moment): return _is_ready_in_play(engine, "Unexpected Courage")),
		Lesson.new(&"second_attack", {"decision": &"attack_target", "round": 2}, [],
			{"text": "Now strike! Click the *Forest Spider*.", "targets": ["card:Forest Spider"],
				"allow": {"cards": ["Forest Spider"]}, "why": "Click the Forest Spider to attack it."}),
		Lesson.new(&"attackers", {"decision": &"attackers", "round": 2}, [],
			{"text": "Attack with both: click *Théodred* and *Beravor*, then *CONFIRM*. 4 attack against 1 defense is 3 damage, just what it has left.",
				"targets": ["card:Théodred", "card:Beravor", "button"],
				"allow": {"cards": ["Théodred", "Beravor"]}, "why": "It takes both of them: click Théodred and Beravor."}),
		Lesson.new(&"farewell", {"event": &"phase_started", "phase": GameState.Phase.REFRESH, "round": 2}, [
			{"title": "The spider is dead", "text": "And you know the game! Every round is like these two: plan, quest, travel, meet the enemies, fight, refresh.", "targets": ["track"]},
			{"title": "Changed your mind?", "text": "*Ctrl+Z* (*Cmd+Z* on a Mac) takes back your last choice, as many times as you want. Try things out."},
			{"title": "The rest is up to you", "text": "The game goes on, and from here *you decide*. When something new comes up I'll explain it, *once*. The T key turns those tips off. Good luck!"},
		]),
	]

static func _is_card(engine: GameEngine, card_id: int, card_name: String) -> bool:
	return card_id >= 0 and engine.state.card(card_id).definition.name == card_name

static func _is_ready_in_play(engine: GameEngine, card_name: String) -> bool:
	var card := engine.find_in_play(card_name)
	return card != null and not card.exhausted
