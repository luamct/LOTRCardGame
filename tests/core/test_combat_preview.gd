extends TestCase

# What the table says before an attack is decided has to be what the rules then do

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func test_attack_preview_is_the_damage_done() -> void:
	var spider := game.setup_attack("Forest Spider")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([spider.id])
	var theodred := game.hero("Théodred")
	var preview := game.engine.combat.preview_attack(spider, [theodred])
	assert_eq(game.state.attack_target, -1)
	assert_eq(theodred.exhausted, false)
	game.answer([theodred.id])
	assert_eq(spider.damage, preview["damage"])
	assert_false(preview["destroyed"])

func test_attack_preview_counts_what_depends_on_the_target() -> void:
	var theodred := game.hero("Théodred")
	game.engine.attach(game.create("Blade of Gondolin"), theodred, 0)
	var orcs := game.put_encounter("Dol Guldur Orcs", GameState.Zone.ENGAGED, 0)
	assert_eq(game.engine.combat.preview_attack(orcs, [theodred])["attack"], theodred.definition.attack + 1)

func test_preview_texts() -> void:
	assert_true(LocalController.attack_text({"attack": 0, "defense": 1, "damage": 0, "left": 4, "destroyed": false}).begins_with("5 attack"))
	assert_true(LocalController.attack_text({"attack": 3, "defense": 1, "damage": 2, "left": 4, "destroyed": false}).contains("2 of 4"))

func test_player_buttons_name_each_player_once() -> void:
	assert_eq(LocalController.player_labels([1, 0], ["Ana", "Bia"], 1), ["Bia (you)", "Ana"])
	assert_eq(LocalController.player_labels([0, 1, 2], ["Ana", "Ana"], 2), ["Ana", "Ana #2", "Player 3 (you)"])
