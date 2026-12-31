# GG Launch for JavaScript

One ES module with no dependencies, for browsers and Node 22 or later. It is not on npm.
These kits, engine examples and starters are public at https://github.com/gglaunch-dev/plugins (MIT).

## Install

Import it from GG Launch. Nothing to copy, and no `baseUrl`:

```js
import { createClient } from "https://api.gglaunch.dev/sdk/v1.js";
```

Or copy `v1.js` and `v1.d.ts` from this folder into your project. This copy always talks to GG Launch.

## Example

Get a public key (pk_...): run createDevKey() once while you build, or open https://gglaunch.dev/key. Never put a secret key (sk_...) in game code.
Serve the page over http(s).

```js
import { createClient } from "./v1.js";

const party = createClient({ key: "pk_..." }); // your public key

try {
  // Open the page with ?room=CODE to join a friend; without it a new room is made.
  const invited = new URLSearchParams(location.search).get("room");
  const code = invited ?? (await party.createRoom({ maxPlayers: 4 })).code;
  const conn = await party.joinRoom(code, { name: "Player" });
  console.log("Room code:", code);
  conn.on("message", (data, fromId) => console.log("Got", data, "from", fromId));
  conn.on("join", (player) => conn.send({ text: "welcome " + player.name }));
  conn.on("error", (err) => console.error(err.code, err.hint));
  conn.on("close", () => console.log("Disconnected"));
  conn.send({ text: "hello" }); // everyone else in the room receives it
} catch (err) {
  console.error(err.code, err.message, err.hint);
}
```

## Limits

- Rooms hold 2 to 8 players. Each plan has its own caps: see https://api.gglaunch.dev/llms.txt.
- Data is JSON only. One message carries at most 8 KB; shared room state at most 32 KB.
- At most 30 messages per second per connection, with a burst of 60. Send positions about 15 times a second.
- Other players can send anything. Check incoming data before you use it.

Read https://api.gglaunch.dev/llms.txt for everything else.
