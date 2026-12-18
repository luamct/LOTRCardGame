class_name RelayLink
extends RefCounted

# One member's connection to a RelayServer: opens a room as its host or joins one as a
# guest, then carries messages to and from the others. NetSession polls it each frame.

# The host's room is open, under `code`
signal room_opened(code: String)
# A guest is in the room, and its host is there (true) or not (false)
signal host_reachable(on: bool)
signal peer_joined(id: int)
signal peer_left(id: int)
signal message(from: int, msg: Dictionary)
# The relay turned this member away; a fatal reason will not change by trying again
signal failed(reason: String, fatal: bool)
# The connection to the relay is gone (or never came up)
signal closed

var code := ""
var _socket: WebSocketPeer
var _hello: Dictionary
var _greeted := false

var is_open: bool:
	get: return _socket != null and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN

# as_host: open a room (asking for `room_code` when given); otherwise join `room_code`
func open(url: String, as_host: bool, room_code: String) -> Error:
	close()
	code = RelayServer.normalize_code(room_code)
	_hello = {"op": "host" if as_host else "join", "code": code, "version": RelayServer.VERSION}
	_greeted = false
	_socket = RelayServer.new_socket()
	var error := _socket.connect_to_url(url)
	if error != OK:
		_socket = null
	return error

func close() -> void:
	if _socket != null:
		_socket.close()
		_socket = null

func send(to: int, msg: Dictionary) -> void:
	_frame({"op": "send", "to": to, "msg": msg})

func drop(id: int) -> void:
	_frame({"op": "drop", "id": id})

func poll() -> void:
	if _socket == null:
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _greeted:
				_greeted = true
				_frame(_hello)
			while _socket != null and _socket.get_available_packet_count() > 0:
				var frame: Variant = bytes_to_var(_socket.get_packet())
				if frame is Dictionary:
					_receive(frame)
		WebSocketPeer.STATE_CLOSED:
			_socket = null
			closed.emit()

func _receive(frame: Dictionary) -> void:
	match str(frame.get("op", "")):
		"room":
			code = str(frame["code"])
			room_opened.emit(code)
		"joined":
			code = str(frame["code"])
			host_reachable.emit(bool(frame["host"]))
		"host_here":
			host_reachable.emit(true)
		"host_gone":
			host_reachable.emit(false)
		"peer_joined":
			peer_joined.emit(int(frame["id"]))
		"peer_left":
			peer_left.emit(int(frame["id"]))
		"msg":
			if frame.get("msg") is Dictionary:
				message.emit(int(frame["from"]), frame["msg"])
		"error":
			failed.emit(str(frame.get("reason", "")), bool(frame.get("fatal", false)))

func _frame(frame: Dictionary) -> void:
	if is_open:
		_socket.send(var_to_bytes(frame))
