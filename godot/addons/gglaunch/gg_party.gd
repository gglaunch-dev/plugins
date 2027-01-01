extends Node
class_name GGParty
## GG Launch client for Godot 4 (rooms over the relay, leaderboards, saves, shared data). One file, no addons. Docs: https://api.gglaunch.dev/llms-full.txt
## Add it to the scene tree, set `key`, connect the signals, then await join_room().
## Send only JSON types (no Vector2 or Color). Every number you receive is a float.

signal message(data: Variant, from_id: String)
signal joined(player: Dictionary)
signal left(id: String)
signal host_changed(id: String)
signal state_changed(data: Variant)
signal error(err: Dictionary)
signal closed(code: int, reason: String)
signal away(id: String)
signal back(id: String)
signal reconnecting()
signal reconnected()
signal open_changed(open: bool) ## Quick match rooms: the host opened or closed the room to new matches.
signal rolled(roll: Dictionary) ## Dice the server rolled, yours too: {from, sides, results, tag?, seq}.
signal cards(deck_name: String, hand: Array) ## Your whole hand in a deck. Only you get it.
signal deck_changed(deck: Dictionary) ## What everyone knows: {deck, left, hands: {player_id: count}, table}.
signal turn_changed(turn: Dictionary) ## {player, n, endsAt?, reason}. player is null when turns stopped.
signal _join_done(result: Dictionary)

enum _Phase { IDLE, JOINING, OPEN, WAITING, RESUMING }

const _BACKOFF_MS: Array[int] = [500, 1000, 2000, 4000]
const _GRACE_MS := 30000
const _QUEUE_CAP := 50
const _PID_FILE := "user://gg_party_pid"

var base_url := "https://api.gglaunch.dev"
var key := "" ## Your public key (pk_...). Never put the secret key (sk_...) in a game.
var me: Dictionary: get = _get_me ## {id, name, host, ref}. ref is your leaderboard entry id, used for bans.
var players: Array: get = _get_players ## [{id, name, host, away?}]
var state: Variant: get = _get_state ## Latest shared state set by the host, or null.
var code: String: get = _get_code ## Room code.
var open: Variant: get = _get_open ## Quick match rooms: true or false, whether it takes new matches. null in private rooms.
var turn_player: String: get = _get_turn_player ## Whose turn it is, or "" when turns are not running.

var _me: Dictionary = {}
var _players: Array = []
var _state: Variant = null
var _code := ""
var _open: Variant = null
var _turn_player := ""
var _pings: Dictionary = {} # ping number -> answered
var _ping_n := 0
var _phase := _Phase.IDLE
var _ws: WebSocketPeer
var _old: WebSocketPeer # a socket that is still finishing its close handshake
var _url := ""
var _token := ""
var _queue: Array[String] = []
var _kicked := false
var _attempt := 0
var _generation := 0
var _drop_ms := 0
var _next_ms := 0
var _deadline_ms := 0

func _get_me() -> Dictionary: return _me
func _get_players() -> Array: return _players
func _get_state() -> Variant: return _state
func _get_code() -> String: return _code
func _get_open() -> Variant: return _open
func _get_turn_player() -> String: return _turn_player

func _init() -> void: process_mode = Node.PROCESS_MODE_ALWAYS # keep the connection alive while the game is paused

## Zero signup: creates a dev project. Call once, then keep publicKey in your game.
func create_dev_key() -> Dictionary: return await _http("/api/v1/projects/dev", HTTPClient.METHOD_POST)

## lasting: the room keeps its code and state after everyone leaves (your plan limits how many).
func create_room(max_players := 8, lasting := false) -> Dictionary: return await _http("/api/v1/rooms", HTTPClient.METHOD_POST, JSON.stringify({"key": key, "maxPlayers": max_players, "lasting": lasting}), true)

func join_room(room_code: String, player_name: String) -> Dictionary:
	if _phase != _Phase.IDLE:
		return _fail("already_joined", "Already in a room", "Call leave() before joining another room.")
	_phase = _Phase.JOINING
	_generation += 1
	var generation := _generation
	var wanted := room_code.strip_edges().to_upper()
	var query := "key=%s&pid=%s" % [key.uri_encode(), _pid().uri_encode()]
	# Looking the room up first gets not_found, room_full and plan_limit back with their hints.
	var info := await _http("/api/v1/rooms/%s?%s" % [wanted.uri_encode(), query])
	if generation != _generation:
		return _fail("closed", "Join was cancelled", "leave() was called while joining.")
	if info.ok and not info.get("open", false):
		info = _fail("room_full", "Room is full", "Create a new room with create_room(), or one with a higher max_players (2-8).")
	if not info.ok:
		_phase = _Phase.IDLE
		return info
	_code = wanted
	_kicked = false
	_url = "%s/api/v1/rooms/%s/ws?name=%s&%s" % ["ws" + base_url.trim_suffix("/").trim_prefix("http"), wanted.uri_encode(), player_name.uri_encode(), query]
	if not _open_socket(_url, 10000):
		_phase = _Phase.IDLE
		return _fail("connection_failed", "Could not open the WebSocket", "Check base_url and the network connection.")
	return await _join_done

