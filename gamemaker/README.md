# GG Launch for GameMaker

**Status: Preview: not yet run in GameMaker.** The request paths, bodies and frames in `gg_wire.gml` are checked against the
service; the GML itself has not been compiled. If something does not compile, fix it and keep `gg_wire.gml`'s templates as they are.

Multiplayer rooms (2 to 8 players), leaderboards and cloud saves. GameMaker 2023 or later, written for desktop and mobile
targets. No extensions and no server of your own. Full reference for AI coding agents: https://api.gglaunch.dev/llms.txt

The repository, with every GG Launch kit, engine example and starter (MIT): https://github.com/gglaunch-dev/plugins

## Install

1. In the Asset Browser, create three Script assets named `gg_wire`, `gg_http` and `gg_room`.
2. Replace each script's contents with the file of the same name from the `gamemaker/` folder.
3. Create an object, for example `obj_gg`, tick **Persistent**, and place one instance in your first room.
4. Add these events to it:

| Event | Code |
|---|---|
| Create | `gg_init("pk_...", { ... });` (see the example) |
| Other, Async - Networking | `gg_async_networking(async_load);` |
| Other, Async - HTTP | `gg_async_http(async_load);` |
| Other, Game End | `gg_leave();` |

Without both Async events nothing arrives.

A public key: `curl -X POST https://api.gglaunch.dev/api/v1/projects/dev` (no signup). Put `publicKey` in the game, open `claimUrl`
within 7 days to keep the project, and never ship `secretKey`.

## Working example

Create event of `obj_gg`. Run one copy with `join_code` empty, then a second with the code the first one logs.

```gml
join_code = "";
gg_init("pk_your_public_key", {
	on_message: function(_data, _from) { show_debug_message(_from + " sent " + json_stringify(_data)); },
	on_join: function(_player) { gg_send({ hello: true }); },
	on_error: function(_error) { show_debug_message(_error.code + ": " + _error.hint); }
});

join = function(_code) {
	gg_join_room(_code, "Alice", function(_result) {
		if (_result.ok) show_debug_message("Room code: " + _result.code);
		else show_debug_message(_result.error.code + ": " + _result.error.hint);
	});
};

if (join_code != "") join(join_code);
else gg_create_room(4, function(_made) {
	if (_made.ok) join(_made.code);
	else show_debug_message(_made.error.code + ": " + _made.error.hint);
});
```

## API

Nothing blocks: HTTP calls and joining answer through a callback that gets `{ok: true, ...}` or
`{ok: false, error: {code, message, hint, docs}}`. Read the hint.

- `gg_init(public_key, handlers, base_url)`: first. `base_url` defaults to `https://api.gglaunch.dev`.
- `gg_create_dev_key(callback)`, `gg_create_room(max_players, callback, lasting)`, `gg_join_room(code, name, callback)`.
- `gg_send(data)`, `gg_send_to(player_id, data)`, `gg_set_state(data)` (host only), `gg_leave()`.
- `gg_me()`, `gg_players()`, `gg_state()`, `gg_code()`.
- `gg_submit_score(board, points, name, callback, order)`, `gg_get_leaderboard(board, callback, limit)`.
- `gg_save(slot, data, callback)`, `gg_load(slot, callback)` (`data` is `undefined` when nothing was saved).
- `gg_async_networking(async_load)`, `gg_async_http(async_load)`.
- Handlers, all optional: `on_message(data, from_id)`, `on_join(player)`, `on_leave(id)`, `on_host(id)`, `on_state(data)`,
  `on_away(id)`, `on_back(id)`, `on_reconnecting()`, `on_reconnected()`, `on_error(error)`, `on_close(reason)`.
  `reason` is `leave`, `kicked` or `reconnect_failed`.

Data is any JSON value: a struct, array, string, number or bool. `id` and `score` are also built-in GameMaker variable names,
so read them from the kit's structs with the accessor: `player[$ "id"]`, `entry[$ "score"]`.

## Reconnect

A dropped connection keeps the seat for 30 seconds. The kit retries by itself (`on_reconnecting`, then `on_reconnected`, same id
and name) and keeps the newest 50 sends made meanwhile. If it cannot, `on_error` gives `resume_failed`, then `on_close`: join
again. GameMaker does not report WebSocket close codes, so a room that expired or a rate-limit close also goes through these
retries before `on_close`.

Player sign-in (Google, Discord) is not available in this kit yet; only the JavaScript SDK has it.

## Limits

- 2 to 8 players per room (4 on an unclaimed dev project). Nicknames 1 to 16 characters.
- A message's data at most 8 KB, shared state 32 KB, any frame 16 KB. 30 messages a second (bursts of 60); send positions at most
  about 15 times a second.
- Saves: 32 KB (8 KB on a dev project), 3 slots per player. Board and slot names: 1 to 32 characters from `a-z 0-9 _ -`.
- Scores come from the game with the public key, so they can be faked. Do not use them for prizes.
- An HTML5 export sends a browser Origin: it must be in your project's allowed origins (empty allows any).
- The anonymous player id is kept in `gg_launch.ini`, so two copies on one computer share scores and saves.

Not in this kit yet (the protocol has them, see section 4 of https://api.gglaunch.dev/llms-full.txt): quick match, kick and ban,
dice, cards and turns, shared game data, ping, fast mode, automatic error reports.

## GameMaker functions used

For a reviewer: every built-in the three scripts call. "Check" marks what is worth confirming in the manual first.

To check:

- `network_create_socket` with `network_socket_ws` / `network_socket_wss`: `wss` needs a recent 2023 release or later.
- `network_connect_raw_async(socket, url, port)`: check that the path and query string in `url` reach the server.
- `network_send_raw(socket, buffer, size, network_send_text)`: check the fourth argument; binary frames are refused.
- `network_destroy`: check that a `bye` sent just before it is still delivered.
- Async Networking keys `id`, `type`, `buffer`, `size`, `succeeded` and the types `network_type_data`,
  `network_type_disconnect`, `network_type_non_blocking_connect`: check a WebSocket client gets the disconnect event.
- Async HTTP keys `id`, `status`, `http_status`, `result`: check the error body arrives in `result` for a 4xx answer.
- `call_later(seconds, time_source_units_seconds, method)`.
- `json_parse` (JSON null arrives as a pointer, handled with `is_ptr`) and `json_stringify` of a plain string or number.
- `string_trim`, `sha1_string_utf8`.

Long-standing:

- Requests: `http_request`, `ds_map_create`, `ds_map_add`, `ds_map_destroy`.
- Buffers: `buffer_create`, `buffer_write`, `buffer_read`, `buffer_peek`, `buffer_poke`, `buffer_copy`, `buffer_seek`,
  `buffer_tell`, `buffer_delete`.
- Strings: `string`, `string_length`, `string_byte_length`, `string_char_at`, `string_copy`, `string_delete`, `string_pos`,
  `string_upper`, `ord`, `chr`, `real`, `min`.
- Structs, arrays, types: `variable_global_exists`, `variable_struct_remove`, `array_push`, `array_delete`, `array_length`,
  `is_struct`, `is_string`, `is_undefined`, `is_ptr`, `method`.
- Device: `ini_open`, `ini_read_string`, `ini_write_string`, `ini_close`, `randomise`, `irandom`, `get_timer`,
  `date_current_datetime`.
