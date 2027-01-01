// Card starter for 2 to 4 players (highest number takes the round), on GG Launch: https://api.gglaunch.dev/llms.txt
//
// What to change first:
//   1. KEY below: your project's public key.
//   2. The rules: CARDS, HAND_SIZE, TARGET and bestPlay().
//   3. The look: render(), index.html and style.css.
//
// The rules: everyone holds HAND_SIZE cards that only they can see, and plays one on their turn. The highest number
// takes the round and leads the next one, then every hand is topped up. The first to TARGET rounds wins.
//
// How it works: the GG Launch server shuffles and deals (conn.deck), says whose turn it is (conn.turns) and rolls the
// die for who starts (conn.roll). A player only calls conn.deck.play; the server refuses a card they do not hold.
// The host's browser reads the public side of the deck, scores the rounds and shares the result with conn.setState,
// so a player who reconnects, or takes over as host, carries on. The server sends a returning player their hand again.
import { createClient, createDevKey } from "https://api.gglaunch.dev/sdk/v1.js";

// Your project's public key (pk_..., never the secret key). Empty: a free dev key is made in the browser of
// whoever first creates a room, and travels in the invite link (the copy hosted on GG Launch uses the shared
// demo key instead). Set it before you share the game.
const KEY = "";

const MAX_PLAYERS = 4; // a dev key allows 4 per room
const JOIN = {};
const DECK = "main";
const CARDS = Array.from({ length: 60 }, (_, i) => String(i + 1)); // enough for 4 players and first to 3
const HAND_SIZE = 3;
const TARGET = 3;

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

// The shared state: {phase, n, players, wins, round, leader, plays, tabled, roll, last, winner}.
// phase is "rolling", "play", "over" or "waiting"; players are the ids in this match; plays are this round's
// [{id, card}]; tabled is how many cards were on the deck's table when the host last counted.
let game = null;
let deck = null; // the public side of the deck: {left, hands: {id: count}, table}
let hand = []; // this player's own cards; nobody else's are ever sent here
let playing = false; // a card is on its way to the server
let ending = false; // host only: a turns.end is on its way

const inMatch = (id) => game?.players.includes(id) === true;
const hasPlayed = (id) => game?.plays.some((p) => p.id === id) === true;
const running = () => game?.phase === "rolling" || game?.phase === "play";
const bestPlay = (plays) => plays.reduce((best, p) => (Number(p.card) > Number(best.card) ? p : best));

// Host only.
function publish(next) {
  game = next;
  conn.setState(next);
  render();
}

// Host only: a new match with everyone here. The die decides who starts.
function startMatch() {
  if (!conn?.me.host || running()) return;
  const players = conn.players.map((p) => p.id);
  if (players.length < 2) return say("You need at least one more player.");
  conn.turns.stop();
  conn.deck.create(DECK, { cards: CARDS });
  deck = null;
  const wins = Object.fromEntries(players.map((id) => [id, 0]));
  publish({ phase: "rolling", n: (game?.n ?? 0) + 1, players, wins, round: 1, leader: "", plays: [], tabled: 0, roll: 0, last: "", winner: "" });
  rollForStart();
}

const rollForStart = () => conn.roll({ sides: game.players.length, tag: "start" });

// Host only: the turns go round from the round's leader.
function startTurns() {
  const first = game.players.indexOf(game.leader);
  conn.turns.start({ order: [...game.players.slice(first), ...game.players.slice(0, first)] });
}

// Host only: fills every hand up, then starts the turns.
function dealAndStart() {
  for (const id of game.players) {
    const count = (hasPlayed(id) ? HAND_SIZE - 1 : HAND_SIZE) - (deck?.hands[id] ?? 0);
    if (count > 0) conn.deck.deal(DECK, { to: id, count });
  }
  startTurns();
}

// Host only: takes players who are gone out of the match. Their cards are dealt with by the server.
function prune() {
  const here = conn.players.map((p) => p.id);
  if (game.players.every((id) => here.includes(id))) return;
  const players = game.players.filter((id) => here.includes(id));
  const plays = game.plays.filter((p) => here.includes(p.id));
  if (players.length < 2) {
    conn.turns.stop();
    return publish({ ...game, phase: "waiting", players, plays: [] });
  }
  publish({ ...game, players, plays, leader: players.includes(game.leader) ? game.leader : players[0] });
  if (game.phase === "rolling") rollForStart();
}

// Host only: moves the match on. Safe to call after any event.
function step() {
  if (!conn?.me.host || !running()) return;
  prune();
  if (game.phase !== "play" || !deck) return;
  const current = conn.turns.current;
  // The player whose turn it is now holds one card fewer: the newest card on the table is theirs.
  if (inMatch(current) && !hasPlayed(current) && (deck.hands[current] ?? 0) < HAND_SIZE && deck.table.length > game.tabled) {
    publish({ ...game, plays: [...game.plays, { id: current, card: deck.table.at(-1) }], tabled: deck.table.length });
  }
  if (game.players.every(hasPlayed)) return finishRound();
  if (current && hasPlayed(current) && !ending) {
    ending = true;
    conn.turns.end();
  }
}