## Join an open room with the same mode and size, or make one: no code to share. Same result as join_room, plus matched.
func quick_match(mode := "default", max_players := 8, player_name := "Player") -> Dictionary:
	if _phase != _Phase.IDLE:
		return _fail("already_joined", "Already in a room", "Call leave() before joining another room.")
	var result: Dictionary = {}
	for attempt in 2:
		_phase = _Phase.JOINING
		_generation += 1
		var generation := _generation
		var found := await _http("/api/v1/match", HTTPClient.METHOD_POST, JSON.stringify({"key": key, "mode": mode, "maxPlayers": max_players}), true)
		if generation != _generation:
			return _fail("closed", "Join was cancelled", "leave() was called while joining.")
		_phase = _Phase.IDLE
		if not found.ok:
			return found
		result = await join_room(found.code, player_name)
		if result.ok:
			result["matched"] = found.matched
		# The seat went or the room ended before we got there: ask once more.
		if result.ok or not result.error.get("code") in ["room_full", "not_found", "connection_failed"]:
			break
	return result

## Leaderboards and cloud saves. Scores come from the client, so they can be faked. Names: a-z 0-9 _ - (max 32).
func submit_score(board: String, score: int, player_name: String, order := "desc") -> Dictionary:
	return await _http("/api/v1/leaderboards/%s/scores" % board.uri_encode(), HTTPClient.METHOD_POST, JSON.stringify({"score": score, "name": player_name, "order": order}), true)

func get_leaderboard(board: String, limit := 10) -> Dictionary:
	return await _http("/api/v1/leaderboards/%s?limit=%d" % [board.uri_encode(), limit], HTTPClient.METHOD_GET, "", true)

func save_data(slot: String, data: Variant) -> Dictionary:
	return await _http("/api/v1/saves/%s" % slot.uri_encode(), HTTPClient.METHOD_PUT, JSON.stringify({"data": data}), true)

## An empty slot is not an error: {ok: true, data: null}.
func load_data(slot: String) -> Dictionary:
	var result := await _http("/api/v1/saves/%s?empty=1" % slot.uri_encode(), HTTPClient.METHOD_GET, "", true)
	if result.ok and not result.has("data"): # 204: nothing saved yet
		return {"ok": true, "slot": slot, "data": null}
	return result

## Deletes this player's saves, leaderboard entries, achievements and player data in this game. Cannot be undone. Result: {ok: true}.
func forget_me() -> Dictionary: return await _http("/api/v1/player", HTTPClient.METHOD_DELETE, "", true)

## Shared game data every player reads. Any player can write an unlocked key, so treat it as untrusted.
## A missing key is not an error: {ok: true, data: null, version: 0}.
func get_data(key_name: String) -> Dictionary:
	var result := await _http(_data_path(key_name), HTTPClient.METHOD_GET, "", true)
	if not result.ok and result.error.get("code") == "not_found":
		return {"ok": true, "key": key_name, "data": null, "version": 0, "locked": false}
	return result

## Last write wins, unless if_version is 0 or more (0: only create); then a changed key returns version_conflict.
func set_data(key_name: String, data: Variant, if_version := -1) -> Dictionary:
	var body := {"data": data}
	if if_version >= 0: body["ifVersion"] = if_version
	return await _http(_data_path(key_name), HTTPClient.METHOD_PUT, JSON.stringify(body), true)

func list_data(prefix := "", limit := 50) -> Dictionary:
	return await _http("/api/v1/data?prefix=%s&limit=%d" % [prefix.uri_encode(), limit], HTTPClient.METHOD_GET, "", true)

var _error_reports := 0

## Tells the game's maker about a problem on this device (read it with the secret key or on the dashboard). Fire and
## forget, at most 5 per run; put no names or other personal data in the message.
func report_error(message: String) -> void:
	if _error_reports >= 5 or message.is_empty():
		return
	_error_reports += 1
	_http("/api/v1/errors", HTTPClient.METHOD_POST, JSON.stringify({"message": message.left(300), "sdk": "godot-1"}))

