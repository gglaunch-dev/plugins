# GG Launch for Unity

**Status: Preview: not yet run in Unity.** If something does not compile, fix it
here and keep the frames in `Runtime/GGWire.cs` as they are: they are checked against the service.

Multiplayer rooms (2 to 8 players), quick match, dice, cards and turns, leaderboards, cloud saves and shared game data. Unity 2021.3 or later, desktop, mobile and WebGL. No third-party
packages and no server of your own. Full reference for AI coding agents: https://api.gglaunch.dev/llms.txt

## Install

In Unity: Window, then Package Manager, Add package from git URL: `https://github.com/gglaunch-dev/plugins.git?path=/unity`

The repository, with every GG Launch kit, engine example and starter (MIT): https://github.com/gglaunch-dev/plugins

A public key: `curl -X POST https://api.gglaunch.dev/api/v1/projects/dev` (no signup). Put `publicKey` in the game, open `claimUrl`
within 7 days to keep the project, and never ship `secretKey`.

## Working example

Add this component to one GameObject in two running copies of the game.

```csharp
using GGLaunchSdk;
using UnityEngine;
public class Hello : MonoBehaviour {
    public string publicKey, code; // leave code empty in the first copy
    GGConnection room;
    async void Start() {
        Application.runInBackground = true;
        GGLaunch.Key = publicKey;
        try {
            if (string.IsNullOrEmpty(code)) code = (await GGLaunch.CreateRoom(4)).Code;
            room = await GGLaunch.JoinRoom(code, "Alice");
            room.OnMessage += (json, from) => Debug.Log(from + " sent " + json);
            room.OnJoin += player => room.Send("{\"hello\":true}");
            Debug.Log("Room code: " + code);
        } catch (GGException e) { Debug.LogError(e.Code + ": " + e.Message + " " + e.Hint); }
    }
    void OnDestroy() { if (room != null) room.Leave(); }
}
```

A fuller one (lobby by code, one moving square per player): Package Manager, GG Launch, Samples, "Lobby and movement", Import.

## API

- `GGLaunch.Key`, `GGLaunch.BaseUrl` (default `https://api.gglaunch.dev`).
- `GGLaunch.CreateDevKey()`, `CreateRoom(maxPlayers, lasting)`, `JoinRoom(code, name)`.
- `GGLaunch.SubmitScore(board, score, name, order)`, `GetLeaderboard(board, limit)`, `Save(slot, json)`, `Load(slot)` (null when empty).
- Connection: `Send(json)`, `SendTo(playerId, json)`, `SetState(json)` (host only), `Leave()`, `Code`, `Me`, `Players`, `State`.
- Quick match (no code): `GGLaunch.QuickMatch(name, mode, maxPlayers)` returns a connection; `Matched` says the room already
  existed. The host may `SetOpen(false)` when the game starts (`IsOpen`, `OnOpen`).
- Shared game data every player reads: `GGLaunch.GetData(key)` (a missing key has Version 0), `SetData(key, json, ifVersion)`,
  `ListData(prefix, limit)`. Any player can write an unlocked key, so check it.
- Host: `Kick(playerId)`, `Ban(playerId)` (they cannot rejoin the room). Anyone: `await Ping()` gives milliseconds.
- Dice, cards and turns, decided by the server: `Roll(sides, count, tag)`; `CreateDeck`, `CreateCustomDeck`, `Deal`, `DrawCards`,
  `PlayCards`, `ShuffleDeck`, `GetHand`; `StartTurns(order, seconds)`, `EndTurn`, `StopTurns`, `TurnPlayer`. Events: `OnRolled`,
  `OnCards` (your hand only), `OnDeck`, `OnTurn`. A refused request arrives as `OnError` (for example `not_your_turn`).
- Events: `OnMessage`, `OnJoin`, `OnLeave`, `OnHost`, `OnState`, `OnAway`, `OnBack`, `OnReconnecting`, `OnReconnected`, `OnError`,
  `OnClose`.

Game data is a JSON string both ways: `JsonUtility.ToJson(value)` and `JsonUtility.FromJson<T>(json)` work for plain
`[Serializable]` classes; use your own JSON library for dictionaries or top-level arrays. `GGJson.Quote` makes a JSON string.
Every failure is a `GGException` with `Code`, `Message`, `Hint` and `Docs`. Read the hint.

Call everything from the main thread; events arrive there. Subscribe right after `await GGLaunch.JoinRoom` returns.

## Reconnect

A dropped connection keeps the seat for 30 seconds. The package retries by itself (`OnReconnecting`, then `OnReconnected`, same id and
name) and keeps the newest 50 sends made meanwhile. If it cannot, `OnError` gives `resume_failed`, then `OnClose`: join again. Other
players appear with `Away` set until they return; do not count on them. Call `Leave()` only when the player really quits.

Player sign-in (Google, Discord) is not available in this kit yet; only the JavaScript SDK has it.

## Limits

- 2 to 8 players per room (4 on an unclaimed dev project). Nicknames 1 to 16 characters.
- A message's data at most 8 KB, shared state 32 KB, any frame 16 KB. 30 messages a second (bursts of 60); send positions at most
  about 15 times a second.
- Saves: 32 KB (8 KB on a dev project), 3 slots per player. Board and slot names: 1 to 32 characters from `a-z 0-9 _ -`.
- Scores come from the game with the public key, so they can be faked. Do not use them for prizes.
- A WebGL build sends a browser Origin: it must be in your project's allowed origins (empty allows any).
- The anonymous player id is kept in `PlayerPrefs`, so two copies on one computer share scores and saves.

Not in this package yet (see section 4 of https://api.gglaunch.dev/llms-full.txt): fast mode, automatic error reports.
