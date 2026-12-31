// Construct 3 script file (main script). Event sheets see it through global variables and functions.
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

async function connect(runtime) {
  const { createClient } = await import("https://api.gglaunch.dev/sdk/v1.js");
  const net = await startParty(createClient, {
    room: runtime.globalVars.JoinCode,
    onStatus: (text) => runtime.callFunction("OnStatus", text),
    onMove: (id, x, y) => runtime.callFunction("OnPlayerMoved", id, x, y),
    onLeave: (id) => runtime.callFunction("OnPlayerLeft", id),
  });
  runtime.globalVars.RoomCode = net.code;
  runtime.addEventListener("tick", () => net.sendPosition(runtime.globalVars.MyX, runtime.globalVars.MyY));
}

runOnStartup(async (runtime) => {
  runtime.addEventListener("beforeprojectstart", () => {
    // Not awaited: the project starts while the room is joined.
    connect(runtime).catch((err) => runtime.callFunction("OnStatus", err.message + " " + (err.hint ?? "")));
  });
});
