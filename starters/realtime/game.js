// Realtime starter for 2 to 8 players (a dev key allows 4), on GG Launch: https://api.gglaunch.dev/llms.txt
//
// What to change first:
//   1. KEY below: your project's public key.
//   2. SPEED, WIN_SCORE and FAST below.
//   3. The goal: score() (here, reaching the star). The look: draw() and style.css.
//
// How it works: each player moves their own dot and sends its position about 10 times a second (unreliable, so a
// lost packet is never retried). The host's browser awards the points and keeps the star and scores in the shared
// state (conn.setState). A player whose connection dropped is drawn faded and cannot score until they are back.
// If the host leaves or drops, another player takes over after about 5 seconds and the round goes on.
import { createClient, createDevKey } from "https://api.gglaunch.dev/sdk/v1.js";

// Your project's public key (pk_..., never the secret key). Empty: a free dev key is made in the browser of
// whoever first creates a room, and travels in the invite link (the copy hosted on GG Launch uses the shared
// demo key instead). Set it before you share the game.
const KEY = "";

const MAX_PLAYERS = 8;
// Fast mode sends positions peer to peer where possible (players can then learn each other's IP address); it
// falls back to the server relay. Set to false to always use the relay.
const FAST = true;
const JOIN = { fast: FAST };
const WIN_SCORE = 5;
const SPEED = 0.5; // field widths per second
const SEND_MS = 100;
const RADIUS = 0.03; // of the field's width
const COLORS = ["#e6194b", "#3cb44b", "#4363d8", "#f58231", "#911eb4", "#42d4f4", "#f032e6", "#9a6324"];

const $ = (id) => document.getElementById(id);
const CODE_RE = /^[BCDFGHJKLMNPQRSTVWXZ]{4}$/;
const KEY_RE = /^pk_[a-z]{2,8}_[0-9A-Za-z]{24}$/;
const KEY_STORE = "starter_key";
const params = () => new URLSearchParams(location.search);
let party = null;
let partyKey = "";
let conn = null;
let quitting = false;

const say = (text) => ($("status").textContent = text);
// A GGError has message (what happened) and hint (what to do next).
const showError = (err) => say(err?.hint ? `${err.message}. ${err.hint}` : String(err?.message ?? err));
const nameOf = (id) => conn?.players.find((p) => p.id === id)?.name ?? "A player";
const isAway = (id) => conn?.players.some((p) => p.id === id && p.away) === true;

/* ---------- key, lobby and room (the same in every starter) ---------- */

// Only for the copy hosted on GG Launch (/starters/): there an empty KEY uses the shared demo key.
// A copy anywhere else never does this; you may delete these lines.
const HOSTED = location.pathname.startsWith("/starters/");
async function demoKey() {
  try {
    const res = await fetch("/examples/demo-key.json");
    const { key } = await res.json();
    return res.ok && KEY_RE.test(key) ? key : "";
  } catch {
    return "";
  }
}
// End of the hosted-copy lines (getClient calls demoKey when HOSTED).

function savedKey() {
  try {
    const saved = JSON.parse(localStorage.getItem(KEY_STORE));
    return saved && Date.parse(saved.expiresAt) > Date.now() && KEY_RE.test(saved.key) ? saved.key : "";
  } catch {
    return "";
  }
}

// KEY wins. Without it, joining uses the key in the invite link, and creating uses this browser's own dev key,
// made once. Never make a key for every player: each key is a separate project.
async function getClient(creating) {
  const linked = params().get("key") ?? "";
  let key = KEY || (!creating && (KEY_RE.test(linked) ? linked : partyKey));
  if (!key && HOSTED) key = await demoKey(); // hosted copy only, see above
  key ||= savedKey();
  if (!key) {
    if (!creating) throw new Error("No key yet. Open the host's invite link, or put the host's key in KEY in game.js.");
    const made = await createDevKey();
    key = made.publicKey;
    try {
      localStorage.setItem(KEY_STORE, JSON.stringify({ key, expiresAt: made.expiresAt }));
    } catch {
      // No storage: a new key is made next time.
    }
    $("note").textContent = `Made a free dev key that lasts 7 days: ${key} (put it in KEY in game.js). To keep it, claim it: ${made.claimUrl}`;
  }
  if (!party || key !== partyKey) {
    party = createClient({ key });
    partyKey = key;
  }
  return party;
}

const busy = (on) => ($("create").disabled = $("join").disabled = on);

