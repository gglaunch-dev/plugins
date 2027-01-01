// GG Launch for GameMaker: the room connection, reconnecting, and the Async Networking event.

/// {id, name, host, ref}, or undefined outside a room. Read the id as gg_me()[$ "id"].
function gg_me() { return gg__g().me; }
/// Array of {id, name, host, away}.
function gg_players() { return gg__g().players; }
/// The latest shared state set by the host, or undefined.
function gg_state() { return gg__g().shared; }
/// The room code, or "".
function gg_code() { return gg__g().code; }

function gg__emit(_name, _first = undefined, _second = undefined) {
	var _handler = gg__g().events[$ _name];
	if (!is_undefined(_handler)) _handler(_first, _second);
}

/// JSON null arrives as a pointer; the kit hands it on as undefined.
function gg__value(_value) {
	return is_ptr(_value) ? undefined : _value;
}

/// Join a room by its code. The callback gets {ok, code, me, players, state} or {ok: false, error}.
function gg_join_room(_code, _name, _callback = undefined) {
	var _g = gg__g();
	if (_g.phase != "idle") {
		gg__done(_callback, gg__fail("already_joined", "Already in a room", "Call gg_leave() before joining another room."));
		return;
	}
	_g.phase = "lookup";
	_g.generation += 1;
	_g.join_done = _callback;
	_g.kicked = false;
	_g.code = string_upper(string_trim(_code));
	var _values = { code: gg__url_encode(_g.code), name: gg__url_encode(_name), key: gg__url_encode(_g.key), pid: gg__url_encode(gg__pid()) };

	// http://localhost:8787 becomes ws://localhost on port 8787; https becomes wss on 443.
	_g.secure = string_pos("https://", _g.base_url) == 1;
	var _host = string_delete(_g.base_url, 1, _g.secure ? 8 : 7);
	_g.port = _g.secure ? 443 : 80;
	var _colon = string_pos(":", _host);
	if (_colon > 0) {
		_g.port = real(string_delete(_host, 1, _colon));
		_host = string_copy(_host, 1, _colon - 1);
	}
	_g.host_name = _host;
	_g.url = (_g.secure ? "wss://" : "ws://") + _host + gg__fill(GG_JOIN_PATH, _values);

	call_later(10, time_source_units_seconds, method({ generation: _g.generation }, function() {
		var _now = gg__g();
		if (_now.generation != generation || (_now.phase != "lookup" && _now.phase != "joining")) return;
		gg__end_join(gg__fail("timeout", "Timed out joining the room", "The server did not answer in 10 seconds; join again."));
	}));

	// Looking the room up first gets not_found, room_full and plan_limit back with their hints.
	var _bound = method({ generation: _g.generation }, function(_info) {
		var _now = gg__g();
		if (_now.generation != generation || _now.phase != "lookup") return;
		if (_info.ok && _info[$ "open"] == false) {
			_info = gg__fail("room_full", "Room is full", "Create a new room, or one with a higher max_players (2-8).");
		}
		if (!_info.ok) {
			gg__end_join(_info);
			return;
		}
		_now.phase = "joining";
		if (!gg__open_socket(_now.url)) {
			gg__end_join(gg__fail("connection_failed", "Could not open the WebSocket", "Check the base URL and the network."));
		}
	});
	gg__http("GET", gg__fill(GG_ROOM_INFO_PATH, _values), "", _bound);
}

function gg__open_socket(_url) {
	var _g = gg__g();
	_g.socket = network_create_socket(_g.secure ? network_socket_wss : network_socket_ws);
	if (_g.socket < 0) return false;
	if (network_connect_raw_async(_g.socket, _url, _g.port) < 0) {
		gg__close_socket();
		return false;
	}
	return true;
}

function gg__close_socket() {
	var _g = gg__g();
	if (_g.socket >= 0) network_destroy(_g.socket);
	_g.socket = -1;
}

function gg__end_join(_result) {
	var _g = gg__g();
	gg__close_socket();
	_g.phase = "idle";
	_g.code = "";
	var _callback = _g.join_done;
	_g.join_done = undefined;
	gg__done(_callback, _result);
}

