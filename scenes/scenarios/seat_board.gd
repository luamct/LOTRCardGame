class_name SeatBoard
extends Node3D

# One player's side of the table: heroes, allies, engaged enemies, deck and discard
# pile, on a playmat with the player's name. Boards sit side by side in seat order,
# SEAT_SPACING apart, the local player's at the origin, where the scene has it (the
# Player node and the scenario's EngagedArea: `wrap`). The others copy its layout
# (`build`). What belongs to no player (staging, quest, encounter deck) is not here:
# it follows the camera (TableCamera), so it is always in view.

# The width of the playmat (Board/Ground), so each one touches the next
const SEAT_SPACING := 96.0
const DECK_SCENE := preload("res://scenes/deck/deck.tscn")
const AREA_SCENE := preload("res://scenes/scenarios/play_area.tscn")
# Top left of the board, above the engaged enemies, left of the encounter cards
# Each board's name and threat written on the table, off for now
const SHOW_NAME_PLATES := false
const NAME_SPOT := Vector3(-43, 0.02, -1.5)
# Each player's playmat has a tint of its own, the same on every machine
const MAT_TINTS: Array[Color] = [Color(1.0, 0.93, 0.8), Color(0.8, 0.9, 1.0), Color(0.84, 1.0, 0.84), Color(1.0, 0.84, 0.88)]

var seat: int
var heroes_area: PlayArea
var allies_area: PlayArea
var engaged_area: PlayArea
var deck: Deck
var discard_pile: Node3D
var name_plate: Label3D

static func offset_of(seat_index: int) -> float:
	return (seat_index - Scenario.local_player) * SEAT_SPACING

# The local player's board: the nodes the scene already has, plus a name
static func wrap(scenario: Scenario) -> SeatBoard:
	var board := SeatBoard.new()
	board.name = "Seat%d" % (Scenario.local_player + 1)
	board.seat = Scenario.local_player
	var player := scenario.player
	board.heroes_area = player.heroes_area
	board.allies_area = player.allies_area
	board.engaged_area = scenario.engaged_area
	board.deck = player.deck
	board.discard_pile = player.discard_pile
	scenario.add_child(board)
	board._add_name_plate()
	return board

# Another player's board, laid out like the local one, `SEAT_SPACING` away per seat
static func build(scenario: Scenario, seat_index: int) -> SeatBoard:
	var board := SeatBoard.new()
	board.name = "Seat%d" % (seat_index + 1)
	board.seat = seat_index
	scenario.add_child(board)
	board.position = Vector3(offset_of(seat_index), 0, 0)
	var player := scenario.player
	board.heroes_area = board._copy_area("HeroesArea", player.heroes_area)
	board.allies_area = board._copy_area("AlliesArea", player.allies_area)
	board.engaged_area = board._copy_area("EngagedArea", scenario.engaged_area)
	board.deck = DECK_SCENE.instantiate()
	board.deck.name = "Deck"
	board.add_child(board.deck)
	board.deck.position = player.deck.position
	board.discard_pile = Node3D.new()
	board.discard_pile.name = "DiscardPile"
	board.add_child(board.discard_pile)
	board.discard_pile.position = player.discard_pile.position
	board._add_mat(scenario)
	board._add_name_plate()
	return board

func area_for(card: Card) -> PlayArea:
	return heroes_area if card.data.type == "Hero" else allies_area

func set_label(text: String, deciding: bool):
	name_plate.text = text
	name_plate.modulate = Color(1.0, 0.85, 0.45) if deciding else Color(0.95, 0.92, 0.85)

func _copy_area(area_name: String, model: PlayArea) -> PlayArea:
	var area: PlayArea = AREA_SCENE.instantiate()
	area.name = area_name
	area.size = model.size
	area.spacing = model.spacing
	area.centered = model.centered
	add_child(area)
	area.position = model.global_position
	return area

# A copy of the scene's playmat under this board
func _add_mat(scenario: Scenario):
	var ground: MeshInstance3D = scenario.get_node("Board/Ground")
	var mat := MeshInstance3D.new()
	mat.name = "Mat"
	mat.mesh = ground.mesh
	add_child(mat)
	mat.position = Vector3(0, ground.position.y, 0)
	_tint(mat)

# The local mat keeps the scene's color when playing alone
func tint_local(scenario: Scenario):
	_tint(scenario.get_node("Board/Ground"))

func _tint(mat: MeshInstance3D):
	var material: StandardMaterial3D = (mat.mesh as PlaneMesh).material.duplicate()
	material.albedo_color = material.albedo_color * MAT_TINTS[seat % MAT_TINTS.size()]
	mat.material_override = material

func _add_name_plate():
	name_plate = Label3D.new()
	name_plate.name = "Name"
	name_plate.font_size = 220
	name_plate.outline_size = 40
	name_plate.outline_modulate = Color(0, 0, 0, 0.8)
	name_plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_plate.rotation_degrees = Vector3(-90, 0, 0)
	name_plate.pixel_size = 0.01
	name_plate.no_depth_test = false
	add_child(name_plate)
	name_plate.position = NAME_SPOT
