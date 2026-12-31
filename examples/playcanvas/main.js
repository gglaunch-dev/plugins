// PlayCanvas engine 2.3.0 from esm.sh
import * as pc from "https://esm.sh/playcanvas@2.3.0";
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

const canvas = document.createElement("canvas");
document.body.appendChild(canvas);
const app = new pc.Application(canvas);
app.setCanvasFillMode(pc.FILLMODE_NONE, 800, 600);
app.setCanvasResolution(pc.RESOLUTION_AUTO);
app.start();

const camera = new pc.Entity("camera");
camera.addComponent("camera", { clearColor: new pc.Color(0.06, 0.06, 0.12) });
camera.setPosition(0, 12, 10);
camera.lookAt(0, 0, 0);
app.root.addChild(camera);
const light = new pc.Entity("light");
light.addComponent("light");
light.setEulerAngles(45, 30, 0);
app.root.addChild(light);

function addBox(color) {
  const material = new pc.StandardMaterial();
  material.diffuse = color;
  material.update();
  const box = new pc.Entity();
  box.addComponent("render", { type: "box" });
  box.render.material = material;
  app.root.addChild(box);
  return box;
}

const me = addBox(new pc.Color(0.3, 0.8, 1));
const others = new Map(); // player id -> entity
let net = null;
startParty(createClient, {
  onStatus,
  onMove(id, x, y) {
    if (!others.has(id)) others.set(id, addBox(new pc.Color(1, 0.65, 0.2)));
    others.get(id).setPosition(x, 0, y);
  },
  onLeave(id) {
    others.get(id)?.destroy();
    others.delete(id);
  },
}).then((started) => (net = started), onFail);

app.on("update", (dt) => {
  const [dx, dy] = arrows();
  me.translate(dx * 5 * dt, 0, dy * 5 * dt);
  const at = me.getPosition();
  net?.sendPosition(at.x, at.z);
});
