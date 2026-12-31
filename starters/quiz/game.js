// Quiz starter for 2 to 8 players (a dev key allows 4), on GG Launch: https://api.gglaunch.dev/llms.txt
//
// What to change first:
//   1. KEY below: your project's public key.
//   2. QUESTIONS below: your own questions; "answer" is the position of the right choice, counted from 0.
//   3. Scoring: reveal().
//
// How it works: the host starts rounds and counts the answers; everyone sees the question, scores and phase in
// the shared state (conn.setState). Players send their pick to the host only. The questions and answers are in
// this file, so a player who reads the source can cheat: keep prizes out of it.
import { createClient, createDevKey } from "https://api.gglaunch.dev/sdk/v1.js";

// Your project's public key (pk_..., never the secret key). Empty: a free dev key is made in the browser of
// whoever first creates a room, and travels in the invite link (the copy hosted on GG Launch uses the shared
// demo key instead). Set it before you share the game.
const KEY = "";

const MAX_PLAYERS = 8;
const JOIN = {};
const QUESTIONS = [
  { text: "Which planet is closest to the Sun?", choices: ["Venus", "Mercury", "Mars"], answer: 1 },
  { text: "How many sides does a hexagon have?", choices: ["Five", "Six", "Eight"], answer: 1 },
  { text: "What do bees collect to make honey?", choices: ["Nectar", "Sap", "Dew"], answer: 0 },
  { text: "Which is the largest ocean?", choices: ["Atlantic", "Indian", "Pacific"], answer: 2 },
  { text: "What is 7 times 8?", choices: ["56", "54", "64"], answer: 0 },
];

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

// The shared state: {n, phase, q, scores, names, answered, answer}. phase: "question", "reveal" or "final".
let game = null;
let mine = null; // this player's own pick: {n, q, pick}
const picks = new Map(); // host only: playerId -> pick for the current question

const current = () => (game && mine && mine.n === game.n && mine.q === game.q ? mine.pick : -1);
const present = () => conn.players.filter((p) => !p.away);

// Host only.
function publish(next) {
  game = next;
  conn.setState(next);
  render();
}

const namesNow = () => ({ ...game?.names, ...Object.fromEntries(conn.players.map((p) => [p.id, p.name])) });

// Host only: a new game from the first question.
function start() {
  if (!conn?.me.host) return;
  if (present().length < 2) return say("Wait for at least one more player.");
  picks.clear();
  publish({ n: (game?.n ?? 0) + 1, phase: "question", q: 0, scores: {}, names: namesNow(), answered: [], answer: -1 });
}

// Host only: counts one pick, and shows the answer once everyone who is here has one.
function take(id, q, pick) {
  if (game?.phase !== "question" || q !== game.q || picks.has(id) || !conn.players.some((p) => p.id === id)) return;
  if (!Number.isInteger(pick) || pick < 0 || pick >= QUESTIONS[game.q].choices.length) return;
  picks.set(id, pick);
  publish({ ...game, names: namesNow(), answered: [...new Set([...game.answered, id])] });
  checkAll();
}

function checkAll() {
  if (conn?.me.host && game?.phase === "question" && present().every((p) => picks.has(p.id))) reveal();
}

function reveal() {
  if (!conn?.me.host || game?.phase !== "question") return;
  const { answer } = QUESTIONS[game.q];
  const scores = { ...game.scores };
  for (const [id, pick] of picks) if (pick === answer) scores[id] = (scores[id] ?? 0) + 1;
  publish({ ...game, phase: "reveal", answer, scores, names: namesNow() });
}

function next() {
  if (!conn?.me.host || game?.phase !== "reveal") return;
  picks.clear();
  if (game.q + 1 >= QUESTIONS.length) return publish({ ...game, phase: "final" });
  publish({ ...game, phase: "question", q: game.q + 1, answered: [], answer: -1 });
}

// Sends this player's pick to whoever is host now (again after a host change: the new host has not seen it).
function sendPick() {
  if (game?.phase !== "question" || current() < 0) return;
  if (conn.me.host) return take(conn.me.id, game.q, current());
  const host = conn.players.find((p) => p.host);
  if (host) conn.sendTo(host.id, { type: "answer", q: game.q, pick: current() });
}

