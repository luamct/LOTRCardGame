class_name DeckPicker
extends Control

# Choosing a deck: the list of DeckCatalog on the left, the chosen one on the right, with
# its heroes, how it plays, how hard it is to play, and every card. Pointing at a card
# shows it. It covers the screen that opened it (the menu, the lobby) and gives it back.
# ↑/↓ walk the list, Enter takes the deck, ESC goes back.

signal chosen(deck_path: String)

const BODY_FONT := preload("res://assets/fonts/EBGaramond-VariableFont_wght.ttf")
const MUTED := Color(0.72, 0.68, 0.6)
const WARNING := Color(1.0, 0.68, 0.56)
const SPHERE_COLORS := {
	"Leadership": Color(0.71, 0.54, 0.84), "Tactics": Color(0.88, 0.44, 0.35),
	"Spirit": Color(0.5, 0.75, 0.9), "Lore": Color(0.45, 0.72, 0.42), "Neutral": Color(0.73, 0.69, 0.64),
}
const CARD_WIDTH := 212.0
const PORTRAIT := Vector2(82, 132)
# Where the hero stands in the scan of a hero card, as fractions of it
const HERO_ART := Rect2(0.38, 0.03, 0.47, 0.54)

var deck_path := ""
var choose_button: Button
var rows: Array[Button] = []
var shown_card: CardData

var _page: MarginContainer
var _details: VBoxContainer
var _card_art: TextureRect
var _note: Label
# What the picker hid of the screen that opened it, and who had the focus there
var _hidden: Array[CanvasItem] = []
var _focus_before: Control

static func open(over: Control, button_text: String, selected: String, on_chosen: Callable) -> DeckPicker:
	var picker := DeckPicker.new()
	picker._focus_before = over.get_viewport().gui_get_focus_owner()
	for child in over.get_children():
		if child is CanvasItem and child.visible:
			child.visible = false
			picker._hidden.append(child)
	over.add_child(picker)
	picker._build(button_text)
	picker.chosen.connect(on_chosen)
	picker.select(selected if not DeckCatalog.entry_of(selected).is_empty() else DeckCatalog.default_deck())
	for i in picker.rows.size():
		if picker.rows[i].button_pressed:
			picker.rows[i].grab_focus()
	return picker

func close() -> void:
	get_parent().remove_child(self)
	for item in _hidden:
		if is_instance_valid(item):
			item.visible = true
	if is_instance_valid(_focus_before) and _focus_before.is_visible_in_tree():
		_focus_before.grab_focus()
	queue_free()

func choose() -> void:
	var path := deck_path
	close()
	chosen.emit(path)

func _unhandled_key_input(event: InputEvent) -> void:
	if GameExit.is_back(event):
		get_viewport().set_input_as_handled()
		close()

func select(path: String) -> void:
	if path == deck_path:
		return
	deck_path = path
	for i in rows.size():
		rows[i].set_pressed_no_signal(DeckCatalog.path(DeckCatalog.DECKS[i]) == path)
	_show_deck()

func show_card(card: CardData) -> void:
	shown_card = card
	_card_art.texture = Card.get_card_art_texture(card)

# ---------------------------------------------------------------- Building