// Host only.
function finishRound() {
  const best = bestPlay(game.plays);
  const wins = { ...game.wins, [best.id]: game.wins[best.id] + 1 };
  const last = `${nameOf(best.id)} took round ${game.round} with ${best.card}.`;
  conn.turns.stop(); // nobody may play until the next hands are dealt
  if (wins[best.id] >= TARGET) return publish({ ...game, phase: "over", wins, last, winner: best.id });
  publish({ ...game, wins, last, round: game.round + 1, leader: best.id, plays: [], tabled: deck.table.length });
  dealAndStart();
}

// Host only: after a drop or a change of host, finish whatever was half done.
function recover() {
  ending = false;
  if (!conn.me.host || !running()) return;
  prune();
  if (game.phase === "rolling") rollForStart();
  else step(); // the server keeps the hands and the turn while the host is gone
}

const canPlay = () =>
  game?.phase === "play" && conn.turns.current === conn.me.id && inMatch(conn.me.id) && !hasPlayed(conn.me.id) && hand.length >= HAND_SIZE && !playing;

function playCard(card) {
  if (!conn || !canPlay()) return;
  playing = true;
  conn.deck.play(DECK, [card]);
  render();
}

/* ---------- screen ---------- */

function cardEl(tag, card, label) {
  const el = document.createElement(tag);
  el.className = "card";
  el.textContent = card;
  el.ariaLabel = label;
  return el;
}

function turnText() {
  if (!game || game.phase === "waiting") {
    if (conn.players.length < 2) return "Waiting for another player. Share the invite link or the room code.";
    return conn.me.host ? "Press Start when everyone is here." : "Waiting for the host to start.";
  }
  if (game.phase === "rolling") return "Rolling for who starts.";
  if (game.phase === "over") return game.winner === conn.me.id ? "You win the match!" : `${nameOf(game.winner)} wins the match.`;
  if (!inMatch(conn.me.id)) return "A match is on. You join the next one.";
  const current = conn.turns.current;
  if (!current || hasPlayed(current)) return "Next turn.";
  if (current === conn.me.id) return "Your turn. Play a card.";
  return isAway(current) ? `${nameOf(current)} is away. Waiting up to 30 seconds.` : `${nameOf(current)}'s turn.`;
}

function resultText() {
  if (!game || game.phase === "waiting") return "";
  if (game.last) return game.last;
  return game.roll ? `The die rolled ${game.roll}: player ${game.roll} of ${game.players.length} starts.` : "";
}

function render() {
  if (!conn) return;
  showPlayers((id) => (inMatch(id) ? `: ${game.wins[id]} won, ${deck?.hands[id] ?? 0} cards` : ""));
  $("turn").textContent = turnText();
  $("result").textContent = resultText();
  const plays = game?.phase === "waiting" ? [] : (game?.plays ?? []);
  $("table").replaceChildren(...plays.map((p) => cardEl("div", p.card, `${nameOf(p.id)} played ${p.card}`)));
  const mine = running() && inMatch(conn.me.id) ? [...hand].sort((a, b) => Number(a) - Number(b)) : [];
  $("hand").replaceChildren(
    ...mine.map((card) => {
      const button = cardEl("button", card, `Play ${card}`);
      button.type = "button";
      button.disabled = !canPlay();
      button.addEventListener("click", () => playCard(card));
      return button;
    }),
  );
  $("start").hidden = !conn.me.host || running() || conn.players.length < 2;
  $("start").textContent = game?.phase === "over" ? "Play again" : "Start";
}

$("start").addEventListener("click", startMatch);

// Asks the server for this player's hand and the deck again.
const askForHand = () => game && game.phase !== "waiting" && conn.deck.hand(DECK);

function onEnter() {
  game = conn.state;
  conn.on("cards", (name, cards) => {
    hand = cards;
    playing = false;
    render();
  });
  conn.on("deck", (next) => {
    deck = next;
    if (!deck.hands[conn.me.id]) hand = [];
    step();
    render();
  });
  conn.on("turn", () => {
    ending = false;
    step();
    render();
  });
  conn.on("rolled", (roll) => {
    // Anyone may roll: only the host's own roll counts.
    if (!conn.me.host || roll.from !== conn.me.id || roll.tag !== "start") return;
    if (game?.phase !== "rolling" || roll.sides !== game.players.length) return;
    const result = roll.results[0];
    publish({ ...game, phase: "play", roll: result, leader: game.players[result - 1] });
    dealAndStart();
  });
  conn.on("state", (data) => {
    if (conn.me.host) return; // the host already has it
    game = data;
    render();
  });
  conn.on("join", render);
  // A player who left just as a round began may still be in the turn order: the server refuses it, so start again.
  conn.on("error", (err) => {
    if (err.code === "no_such_player" && conn.me.host && game?.phase === "play") startTurns();
  });
  conn.on("leave", () => {
    say("A player left.");
    step();
    render();
  });
  conn.on("host", () => {
    if (conn.me.host) {
      game = conn.state ?? game;
      say("You are the host now.");
      askForHand();
      recover();
    }
    render();
  });
  conn.on("away", render);
  conn.on("back", render);
  conn.on("reconnected", () => {
    say("Reconnected.");
    playing = false;
    if (!conn.me.host) game = conn.state;
    else if (game) conn.setState(game);
    askForHand();
    recover();
    render();
  });
  // A player who reloaded gets their hand back here.
  askForHand();
  recover();
  render();
}

function onClose() {
  game = null;
  deck = null;
  hand = [];
  playing = false;
}
