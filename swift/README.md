# GG Launch for Swift

**Status: Tested with Swift 6.2.1 on the command line; not yet in a shipped app.** Rooms, messages, shared state, reconnect,
kick, ban, quick match, dice, cards, turns, scores, saves and shared data were run against the service from a command-line program,
with a second player on the JavaScript kit. The SpriteKit example compiles; it has not been run on a screen. If something does not
work, fix it here and keep the frames in `Sources/GGLaunch/GGWire.swift` as they are: they are checked against the service.

Multiplayer rooms (2 to 8 players), quick match, dice, cards and turns, leaderboards, cloud saves and shared game data, for Apple
games. One Swift package with no dependencies (Foundation only) and no server of your own. `Package.swift` declares iOS 15,
macOS 12, tvOS 15 and visionOS 1 or later. Full reference for AI coding agents: https://api.gglaunch.dev/llms.txt

## Install

The repository, with every GG Launch kit, engine example and starter (MIT): https://github.com/gglaunch-dev/plugins

Copy `swift` from the repository into your project and add it as a local package (Xcode: File, Add Package Dependencies, Add Local), product `GGLaunch`. In a `Package.swift`: `.package(path: "swift")` and `.product(name: "GGLaunch", package: "swift")`.

A public key: `curl -X POST https://api.gglaunch.dev/api/v1/projects/dev` (no signup). Put `publicKey` in the game, open `claimUrl`
within 7 days to keep the project, and never ship `secretKey`.

In the app: a sandboxed Mac app needs "Outgoing Connections". The anonymous player id is kept in `UserDefaults`, so your app's
privacy manifest must declare that (reason CA92.1).

## SpriteKit example

Two players see each other move. Present this scene (`view.presentScene(GameScene(size: view.bounds.size))`), put your public key
in it, and run two copies; give the second one the room code the first one shows, in `roomCode`. Also in
`examples/swift/GameScene.swift`.

```swift
import GGLaunch
import SpriteKit

/// Two players see each other move. Leave roomCode empty in the first copy; give its code to the second.
final class GameScene: SKScene {
    let gg = GGLaunch(key: "pk_...") // your public key, never the secret key
    var roomCode = ""
    var room: GGRoom?
    let me = SKShapeNode(circleOfRadius: 20)
    var others: [String: SKShapeNode] = [:]
    let status = SKLabelNode(text: "Connecting...")
    var moved = true
    var sentAt: TimeInterval = 0

    override func didMove(to view: SKView) {
        me.fillColor = .cyan
        me.position = CGPoint(x: frame.midX, y: frame.midY)
        status.fontSize = 20
        status.position = CGPoint(x: frame.midX, y: frame.maxY - 80)
        addChild(me)
        addChild(status)
        Task { await start() }
    }

    func start() async {
        do {
            if roomCode.isEmpty { roomCode = try await gg.createRoom(maxPlayers: 4).code }
            room = try await gg.joinRoom(roomCode, name: "Player") { room in
                room.onMessage = { [weak self] data, id in self?.place(id, data) }
                room.onJoin = { [weak self] _ in self?.moved = true } // show the newcomer where you are
                room.onLeave = { [weak self] id, _ in self?.others.removeValue(forKey: id)?.removeFromParent() }
                room.onError = { [weak self] error in self?.status.text = "\(error.code): \(error.hint)" }
                room.onClose = { [weak self] _, _ in self?.status.text = "Disconnected" }
            }
            status.text = "Room code: \(roomCode)"
        } catch let error as GGError {
            status.text = "\(error.code): \(error.hint)"
        } catch {
            status.text = error.localizedDescription
        }
    }

    /// Other players can send anything: check it.
    func place(_ id: String, _ data: GGValue) {
        guard let x = data["x"].doubleValue, let y = data["y"].doubleValue else { return }
        if others[id] == nil {
            let dot = SKShapeNode(circleOfRadius: 20)
            dot.fillColor = .orange
            others[id] = dot
            addChild(dot)
        }
        others[id]?.position = CGPoint(x: x, y: y)
    }

    func move(to point: CGPoint) {
        me.position = point
        moved = true
    }

    #if os(macOS)
    override func mouseDragged(with event: NSEvent) { move(to: event.location(in: self)) }
    #else
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { move(to: touch.location(in: self)) }
    }
    #endif

    override func update(_ currentTime: TimeInterval) {
        guard moved, currentTime - sentAt > 1.0 / 15, let room, !room.isClosed else { return }
        sentAt = currentTime
        moved = false
        room.send(["x": .number(me.position.x.rounded()), "y": .number(me.position.y.rounded())])
    }

    override func willMove(from view: SKView) {
        room?.leave()
    }
}
```