func _build(button_text: String) -> void:
	MenuStyle.backdrop(self)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	margin.add_theme_constant_override("margin_top", 12)
	add_child(margin)
	_page = margin
	var page := _box(margin, true, 10)
	MenuStyle.title(page, "Choose your deck", 32)
	var back := MenuStyle.link(self, "Back (Esc)", close)
	back.position = Vector2(24, 22)
	var columns := _box(page, false, 14)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var list := MenuStyle.panel(columns)
	list.add_theme_constant_override("separation", 6)
	var group := ButtonGroup.new()
	for entry in DeckCatalog.DECKS:
		rows.append(_row(list, entry, group))

	var sheet := MenuStyle.panel(columns)
	(sheet.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var halves := _box(sheet, false, 18)
	halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_details = _box(halves, true, 9)
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var side_column := _box(halves, true, 8)
	_card_art = _picture(side_column, Vector2(CARD_WIDTH, CARD_WIDTH * 1.417))
	_centered(_text(side_column, "Point at a card to read it", 15, MUTED))
	_note = _centered(_text(side_column, "", 17, MenuStyle.GOLD))
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_column.add_child(space)
	choose_button = MenuStyle.button(side_column, button_text, MenuStyle.GOLD, choose)
	choose_button.custom_minimum_size.x = CARD_WIDTH

# A deck in the list: its name by the spheres of its heroes, what it does, how hard it is
func _row(parent: Node, entry: Dictionary, group: ButtonGroup) -> Button:
	var path := DeckCatalog.path(entry)
	var row := Button.new()
	row.toggle_mode = true
	row.button_group = group
	row.custom_minimum_size = Vector2(280, 0)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var styles := {"normal": Color(1, 1, 1, 0.03), "hover": Color(MenuStyle.GOLD, 0.12), "pressed": Color(MenuStyle.GOLD, 0.24)}
	styles["hover_pressed"] = styles["pressed"]
	for state: String in styles:
		var style := StyleBoxFlat.new()
		style.bg_color = styles[state]
		style.set_corner_radius_all(4)
		if state.ends_with("pressed"):
			style.border_color = MenuStyle.GOLD
			style.set_border_width_all(2)
		row.add_theme_stylebox_override(state, style)
	row.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# The arrows move the focus, and the sheet follows it; Enter takes the deck
	row.focus_entered.connect(select.bind(path))
	row.pressed.connect(select.bind(path))
	row.gui_input.connect(func(event: InputEvent):
		if event.is_action_pressed("ui_accept"):
			row.accept_event()
			choose())
	parent.add_child(row)

	var box := _box(row, true, 3)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var top := _box(box, false, 8)
	MenuStyle.title(top, entry["name"], 24)
	sphere_icons(top, load(path), 28)
	_text(box, entry["tagline"], 17, MenuStyle.TEXT)
	var bottom := _box(box, false, 8)
	_level(bottom, entry["level"])
	if entry["with_others"]:
		_text(bottom, "· Best with others", 15, MUTED)
	_let_mouse_through(box)
	return row

func _show_deck() -> void:
	var entry := DeckCatalog.entry_of(deck_path)
	var deck: DeckList = load(deck_path)
	deck.load()
	for child in _details.get_children():
		_details.remove_child(child)
		child.queue_free()

	var top := _box(_details, false, 8)
	MenuStyle.title(top, entry["name"], 30)
	sphere_icons(top, deck, 30)
	var names := _text(top, ", ".join(DeckCatalog.spheres(deck)), 17, MenuStyle.TEXT)
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var middle := _box(_details, false, 14)
	var heroes := _box(middle, false, 6)
	for hero in deck.heroes:
		_hero(heroes, hero)
	var words := _box(middle, true, 6)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wrapped(_text(words, entry["plan"], 17, MenuStyle.TEXT))
	_wrapped(_text(words, "Watch out: " + entry["watch"], 17, WARNING))

	var numbers := _box(_details, false, 18)
	for stat: Array in [["Threat", "threat_cost"], ["Willpower", "willpower"], ["Attack", "attack"], ["Defense", "defense"]]:
		var total: int = deck.heroes.reduce(func(sum: int, hero: CardData): return sum + hero.get(stat[1]), 0)
		_text(numbers, "%s %d" % [stat[0], total], 17, ThreatDial.GOLD)
	var level := _box(_details, false, 10)
	_level(level, entry["level"])
	_wrapped(_text(level, entry["why"], 16, MenuStyle.TEXT))

	var contents := _box(_details, false, 12)
	for type: String in DeckList.DECK_TYPES:
		# "3× Daughter of the Nimrodel" needs more room than any attachment
		_cards_of(contents, deck, type).size_flags_stretch_ratio = {"Ally": 1.2, "Attachment": 0.95, "Event": 1.1}[type]

	_note.text = "Best with other players" if entry["with_others"] else ""
	show_card(CardDatabase.card_by_name(entry["card"]))

func _hero(parent: Node, hero: CardData) -> void:
	var column := _box(parent, true, 2)
	var scan := Card.get_card_art_texture(hero) as Texture2D
	var art := AtlasTexture.new()
	art.atlas = scan
	art.region = Rect2(HERO_ART.position * scan.get_size(), HERO_ART.size * scan.get_size())
	var picture := _picture(column, PORTRAIT)
	picture.texture = art
	picture.mouse_filter = Control.MOUSE_FILTER_STOP
	picture.mouse_entered.connect(show_card.bind(hero))
	_centered(_text(column, hero.name, 15, SPHERE_COLORS[hero.sphere]))

# One line per card, with its copies and the color of its sphere
func _cards_of(parent: Node, deck: DeckList, type: String) -> Control:
	var copies := {}
	for card in deck.cards:
		if card.type == type:
			copies[card] = copies.get(card, 0) + 1
	var column := _box(parent, true, 0)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var plural: String = {"Ally": "Allies"}.get(type, type + "s")
	_text(column, "%s (%d)" % [plural, copies.values().reduce(func(a: int, b: int): return a + b, 0)], 16, ThreatDial.GOLD)
	for card: CardData in copies:
		var color: Color = SPHERE_COLORS[card.sphere].lerp(Color.WHITE, 0.35)
		var line := _text(column, "%d× %s" % [copies[card], card.name], 15, color)
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.mouse_filter = Control.MOUSE_FILTER_STOP
		line.mouse_entered.connect(func():
			line.add_theme_color_override("font_color", MenuStyle.GOLD)
			show_card(card))
		line.mouse_exited.connect(func(): line.add_theme_color_override("font_color", color))
	return column

func _level(parent: Node, level: int) -> void:
	var pips := Pips.new()
	pips.level = level
	parent.add_child(pips)
	var label := _text(parent, DeckCatalog.LEVELS[level], 16, MenuStyle.GOLD)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

# ---------------------------------------------------------------- Pieces

# The emblems of the spheres of the deck's heroes, as they are on the cards
static func sphere_icons(parent: Node, deck: DeckList, size_in_px: float) -> void:
	for sphere in DeckCatalog.spheres(deck):
		var icon := _picture(parent, Vector2.ONE * size_in_px)
		icon.texture = DeckCatalog.sphere_icon(sphere)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.tooltip_text = sphere

static func _picture(parent: Node, size_in_px: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.custom_minimum_size = size_in_px
	picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(picture)
	return picture

static func _box(parent: Node, vertical: bool, separation: int) -> BoxContainer:
	var box: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	parent.add_child(box)
	return box

static func _text(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _body_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

# The font leaves a lot of air between lines: with less of it the longest deck fits
static var _tight_font: FontVariation

static func _body_font() -> Font:
	if _tight_font == null:
		_tight_font = FontVariation.new()
		_tight_font.base_font = BODY_FONT
		_tight_font.spacing_top = -1
		_tight_font.spacing_bottom = -2
	return _tight_font

static func _wrapped(label: Label) -> Label:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

static func _centered(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label

# What is drawn on a button leaves the clicks to it
static func _let_mouse_through(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in control.get_children():
		if child is Control:
			_let_mouse_through(child)

# How hard the deck is to play: one to three diamonds
class Pips extends Control:
	const RADIUS := 6.0
	const STEP := 15.0
	var level := 1

	func _init() -> void:
		custom_minimum_size = Vector2(STEP * 3, RADIUS * 2)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		for i in 3:
			var center := Vector2(RADIUS + STEP * i, size.y / 2)
			var points := PackedVector2Array([center + Vector2.UP * RADIUS, center + Vector2.RIGHT * RADIUS,
				center + Vector2.DOWN * RADIUS, center + Vector2.LEFT * RADIUS])
			draw_colored_polygon(points, MenuStyle.GOLD if i < level else Color(0.3, 0.26, 0.2))
