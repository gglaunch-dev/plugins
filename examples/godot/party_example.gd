# Download https://api.gglaunch.dev/examples/godot/gg_party.gd into the folder of this script (see "files").
extends Node

const Party := preload("gg_party.gd")
var party := Party.new()

func _ready() -> void:
	party.base_url = "https://api.gglaunch.dev"
	party.key = "pk_..." # your public key (create_project)
	add_child(party)
	await get_tree().process_frame # wait one frame before the first call
	party.message.connect(func(data: Variant, from_id: String) -> void: print("Got ", data, " from ", from_id))
	party.joined.connect(func(player: Dictionary) -> void: party.send({"text": "welcome " + player.name}))
	party.error.connect(func(err: Dictionary) -> void: printerr(err.code, " ", err.hint))
	party.closed.connect(func(close_code: int, reason: String) -> void: print("Disconnected ", close_code, " ", reason))

	# Run with "-- CODE" to join a friend; without it a new room is created.
	var args := OS.get_cmdline_user_args()
	var room_code: String = args[0] if not args.is_empty() else ""
	if room_code.is_empty():
		var created := await party.create_room(4)
		if not created.ok:
			printerr(created.error.message, " ", created.error.hint)
			return
		room_code = created.code
	var result := await party.join_room(room_code, "Player")
	if not result.ok:
		printerr(result.error.message, " ", result.error.hint)
		return
	print("Room code: ", party.code)
	party.send({"text": "hello"}) # everyone else in the room receives it
	# Shared game data every player reads. Players can overwrite it: treat it as untrusted.
	var world := await party.get_data("world")
	if world.ok and world.data == null:
		await party.set_data("world", {"day": 1}, 0)
