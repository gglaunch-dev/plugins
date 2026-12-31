// GDevelop JavaScript code event. It runs every frame: it joins once, then sends your position.
/* ---- GG Launch networking: the same in every engine example ---- */
const KEY = "pk_..."; // your public key (create_project), never the secret key
const SEND_MS = 1000 / 15;

// room: a code to join. Empty: ?room=CODE in the page address, else a new room is made.
async function startParty(createClient, { room, onStatus, onMove, onLeave }) {
  const party = createClient({ key: KEY });
  const invited = room || new URLSearchParams(location.search).get("room") || "";
  const code = invited.trim().toUpperCase() || (await party.createRoom({ maxPlayers: 4 })).code;
  const conn = await party.joinRoom(code, { name: "Player" });
  conn.on("message", (data, id) => {
    // Other players can send anything: check it.
    if (Number.isFinite(data?.x) && Number.isFinite(data?.y)) onMove(id, data.x, data.y);
  });
  conn.on("join", (player) => onStatus(player.name + " joined room " + code));
  conn.on("leave", (id) => {
    onLeave(id);
    onStatus("A player left room " + code);
  });
  // The SDK reconnects a dropped connection by itself, for up to 30 seconds.
  conn.on("reconnecting", () => onStatus("Connection lost. Reconnecting..."));
  conn.on("reconnected", () => onStatus("Room code: " + code));
  conn.on("error", (err) => onStatus(err.message + " " + err.hint));
  conn.on("close", () => onStatus("Disconnected"));
  onStatus("Room code: " + code);
  let sentAt = 0;
  return {
    code,
    // Call it every frame: it sends about 15 times a second at most.
    sendPosition(x, y) {
      if (Date.now() - sentAt < SEND_MS) return;
      sentAt = Date.now();
      conn.send({ x: Math.round(x * 100) / 100, y: Math.round(y * 100) / 100 });
    },
  };
}

const game = runtimeScene.getGame();
const variable = (name) => game.getVariables().get(name);

if (!game.ggLaunch) {
  const state = (game.ggLaunch = { net: null });
  import("https://api.gglaunch.dev/sdk/v1.js")
    .then(({ createClient }) =>
      startParty(createClient, {
        room: variable("JoinCode").getAsString(),
        onStatus: (text) => variable("Status").setString(text),
        onMove: (id, x, y) => {
          const other = variable("Others").getChild(id);
          other.getChild("X").setNumber(x);
          other.getChild("Y").setNumber(y);
        },
        onLeave: (id) => variable("Others").removeChild(id),
      }),
    )
    .then((net) => {
      state.net = net;
      variable("RoomCode").setString(net.code);
    })
    .catch((err) => variable("Status").setString(err.message + " " + (err.hint ?? "")));
}

game.ggLaunch.net?.sendPosition(variable("MyX").getAsNumber(), variable("MyY").getAsNumber());
