class_name Player
extends Node3D

# One player's side of the table: deck, hand fan, hero and ally areas and the
# threat counter. Shows what the engine says; holds no rules.

@export var decklist: DeckList

@onready var heroes_area: PlayArea = $HeroesArea
@onready var allies_area: PlayArea = $AlliesArea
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
# Where a drawn card is shown before it joins the hand, for how long, and how far above
# the hand it lies
const DRAW_SPOT := Vector3(7.5, 0, -8)
const DRAW_HOLD := 0.2
const DRAW_CLEARANCE := 0.3
# Collision layer of the cards' Area3D (the scene default)
const CARDS_LAYER := 1

var hand_cards: Array[Card]
# The order the player gave the hand by dragging, as card ids. The core knows nothing of
# it. Static, so it survives the reload of an undo. Cards that left the hand stay listed:
# one that an undo brings back returns to its place
static var _order: Array[int] = []
static var _order_seed := 0
# Drawn, on their way to the hand. Each lies above the ones before it
var _arriving: Array[Card] = []
const HAND_LAYER := 0.03
# The hand hangs below the screen's edge, which cuts the highest card (the middle of the
# fan) just past its art, this far down the card (the art ends at about 0.56 on the
# scans); the outer cards, lower, lose some art
const HAND_CUT := 0.59
# The hand card under the mouse, picked by column so overlapping corners never compete
var _focused: Card
var discard_pile: Node3D
# The threat, top left of the screen
var threat_dial := ThreatDial.new()

func _ready():
	assert(decklist)
	dragging(false)
	discard_pile = Node3D.new()
	discard_pile.name = "DiscardPile"
	add_child(discard_pile)
	discard_pile.position = deck.position + Vector3(-6, 0, 0)
	threat_dial.name = "ThreatDial"
	threat_dial.position = Vector2(20, 14)
	$UI.add_child(threat_dial)

# Flies the card from the deck into the hand. Returns how long the caller should
# wait before the next animation.
func add_to_hand(card: Card) -> float:
	if card.get_parent() != null:
		card.reparent(cards_container, true)
	else:
		# Created straight into the hand: it comes off the deck like a drawn card
		cards_container.add_child(card)
		card.global_position = deck.global_position
	card.zone = Card.Zone.HAND

	var layer := (hand_cards.size() + _arriving.size()) * HAND_LAYER + DRAW_CLEARANCE
	_arriving.append(card)
	card.fly_to_hand(DRAW_SPOT + Vector3.UP * layer, camera.position, DRAW_DURATION).tween_callback(func():
		_arriving.erase(card)
		if card.zone == Card.Zone.HAND and card not in hand_cards:
			_order.erase(card.card_id)
			_put_in_place(card)
			adjust_cards_in_hand()
	).set_delay(DRAW_DURATION + DRAW_HOLD)
	return 0.2

# Straight into the hand, with no flight from the deck: the table is being rebuilt, or
# the card was never really played (`keep_place`: it goes back from where it is)
func add_to_hand_now(card: Card, keep_place: bool = false):
	if card.get_parent():
		card.reparent(cards_container, keep_place)
	else:
		cards_container.add_child(card)
	card.zone = Card.Zone.HAND
	_put_in_place(card)
	adjust_cards_in_hand()

# The order kept belongs to one game: another one starts afresh
static func keep_order_for(game_seed: int):
	if game_seed != _order_seed:
		_order.clear()
	_order_seed = game_seed

# Into the hand where the order has it, or last if the order doesn't know it
func _put_in_place(card: Card):
	hand_cards.erase(card)
	hand_cards.insert(_place_of(card), card)

func _place_of(card: Card) -> int:
	if card.card_id not in _order:
		_order.append(card.card_id)
	var rank := _order.find(card.card_id)
	var others := hand_cards.filter(func(other: Card): return other != card)
	for i in others.size():
		if _order.find(others[i].card_id) > rank:
			return i
	return others.size()

# A card dragged along the hand takes the place under the mouse, and the others make room.
# Over the table (`over_table`) its own place waits for it, in case it isn't played
func drag_through_hand(card: Card, screen_position: Vector2, over_table: bool):
	var from := hand_cards.find(card)
	if from < 0:
		return
	var to := _place_of(card) if over_table else _column_at(screen_position)
	if to < 0 or to == from:
		return
	hand_cards.remove_at(from)
	hand_cards.insert(to, card)
	adjust_cards_in_hand()

