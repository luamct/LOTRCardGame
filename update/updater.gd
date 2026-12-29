class_name Updater
extends Node

# The autoload `Updates`: at the start, asks GitHub Releases for the last version of the
# game and downloads its update pack in the background, checked against the size and the
# SHA-256 that the release gives. The pack takes effect on the next start (UpdateBoot),
# or at once with restart(). The menu shows how it is going (`changed`).
#
# A release has `update.json` ({version, base, size, sha256}) and, unless it is a full
# install itself, `update.pck`. Without a connection the game goes on as it is.

signal changed

enum Status {
	OFF,          # running from the source
	CHECKING,
	CURRENT,      # nothing newer
	DOWNLOADING,
	READY,        # the next start is the new version
	REINSTALL,    # the new version needs a new install (Godot itself changed, say)
	FAILED,
}

const RELEASES := "https://github.com/luamct/LOTRCardGame/releases"
const MANIFEST := "update.json"
const PACK := "update.pck"
const CHECK_TIMEOUT := 8.0
# A download with no new data for this long is given up
const STALL_TIMEOUT := 30.0

var status := Status.OFF
var new_version := 0
# The install that `new_version` needs
var new_base := 0
var problem := ""
var folder := UpdateBoot.FOLDER
var source := RELEASES
# What this game is; tests change them
var version := 0
var base := 0
var _size := 0
var _sha256 := ""
var _request: HTTPRequest
var _part := ""
var _received := 0
var _quiet_for := 0.0

# Going online now would likely meet someone on the other version
var busy: bool:
	get: return status in [Status.CHECKING, Status.DOWNLOADING, Status.READY]

func _ready() -> void:
	set_process(false)
	if not UpdateBoot.enabled():
		return
	version = UpdateBoot.version
	base = UpdateBoot.base
	if UpdateBoot.source_option() != "":
		source = UpdateBoot.source_option()
	check()
	# The main scene is added after the autoloads
	while get_tree().current_scene == null:
		await get_tree().process_frame
	await get_tree().process_frame
	UpdateBoot.settled(folder)
	print("Rules version ", RulesVersion.fingerprint())

func _exit_tree() -> void:
	_forget_part()

func check() -> void:
	_set_status(Status.CHECKING)
	_ask("%s/latest/download/%s" % [source, MANIFEST], _on_manifest, CHECK_TIMEOUT)

# Closes the game and opens it again, the same way it was opened
func restart() -> void:
	var args := OS.get_cmdline_args()
	var user_args := OS.get_cmdline_user_args()
	if not user_args.is_empty():
		args.append("--")
		args.append_array(user_args)
	OS.set_restart_on_exit(true, args)
	get_tree().quit()

# Where to get the new install
func install_page() -> String:
	return "%s/tag/v%d" % [source, new_base]

# From 0 to 1
func progress() -> float:
	return clampf(_received / float(_size), 0.0, 1.0) if _size > 0 else 0.0

func _process(delta: float) -> void:
	var received := _request.get_downloaded_bytes()
	if received != _received:
		_received = received
		_quiet_for = 0.0
		changed.emit()
		return
	_quiet_for += delta
	if _quiet_for > STALL_TIMEOUT:
		_request.cancel_request()
		_fail("the download stopped")

# ---------------------------------------------------------------- Answers

func _on_manifest(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("no answer (result %d, status %d)" % [result, code])
		return
	read_manifest(body.get_string_from_utf8())

func read_manifest(text: String) -> void:
	var json := JSON.new()
	if json.parse(text) != OK or json.data is not Dictionary:
		_fail("the release can't be read")
		return
	var manifest: Dictionary = json.data
	for key in ["version", "base"]:
		if manifest.get(key) is not float:
			_fail("the release has no %s" % key)
			return
	new_version = int(manifest["version"])
	new_base = int(manifest["base"])
	if new_version <= version or new_version == UpdateBoot.broken_version(folder):
		_set_status(Status.CURRENT)
	elif new_base != base:
		_set_status(Status.REINSTALL)
	elif UpdateBoot.kept_version(folder) == new_version:
		_set_status(Status.READY)
	elif manifest.get("size") is not float or manifest.get("sha256") is not String:
		_fail("the release has no size or sha256")
	else:
		_size = int(manifest["size"])
		_sha256 = manifest["sha256"]
		_download()

func _download() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	_part = folder.path_join("v%d.%d.part" % [new_version, OS.get_process_id()])
	_received = 0
	_quiet_for = 0.0
	_ask("%s/download/v%d/%s" % [source, new_version, PACK], _on_pack, 0.0, _part)
	if status != Status.FAILED:
		_set_status(Status.DOWNLOADING)
		set_process(true)

func _on_pack(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("the download failed (result %d, status %d)" % [result, code])
		return
	accept_pack(_part)

# Only a whole and right file gets the name that UpdateBoot loads
func accept_pack(part: String) -> void:
	set_process(false)
	_part = part
	var file := FileAccess.open(part, FileAccess.READ)
	var size := file.get_length() if file != null else -1
	file = null
	if size != _size or FileAccess.get_sha256(part) != _sha256:
		_fail("the download is damaged")
		return
	var path := UpdateBoot.pack_path(folder, new_version)
	if DirAccess.rename_absolute(part, path) != OK or UpdateBoot.keep(folder, new_version, new_base, size) != OK:
		_fail("the update could not be saved")
		return
	_part = ""
	_set_status(Status.READY)

# ---------------------------------------------------------------- Helpers

func _ask(url: String, answered: Callable, timeout: float, file := "") -> void:
	if _request != null:
		_request.queue_free()
	_request = HTTPRequest.new()
	_request.use_threads = true
	_request.timeout = timeout
	_request.download_file = file
	_request.request_completed.connect(answered)
	add_child(_request)
	if _request.request(url) != OK:
		_fail("can't ask %s" % url)

func _fail(reason: String) -> void:
	set_process(false)
	problem = reason
	print("Update: ", reason)
	_forget_part()
	_set_status(Status.FAILED)

func _forget_part() -> void:
	if _part != "" and FileAccess.file_exists(_part):
		DirAccess.remove_absolute(_part)
	_part = ""

func _set_status(value: Status) -> void:
	status = value
	if value in [Status.CURRENT, Status.READY, Status.REINSTALL]:
		print("Update: %s, last version is %d" % [Status.keys()[value], new_version])
	changed.emit()
