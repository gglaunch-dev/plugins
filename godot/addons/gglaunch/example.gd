extends Node2D
## Multiplayer squares: attach to a Node2D, keep gg_party.gd in the same folder, set KEY, run two instances.
## The first instance creates a room (code shown on screen). Start the second with: godot --path . -- CODE

const Party := preload("gg_party.gd")
const BASE_URL := "https://api.gglaunch.dev"
const KEY := "pk_..." # your public key (create_dev_key() or the dashboard)
const ROOM := "" # set a room code here to join it, or pass it as a command-line argument
const SPEED := 200.0
const SEND_EVERY := 1.0 / 15.0

var party := Party.new()
var pos := Vector2(200, 200)
var others: Dictionary = {} # player id -> Vector2
var status := "Connecting..."
var since_send := 0.0

func _ready() -> void:
	party.base_url = BASE_URL
	party.key = KEY
	add_child(party)
	await get_tree().process_frame # wait one frame before the first call
	party.message.connect(_on_message)
	party.left.connect(func(id: String) -> void: others.erase(id))
	party.error.connect(func(err: Dictionary) -> void: _fail(err))
	party.reconnecting.connect(func() -> void: status = "Reconnecting...")
	party.reconnected.connect(func() -> void: status = "Room " + party.code)
	party.closed.connect(func(_code: int, reason: String) -> void: status = "Disconnected: " + reason)

	var room := ROOM
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		room = args[0]
	if room.is_empty():
		var created := await party.create_room(4)
		if not created.ok:
			return _fail(created.error)
		room = created.code
	var result := await party.join_room(room, "Player")
	if not result.ok:
		return _fail(result.error)
	status = "Room " + party.code
	print(status)

func _fail(err: Dictionary) -> void:
	status = "%s. %s" % [err.message, err.hint]
	printerr(err.code, ": ", status)

func _on_message(data: Variant, from_id: String) -> void:
	# Treat network data as untrusted: check its shape first.
	if data is Dictionary and data.get("x") is float and data.get("y") is float:
		others[from_id] = Vector2(data.x, data.y)

func _process(delta: float) -> void:
	pos += Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down") * SPEED * delta
	since_send += delta
	if since_send >= SEND_EVERY and party.players.size() > 1:
		since_send = 0.0
		party.send({"x": pos.x, "y": pos.y})
	queue_redraw()

func _draw() -> void:
	draw_string(ThemeDB.fallback_font, Vector2(10, 24), status)
	for id: String in others:
		draw_rect(Rect2(others[id] - Vector2(12, 12), Vector2(24, 24)), Color.from_hsv((id.hash() % 360) / 360.0, 0.7, 0.9))
	draw_rect(Rect2(pos - Vector2(12, 12), Vector2(24, 24)), Color.WHITE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		party.leave() # the player is really quitting
