// Load Phaser 3 first (it provides the global Phaser), then load this file with type="module".
import { createClient } from "https://api.gglaunch.dev/sdk/v1.js";

const party = createClient({ key: "pk_..." }); // your public key (create_project)
const SEND_MS = 1000 / 15;

class PartyScene extends Phaser.Scene {
  create() {
    this.conn = null;
    this.sinceSend = 0;
    this.others = new Map(); // player id -> { sprite, x, y }
    this.me = this.add.circle(400, 300, 12, 0x44ccff);
    this.cursors = this.input.keyboard.createCursorKeys();
    this.status = this.add.text(10, 10, "Connecting...");
    this.connect().catch((err) => this.status.setText(err.message + " " + err.hint));
  }

  async connect() {
    const invited = new URLSearchParams(location.search).get("room");
    const code = invited ?? (await party.createRoom({ maxPlayers: 4 })).code;
    const conn = await party.joinRoom(code, { name: "Player" });
    this.status.setText("Room code: " + code);

    conn.on("message", (data, fromId) => {
      if (typeof data?.x !== "number" || typeof data?.y !== "number") return;
      let other = this.others.get(fromId);
      if (!other) {
        other = { sprite: this.add.circle(data.x, data.y, 12, 0xffaa33), x: data.x, y: data.y };
        this.others.set(fromId, other);
      }
      other.x = data.x;
      other.y = data.y;
    });
    conn.on("leave", (id) => {
      this.others.get(id)?.sprite.destroy();
      this.others.delete(id);
    });
    conn.on("error", (err) => this.status.setText(err.message + " " + err.hint));
    conn.on("close", () => this.status.setText("Disconnected"));
    this.conn = conn;

    // Shared game data every player reads (a world, a daily challenge). Players can overwrite it: treat it as untrusted.
    // listData, not getData: the browser logs a console error for reading a key that does not exist yet.
    const { keys } = await party.listData({ prefix: "world" });
    const known = keys.some((k) => k.key === "world");
    const world = known ? await party.getData("world") : await party.setData("world", { day: 1 });
  }

  update(_time, delta) {
    const step = 0.2 * delta;
    if (this.cursors.left.isDown) this.me.x -= step;
    if (this.cursors.right.isDown) this.me.x += step;
    if (this.cursors.up.isDown) this.me.y -= step;
    if (this.cursors.down.isDown) this.me.y += step;

    for (const { sprite, x, y } of this.others.values()) {
      sprite.x += (x - sprite.x) * 0.25; // smooth the gaps between updates
      sprite.y += (y - sprite.y) * 0.25;
    }

    this.sinceSend += delta;
    if (this.conn && this.sinceSend >= SEND_MS) {
      this.sinceSend = 0;
      this.conn.send({ x: Math.round(this.me.x), y: Math.round(this.me.y) });
    }
  }
}

new Phaser.Game({ type: Phaser.AUTO, width: 800, height: 600, scene: PartyScene });