// code null: make a new room.
async function enter(code) {
  busy(true);
  say(code ? `Joining ${code}...` : "Creating a room...");
  try {
    const client = await getClient(!code);
    const room = code ?? (await client.createRoom({ maxPlayers: MAX_PLAYERS })).code;
    conn = await client.joinRoom(room, { name: $("name").value.trim() || "Player", ...JOIN });
  } catch (err) {
    // A saved key that has expired or gone is forgotten, so the next try makes a new one.
    if ((err?.code === "invalid_key" || err?.code === "key_expired") && partyKey === savedKey()) {
      try {
        localStorage.removeItem(KEY_STORE);
      } catch {
        // No storage, so nothing was saved.
      }
      partyKey = "";
    }
    return showError(err);
  } finally {
    busy(false);
  }
  quitting = false;
  $("lobby").hidden = true;
  $("room").hidden = false;
  $("room-code").textContent = conn.code;
  const link = `${location.origin}${location.pathname}?room=${conn.code}${KEY ? "" : `&key=${partyKey}`}`;
  $("invite").href = link;
  $("invite").textContent = link;
  history.replaceState(null, "", link); // so that a reload can join this room again
  say(`You are in as ${conn.me.name}.`);
  // Fast mode falls back to the server relay by itself; that needs no message to the player.
  conn.on("error", (err) => err.code === "webrtc_unsupported" || err.code === "turn_unavailable" || showError(err));
  conn.on("reconnecting", () => say("Connection lost. Reconnecting..."));
  conn.on("close", (closeCode) => {
    conn = null;
    $("lobby").hidden = false;
    $("room").hidden = true;
    history.replaceState(null, "", location.pathname);
    onClose();
    say(quitting ? "You left the room." : `Disconnected (code ${closeCode}). Join again to keep playing.`);
  });
  onEnter();
}

function showPlayers(extra = () => "") {
  if (!conn) return;
  $("players").replaceChildren(
    ...conn.players.map((p) => {
      const li = document.createElement("li");
      const tags = [p.id === conn.me.id ? "you" : "", p.host ? "host" : "", p.away ? "away" : ""].filter(Boolean).join(", ");
      li.textContent = `${p.name}${tags ? ` (${tags})` : ""}${extra(p.id)}`;
      return li;
    }),
  );
}

$("create").addEventListener("click", () => enter(null));
$("join").addEventListener("click", () => {
  const code = $("code").value.trim().toUpperCase();
  if (CODE_RE.test(code)) enter(code);
  else say("Enter the 4-letter room code (consonants only).");
});
$("leave").addEventListener("click", () => {
  quitting = true;
  conn?.leave();
});
// No leave() on pagehide or visibilitychange: phones fire those when the player only switches apps.

// An invite link (?room=CODE) fills in the code.
const invited = (params().get("room") ?? "").trim().toUpperCase();
if (CODE_RE.test(invited)) {
  $("code").value = invited;
  say(`You are invited to room ${invited}. Type a nickname and press Join room.`);
}

/* ---------- the game ---------- */

// The shared state: {n, star: {x, y}, scores: {playerId: points}, winner: playerId or ""}.
let game = null;
let timer = 0;
let pointer = null;
let last = 0;
let sent = 0;
let moved = true;
const me = { x: 0.5, y: 0.5 }; // positions run from 0 to 1 across and down the field
const others = new Map(); // playerId -> latest position
const held = new Set();
const DIRS = { arrowleft: [-1, 0], a: [-1, 0], arrowright: [1, 0], d: [1, 0], arrowup: [0, -1], w: [0, -1], arrowdown: [0, 1], s: [0, 1] };
const ASPECT = 400 / 640; // field height / width

const field = $("field");
const ctx = field.getContext("2d");
const clamp = (v) => Math.min(1, Math.max(0, v));
const apart = (a, b) => Math.hypot(a.x - b.x, (a.y - b.y) * ASPECT);
const points = (id) => game?.scores[id] ?? 0;

// A spot for the next star, away from every player.
function newStar() {
  let star;
  for (let tries = 0; tries < 20; tries++) {
    star = { x: 0.1 + Math.random() * 0.8, y: 0.1 + Math.random() * 0.8 };
    if ([me, ...others.values()].every((p) => apart(p, star) > 0.2)) break;
  }
  return star;
}

// Host only.
function publish(next) {
  game = next;
  conn.setState(next);
  render();
}

const newRound = (n) => publish({ n, star: newStar(), scores: {}, winner: "" });

// Host only: the one place points are given.
function score(id, position) {
  if (!conn?.me.host || !game || game.winner || isAway(id) || conn.players.length < 2) return;
  if (apart(position, game.star) > RADIUS * 2) return;
  const scores = { ...game.scores, [id]: points(id) + 1 };
  publish({ ...game, scores, winner: scores[id] >= WIN_SCORE ? id : "", star: newStar() });
}

function playAgain() {
  if (!conn || !game?.winner) return;
  if (conn.me.host) newRound(game.n + 1);
  else conn.send({ type: "again" });
}

function step(dt) {
  let [dx, dy] = [0, 0];
  for (const k of held) [dx, dy] = [dx + DIRS[k][0], dy + DIRS[k][1]];
  if (pointer) [dx, dy] = [pointer.x - me.x, pointer.y - me.y];
  const length = Math.hypot(dx, dy);
  if (length < 0.005) return;
  const far = Math.min(SPEED * dt, length) / length;
  me.x = clamp(me.x + dx * far);
  me.y = clamp(me.y + dy * far);
  moved = true;
}

