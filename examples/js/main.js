import { createClient } from "https://api.gglaunch.dev/sdk/v1.js";

const party = createClient({ key: "pk_..." }); // your public key (create_project)

try {
  // Open the page with ?room=CODE to join a friend; without it a new room is created.
  const invited = new URLSearchParams(location.search).get("room");
  const code = invited ?? (await party.createRoom({ maxPlayers: 4 })).code;
  const conn = await party.joinRoom(code, { name: "Player" });
  console.log("Room code:", code);

  conn.on("message", (data, fromId) => console.log("Got", data, "from", fromId));
  conn.on("join", (player) => conn.send({ text: "welcome " + player.name }));
  conn.on("error", (err) => console.error(err.code, err.hint));
  conn.on("close", (closeCode, reason) => console.log("Disconnected", closeCode, reason));

  conn.send({ text: "hello" }); // everyone else in the room receives it

  // Shared game data every player reads (a world, a daily challenge). Players can overwrite it: treat it as untrusted.
  // listData, not getData: the browser logs a console error for reading a key that does not exist yet.
  const { keys } = await party.listData({ prefix: "world" });
  const known = keys.some((k) => k.key === "world");
  const world = known ? await party.getData("world") : await party.setData("world", { day: 1 });
} catch (err) {
  console.error(err.code, err.message, err.hint);
}
