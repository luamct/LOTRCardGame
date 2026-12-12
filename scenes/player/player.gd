class_name Player
extends Node3D

# One player's side of the table: deck, hand fan, hero and ally areas and the
# threat counter. Shows what the engine says; holds no rules.

@export var decklist: DeckList

@onready var heroes_area: PlayArea = $HeroesArea
@onready var allies_area: PlayArea = $AlliesArea
@onready var ui_threat: Label = $UI.find_child("ThreatValue")
@onready var camera: Camera3D = %Camera3D
@onready var deck: Deck = $Deck

@export_group("Hand")
@onready var drop_to_play_marker = %DropToPlayMarker
@onready var dragging_surface_collision = %DraggingSurface/CollisionShape3D
@onready var cards_container = %CardsContainer

# How much each card is not covered by the neighbouring ones (as a percentage of its width)
@export var card_spacing: float = 0.5

@export var max_card_height: float
@export var cards_height_curve: Curve

@export var max_card_rotation: float = -4
@export var cards_rotation_curve: Curve

const DRAW_DURATION := 0.5

var hand_cards: Array[Card]
var discard_pile: Node3D

func _ready():
	assert(decklist)
	dragging(false)
	discard_pile = Node3D.new()
	discard_pile.name = "DiscardPile"
	add_child(discard_pile)
	discard_pile.position = deck.position + Vector3(6, 0, 0)

# Flies the card from the deck into the hand. Returns how long the caller should
# wait before the next animation.
func add_to_hand(card: Card) -> float:
	card.reparent(cards_container, true)
	card.zone = Card.Zone.HAND

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(card, "position", Vector3(7.5, 0, -8), DRAW_DURATION)
	tween.tween_property(card, "rotation_degrees", Vector3.ZERO, DRAW_DURATION)
	tween.tween_callback(func():
		hand_cards.append(card)
		adjust_cards_in_hand()
	).set_delay(DRAW_DURATION + 0.2)
	return 0.2

func remove_from_hand(card: Card):
	hand_cards.erase(card)
	adjust_cards_in_hand()

func area_for(card: Card) -> PlayArea:
	return heroes_area if card.data.type == "Hero" else allies_area

func add_to_discard(card: Card):
	card.reparent(discard_pile, true)
	card.zone = Card.Zone.DISCARD
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(card, "position", Vector3(0, 0.02 * discard_pile.get_child_count(), 0), 0.3)
	tween.tween_property(card, "rotation_degrees", Vector3.ZERO, 0.3)

func adjust_cards_in_hand():
	if hand_cards.size() == 0:
		return

	var card_width = hand_cards[0].width
	var card_height = hand_cards[0].height
	var n: int = hand_cards.size()

	var offset = (n - 1) * (card_width * card_spacing) * 0.5

	# When there are more than 6 cards, we need to squeeze them more
	var height_curve_step = min(0.1, 0.5/max(n - 1, 1))
	for i in n:
		var card = hand_cards[i]
		var x_index = 0.5 + (1 + 2*i - n) * height_curve_step

		var tween: Tween = create_tween().set_parallel(true)
		var new_position: Vector3 = Vector3(
			card_width * card_spacing * i - offset,
			i * 0.01,
			- cards_height_curve.sample(x_index) * max_card_height * card_height
		)
		tween.tween_property(card, "position", new_position, 0.1)

		var middle = (n - 1) * 0.5
		tween.tween_property(card, "rotation_degrees:y", (i - middle) * max_card_rotation, 0.1)

func set_threat(value: int):
	ui_threat.text = str(value)

func dragging(enabled: bool):
	dragging_surface_collision.disabled = !enabled