function answer(pick) {
  if (!conn || game?.phase !== "question" || current() >= 0) return;
  mine = { n: game.n, q: game.q, pick };
  sendPick();
  render();
}

/* ---------- screen ---------- */

const points = (id) => game?.scores[id] ?? 0;

function progressText() {
  if (!game) return conn.me.host ? "Start when everyone is in." : "Waiting for the host to start.";
  if (game.phase === "final") return conn.me.host ? "That was the last question." : "That was the last question. The host can start again.";
  const count = `Question ${game.q + 1} of ${QUESTIONS.length}.`;
  if (game.phase === "question") return `${count} ${present().filter((p) => game.answered.includes(p.id)).length} of ${present().length} answered.`;
  const result = current() === game.answer ? "You were right." : current() < 0 ? "You did not answer." : "Not this time.";
  return `${count} ${result}`;
}

function finalRows() {
  return Object.entries(namesNow())
    .map(([id, name]) => ({ name, score: points(id) }))
    .sort((a, b) => b.score - a.score || a.name.localeCompare(b.name))
    .map(({ name, score }) => {
      const li = document.createElement("li");
      li.textContent = `${name}: ${score}`;
      return li;
    });
}

function render() {
  if (!conn) return;
  showPlayers((id) => (game ? `: ${points(id)}` : ""));
  const asking = game?.phase === "question" || game?.phase === "reveal";
  const question = asking ? QUESTIONS[game.q] : null;
  $("question").textContent = question?.text ?? "";
  $("progress").textContent = progressText();
  $("choices").replaceChildren(
    ...(question?.choices ?? []).map((choice, i) => {
      const button = document.createElement("button");
      button.type = "button";
      const right = game.phase === "reveal" && i === game.answer;
      button.textContent = `${choice}${right ? " (right answer)" : ""}${i === current() ? " (your pick)" : ""}`;
      button.className = right ? "correct" : i === current() ? "picked" : "";
      button.disabled = game.phase !== "question" || current() >= 0;
      button.addEventListener("click", () => answer(i));
      return button;
    }),
  );
  const host = conn.me.host;
  $("start").hidden = !host || asking;
  $("start").textContent = game?.phase === "final" ? "Play again" : "Start quiz";
  $("reveal").hidden = !host || game?.phase !== "question";
  $("next").hidden = !host || game?.phase !== "reveal";
  $("next").textContent = game && game.q + 1 >= QUESTIONS.length ? "Show the final board" : "Next question";
  $("board-title").hidden = game?.phase !== "final";
  $("final").replaceChildren(...(game?.phase === "final" ? finalRows() : []));
}

$("start").addEventListener("click", start);
$("reveal").addEventListener("click", reveal);
$("next").addEventListener("click", next);

function onEnter() {
  game = conn.state;
  conn.on("message", (data, from) => {
    if (conn.me.host && data?.type === "answer") take(from, data.q, data.pick);
  });
  conn.on("state", (data) => {
    if (conn.me.host) return; // the host already has it, or newer
    game = data;
    render();
  });
  conn.on("join", render);
  conn.on("leave", (id) => {
    say("A player left.");
    picks.delete(id);
    checkAll();
    render();
  });
  conn.on("away", () => {
    checkAll();
    render();
  });
  conn.on("back", (id) => {
    if (conn.players.find((p) => p.id === id)?.host) sendPick();
    render();
  });
  conn.on("host", () => {
    if (conn.me.host) {
      game = conn.state ?? game;
      picks.clear();
      say("You are the host now: you move the quiz on.");
    }
    sendPick();
    checkAll();
    render();
  });
  conn.on("reconnected", () => {
    say("Reconnected.");
    if (!conn.me.host) game = conn.state;
    else if (game) conn.setState(game);
    sendPick();
    render();
  });
  render();
}

function onClose() {
  game = null;
  mine = null;
  picks.clear();
}
