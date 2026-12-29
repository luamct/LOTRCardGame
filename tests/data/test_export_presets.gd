extends TestCase

# RulesVersion.fingerprint() hashes the .gd and .tres files as text. A build that ships
# them compiled or in binary gets another version, and can't play with a source checkout.

func _presets() -> ConfigFile:
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	return presets

func _names(presets: ConfigFile) -> Array:
	return Array(presets.get_sections()).filter(func(section: String): return not section.ends_with(".options"))

func test_every_platform_has_a_preset() -> void:
	var presets := _presets()
	var names := _names(presets).map(func(section: String): return presets.get_value(section, "name"))
	assert_eq(names, ["macOS", "Windows", "Linux"])

func test_scripts_ship_as_text() -> void:
	var presets := _presets()
	for section in _names(presets):
		assert_eq(presets.get_value(section, "script_export_mode"), 0, presets.get_value(section, "name"))

func test_resources_ship_as_text() -> void:
	assert_eq(ProjectSettings.get_setting("editor/export/convert_text_resources_to_binary"), false)

func test_nothing_the_fingerprint_reads_is_left_out() -> void:
	var presets := _presets()
	for section in _names(presets):
		for pattern in String(presets.get_value(section, "exclude_filter")).split(",", false):
			for path in RulesVersion.files():
				assert_false(path.trim_prefix("res://").match(pattern.strip_edges()), "%s leaves out %s" % [presets.get_value(section, "name"), path])

# Not a resource, so it only goes in by name; without it a build would not know its version
func test_the_version_ships() -> void:
	var presets := _presets()
	for section in _names(presets):
		assert_eq(presets.get_value(section, "include_filter"), "version.cfg", presets.get_value(section, "name"))