## "." and ".." would vanish from the URL path; "..." reaches the server, which refuses it.
func _data_path(key_name: String) -> String: return "/api/v1/data/" + ("..." if key_name in [".", ".."] else key_name.uri_encode())

func send(data: Variant) -> bool: return _frame({"t": "msg", "data": data})
func send_to(player_id: String, data: Variant) -> bool: return _frame({"t": "to", "target": player_id, "data": data})
func set_state(data: Variant) -> bool: return _host_only("set state") and _frame({"t": "state", "data": data})
func kick(player_id: String) -> bool: return _host_only("kick players") and _frame({"t": "kick", "target": player_id})
## Host only: remove a player and keep them out of this room.
func ban(player_id: String) -> bool: return _host_only("ban players", "not_host") and _frame({"t": "ban", "id": player_id})

## Host of a quick match room only: close it to new matches (the game started) or open it again.
func set_open(open: bool) -> bool: return _host_only("open or close matching", "bad_message") and _frame({"t": "open", "open": open})

## Fair-play helpers: the server rolls, shuffles, holds the hands and keeps the turn order. See the rolled, cards,
## deck_changed and turn_changed signals; a refused request arrives as the error signal.
func roll(sides := 6, count := 1, tag := "") -> bool:
	var frame := {"t": "roll", "sides": sides, "count": count}
	if not tag.is_empty(): frame["tag"] = tag
	return _frame(frame)

## Host only. opts: {"preset": "standard52" or "standard54"} or {"cards": [...]}, plus optional "draw": "host" or "anyone".
func create_deck(deck_name: String, opts := {"preset": "standard52"}) -> bool:
	var frame := opts.duplicate()
	frame.merge({"t": "deck.create", "deck": deck_name}, true)
	return _host_only("create a deck", "not_host") and _frame(frame)

## Host only. to: a player id or "table".
func deal(deck_name: String, to: String, count := 1) -> bool: return _host_only("deal cards", "not_host") and _frame({"t": "deck.deal", "deck": deck_name, "to": to, "count": count})
## Take cards yourself. The deck needs "draw": "anyone" (the host always may).
func draw_cards(deck_name: String, count := 1) -> bool: return _frame({"t": "deck.draw", "deck": deck_name, "count": count})
## Move cards you hold to the table, or to another player.
func play_cards(deck_name: String, played: Array, to := "table") -> bool: return _frame({"t": "deck.play", "deck": deck_name, "cards": played, "to": to})
## Host only. collect: put every hand and the table back first.
func shuffle_deck(deck_name: String, collect := false) -> bool: return _host_only("shuffle", "not_host") and _frame({"t": "deck.shuffle", "deck": deck_name, "collect": collect})
## Asks for your hand and the deck again (cards and deck_changed).
func get_hand(deck_name: String) -> bool: return _frame({"t": "deck.hand", "deck": deck_name})

## Host only. order: player ids (empty: everyone, in join order). seconds: 5 to 600 per turn, 0 for no limit.
func start_turns(order: Array = [], seconds := 0) -> bool:
	var frame := {"t": "turns.start"}
	if not order.is_empty(): frame["order"] = order
	if seconds > 0: frame["seconds"] = seconds
	return _host_only("start turns", "not_host") and _frame(frame)

func end_turn() -> bool: return _frame({"t": "turns.end"}) ## The current player or the host.
func stop_turns() -> bool: return _host_only("stop turns", "not_host") and _frame({"t": "turns.stop"})

## Round trip to the server: {ok: true, ms} or {ok: false, error}. Await it.
func ping() -> Dictionary:
	if _phase != _Phase.OPEN:
		return _fail("closed", "Connection is closed", "Await join_room() before ping().")
	_ping_n += 1
	var n := _ping_n
	var socket := _ws
	var started := Time.get_ticks_msec()
	_pings[n] = false
	socket.send_text(JSON.stringify({"t": "ping", "n": n}))
	while Time.get_ticks_msec() - started < 5000:
		if _pings[n]:
			_pings.erase(n)
			return {"ok": true, "ms": Time.get_ticks_msec() - started}
		if socket != _ws or _phase != _Phase.OPEN:
			_pings.erase(n)
			return _fail("closed", "Connection is closed", "Ping again after the reconnected signal.")
		await get_tree().process_frame
	_pings.erase(n)
	return _fail("timeout", "Ping timed out", "The connection may be dead; call leave() and join_room() again.")