/// Sends one text frame. The server refuses binary frames.
function gg__write(_text) {
	var _buffer = buffer_create(string_byte_length(_text), buffer_fixed, 1);
	buffer_write(_buffer, buffer_text, _text);
	var _sent = network_send_raw(gg__g().socket, _buffer, buffer_tell(_buffer), network_send_text);
	buffer_delete(_buffer);
	return _sent >= 0;
}

function gg__send_frame(_frame) {
	var _g = gg__g();
	if (_g.phase == "open") return gg__write(_frame);
	if (_g.phase == "waiting" || _g.phase == "resuming") {
		array_push(_g.queue, _frame); // sent after reconnecting; the newest GG_QUEUE_CAP are kept
		if (array_length(_g.queue) > GG_QUEUE_CAP) array_delete(_g.queue, 0, 1);
		return true;
	}
	gg__emit("on_error", gg__error("closed", "Not connected to a room", "Send only after the gg_join_room callback reports ok."));
	return false;
}

/// To everyone else in the room.
function gg_send(_data) {
	return gg__send_frame(gg__fill(GG_MSG_FRAME, { data: json_stringify(_data) }));
}

/// To one player.
function gg_send_to(_player_id, _data) {
	return gg__send_frame(gg__fill(GG_TO_FRAME, { target: json_stringify(_player_id), data: json_stringify(_data) }));
}

/// Host only: replaces the shared state that everyone, and every later joiner, receives.
function gg_set_state(_data) {
	var _me = gg__g().me;
	if (is_undefined(_me) || !_me[$ "host"]) {
		gg__emit("on_error", gg__error("forbidden", "Host only", "Only the host may set state; check gg_me()[$ \"host\"] first."));
		return false;
	}
	return gg__send_frame(gg__fill(GG_STATE_FRAME, { data: json_stringify(_data) }));
}

/// Call only when the player really quits. A dropped connection reconnects by itself.
function gg_leave() {
	var _g = gg__g();
	if (_g.phase == "lookup" || _g.phase == "joining") {
		_g.generation += 1;
		gg__end_join(gg__fail("closed", "Join was cancelled", "gg_leave() was called while joining."));
	} else if (_g.phase != "idle") {
		if (_g.phase == "open") gg__write(GG_BYE_FRAME);
		gg__finish("leave");
	}
}

function gg__finish(_reason) {
	var _g = gg__g();
	gg__close_socket();
	_g.phase = "idle";
	_g.generation += 1;
	_g.serial += 1;
	_g.queue = [];
	_g.token = "";
	_g.code = "";
	_g.me = undefined;
	_g.players = [];
	_g.shared = undefined;
	gg__emit("on_close", _reason);
}

/// The connection ended without gg_leave().
function gg__dropped() {
	var _g = gg__g();
	gg__close_socket();
	if (_g.phase == "joining") {
		gg__end_join(gg__fail("connection_failed", "Could not join the room",
			"The room may be full or gone, or the nickname invalid (1-16 characters); then retry."));
	} else if (_g.phase == "resuming") {
		gg__schedule_retry();
	} else if (_g.phase == "open") {
		if (_g.kicked) {
			gg__finish("kicked");
			return;
		}
		_g.drop_ms = current_time;
		_g.attempt = 0;
		gg__schedule_retry();
		gg__emit("on_reconnecting");
	}
}

/// Retries with 0.5, 1, 2, then 4 seconds between tries, for as long as the server keeps the seat.
function gg__schedule_retry() {
	var _g = gg__g();
	var _delays = [0.5, 1, 2, 4];
	var _delay = _delays[min(_g.attempt, 3)];
	if (current_time - _g.drop_ms + _delay * 1000 > GG_GRACE_MS) {
		gg__emit("on_error", gg__error("resume_failed", "Could not reconnect before the server released your seat",
			"Call gg_join_room() again to take a new seat."));
		gg__finish("reconnect_failed");
		return;
	}
	_g.attempt += 1;
	_g.phase = "waiting";
	_g.serial += 1;
	call_later(_delay, time_source_units_seconds, method({ serial: _g.serial }, function() {
		var _now = gg__g();
		if (_now.serial != serial || _now.phase != "waiting") return;
		_now.phase = "resuming";
		if (!gg__open_socket(_now.url + gg__fill(GG_RESUME_SUFFIX, { token: gg__url_encode(_now.token) }))) {
			gg__schedule_retry();
			return;
		}
		_now.serial += 1;
		call_later(5, time_source_units_seconds, method({ serial: _now.serial }, function() {
			var _later = gg__g();
			if (_later.serial != serial || _later.phase != "resuming") return;
			gg__close_socket();
			gg__schedule_retry();
		}));
	}));
}

