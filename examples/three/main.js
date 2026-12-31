// three.js 0.170.0 from jsDelivr
import * as THREE from "https://cdn.jsdelivr.net/npm/three@0.170.0/build/three.module.js";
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

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(60, 800 / 600, 0.1, 100);
camera.position.set(0, 12, 10);
camera.lookAt(0, 0, 0);
const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setSize(800, 600);
document.body.appendChild(renderer.domElement);
scene.add(new THREE.GridHelper(20, 20));

function addBox(color) {
  const mesh = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshBasicMaterial({ color }));
  scene.add(mesh);
  return mesh;
}

const me = addBox(0x44ccff);
const others = new Map(); // player id -> mesh
let net = null;
startParty(createClient, {
  onStatus,
  onMove(id, x, y) {
    if (!others.has(id)) others.set(id, addBox(0xffaa33));
    others.get(id).position.set(x, 0, y);
  },
  onLeave(id) {
    const mesh = others.get(id);
    if (mesh) scene.remove(mesh);
    others.delete(id);
  },
}).then((started) => (net = started), onFail);

let last = 0;
renderer.setAnimationLoop((time) => {
  const step = 5 * Math.min(0.1, (time - last) / 1000);
  last = time;
  const [dx, dy] = arrows();
  me.position.x += dx * step;
  me.position.z += dy * step;
  net?.sendPosition(me.position.x, me.position.z);
  renderer.render(scene, camera);
});