# The card was let go in the hand: the place it has now is its own
func settle_in_hand(card: Card):
	var index := hand_cards.find(card)
	if index >= 0 and index != _place_of(card):
		_order.erase(card.card_id)
		if index + 1 < hand_cards.size():
			_order.insert(_order.find(hand_cards[index + 1].card_id), card.card_id)
		else:
			_order.insert(_order.find(hand_cards[index - 1].card_id) + 1, card.card_id)
	adjust_cards_in_hand()

func remove_from_hand(card: Card):
	hand_cards.erase(card)
	_arriving.erase(card)
	if card == _focused:
		_focused = null
	card.drop_hand_focus()
	adjust_cards_in_hand()

func _input(event: InputEvent):
	if event is InputEventMouseMotion and not ScenarioUI.table_is_covered():
		_update_focus(event.position)

func _update_focus(screen_position: Vector2):
	if is_instance_valid(_focused) and _focused.state == Card.State.DRAGGING:
		return
	var card := _hand_card_at(screen_position)
	if is_instance_valid(_focused) and _focused != card:
		_focused.set_hand_focus(false)
	_focused = card
	if card != null:
		card.set_hand_focus(true)

# The cards' own boxes say whether the mouse is on the hand at all. Which card it is
# comes from the column: each card owns the strip of it left uncovered by the next one
# (the one to its right lies on top), and the last card owns the whole of its width
func _hand_card_at(screen_position: Vector2) -> Card:
	if hand_cards.is_empty():
		return null
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 100, CARDS_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not (hit["collider"].get_parent() in hand_cards):
		return null
	var index := _column_at(screen_position)
	return hand_cards[index] if index >= 0 else null

# The place in the hand whose strip is under this point of the screen, the first or the
# last one past the ends; -1 when there is none
func _column_at(screen_position: Vector2) -> int:
	if hand_cards.is_empty():
		return -1
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var local_origin: Vector3 = cards_container.to_local(origin)
	var local_direction: Vector3 = cards_container.global_transform.basis.inverse() * direction
	if is_zero_approx(local_direction.y):
		return -1
	var x: float = (local_origin + local_direction * (-local_origin.y / local_direction.y)).x
	var step := _card_width() * card_spacing
	var left_edge := -_hand_offset() - _card_width() * 0.5
	return clampi(floori((x - left_edge) / step), 0, hand_cards.size() - 1)

func _card_width() -> float:
	return hand_cards[0].width

func _hand_offset() -> float:
	return (hand_cards.size() - 1) * (_card_width() * card_spacing) * 0.5

# How far down the fan sits for its peak to meet the screen's edge at HAND_CUT. The
# camera looks straight down on the hand, and its field of view is vertical, so this
# holds for any window shape
func _hand_drop(card_height: float) -> float:
	var screen_edge := camera.position.z + camera.position.y * tan(deg_to_rad(camera.fov * 0.5))
	var peak := cards_height_curve.sample(0.5) * max_card_height * card_height
	return screen_edge - (HAND_CUT - 0.5) * card_height + peak

func area_for(card: Card) -> PlayArea:
	return heroes_area if card.data.type == "Hero" else allies_area

func adjust_cards_in_hand():
	if hand_cards.size() == 0:
		return

	var card_width = _card_width()
	var card_height = hand_cards[0].height
	var n: int = hand_cards.size()

	var offset = _hand_offset()
	var drop := _hand_drop(card_height)

	# When there are more than 6 cards, we need to squeeze them more
	var height_curve_step = min(0.1, 0.5/max(n - 1, 1))
	for i in n:
		var card = hand_cards[i]
		# The dragged card goes where the mouse does; its place stays open
		if card.state == Card.State.DRAGGING:
			continue
		var x_index = 0.5 + (1 + 2*i - n) * height_curve_step

		# Each card lies clear of the one under it (the mesh is 0.02 thick), so its
		# outline shows over that neighbour instead of sinking into it
		var new_position: Vector3 = Vector3(
			card_width * card_spacing * i - offset,
			i * HAND_LAYER,
			drop - cards_height_curve.sample(x_index) * max_card_height * card_height
		)
		var middle = (n - 1) * 0.5
		card.follow(new_position, Vector3(0, (i - middle) * max_card_rotation, 0))

func set_threat(value: int):
	threat_dial.set_threat(value)

func dragging(enabled: bool):
	dragging_surface_collision.disabled = !enabled
