// GG Launch for GameMaker: setup, the HTTP calls (keys, rooms, scores, saves) and the Async HTTP event.
// Every callback gets one struct: the server's answer with ok set to true, or {ok: false, error: {code, message, hint, docs}}.

/// The kit's one state struct, made on first use.
function gg__g() {
	if (!variable_global_exists("gg__data")) {
		global.gg__data = {
			key: "", base_url: GG_DEFAULT_BASE_URL, events: {}, pending: {},
			// The room connection. phase: idle, lookup, joining, open, waiting, resuming.
			phase: "idle", socket: -1, url: "", host_name: "", port: 0, secure: true, token: "",
			code: "", me: undefined, players: [], shared: undefined, join_done: undefined,
			queue: [], kicked: false, attempt: 0, drop_ms: 0, generation: 0, serial: 0
		};
	}
	return global.gg__data;
}

/// Call first. _public_key is pk_... (never sk_...). _events is a struct of handlers, all optional:
/// on_message(data, from_id), on_join(player), on_leave(id), on_host(id), on_state(data), on_away(id), on_back(id),
/// on_reconnecting(), on_reconnected(), on_error(error), on_close(reason).
function gg_init(_public_key, _events = {}, _base_url = GG_DEFAULT_BASE_URL) {
	var _g = gg__g();
	_g.key = _public_key;
	_g.events = _events;
	if (string_char_at(_base_url, string_length(_base_url)) == "/") _base_url = string_delete(_base_url, string_length(_base_url), 1);
	_g.base_url = _base_url;
}

function gg__error(_code, _message, _hint) {
	return { code: _code, message: _message, hint: _hint, docs: GG_DOCS_URL + _code };
}

function gg__fail(_code, _message, _hint) {
	return { ok: false, error: gg__error(_code, _message, _hint) };
}

function gg__done(_callback, _result) {
	if (!is_undefined(_callback)) _callback(_result);
}

/// The anonymous player id, kept on the device: it owns this player's scores and saves. Keep it private.
function gg__pid() {
	ini_open("gg_launch.ini");
	var _pid = ini_read_string("player", "id", "");
	if (string_length(_pid) < 8 || string_length(_pid) > 64) {
		randomise();
		_pid = sha1_string_utf8(string(date_current_datetime()) + ":" + string(get_timer()) + ":" + string(irandom(2000000000))
			+ ":" + string(irandom(2000000000)));
		ini_write_string("player", "id", _pid);
	}
	ini_close();
	return _pid;
}

function gg__http(_method, _path, _body, _callback) {
	var _g = gg__g();
	var _headers = ds_map_create();
	ds_map_add(_headers, "Content-Type", "application/json");
	if (_g.key != "") ds_map_add(_headers, "X-GG-Key", _g.key);
	ds_map_add(_headers, "X-GG-Player", gg__pid());
	var _request = http_request(_g.base_url + _path, _method, _headers, _body);
	ds_map_destroy(_headers);
	if (_request < 0) {
		gg__done(_callback, gg__fail("network", "Could not send the request", "Check the network and the base URL."));
		return;
	}
	_g.pending[$ string(_request)] = { done: _callback };
}

/// Call from the Async - HTTP event: gg_async_http(async_load). Returns true when the event was one of the kit's.
function gg_async_http(_load) {
	var _g = gg__g();
	var _id = string(_load[? "id"]);
	var _request = _g.pending[$ _id];
	if (is_undefined(_request)) return false;
	var _status = _load[? "status"];
	if (_status == 1) return true; // still downloading
	variable_struct_remove(_g.pending, _id);

	var _http_status = _load[? "http_status"];
	var _text = _load[? "result"];
	var _body = undefined;
	if (is_string(_text) && _text != "") {
		try {
			_body = json_parse(_text);
		} catch (_e) {
			_body = undefined;
		}
	}
	var _success = !is_undefined(_http_status) && _http_status >= 200 && _http_status < 300;
	var _result;
	if (is_struct(_body) && is_struct(_body[$ "error"])) {
		_result = { ok: false, error: _body[$ "error"] };
	} else if (_success && _http_status == 204) {
		_result = { ok: true, data: undefined };
	} else if (_success && is_struct(_body)) {
		_body[$ "ok"] = true;
		_result = _body;
	} else if (_status < 0) {
		_result = gg__fail("network", "Could not reach the server", "Check the network and the base URL.");
	} else {
		_result = gg__fail("bad_response", "Request failed with status " + string(_http_status), "Check the base URL points at GG Launch.");
	}
	gg__done(_request.done, _result);
	return true;
}

/// No signup: makes a dev project. Call once while developing and put publicKey in gg_init. Never ship secretKey.
function gg_create_dev_key(_callback) {
	gg__http("POST", GG_DEV_KEY_PATH, "", _callback);
}

/// The answer has code and inviteUrl. A lasting room keeps its code and state after everyone leaves.
function gg_create_room(_max_players = GG_MAX_PLAYERS, _callback = undefined, _lasting = false) {
	var _body = gg__fill(GG_CREATE_ROOM_BODY, {
		key: json_stringify(gg__g().key),
		maxPlayers: json_stringify(_max_players),
		lasting: _lasting ? "true" : "false"
	});
	gg__http("POST", GG_ROOMS_PATH, _body, _callback);
}

/// Board names: a-z 0-9 _ - (1 to 32). Scores come from the game with the public key, so they can be faked.
function gg_submit_score(_board, _points, _name, _callback = undefined, _order = "desc") {
	var _path = gg__fill(GG_SCORE_PATH, { board: gg__url_encode(_board) });
	var _body = gg__fill(GG_SCORE_BODY, { score: json_stringify(_points), name: json_stringify(_name), order: json_stringify(_order) });
	gg__http("POST", _path, _body, _callback);
}

function gg_get_leaderboard(_board, _callback, _limit = 10) {
	gg__http("GET", gg__fill(GG_BOARD_PATH, { board: gg__url_encode(_board), limit: gg__url_encode(_limit) }), "", _callback);
}

/// _data is any JSON value: a struct, array, string, number or bool.
function gg_save(_slot, _data, _callback = undefined) {
	var _path = gg__fill(GG_SAVE_PATH, { slot: gg__url_encode(_slot) });
	gg__http("PUT", _path, gg__fill(GG_SAVE_BODY, { data: json_stringify(_data) }), _callback);
}

/// An empty slot is not an error: ok is true and data is undefined.
function gg_load(_slot, _callback) {
	gg__http("GET", gg__fill(GG_LOAD_PATH, { slot: gg__url_encode(_slot) }), "", _callback);
}