## Call only when the player really quits. A dropped connection reconnects by itself.
func leave() -> void:
	if _phase == _Phase.JOINING:
		_generation += 1
		if _ws == null:
			_phase = _Phase.IDLE
		else:
			_end_join(_fail("closed", "Join was cancelled", "leave() was called while joining."))
	elif _phase != _Phase.IDLE:
		if _phase == _Phase.OPEN:
			_ws.send_text(JSON.stringify({"t": "bye"}))
		_retire_socket()
		_finish(1000, "leave")

## Test hook: cuts the connection without a close frame, as a network loss would.
func _debug_drop() -> void:
	if _ws: _ws.close(-1)

func _process(_delta: float) -> void:
	if _old: _old.poll() # lets the close handshake of a retired socket finish
	if _phase == _Phase.WAITING:
		if Time.get_ticks_msec() >= _next_ms:
			_phase = _Phase.RESUMING
			if not _open_socket("%s&resume=%s" % [_url, _token.uri_encode()], 5000):
				_schedule_retry()
		return
	var socket := _ws
	if not socket: return
	socket.poll()
	# A signal handler may call leave(), which replaces _ws: stop reading then.
	while socket == _ws and socket.get_available_packet_count() > 0:
		_on_frame(socket.get_packet().get_string_from_utf8())
	if socket != _ws:
		return
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_on_closed(socket.get_close_code(), socket.get_close_reason())
	elif _phase != _Phase.OPEN and Time.get_ticks_msec() > _deadline_ms:
		if _phase == _Phase.JOINING:
			_end_join(_fail("timeout", "Timed out joining the room", "The server did not answer in 10 seconds; retry join_room()."))
		else:
			_retire_socket()
			_schedule_retry()

func _open_socket(url: String, timeout_ms: int) -> bool:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 18
	_ws.outbound_buffer_size = 1 << 20
	_deadline_ms = Time.get_ticks_msec() + timeout_ms
	var ok := _ws.connect_to_url(url) == OK
	if not ok: _ws = null
	return ok

func _retire_socket() -> void:
	if _ws != null:
		_ws.close(1000, "leave")
		_old = _ws
		_ws = null

func _on_closed(close_code: int, reason: String) -> void:
	if close_code < 0: close_code = 1006 # no close frame
	_ws = null
	if _phase == _Phase.JOINING:
		_end_join(_fail("connection_failed", "Could not join the room (close code %d)" % close_code, "The room may be full or gone, or the nickname invalid (1-16 characters); then retry."))
	elif _phase == _Phase.RESUMING:
		_schedule_retry()
	elif _kicked or close_code == 4001 or close_code == 1008 or (close_code == 1001 and reason == "room expired"):
		_finish(close_code, reason)
	else:
		_drop_ms = Time.get_ticks_msec()
		_attempt = 0
		_schedule_retry()
		reconnecting.emit()

func _schedule_retry() -> void:
	var delay := _BACKOFF_MS[mini(_attempt, _BACKOFF_MS.size() - 1)]
	if Time.get_ticks_msec() - _drop_ms + delay > _GRACE_MS:
		error.emit(_error("resume_failed", "Could not reconnect before the server released your seat", "Call join_room() again to take a new seat."))
		_finish(1006, "reconnect failed")
		return
	_attempt += 1
	_next_ms = Time.get_ticks_msec() + delay
	_phase = _Phase.WAITING

func _finish(close_code: int, reason: String) -> void:
	_phase = _Phase.IDLE
	_queue.clear()
	_token = ""
	closed.emit(close_code, reason)

func _end_join(result: Dictionary) -> void:
	_retire_socket()
	_phase = _Phase.IDLE
	_join_done.emit(result)

