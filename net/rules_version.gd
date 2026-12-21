class_name RulesVersion
extends RefCounted

# A fingerprint of the code and data that decide the game: the rules core, the card
# scripts, the network protocol and the card, deck and scenario resources. Two
# machines replay the same answers into the same game only if these match, so the
# host turns away a client whose fingerprint differs (NetHost._hello) instead of
# letting its copy drift and fail every resync. The relay and the presentation are
# left out: they can differ without changing the game.
#
# Taken once per run, from the files as the game loaded them: a process started before
# a change keeps the old fingerprint, as it keeps the old rules.

const SOURCES := ["res://core", "res://cards", "res://net", "res://scripts/resources", "res://assets/resources"]
const SKIPPED := ["res://net/relay"]
const EXTENSIONS := ["gd", "tres"]

static var _fingerprint := ""

static func fingerprint() -> String:
	if _fingerprint == "":
		_fingerprint = of_files(files())
	return _fingerprint

# Every file that counts, sorted so every machine hashes them in the same order
static func files() -> PackedStringArray:
	var found := PackedStringArray()
	for source in SOURCES:
		_collect(source, found)
	found.sort()
	return found

# Paths and contents, with line ends made alike (a checkout on Windows may have CRLF)
static func of_files(paths: PackedStringArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	for path in paths:
		var text := FileAccess.get_file_as_string(path).replace("\r\n", "\n")
		hashing.update((path + "\n" + text + "\n").to_utf8_buffer())
	return hashing.finish().hex_encode().left(8)

static func _collect(folder: String, found: PackedStringArray) -> void:
	if folder in SKIPPED:
		return
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() in EXTENSIONS:
			found.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		_collect(folder.path_join(sub), found)