/// Call from the Async - Networking event: gg_async_networking(async_load). Returns true when the event was the kit's.
function gg_async_networking(_load) {
	var _g = gg__g();
	if (_g.socket < 0 || _load[? "id"] != _g.socket) return false;
	var _type = _load[? "type"];
	if (_type == network_type_data) {
		var _size = _load[? "size"];
		var _copy = buffer_create(_size + 1, buffer_fixed, 1);
		buffer_copy(_load[? "buffer"], 0, _size, _copy, 0);
		buffer_poke(_copy, _size, buffer_u8, 0);
		buffer_seek(_copy, buffer_seek_start, 0);
		var _text = buffer_read(_copy, buffer_string);
		buffer_delete(_copy);
		gg__on_frame(_text);
	} else if (_type == network_type_non_blocking_connect) {
		if (!_load[? "succeeded"]) gg__dropped();
	} else if (_type == network_type_disconnect) {
		gg__dropped();
	}
	return true;
}

function gg__find_player(_id) {
	var _players = gg__g().players;
	for (var _i = 0; _i < array_length(_players); _i++) {
		if (_players[_i][$ "id"] == _id) return _i;
	}
	return -1;
}

function gg__on_frame(_text) {
	var _g = gg__g();
	var _frame = undefined;
	try {
		_frame = json_parse(_text);
	} catch (_e) {
		return;
	}
	if (!is_struct(_frame)) return;
	switch (_frame[$ "t"]) {
		case "welcome":
			_g.me = _frame[$ "you"];
			_g.players = _frame[$ "players"];
			_g.shared = gg__value(_frame[$ "state"]);
			_g.token = _frame[$ "resumeToken"];
			var _first = _g.phase == "joining";
			_g.phase = "open";
			if (_first) {
				var _callback = _g.join_done;
				_g.join_done = undefined;
				gg__done(_callback, { ok: true, code: _g.code, me: _g.me, players: _g.players, state: _g.shared });
			} else {
				var _queued = _g.queue;
				_g.queue = [];
				for (var _i = 0; _i < array_length(_queued); _i++) gg__write(_queued[_i]);
				gg__emit("on_reconnected");
			}
			break;
		case "joined":
			array_push(_g.players, _frame[$ "player"]);
			gg__emit("on_join", _frame[$ "player"]);
			break;
		case "left":
			var _gone = gg__find_player(_frame[$ "id"]);
			if (_gone >= 0) array_delete(_g.players, _gone, 1);
			gg__emit("on_leave", _frame[$ "id"]);
			break;
		case "away":
			var _lost = gg__find_player(_frame[$ "id"]);
			if (_lost >= 0) _g.players[_lost][$ "away"] = true;
			gg__emit("on_away", _frame[$ "id"]);
			break;
		case "back":
			var _returned = gg__find_player(_frame[$ "id"]);
			if (_returned >= 0) _g.players[_returned][$ "away"] = false;
			gg__emit("on_back", _frame[$ "id"]);
			break;
		case "host":
			for (var _p = 0; _p < array_length(_g.players); _p++) {
				_g.players[_p][$ "host"] = _g.players[_p][$ "id"] == _frame[$ "id"];
			}
			_g.me[$ "host"] = _g.me[$ "id"] == _frame[$ "id"];
			gg__emit("on_host", _frame[$ "id"]);
			break;
		case "msg":
			gg__emit("on_message", gg__value(_frame[$ "data"]), _frame[$ "from"]);
			break;
		case "state":
			_g.shared = gg__value(_frame[$ "data"]);
			gg__emit("on_state", _g.shared);
			break;
		case "kicked":
			_g.kicked = true;
			break;
		case "error":
			var _error = {
				code: _frame[$ "code"], message: _frame[$ "message"], hint: _frame[$ "hint"], docs: _frame[$ "docs"]
			};
			if (_g.phase == "joining") gg__end_join({ ok: false, error: _error });
			else gg__emit("on_error", _error);
			break;
	}
}
