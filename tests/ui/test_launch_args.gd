extends TestCase

# Which scene the options after `--` open, skipping the menu

func test_no_options_open_the_menu() -> void:
	assert_eq(LaunchArgs.scene_for([]), "")

func test_options_that_choose_no_scene_open_the_menu() -> void:
	assert_eq(LaunchArgs.scene_for(["windowed"]), "")

func test_table_options_open_the_table() -> void:
	for option in ["seed=7", "players=2", "deck=mirkwood_muralha", "load", "load=/tmp/a.save"]:
		assert_eq(LaunchArgs.scene_for(["windowed", option]), LaunchArgs.TABLE_SCENE, option)

func test_lobby_options_open_the_lobby() -> void:
	for option in ["host", "host=ABCD", "join=ABCD", "name=Ana", "direct", "relay=ws://127.0.0.1:1"]:
		assert_eq(LaunchArgs.scene_for(["windowed", option]), LaunchArgs.LOBBY_SCENE, option)

func test_a_deck_with_lobby_options_is_the_lobbys() -> void:
	assert_eq(LaunchArgs.scene_for(["deck=mirkwood_muralha", "host=ABCD"]), LaunchArgs.LOBBY_SCENE)

func test_every_scene_exists() -> void:
	for scene in [LaunchArgs.TABLE_SCENE, LaunchArgs.LOBBY_SCENE, MainMenu.SCENE]:
		assert_true(ResourceLoader.exists(scene), scene)
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), MainMenu.SCENE)

func test_spent_options_are_gone() -> void:
	var before := LaunchArgs.spent
	LaunchArgs.spent = true
	assert_eq(LaunchArgs.current().size(), 0)
	LaunchArgs.spent = before
