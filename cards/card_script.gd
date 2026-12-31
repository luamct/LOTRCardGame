class_name CardScript
extends RefCounted

# Base class for card text. One script per card with non-trivial text lives in
# cards/scripts/<card_name>.gd (see CardScripts.file_name()). Override only the
# hooks the card uses; every hook gets the engine and the card the text is on.
#
# Effects that ask players something go through engine.select_cards(),
# engine.choose_option() or engine.choose_player(), which take a callback (losses and
# searches through engine.select_or_take(), which doesn't ask about a single card). Those
# questions are queued, so code written after them runs *before* the answer: put
# what depends on the answer in the callback, or schedule it with engine.later().

# False while the text is only partly implemented: the card is then left out of decks
func is_implemented() -> bool:
	return true

# ------------------------------------------------------------ Player cards

# Extra condition to play the card from hand, on top of cost and timing
func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return true

# Events: the effect, after the cost was paid
func play(_engine: GameEngine, _card: CardState) -> void:
	pass

# Attachments: the cards it can be attached to
func attach_targets(_engine: GameEngine, _card: CardState) -> Array[CardState]:
	return []

# Names of the Action abilities the card can use right now; empty if none
func get_actions(_engine: GameEngine, _card: CardState) -> PackedStringArray:
	return PackedStringArray()

func activate(_engine: GameEngine, _card: CardState, _action: String) -> void:
	pass

# The actions `player` may use on this card. Only its controller, with get_actions, unless
# the text lets any player trigger it ("each player may…"): then override this and
# activate_by, which say who acts
func get_actions_for(engine: GameEngine, card: CardState, player: int) -> PackedStringArray:
	return get_actions(engine, card) if player == card.controller else PackedStringArray()

func activate_by(engine: GameEngine, card: CardState, action: String, _player: int) -> void:
	activate(engine, card, action)

# Responses: whether this card can answer `trigger` (with its context), and the
# effect. Works for events in hand (the engine pays the cost) and for cards in play
# (the effect pays its own cost, such as exhausting the card). Triggers and their
# context are listed at GameEngine.trigger()
func responds_to(_engine: GameEngine, _card: CardState, _trigger: StringName, _context: Dictionary) -> bool:
	return false

func respond(_engine: GameEngine, _card: CardState, _context: Dictionary) -> void:
	pass

# For a response that asks the player to choose something, instead of `respond`: the choice,
# from engine.card_choice() or engine.option_choice(), whose callback is the effect. The
# engine asks it once, with "Don't use" among the answers, so using the response and
# choosing are a single question. Null when there is nothing to choose
func response_choice(_engine: GameEngine, _card: CardState, _context: Dictionary) -> Decision:
	return null

# What the response does, for the question put to the player, without the final "?"
# ("Spend 1 resource to ready him"). Empty asks "Use <card>?" or "Play <card>?"
func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return ""

# The response costs nothing and is not worth declining: the table accepts it by itself,
# except under full control (Decision.automatic) or when response_choice leaves more than
# one thing to choose
func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return false

# Extra rule on how the card is paid for (Thicket of Spears), given {hero_id: amount}
func valid_payment(_engine: GameEngine, _card: CardState, _payment: Dictionary) -> bool:
	return true

# Where the card goes instead of its discard pile (Banks of the Anduin, objectives), or
# -1 to be discarded as usual
func discard_destination(_engine: GameEngine, _card: CardState) -> int:
	return -1

# The players must travel here when there is no active location (The East Bight)
func must_travel_to(_engine: GameEngine, _card: CardState) -> bool:
	return false

# The character may attack an enemy in the staging area when it attacks alone (Dúnhere)
func attacks_into_staging(_engine: GameEngine, _card: CardState) -> bool:
	return false

# A response from the hand that puts the card into play instead of playing it (Brok
# Ironfist): no cost is paid, and `respond` puts it into play
func enters_play_as_response() -> bool:
	return false

# ------------------------------------------------------------ Encounter and quest cards

# Quest cards: side A setup instructions
func setup(_engine: GameEngine, _card: CardState) -> void:
	pass

# Encounter cards when revealed, quest cards when their side B is revealed
func when_revealed(_engine: GameEngine, _card: CardState) -> void:
	pass

# `attack` holds "enemy", "player", "defender" (CardState or null) and "undefended"
func shadow(_engine: GameEngine, _card: CardState, _attack: Dictionary) -> void:
	pass

# Locations: whether the travel cost can be paid, and paying it
func can_travel(_engine: GameEngine, _card: CardState) -> bool:
	return true

func pay_travel_cost(_engine: GameEngine, _card: CardState) -> void:
	pass

func after_travel(_engine: GameEngine, _card: CardState) -> void:
	pass

func after_explored(_engine: GameEngine, _card: CardState) -> void:
	pass

func after_engaged(_engine: GameEngine, _card: CardState, _player: int) -> void:
	pass

func when_attacks(_engine: GameEngine, _card: CardState, _attack: Dictionary) -> void:
	pass

func after_attacks(_engine: GameEngine, _card: CardState, _attack: Dictionary) -> void:
	pass

# Quest cards: return true when the card handled what comes after its defeat
func on_defeated(_engine: GameEngine, _card: CardState) -> bool:
	return false

# ------------------------------------------------------------ Any card in play

# Forced reactions to a trigger, with no choice (see GameEngine.trigger()). Hooks such
# as after_travel are about the card's own text; this one is for reacting to others
func on_trigger(_engine: GameEngine, _card: CardState, _trigger: StringName, _context: Dictionary) -> void:
	pass

func end_of_round(_engine: GameEngine, _card: CardState) -> void:
	pass

# Runs before cards ready in the refresh phase; engine.keep_exhausted(card) stops one from readying
func before_refresh(_engine: GameEngine, _card: CardState) -> void:
	pass

# Called for every card in play after any card is destroyed or explored
func after_card_left_play(_engine: GameEngine, _card: CardState, _gone: CardState) -> void:
	pass

# Constant abilities. Added to `target`'s `stat` while this card is in play
func modify_stat(_engine: GameEngine, _card: CardState, _target: CardState, _stat: StringName) -> int:
	return 0

# Constant abilities that give `target` a trait while this card is in play (Steward of
# Gondor). Read through engine.has_trait()
func grants_trait(_engine: GameEngine, _card: CardState, _target: CardState, _trait_name: String) -> bool:
	return false

# Constant abilities that forbid something: &"draw" (target is a player index),
# &"attack" (an enemy), &"defeat_stage" (a quest card)
func prevents(_engine: GameEngine, _card: CardState, _what: StringName, _target: Variant) -> bool:
	return false
