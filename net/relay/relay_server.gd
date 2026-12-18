class_name RelayServer
extends RefCounted

# Rooms on a server every player reaches, for games across the internet with no
# port to open: the host opens a room under a short code, the others join it with
# the code, and the relay passes each message between the host and one guest. It
# knows nothing of the game, so new rules or cards never need a new relay.
#
# Every frame is var_to_bytes of a Dictionary with an "op" (RelayLink is the other end):
#   from a member: host {code, version}, join {code, version}, send {to, msg}, drop {id}
#   to a member:   room {code}, joined {code, host}, host_here, host_gone,
#                  peer_joined {id}, peer_left {id}, msg {from, msg}, error {reason, fatal}
#
# A guest may join a room before its host opens it, and waits there; a host who comes
# back asking for the same code gets the room and its guests again, taking the place of
# a connection of its own the relay has not seen die yet. Rooms live in memory: one
# relay process serves everyone.

const VERSION := 1
const DEFAULT_PORT := 8916
# What a guest calls the host of its room; guests get ids from 2 up
const HOST_ID := 1
const CODE_LENGTH := 4
# No I/1, O/0, S/5: a code read aloud should not be mistyped
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRTUVWXYZ2346789"
const MAX_GUESTS := 7
# Room for a save of a long game, well past the default 64 KB; reserved per connection, both ways
const BUFFER_SIZE := 1 << 20
const HEARTBEAT_SECONDS := 10
# A connection that has not finished the WebSocket handshake by then is dropped
const HANDSHAKE_MS := 10000

class Member extends RefCounted:
	var id: int
	var socket: WebSocketPeer
	var room := ""
	var is_host := false
	var since := Time.get_ticks_msec()

class Room extends RefCounted:
	var host := 0
	var guests: Array[int] = []

var log_line: Callable = func(text: String): printerr("[relay] %s" % text)

var _server := TCPServer.new()
var _members: Dictionary[int, Member] = {}
var _rooms: Dictionary[String, Room] = {}
var _next_id := HOST_ID + 1
var _rng := RandomNumberGenerator.new()

static func normalize_code(raw: String) -> String:
	return raw.strip_edges().to_upper()

static func new_socket() -> WebSocketPeer:
	var socket := WebSocketPeer.new()
	socket.inbound_buffer_size = BUFFER_SIZE
	socket.outbound_buffer_size = BUFFER_SIZE
	socket.heartbeat_interval = HEARTBEAT_SECONDS
	return socket

func listen(port: int = DEFAULT_PORT, bind_address: String = "*") -> Error:
	_rng.randomize()
	var error := _server.listen(port, bind_address)
	if error == OK:
		log_line.call("listening on port %d" % port)
	return error

func stop() -> void:
	for member: Member in _members.values():
		member.socket.close()
	_members.clear()
	_rooms.clear()
	_server.stop()

func room_count() -> int:
	return _rooms.size()

func poll() -> void:
	while _server.is_connection_available():
		var member := Member.new()
		member.id = _next_id
		_next_id += 1
		member.socket = new_socket()
		if member.socket.accept_stream(_server.take_connection()) == OK:
			_members[member.id] = member
	for member: Member in _members.values():
		member.socket.poll()
		match member.socket.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				while member.socket.get_available_packet_count() > 0:
					var frame: Variant = bytes_to_var(member.socket.get_packet())
					if frame is Dictionary:
						_receive(member, frame)
			WebSocketPeer.STATE_CONNECTING:
				if Time.get_ticks_msec() - member.since > HANDSHAKE_MS:
					member.socket.close()
			WebSocketPeer.STATE_CLOSED:
				_leave(member)
				_members.erase(member.id)

func _receive(member: Member, frame: Dictionary) -> void:
	match str(frame.get("op", "")):
		"host", "join":
			if member.room != "":
				return
			if int(frame.get("version", 0)) != VERSION:
				_send(member, {"op": "error", "reason": "the relay speaks version %d, this game %s" % [VERSION, frame.get("version")], "fatal": true})
				return
			if frame["op"] == "host":
				_open_room(member, normalize_code(str(frame.get("code", ""))))
			else:
				_join_room(member, normalize_code(str(frame.get("code", ""))))
		"send":
			var target := _target(member, int(frame.get("to", 0)))
			if target != null:
				_send(target, {"op": "msg", "from": HOST_ID if member.is_host else member.id, "msg": frame.get("msg")})
		"drop":
			var guest := _target(member, int(frame.get("id", 0)))
			if member.is_host and guest != null:
				guest.socket.close()

func _open_room(member: Member, code: String) -> void:
	if code.length() != CODE_LENGTH:
		code = _new_code()
	var room: Room = _rooms.get(code)
	if room == null:
		room = Room.new()
		_rooms[code] = room
	if room.host != 0:
		var old: Member = _members[room.host]
		old.room = ""
		_send(old, {"op": "error", "reason": "the room was opened again somewhere else", "fatal": true})
		old.socket.close()
	room.host = member.id
	member.room = code
	member.is_host = true
	_send(member, {"op": "room", "code": code})
	for guest_id in room.guests:
		_send(member, {"op": "peer_joined", "id": guest_id})
		_send(_members[guest_id], {"op": "host_here"})
	log_line.call("room %s opened (%d waiting)" % [code, room.guests.size()])

func _join_room(member: Member, code: String) -> void:
	if code.length() != CODE_LENGTH:
		_send(member, {"op": "error", "reason": "a room code has %d letters" % CODE_LENGTH, "fatal": true})
		return
	var room: Room = _rooms.get(code)
	if room == null:
		room = Room.new()
		_rooms[code] = room
	if room.guests.size() >= MAX_GUESTS:
		_send(member, {"op": "error", "reason": "the room is full", "fatal": true})
		return
	room.guests.append(member.id)
	member.room = code
	_send(member, {"op": "joined", "code": code, "host": room.host != 0})
	if room.host != 0:
		_send(_members[room.host], {"op": "peer_joined", "id": member.id})

func _leave(member: Member) -> void:
	var room: Room = _rooms.get(member.room)
	if room == null:
		return
	if member.is_host:
		room.host = 0
		for guest_id in room.guests:
			_send(_members[guest_id], {"op": "host_gone"})
	else:
		room.guests.erase(member.id)
		if room.host != 0:
			_send(_members[room.host], {"op": "peer_left", "id": member.id})
	if room.host == 0 and room.guests.is_empty():
		_rooms.erase(member.room)
		log_line.call("room %s closed" % member.room)
	member.room = ""

# Who a message from `member` may go to: a guest of its room for the host, the host for a guest
func _target(member: Member, to: int) -> Member:
	var room: Room = _rooms.get(member.room)
	if room == null:
		return null
	if member.is_host:
		return _members[to] if to in room.guests else null
	return _members[room.host] if room.host != 0 else null

func _send(member: Member, frame: Dictionary) -> void:
	if member.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		member.socket.send(var_to_bytes(frame))

func _new_code() -> String:
	while true:
		var code := ""
		for i in CODE_LENGTH:
			code += CODE_ALPHABET[_rng.randi_range(0, CODE_ALPHABET.length() - 1)]
		if not _rooms.has(code):
			return code
	return ""