// Every SEND_MS: the position when it changed, and once a second anyway so that newcomers see it.
function sendPosition() {
  if (!conn || (!moved && Date.now() - sent < 1000)) return;
  moved = false;
  sent = Date.now();
  conn.send({ type: "pos", x: Math.round(me.x * 1000) / 1000, y: Math.round(me.y * 1000) / 1000 }, { reliable: false });
}

/* ---------- screen ---------- */

const colorFor = (id) => COLORS[[...id].reduce((h, ch) => (h * 31 + ch.charCodeAt(0)) >>> 0, 0) % COLORS.length];

function dot(x, y, radius, color) {
  ctx.beginPath();
  ctx.arc(x * field.width, y * field.height, radius * field.width, 0, Math.PI * 2);
  ctx.fillStyle = color;
  ctx.fill();
}

function draw() {
  ctx.clearRect(0, 0, field.width, field.height);
  ctx.font = "13px system-ui, sans-serif";
  ctx.textAlign = "center";
  if (game && !game.winner) {
    dot(game.star.x, game.star.y, RADIUS, "#f5b301");
    ctx.fillStyle = "#8a8f98";
    ctx.fillText("star", game.star.x * field.width, game.star.y * field.height - RADIUS * field.width - 4);
  }
  for (const p of conn.players) {
    const at = p.id === conn.me.id ? me : others.get(p.id);
    if (!at) continue;
    ctx.globalAlpha = p.away ? 0.35 : 1;
    dot(at.x, at.y, RADIUS, colorFor(p.id));
    ctx.fillStyle = "#8a8f98";
    ctx.fillText(p.name, at.x * field.width, at.y * field.height + RADIUS * field.width + 14);
    ctx.globalAlpha = 1;
  }
}

function turnText() {
  if (game?.winner) return game.winner === conn.me.id ? "You win!" : `${nameOf(game.winner)} wins.`;
  if (conn.players.length < 2) return "Waiting for another player. Share the invite link or the room code.";
  const gone = conn.players.filter((p) => p.away);
  if (gone.some((p) => p.host)) return "The host is away. Points pause until the host is back or another player takes over.";
  if (gone.length) return `Away: ${gone.map((p) => p.name).join(", ")}. The round goes on.`;
  return `Reach the star. First to ${WIN_SCORE} wins.`;
}

function render() {
  if (!conn) return;
  showPlayers((id) => `: ${points(id)}`);
  $("turn").textContent = turnText();
  $("again").hidden = !game?.winner;
}

function frame(now) {
  if (conn) {
    const dt = Math.min(0.1, (now - last) / 1000);
    if (dt > 0) step(dt);
    score(conn.me.id, me);
    draw();
  }
  last = now;
  requestAnimationFrame(frame);
}

/* ---------- input ---------- */

window.addEventListener("keydown", (e) => {
  const k = e.key.toLowerCase();
  if (!conn || !DIRS[k]) return; // typing in the lobby is not movement
  held.add(k);
  e.preventDefault();
});
window.addEventListener("keyup", (e) => held.delete(e.key.toLowerCase()));
window.addEventListener("blur", () => held.clear());

const aim = (e) => {
  const r = field.getBoundingClientRect();
  pointer = { x: clamp((e.clientX - r.left) / r.width), y: clamp((e.clientY - r.top) / r.height) };
};
field.addEventListener("pointerdown", aim);
field.addEventListener("pointermove", (e) => e.buttons && aim(e));
for (const type of ["pointerup", "pointercancel", "pointerleave"]) field.addEventListener(type, () => (pointer = null));
$("again").addEventListener("click", playAgain);
requestAnimationFrame(frame);

function onEnter() {
  game = conn.state;
  me.x = 0.1 + Math.random() * 0.8;
  me.y = 0.1 + Math.random() * 0.8;
  moved = true;
  conn.on("message", (data, from) => {
    if (data?.type === "pos" && Number.isFinite(data.x) && Number.isFinite(data.y)) {
      const at = { x: clamp(data.x), y: clamp(data.y) };
      others.set(from, at);
      score(from, at);
    }
    if (data?.type === "again" && conn.me.host && game?.winner) newRound(game.n + 1);
  });
  conn.on("state", (data) => {
    if (conn.me.host) return; // the host already has it, or newer
    game = data;
    render();
  });
  conn.on("join", () => {
    moved = true;
    render();
  });
  conn.on("leave", (id) => {
    say("A player left.");
    others.delete(id);
    render();
  });
  conn.on("away", render);
  conn.on("back", render);
  conn.on("host", () => {
    if (conn.me.host) {
      game = conn.state ?? game;
      say("You are the host now. The round goes on.");
      if (!game) newRound(1);
    }
    render();
  });
  conn.on("reconnected", () => {
    say("Reconnected.");
    if (!conn.me.host) game = conn.state;
    else if (game) conn.setState(game);
    render();
  });
  if (conn.me.host && !game) newRound(1);
  timer = setInterval(sendPosition, SEND_MS);
  render();
}

function onClose() {
  clearInterval(timer);
  others.clear();
  held.clear();
  pointer = null;
  game = null;
}
