// Babylon.js (@babylonjs/core) 7.0.0 from esm.sh
import { Engine, Scene, FreeCamera, HemisphericLight, Vector3, Color3, MeshBuilder, StandardMaterial } from "https://esm.sh/@babylonjs/core@7.0.0";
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
canvas.width = 800;
canvas.height = 600;
document.body.appendChild(canvas);
const engine = new Engine(canvas, true);
const scene = new Scene(engine);
const camera = new FreeCamera("camera", new Vector3(0, 12, -10), scene);
camera.setTarget(Vector3.Zero());
new HemisphericLight("light", new Vector3(0, 1, 0), scene);
MeshBuilder.CreateGround("ground", { width: 20, height: 20 }, scene);

function addBox(name, color) {
  const mesh = MeshBuilder.CreateBox(name, { size: 1 }, scene);
  const material = new StandardMaterial(name, scene);
  material.diffuseColor = color;
  mesh.material = material;
  mesh.position.y = 0.5;
  return mesh;
}

const me = addBox("me", new Color3(0.3, 0.8, 1));
const others = new Map(); // player id -> mesh
let net = null;
startParty(createClient, {
  onStatus,
  onMove(id, x, y) {
    if (!others.has(id)) others.set(id, addBox(id, new Color3(1, 0.65, 0.2)));
    const mesh = others.get(id);
    mesh.position.x = x;
    mesh.position.z = y;
  },
  onLeave(id) {
    others.get(id)?.dispose();
    others.delete(id);
  },
}).then((started) => (net = started), onFail);

engine.runRenderLoop(() => {
  const step = 5 * Math.min(0.1, engine.getDeltaTime() / 1000);
  const [dx, dy] = arrows();
  me.position.x += dx * step;
  me.position.z -= dy * step;
  net?.sendPosition(me.position.x, me.position.z);
  scene.render();
});
