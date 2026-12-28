extends Node
## Online co-op link for Tank Fury: two tanks fight the same mission.
## The host phone runs the whole battle (enemies, damage, pickups) and publishes a
## snapshot; the guest phone drives its own tank and sends its position, its hits on
## enemies and the pickups it took. Both sides talk through the Firebase Realtime
## Database REST API at rooms/<6-digit code>/<h|g> (same rules as Command Strike).
## Setting COOP_FILE_DIR swaps the network for JSON files so two copies of the game
## can be tested on one computer.

const DB := "https://command-strike-online-default-rtdb.europe-west1.firebasedatabase.app"
const SEND_EVERY := 0.11

var code := ""
var host := true
var me := "h"
var other := "g"
var file_dir := ""
var remote := {}          # latest state received from the other phone
var remote_seq := -1
var _seq := 0
var _send_t := 0.0
var _send_busy := false
var _poll_busy := false
var _pending: Dictionary = {}
var _http_send: HTTPRequest
var _http_poll: HTTPRequest
var last_heard := 0.0     # seconds since the other phone last answered


func setup(room: String, is_host: bool) -> void:
	code = room
	host = is_host
	me = "h" if is_host else "g"
	other = "g" if is_host else "h"
	file_dir = OS.get_environment("COOP_FILE_DIR")
	if file_dir == "":
		_http_send = HTTPRequest.new()
		_http_poll = HTTPRequest.new()
		add_child(_http_send)
		add_child(_http_poll)
		_http_send.request_completed.connect(func(_r, _c, _h, _b): _send_busy = false)
		_http_poll.request_completed.connect(_on_poll)
		_http_poll.timeout = 4.0
		_http_send.timeout = 4.0


## Queue this phone's newest state; it goes out on the next send tick.
func publish(state: Dictionary) -> void:
	_pending = state


func _process(dt: float) -> void:
	last_heard += dt
	_send_t -= dt
	if _send_t <= 0.0 and not _pending.is_empty():
		_send_t = SEND_EVERY
		_seq += 1
		_pending["seq"] = _seq
		_send(_pending)
	_poll()


func _send(state: Dictionary) -> void:
	var body := JSON.stringify(state)
	if file_dir != "":
		var f := FileAccess.open(file_dir.path_join("%s_%s.json" % [code, me]), FileAccess.WRITE)
		if f:
			f.store_string(body)
		return
	if _send_busy:
		return
	_send_busy = true
	var err := _http_send.request("%s/rooms/%s/%s.json" % [DB, code, me], ["Content-Type: application/json"], HTTPClient.METHOD_PUT, body)
	if err != OK:
		_send_busy = false


func _poll() -> void:
	if file_dir != "":
		var p := file_dir.path_join("%s_%s.json" % [code, other])
		if FileAccess.file_exists(p):
			_take(FileAccess.get_file_as_string(p))
		return
	if _poll_busy:
		return
	_poll_busy = true
	if _http_poll.request("%s/rooms/%s/%s.json" % [DB, code, other]) != OK:
		_poll_busy = false


func _on_poll(_result: int, rc: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	_poll_busy = false
	if rc == 200:
		_take(body.get_string_from_utf8())


func _take(txt: String) -> void:
	var v = JSON.parse_string(txt)
	if typeof(v) != TYPE_DICTIONARY:
		return
	var s := int(v.get("seq", 0))
	if s != remote_seq:
		remote_seq = s
		remote = v
		last_heard = 0.0


## Remove the room when the battle is over (host only).
func close_room() -> void:
	if file_dir != "" or not host:
		return
	var h := HTTPRequest.new()
	add_child(h)
	h.request("%s/rooms/%s.json" % [DB, code], [], HTTPClient.METHOD_DELETE)
