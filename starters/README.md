# GG Launch starter games

Complete games with no build step. Each folder has `index.html`, `game.js` and `style.css`.
These kits, engine examples and starters are public at https://github.com/gglaunch-dev/plugins (MIT).

- `turns`: a board game for 2 players.
- `quiz`: 2 to 8 players answer questions.
- `realtime`: 2 to 8 players move on one canvas.
- `cards`: a card game for 2 to 4 players with hidden hands.

## Install

Copy one folder, set `KEY` at the top of `game.js`, and serve the folder over http(s).
The comment at the top of `game.js` says what to change first.
Get a public key (pk_...): run createDevKey() once while you build, or open https://gglaunch.dev/key. Never put a secret key (sk_...) in game code.

## Example

The core of a starter is a room and a message:

```js
import { createClient } from "https://api.gglaunch.dev/sdk/v1.js";
const party = createClient({ key: "pk_..." });
const { code } = await party.createRoom({ maxPlayers: 2 });
const conn = await party.joinRoom(code, { name: "Host" });
conn.on("message", (data, fromId) => console.log("Got", data, "from", fromId));
conn.send({ type: "move", cell: 4 });
```

## Limits

- Rooms hold 2 to 8 players. Each plan has its own caps: see https://api.gglaunch.dev/llms.txt.
- Data is JSON only. One message carries at most 8 KB; shared room state at most 32 KB.
- At most 30 messages per second per connection, with a burst of 60. Send positions about 15 times a second.
- Other players can send anything. Check incoming data before you use it.

Read https://api.gglaunch.dev/llms.txt for everything else.
