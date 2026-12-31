// PixiJS 8.6.6 from jsDelivr
import { Application, Graphics } from "https://cdn.jsdelivr.net/npm/pixi.js@8.6.6/dist/pixi.min.mjs";
import { createClient } from "https://api.gglaunch.dev/sdk/v1.js";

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

const held = new Set();
window.addEventListener("keydown", (e) => held.add(e.key));
window.addEventListener("keyup", (e) => held.delete(e.key));
window.addEventListener("blur", () => held.clear());
const arrows = () => [
  Number(held.has("ArrowRight")) - Number(held.has("ArrowLeft")),
  Number(held.has("ArrowDown")) - Number(held.has("ArrowUp")),
];

const status = document.createElement("p");
status.textContent = "Connecting...";
document.body.appendChild(status);
const onStatus = (text) => (status.textContent = text);
const onFail = (err) => onStatus(err.message + " " + (err.hint ?? ""));

const app = new Application();
await app.init({ width: 800, height: 600, background: 0x101020 });
document.body.appendChild(app.canvas);

function addDot(color, x, y) {
  const dot = new Graphics().circle(0, 0, 12).fill(color);
  dot.position.set(x, y);
  app.stage.addChild(dot);
  return dot;
}

const me = addDot(0x44ccff, 400, 300);
const others = new Map(); // player id -> dot
let net = null;
startParty(createClient, {
  onStatus,
  onMove(id, x, y) {
    if (!others.has(id)) others.set(id, addDot(0xffaa33, x, y));
    others.get(id).position.set(x, y);
  },
  onLeave(id) {
    others.get(id)?.destroy();
    others.delete(id);
  },
}).then((started) => (net = started), onFail);

app.ticker.add((ticker) => {
  const step = 0.2 * ticker.deltaMS;
  const [dx, dy] = arrows();
  me.x += dx * step;
  me.y += dy * step;
  net?.sendPosition(me.x, me.y);
});
