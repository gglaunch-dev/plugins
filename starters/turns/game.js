// Turn-based starter for 2 players (three in a row), on GG Launch: https://api.gglaunch.dev/llms.txt
//
// What to change first:
//   1. KEY below: your project's public key.
//   2. The rules: CELLS, freshBoard(), winnerOf() and apply().
//   3. The look: render(), index.html and style.css.
//
// How it works: the host's browser holds the rules. The other player sends {type: "move"}; the host checks it
// and shares the new board with conn.setState, so a player who reconnects, or takes over as host, has it.
// If the other player leaves for good, whoever stays is X and waits for a new opponent.
import { createClient, createDevKey } from "https://api.gglaunch.dev/sdk/v1.js";

// Your project's public key (pk_..., never the secret key). Empty: a free dev key is made in the browser of
// whoever first creates a room, and travels in the invite link (the copy hosted on GG Launch uses the shared
// demo key instead). Set it before you share the game.
const KEY = "";

const MAX_PLAYERS = 2;
const JOIN = {};
const CELLS = 9;
const LINES = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]];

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

// The shared state: {n, x, o, first, board, next, winner}. x and o are player ids; o is "" while waiting.
let game = null;

const sideOf = (id) => (id === game?.x ? "X" : id === game?.o ? "O" : "");
// n counts the boards; first is who starts this one.
const freshBoard = (x, o, n, first = "X") => ({ n, x, o, first, board: Array(CELLS).fill(""), next: first, winner: "" });
const waiting = () => !game || !game.o || isAway(game.x) || isAway(game.o);

function winnerOf(board) {
  const line = LINES.find(([a, b, c]) => board[a] && board[a] === board[b] && board[a] === board[c]);
  if (line) return board[line[0]];
  return board.every(Boolean) ? "draw" : "";
}

// Takes a new state, from the host's own hand or from the network.
function setGame(next) {
  const before = game;
  game = next;
  render();
  const won = before && game && before.n === game.n && !before.winner && game.winner;
  if (won && game.winner === sideOf(conn.me.id)) addWin();
}

// Host only.
function publish(next) {
  conn.setState(next);
  setGame(next);
}

// Host only: gives the two seats to the players who are here. The host is X of every new pairing.
function seat() {
  if (!conn?.me.host) return;
  const ids = conn.players.map((p) => p.id);
  const kept = Boolean(game) && ids.includes(game.x) && (!game.o || ids.includes(game.o));
  const x = kept ? game.x : conn.me.id;
  const o = ids.find((id) => id !== x) ?? "";
  if (kept && (game.o || !o)) return render();
  publish(freshBoard(x, o, (game?.n ?? 0) + 1));
}

// Host only: the one place a move is checked.
function apply(id, cell) {
  const side = sideOf(id);
  if (!side || waiting() || game.winner || side !== game.next || !Number.isInteger(cell) || game.board[cell] !== "") return;
  const board = game.board.slice();
  board[cell] = side;
  publish({ ...game, board, winner: winnerOf(board), next: side === "X" ? "O" : "X" });
}

function move(cell) {
  if (!conn || waiting()) return;
  if (conn.me.host) apply(conn.me.id, cell);
  else conn.send({ type: "move", cell });
}

// Host only: the same two players, and the other one starts.
const rematch = () => publish(freshBoard(game.x, game.o, game.n + 1, game.first === "X" ? "O" : "X"));

function playAgain() {
  if (!conn || !game?.winner || waiting()) return;
  if (conn.me.host) rematch();
  else conn.send({ type: "again" });
}

/* ---------- wins leaderboard (scores come from players' browsers, so they can be faked) ---------- */

async function addWin() {
  const name = conn.me.name;
  try {
    const board = await party.getLeaderboard("wins", { limit: 1 });
    await party.submitScore("wins", (board.me?.score ?? 0) + 1, { name });
    await showWins();
  } catch (err) {
    showError(err);
  }
}

async function showWins() {
  try {
    const board = await party.getLeaderboard("wins", { limit: 10 });
    $("wins").replaceChildren(
      ...board.entries.map((entry) => {
        const li = document.createElement("li");
        li.textContent = `${entry.name}: ${entry.score}`;
        return li;
      }),
    );
  } catch (err) {
    showError(err);
  }
}

/* ---------- screen ---------- */

const cells = Array.from({ length: CELLS }, (_, i) => {
  const button = document.createElement("button");
  button.type = "button";
  button.addEventListener("click", () => move(i));
  return button;
});
$("board").replaceChildren(...cells);

function turnText() {
  if (!game || !game.o) return "Waiting for an opponent. Share the invite link or the room code.";
  const mine = sideOf(conn.me.id);
  const other = mine === "X" ? game.o : game.x;
  if (game.winner === "draw") return "A draw.";
  if (game.winner) return game.winner === mine ? "You win!" : `${nameOf(other)} wins.`;
  if (isAway(other)) return `${nameOf(other)} is away. Waiting up to 30 seconds.`;
  return game.next === mine ? `Your turn (${mine}).` : `${nameOf(other)}'s turn.`;
}

function render() {
  if (!conn) return;
  showPlayers((id) => (sideOf(id) ? `: ${sideOf(id)}` : ""));
  $("turn").textContent = turnText();
  const myTurn = !waiting() && !game.winner && game.next === sideOf(conn.me.id);
  cells.forEach((button, i) => {
    const mark = game?.board[i] ?? "";
    button.textContent = mark;
    button.ariaLabel = `Square ${i + 1}: ${mark || "empty"}`;
    button.disabled = !myTurn || mark !== "";
  });
  $("again").hidden = !game?.winner || waiting();
}

$("again").addEventListener("click", playAgain);

function onEnter() {
  game = conn.state;
  conn.on("message", (data, from) => {
    if (!conn.me.host) return;
    if (data?.type === "move") apply(from, data.cell);
    if (data?.type === "again" && game?.winner && sideOf(from)) rematch();
  });
  conn.on("state", (data) => conn.me.host || setGame(data)); // the host already has it
  conn.on("join", seat);
  conn.on("join", render);
  conn.on("leave", () => {
    say("The other player left.");
    seat();
    render();
  });
  conn.on("host", () => {
    if (conn.me.host) {
      game = conn.state ?? game;
      say("You are the host now.");
      seat();
    }
    render();
  });
  conn.on("away", render);
  conn.on("back", render);
  conn.on("reconnected", () => {
    say("Reconnected.");
    if (!conn.me.host) game = conn.state;
    else if (game) conn.setState(game);
    seat();
    render();
  });
  seat();
  render();
  showWins();
}

function onClose() {
  game = null;
}
