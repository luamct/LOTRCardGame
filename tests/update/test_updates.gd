extends TestCase

# The choice of the pack to load at the start (UpdateBoot) and what the updater does with
# each answer. The way through real packs and a server is in tools/test_update.sh.

const FOLDER := "user://test_updates"

func before_each() -> void:
	_clean()
	DirAccess.make_dir_recursive_absolute(FOLDER)

func _clean() -> void:
	if DirAccess.dir_exists_absolute(FOLDER):
		for file in DirAccess.get_files_at(FOLDER):
			DirAccess.remove_absolute(FOLDER.path_join(file))
		DirAccess.remove_absolute(FOLDER)

func _put(name: String, text := "a pack") -> String:
	var path := FOLDER.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	return path

func _keep(version: int, base: int) -> String:
	var path := _put("v%d.pck" % version)
	UpdateBoot.keep(FOLDER, version, base, 6)
	return path

func _updater(version := 10, base := 10) -> Updater:
	var updater := Updater.new()
	updater.folder = FOLDER
	updater.version = version
	updater.base = base
	return updater

func _manifest(values: Dictionary) -> String:
	return JSON.stringify({"version": 12, "base": 10, "size": 6, "sha256": "a pack".sha256_text()}.merged(values, true))

# ---------------------------------------------------------------- UpdateBoot

func test_a_game_from_the_source_does_not_update_itself() -> void:
	assert_false(UpdateBoot.enabled())
	assert_eq(Updates.status, Updater.Status.OFF)

func test_boot_comes_before_every_other_autoload() -> void:
	var file := ConfigFile.new()
	assert_eq(file.load("res://project.godot"), OK)
	assert_eq(file.get_section_keys("autoload")[0], "Boot")

func test_boot_uses_no_other_script_of_the_game() -> void:
	var code := FileAccess.get_file_as_string("res://update/update_boot.gd")
	assert_false(code.contains("load(\"res://"), "what it loads would come from the old version")
	var lines := Array(code.split("\n")).filter(func(line: String): return not line.strip_edges().begins_with("#"))
	for entry in ProjectSettings.get_global_class_list():
		if entry["class"] == &"UpdateBoot":
			continue
		var word := RegEx.create_from_string("\\b%s\\b" % entry["class"])
		assert_null(word.search("\n".join(lines)), "it uses %s" % entry["class"])

func test_the_kept_pack_is_loaded() -> void:
	var path := _keep(12, 10)
	assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), path)

func test_without_a_pack_nothing_is_loaded() -> void:
	assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), "")
	assert_eq(UpdateBoot.pack_to_load("user://no_such_folder", 10, 10), "")

func test_a_pack_for_another_install_is_thrown_away() -> void:
	var path := _keep(12, 10)
	assert_eq(UpdateBoot.pack_to_load(FOLDER, 11, 11), "")
	assert_false(FileAccess.file_exists(path))
	assert_eq(UpdateBoot.broken_version(FOLDER), 0)

func test_a_pack_no_newer_than_the_install_is_thrown_away() -> void:
	_keep(12, 12)
	assert_eq(UpdateBoot.pack_to_load(FOLDER, 12, 12), "")

func test_a_pack_cut_short_is_thrown_away_and_can_be_downloaded_again() -> void:
	_keep(12, 10)
	_put("v12.pck", "a p")
	assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), "")
	assert_eq(UpdateBoot.kept_version(FOLDER), 0)
	assert_eq(UpdateBoot.broken_version(FOLDER), 0)

func test_an_update_that_never_starts_is_given_up() -> void:
	var path := _keep(12, 10)
	for i in UpdateBoot.MAX_STARTS:
		assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), path)
	assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), "")
	assert_eq(UpdateBoot.broken_version(FOLDER), 12)
	var updater := _updater()
	updater.read_manifest(_manifest({}))
	assert_eq(updater.status, Updater.Status.CURRENT)
	updater.free()

func test_a_good_start_clears_the_count() -> void:
	var path := _keep(12, 10)
	for i in UpdateBoot.MAX_STARTS * 2:
		assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), path)
		UpdateBoot.settled(FOLDER)

func test_old_packs_are_cleared_but_not_a_download_under_way() -> void:
	var old := _put("v11.pck")
	var part := _put("v13.99.part")
	_keep(12, 10)
	UpdateBoot.pack_to_load(FOLDER, 10, 10)
	assert_false(FileAccess.file_exists(old))
	assert_true(FileAccess.file_exists(part))

# ---------------------------------------------------------------- Updater

func test_the_same_or_an_older_version_is_current() -> void:
	var updater := _updater(12)
	for version in [12, 11]:
		updater.read_manifest(_manifest({"version": version}))
		assert_eq(updater.status, Updater.Status.CURRENT)
	updater.free()

func test_a_new_base_asks_for_a_new_install() -> void:
	var updater := _updater()
	updater.read_manifest(_manifest({"version": 13, "base": 13}))
	assert_eq(updater.status, Updater.Status.REINSTALL)
	assert_false(updater.busy, "the lobby stays open")
	assert_eq(updater.install_page(), "https://github.com/luamct/LOTRCardGame/releases/tag/v13")
	updater.free()

func test_a_pack_already_here_is_not_downloaded_again() -> void:
	_keep(12, 10)
	var updater := _updater()
	updater.read_manifest(_manifest({}))
	assert_eq(updater.status, Updater.Status.READY)
	updater.free()

func test_a_release_that_makes_no_sense_changes_nothing() -> void:
	for text in ["", "<html>", "[]", "{}", _manifest({"version": "12"}), _manifest({"size": null}), _manifest({"sha256": 5})]:
		var updater := _updater()
		updater.read_manifest(text)
		assert_eq(updater.status, Updater.Status.FAILED, text)
		updater.free()

func test_only_the_right_file_is_kept() -> void:
	for text in ["a pack", "a pacK", "a pack and more"]:
		_clean()
		DirAccess.make_dir_recursive_absolute(FOLDER)
		var updater := _updater()
		updater.new_version = 12
		updater.new_base = 10
		updater._size = 6
		updater._sha256 = "a pack".sha256_text()
		var part := _put("v12.1.part", text)
		updater.accept_pack(part)
		assert_false(FileAccess.file_exists(part))
		var right: bool = text == "a pack"
		assert_eq(updater.status, Updater.Status.READY if right else Updater.Status.FAILED, text)
		assert_eq(UpdateBoot.pack_to_load(FOLDER, 10, 10), UpdateBoot.pack_path(FOLDER, 12) if right else "", text)
		updater.free()
	_clean()

# ---------------------------------------------------------------- ShellVersion

func test_the_shell_changes_with_godot_and_with_each_file() -> void:
	var before := ShellVersion.of("4.8", ["a\n", "b"])
	assert_eq(ShellVersion.of("4.8", ["a\r\n", "b"]), before)
	assert_ne(ShellVersion.of("4.9", ["a\n", "b"]), before)
	assert_ne(ShellVersion.of("4.8", ["a\n", "c"]), before)
	for path in ShellVersion.FILES:
		assert_true(FileAccess.file_exists(path), path)