func _on_frame(text: String) -> void:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return
	var f: Dictionary = json.data
	match f.get("t"):
		"welcome":
			_me = f.you
			_players = f.players
			_state = f.get("state")
			_token = f.resumeToken
			_open = f.get("open")
			_turn_player = "" # a turn frame follows when turns are running
			var first := _phase == _Phase.JOINING
			_phase = _Phase.OPEN
			if first:
				_join_done.emit({"ok": true, "code": _code, "me": _me, "players": _players, "state": _state})
			else:
				for raw in _queue:
					_ws.send_text(raw)
				_queue.clear()
				reconnected.emit()
		"joined":
			_players.append(f.player)
			joined.emit(f.player)
		"left":
			_players = _players.filter(func(p: Dictionary) -> bool: return p.id != f.id)
			left.emit(f.id)
		"away", "back":
			for p in _players:
				if p.id == f.id:
					p["away"] = f.t == "away"
			(away if f.t == "away" else back).emit(f.id)
		"host":
			for p in _players:
				p["host"] = p.id == f.id
			_me["host"] = _me.id == f.id
			host_changed.emit(f.id)
		"msg":
			message.emit(f.get("data"), f.from)
		"state":
			_state = f.get("data")
			state_changed.emit(_state)
		"open":
			_open = f.open
			open_changed.emit(f.open)
		"rolled":
			f.erase("t")
			rolled.emit(f)
		"cards":
			cards.emit(f.deck, f.cards)
		"deck":
			f.erase("t")
			deck_changed.emit(f)
		"turn":
			f.erase("t")
			_turn_player = "" if f.get("player") == null else str(f.player)
			turn_changed.emit(f)
		"pong":
			if _pings.has(int(f.n)):
				_pings[int(f.n)] = true
		"kicked":
			_kicked = true
		"error":
			var err := _error(f.get("code", "error"), f.get("message", "Server error"), f.get("hint", ""), f.get("docs", ""))
			if _phase == _Phase.JOINING:
				_end_join({"ok": false, "error": err})
			else:
				error.emit(err)

func _frame(frame: Dictionary) -> bool:
	if _phase == _Phase.OPEN:
		return _ws.send_text(JSON.stringify(frame)) == OK
	if _phase == _Phase.WAITING or _phase == _Phase.RESUMING:
		_queue.append(JSON.stringify(frame)) # sent after reconnecting; the newest 50 are kept
		if _queue.size() > _QUEUE_CAP:
			_queue.pop_front()
		return true
	error.emit(_error("closed", "Not connected to a room", "Await join_room() before sending."))
	return false

func _host_only(what: String, error_code := "forbidden") -> bool:
	if _me.get("host", false):
		return true
	error.emit(_error(error_code, "Host only", "Only the host may %s; check me.host first." % what))
	return false

func _error(error_code: String, text: String, hint: String, docs := "") -> Dictionary:
	var link := docs if docs else "https://api.gglaunch.dev/docs/errors.html#" + error_code
	return {"code": error_code, "message": text, "hint": hint, "docs": link}

func _fail(error_code: String, text: String, hint: String) -> Dictionary: return {"ok": false, "error": _error(error_code, text, hint)}

## Returns {ok: true, ...body} or {ok: false, error}. Never crashes on a network failure.
func _http(path: String, method := HTTPClient.METHOD_GET, body := "", as_player := false) -> Dictionary:
	var offline := _fail("network", "Could not reach the server", "Check the network and base_url; GGParty must be added to the scene tree.")
	if not is_inside_tree():
		return offline
	var request := HTTPRequest.new()
	request.timeout = 10.0
	add_child(request)
	var headers := PackedStringArray(["content-type: application/json"])
	if not key.is_empty():
		headers.append("x-gg-key: " + key.uri_encode())
	if as_player:
		headers.append("x-gg-player: " + _pid())
	if request.request(base_url.trim_suffix("/") + path, headers, method, body) != OK:
		request.queue_free()
		return offline
	var reply: Array = await request.request_completed # [result, status, headers, body]
	request.queue_free()
	if reply[0] != HTTPRequest.RESULT_SUCCESS:
		return offline
	var status: int = reply[1]
	if status == 204:
		return {"ok": true}
	var json := JSON.new()
	var parsed: bool = json.parse((reply[3] as PackedByteArray).get_string_from_utf8()) == OK and json.data is Dictionary
	if parsed and status >= 200 and status < 300:
		var result: Dictionary = json.data
		result["ok"] = true
		return result
	if parsed and json.data.get("error") is Dictionary:
		return {"ok": false, "error": json.data.error}
	return _fail("http_%d" % status, "Request failed (%d)" % status, "Check base_url points at the GG Launch server.")

## Stable anonymous player id: counts monthly players and owns this player's scores and saves. Keep it private.
func _pid() -> String:
	var saved := FileAccess.get_file_as_string(_PID_FILE).strip_edges()
	if saved.length() >= 8 and saved.length() <= 64:
		return saved
	var fresh := Crypto.new().generate_random_bytes(16).hex_encode()
	var file := FileAccess.open(_PID_FILE, FileAccess.WRITE)
	if file != null:
		file.store_string(fresh)
	return fresh
