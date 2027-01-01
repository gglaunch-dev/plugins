// GG Launch for GameMaker: every request path, body and frame the kit sends, and the two text helpers they need.
// The server checks these shapes, so change them only together with the protocol (section 4 of
// https://api.gglaunch.dev/llms-full.txt). In the path templates, values are URL encoded; in bodies and frames they are JSON.

#macro GG_DEFAULT_BASE_URL "https://api.gglaunch.dev"
#macro GG_DOCS_URL "https://api.gglaunch.dev/docs/errors.html#"
#macro GG_MAX_PLAYERS 8
#macro GG_GRACE_MS 30000
#macro GG_QUEUE_CAP 50

#macro GG_DEV_KEY_PATH "/api/v1/projects/dev"
#macro GG_ROOMS_PATH "/api/v1/rooms"
#macro GG_ROOM_INFO_PATH "/api/v1/rooms/$code?key=$key&pid=$pid"
#macro GG_JOIN_PATH "/api/v1/rooms/$code/ws?name=$name&key=$key&pid=$pid"
#macro GG_RESUME_SUFFIX "&resume=$token"
#macro GG_SCORE_PATH "/api/v1/leaderboards/$board/scores"
#macro GG_BOARD_PATH "/api/v1/leaderboards/$board?limit=$limit"
#macro GG_SAVE_PATH "/api/v1/saves/$slot"
#macro GG_LOAD_PATH "/api/v1/saves/$slot?empty=1"

#macro GG_CREATE_ROOM_BODY "{\"key\":$key,\"maxPlayers\":$maxPlayers,\"lasting\":$lasting}"
#macro GG_SCORE_BODY "{\"score\":$score,\"name\":$name,\"order\":$order}"
#macro GG_SAVE_BODY "{\"data\":$data}"

#macro GG_MSG_FRAME "{\"t\":\"msg\",\"data\":$data}"
#macro GG_TO_FRAME "{\"t\":\"to\",\"target\":$target,\"data\":$data}"
#macro GG_STATE_FRAME "{\"t\":\"state\",\"data\":$data}"
#macro GG_BYE_FRAME "{\"t\":\"bye\"}"

/// Replaces each $name in a template with _values[$ "name"], in one pass, so a value is never read as a placeholder.
function gg__fill(_template, _values) {
	var _out = "";
	var _length = string_length(_template);
	var _i = 1;
	while (_i <= _length) {
		var _c = string_char_at(_template, _i);
		_i += 1;
		if (_c != "$") {
			_out += _c;
			continue;
		}
		var _name = "";
		while (_i <= _length) {
			var _o = ord(string_char_at(_template, _i));
			if (!((_o >= ord("a") && _o <= ord("z")) || (_o >= ord("A") && _o <= ord("Z")))) break;
			_name += chr(_o);
			_i += 1;
		}
		_out += string(_values[$ _name]);
	}
	return _out;
}

/// Percent-encodes the UTF-8 bytes of a value for a URL.
function gg__url_encode(_value) {
	var _text = string(_value);
	var _size = string_byte_length(_text);
	if (_size == 0) return "";
	var _buffer = buffer_create(_size, buffer_fixed, 1);
	buffer_write(_buffer, buffer_text, _text);
	var _hex = "0123456789ABCDEF";
	var _out = "";
	for (var _i = 0; _i < _size; _i++) {
		var _b = buffer_peek(_buffer, _i, buffer_u8);
		var _safe = (_b >= 48 && _b <= 57) || (_b >= 65 && _b <= 90) || (_b >= 97 && _b <= 122)
			|| _b == 45 || _b == 46 || _b == 95 || _b == 126;
		if (_safe) {
			_out += chr(_b);
		} else {
			_out += "%" + string_char_at(_hex, (_b div 16) + 1) + string_char_at(_hex, (_b mod 16) + 1);
		}
	}
	buffer_delete(_buffer);
	return _out;
}