## API

`GGLaunch(key:)` is the client; `GGRoom` is a joined room. Use both from the main actor.

```swift
let gg = GGLaunch(key: "pk_...")
let code = try await gg.createRoom(maxPlayers: 4).code
let room = try await gg.joinRoom(code, name: "Ann")
room.send(["x": 1])
for await event in room.events {
    if case .message(let data, let from) = event { print(from, data["x"].intValue ?? 0) }
}
```

- `GGLaunch`: `createDevKey()`, `createRoom(maxPlayers:lasting:)`, `joinRoom(_:name:configure:)`,
  `quickMatch(name:mode:maxPlayers:configure:)`, `submitScore(_:score:name:order:)`, `leaderboard(_:limit:)`, `save(_:_:)`,
  `load(_:)` (nil when the slot is empty), `getData(_:)` (nil for a missing key), `setData(_:_:ifVersion:)`,
  `listData(prefix:limit:after:)`.
- `GGRoom`: `code`, `me`, `players`, `state`, `matched`, `isOpen`, `turnPlayer`, `isReconnecting`, `isClosed`; `send(_:)`,
  `send(_:to:)`, `setState(_:)`, `kick`, `ban`, `setOpen(_:)`, `ping()`, `leave()`.
- Dice, cards and turns, decided by the server: `roll(sides:count:tag:)`, `createDeck`, `deal`, `drawCards`, `playCards`,
  `shuffleDeck`, `requestHand`, `startTurns(order:seconds:)`, `endTurn`, `stopTurns`.
- Events: `for await event in room.events` (one reader; it ends after `.close`), or the callbacks `onEvent`, `onMessage`, `onJoin`,
  `onLeave`, `onState`, `onError`, `onClose`. Set callbacks in the `configure` closure of `joinRoom` so that none is missed.
- Data is a `GGValue`: literals such as `["x": 1, "name": "Ann"]`, `.null`, `data["x"].intValue`, `GGValue(encoding: myStruct)`
  and `data.decode(MyStruct.self)`.

A failed call throws `GGError` with `code`, `message`, `hint` and `docs`; a refused send arrives as `.error` (for example
`not_your_turn`). Read the hint.

## Reconnect

A dropped connection keeps the seat for 30 seconds. The package retries by itself (`.reconnecting`, then `.reconnected`, same id
and name) and keeps the newest 50 sends made meanwhile. If it cannot, you get `.error` `resume_failed`, then `.close`: join again.
Other players appear with `isAway` set until they return; do not count on them. Call `leave()` only when the player really quits.

## Limits

- 2 to 8 players per room (4 on an unclaimed dev project). Nicknames 1 to 16 characters.
- A message's data at most 8 KB, shared state 32 KB, any frame 16 KB. 30 messages a second (bursts of 60); send positions at most
  about 15 times a second.
- Saves: 32 KB (8 KB on a dev project), 3 slots per player. Board and slot names: 1 to 32 characters from `a-z 0-9 _ -`.
- Scores come from the game with the public key, so they can be faked. Do not use them for prizes.
- Two copies of one program on one computer share the player id, so they share scores and saves. Pass `playerId:` to tell them apart.

Left out (the protocol has it, see section 4 of https://api.gglaunch.dev/llms-full.txt): fast mode, text chat, bots,
achievements and seasons. Also not here yet: automatic error reports.
