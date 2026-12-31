# GG Launch for Godot 4

Status: Tested in Godot 4.4.1.
One GDScript client for rooms (over the relay), leaderboards, saves and shared game data.

## Install

Copy `godot/addons` from the repository (https://github.com/gglaunch-dev/plugins) into your project. You do not need to enable the plugin.
Later you will also be able to import it from the Godot Asset Library; it is not listed there yet.

## Example

Get a public key (pk_...): run createDevKey() once while you build, or open https://gglaunch.dev/key. Never put a secret key (sk_...) in game code.
Attach this script to a node. In Godot, call `create_dev_key()` once to get a key.

```gdscript
extends Node
const Party := preload("res://addons/gglaunch/gg_party.gd")
var party := Party.new()
func _ready() -> void:
	party.key = "pk_..." # your public key
	add_child(party)
	await get_tree().process_frame # wait one frame before the first call
	party.message.connect(func(data, from_id): print("Got ", data, " from ", from_id))
	party.error.connect(func(err): printerr(err.code, " ", err.hint))
	var args := OS.get_cmdline_user_args() # run with "-- CODE" to join a friend
	var code: String = args[0] if not args.is_empty() else ""
	if code.is_empty():
		var created := await party.create_room(4)
		if not created.ok:
			printerr(created.error.message, " ", created.error.hint)
			return
		code = created.code
	var joined := await party.join_room(code, "Player")
	if not joined.ok:
		printerr(joined.error.message, " ", joined.error.hint)
		return
	print("Room code: ", party.code)
	party.send({"text": "hello"})
```

Caution: wait one frame after adding the GGParty node to the tree (`await get_tree().process_frame`) before the first call.

`addons/gglaunch/example.gd` is a longer demo: attach it to a `Node2D` and set `KEY`.

## Limits

- Rooms hold 2 to 8 players. Each plan has its own caps: see https://api.gglaunch.dev/llms.txt.
- Data is JSON only. One message carries at most 8 KB; shared room state at most 32 KB.
- At most 30 messages per second per connection, with a burst of 60. Send positions about 15 times a second.
- Other players can send anything. Check incoming data before you use it.
- Send only JSON types (no `Vector2`). Numbers arrive as floats.

Read https://api.gglaunch.dev/llms.txt for everything else.
