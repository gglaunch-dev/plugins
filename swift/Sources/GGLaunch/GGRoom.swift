// The room connection: events, sends, and resume after a dropped connection. All on the main actor.
import Foundation

/// A joined room. Read events from `events` or set the callbacks, not necessarily both.
@MainActor
public final class GGRoom {
    public let code: String
    public private(set) var me = GGPlayer(.null)
    public private(set) var players: [GGPlayer] = []
    /// The latest shared state the host set, or `.null`.
    public private(set) var state: GGValue = .null
    /// Quick match rooms: whether the room takes new matches. nil in other rooms.
    public private(set) var isOpen: Bool?
    /// The player id whose turn it is, or nil.
    public private(set) var turnPlayer: String?
    public private(set) var isReconnecting = false
    public private(set) var isClosed = false
    /// quickMatch only: true when the room already existed.
    public internal(set) var matched = false

    /// Every event, from the join on, for `for await event in room.events`. One reader; it ends after `.close`.
    public let events: AsyncStream<GGEvent>

    public var onEvent: ((GGEvent) -> Void)?
    public var onMessage: ((GGValue, String) -> Void)?
    public var onJoin: ((GGPlayer) -> Void)?
    public var onLeave: ((String, String?) -> Void)?
    public var onState: ((GGValue) -> Void)?
    public var onError: ((GGError) -> Void)?
    public var onClose: ((Int, String) -> Void)?

    private let stream: AsyncStream<GGEvent>.Continuation
    private let url: String
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var joining: CheckedContinuation<Void, Error>?
    private var kicked = false
    private var resumeToken = ""
    private var queue: [String] = []
    private var droppedAt = Date()
    private var attempt = 0
    /// Waits for the next retry, or for the welcome of an attempt.
    private var timer: Task<Void, Never>?
    private var keepAlive: Task<Void, Never>?
    private var pings: [Int: (sent: Date, done: CheckedContinuation<Int, Error>)] = [:]
    private var pingNumber = 0

    private static let graceSeconds = 30.0
    private static let joinTimeout = 10.0
    private static let attemptTimeout = 5.0
    private static let backoff = [0.5, 1.0, 2.0, 4.0]
    private static let queueCap = 50

    init(code: String, url: String, session: URLSession) {
        self.code = code
        self.url = url
        self.session = session
        var continuation: AsyncStream<GGEvent>.Continuation!
        events = AsyncStream(bufferingPolicy: .bufferingNewest(500)) { continuation = $0 }
        stream = continuation
    }

    // MARK: Sending

    /// Sends to everyone else in the room (not echoed back). At most about 15 times a second.
    public func send(_ data: GGValue) {
        sendFrame(GGWire.fill(GGWire.msgFrame, ["data": data.json]))
    }

    public func send(_ data: GGValue, to playerId: String) {
        sendFrame(GGWire.fill(GGWire.toFrame, ["target": quote(playerId), "data": data.json]))
    }

    /// Host only: replaces the shared state (at most 32 KB). Everyone, you too, gets `.state`.
    public func setState(_ data: GGValue) {
        guard hostOnly("set state", "forbidden") else { return }
        sendFrame(GGWire.fill(GGWire.stateFrame, ["data": data.json]))
    }

    /// Host only: removes a player.
    public func kick(_ playerId: String) {
        guard hostOnly("kick players", "forbidden") else { return }
        sendFrame(GGWire.fill(GGWire.kickFrame, ["target": quote(playerId)]))
    }

    /// Host only: removes a player and keeps them out of this room.
    public func ban(_ playerId: String) {
        guard hostOnly("ban players", "not_host") else { return }
        sendFrame(GGWire.fill(GGWire.banFrame, ["id": quote(playerId)]))
    }

    /// Host of a quick match room only: close it to new matches or open it again.
    public func setOpen(_ open: Bool) {
        guard hostOnly("open or close matching", "bad_message") else { return }
        sendFrame(GGWire.fill(GGWire.openFrame, ["open": String(open)]))
    }

    /// The round trip to the server in milliseconds.
    public func ping() async throws -> Int {
        if isClosed || isReconnecting { throw Self.closedError }
        pingNumber += 1
        let number = pingNumber
        return try await withCheckedThrowingContinuation { done in
            pings[number] = (Date(), done)
            sendFrame(GGWire.fill(GGWire.pingFrame, ["n": String(number)]))
            Task { @MainActor [weak self] in
                await Self.sleep(5)
                self?.pings.removeValue(forKey: number)?.done.resume(
                    throwing: GGError("timeout", "Ping timed out", "The connection may be dead; call leave() and joinRoom() again."))
            }
        }
    }

    /// Call only when the player really quits. A dropped connection reconnects by itself.
    public func leave() {
        if isClosed { return }
        if joining != nil { return failJoin(Self.closedError) }
        if !isReconnecting { socket?.send(.string(GGWire.byeFrame)) { _ in } } // not a dropped connection
        drop(.normalClosure, "leave")
        finish(1000, "leave")
    }

    // MARK: Dice, cards and turns (decided by the server)

    /// Everyone gets `.rolled`. `sides` 2 to 1000, `count` 1 to 20.
    public func roll(sides: Int = 6, count: Int = 1, tag: String = "") {
        sendFrame(GGWire.fill(GGWire.rollFrame, ["sides": String(sides), "count": String(count), "tag": quote(tag)]))
    }

    /// Host only. `preset` "standard52" or "standard54"; `draw` "host" or "anyone".
    public func createDeck(_ deck: String, preset: String = "standard52", draw: String = "host") {
        guard hostOnly("create a deck", "not_host") else { return }
        sendFrame(GGWire.fill(GGWire.deckPresetFrame, ["deck": quote(deck), "preset": quote(preset), "draw": quote(draw)]))
    }

    /// Host only: a deck of your own cards (each 1 to 24 characters).
    public func createDeck(_ deck: String, cards: [String], draw: String = "host") {
        guard hostOnly("create a deck", "not_host") else { return }
        sendFrame(GGWire.fill(GGWire.deckCardsFrame, ["deck": quote(deck), "cards": list(cards), "draw": quote(draw)]))
    }

    /// Host only. `to` is a player id or "table".
    public func deal(_ deck: String, to: String, count: Int = 1) {
        guard hostOnly("deal cards", "not_host") else { return }
        sendFrame(GGWire.fill(GGWire.dealFrame, ["deck": quote(deck), "to": quote(to), "count": String(count)]))
    }

    public func drawCards(_ deck: String, count: Int = 1) {
        sendFrame(GGWire.fill(GGWire.drawFrame, ["deck": quote(deck), "count": String(count)]))
    }

    /// Moves cards you hold to the table, or to another player.
    public func playCards(_ deck: String, _ cards: [String], to: String = "table") {
        sendFrame(GGWire.fill(GGWire.playFrame, ["deck": quote(deck), "cards": list(cards), "to": quote(to)]))
    }

    /// Host only. `collect` puts every hand and the table back first.
    public func shuffleDeck(_ deck: String, collect: Bool = false) {
        guard hostOnly("shuffle", "not_host") else { return }
        sendFrame(GGWire.fill(GGWire.shuffleFrame, ["deck": quote(deck), "collect": String(collect)]))
    }

    /// Asks for your hand and the deck again: `.cards` and `.deck`.
    public func requestHand(_ deck: String) {
        sendFrame(GGWire.fill(GGWire.handFrame, ["deck": quote(deck)]))
    }

    /// Host only. Empty `order`: everyone in join order. `seconds` 5 to 600 per turn, nil for no limit.
    public func startTurns(order: [String] = [], seconds: Int? = nil) {
        guard hostOnly("start turns", "not_host") else { return }
        sendFrame(GGWire.fill(GGWire.turnsStartFrame, [
            "order": order.isEmpty ? "" : GGWire.fill(GGWire.turnOrderPart, ["order": list(order)]),
            "seconds": seconds.map { GGWire.fill(GGWire.turnSecondsPart, ["seconds": String($0)]) } ?? "",
        ]))
    }

    /// The current player or the host.
    public func endTurn() {
        sendFrame(GGWire.turnsEndFrame)
    }

    public func stopTurns() {
        guard hostOnly("stop turns", "not_host") else { return }
        sendFrame(GGWire.turnsStopFrame)
    }

    // MARK: Internals

    private static let closedError = GGError("closed", "Connection is closed", "Join again with joinRoom(); a closed connection cannot be reused.")

    private static func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func quote(_ text: String) -> String { GGValue.string(text).json }
    private func list(_ items: [String]) -> String { GGValue.array(items.map(GGValue.string)).json }

    private func hostOnly(_ what: String, _ code: String) -> Bool {
        if me.isHost { return true }
        emit(.error(GGError(code, "Host only", "Only the host may \(what); check me.isHost first, or ask the host to do it.")))
        return false
    }

    private func sendFrame(_ frame: String) {
        if isClosed {
            emit(.error(Self.closedError))
        } else if isReconnecting {
            // Keep the newest frames and send them after the resume.
            queue.append(frame)
            if queue.count > Self.queueCap { queue.removeFirst() }
        } else {
            socket?.send(.string(frame)) { _ in } // a failed send shows as a failed receive
        }
    }

    func connect() async throws {
        if isClosed { throw Self.closedError } // `configure` called leave()
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            joining = done
            open(url, timeout: Self.joinTimeout)
        }
    }

    private func open(_ address: String, timeout: Double) {
        guard let address = URL(string: address) else {
            closed(1006, "")
            return
        }
        let task = session.webSocketTask(with: address)
        socket = task
        task.resume()
        receive(task)
        timer?.cancel()
        timer = Task { @MainActor [weak self] in
            await Self.sleep(timeout)
            if !Task.isCancelled { self?.timedOut() }
        }
    }

    private func receive(_ task: URLSessionWebSocketTask) {
        Task { @MainActor in
            while true {
                do {
                    let message = try await task.receive()
                    if task !== socket { return } // a dropped socket
                    if case .string(let text) = message { handle(text) }
                } catch {
                    if task !== socket { return }
                    let reason = task.closeReason.map { String(decoding: $0, as: UTF8.self) } ?? ""
                    socket = nil
                    closed(task.closeCode == .invalid ? 1006 : task.closeCode.rawValue, reason)
                    return
                }
            }
        }
    }

    private func drop(_ code: URLSessionWebSocketTask.CloseCode, _ reason: String) {
        let old = socket
        socket = nil
        old?.cancel(with: code, reason: Data(reason.utf8))
    }

    private func timedOut() {
        if joining != nil {
            failJoin(GGError("timeout", "Timed out joining the room", "The server did not answer in 10 seconds; retry joinRoom()."))
        } else if isReconnecting {
            drop(.normalClosure, "timeout")
            retry()
        }
    }

    private func closed(_ code: Int, _ reason: String) {
        if joining != nil {
            failJoin(GGError(
                "connection_failed", "Could not join the room (close code \(code))",
                "The room may be full, closed or have an invalid nickname. Check the nickname (1 to 16 characters), then retry."))
        } else if isClosed {
            return
        } else if isReconnecting {
            retry()
        } else if kicked || code == 4001 || code == 1008 || (code == 1001 && reason == "room expired") {
            finish(code, reason) // kicked, rate limited or the room ended: no resume
        } else {
            startReconnecting()
        }
    }

    private func startReconnecting() {
        isReconnecting = true
        keepAlive?.cancel()
        droppedAt = Date()
        attempt = 0
        failPings()
        retry()
        emit(.reconnecting)
    }

    private func retry() {
        let delay = Self.backoff[min(attempt, Self.backoff.count - 1)]
        if Date().timeIntervalSince(droppedAt) + delay > Self.graceSeconds {
            emit(.error(GGError(
                "resume_failed", "Could not reconnect before the server released your seat",
                "Call joinRoom() again to take a new seat, and check the player's network connection.")))
            if !isClosed { finish(1006, "reconnect failed") } // a handler may have called leave()
            return
        }
        attempt += 1
        timer?.cancel()
        timer = Task { @MainActor [weak self] in
            await Self.sleep(delay)
            if Task.isCancelled { return }
            guard let self, self.isReconnecting else { return }
            let suffix = GGWire.fill(GGWire.resumeSuffix, ["token": GGWire.encode(self.resumeToken)])
            self.open(self.url + suffix, timeout: Self.attemptTimeout)
        }
    }

    /// Protocol pings keep an idle connection open and find a dead one; they do not reach the room.
    private func startKeepAlive() {
        keepAlive?.cancel()
        keepAlive = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await Self.sleep(20)
                guard !Task.isCancelled, let task = self?.socket else { return }
                var answered = false
                task.sendPing { error in
                    Task { @MainActor in answered = error == nil }
                }
                await Self.sleep(10)
                if !Task.isCancelled, !answered, let self, self.socket === task {
                    self.drop(.goingAway, "")
                    self.closed(1006, "")
                }
            }
        }
    }

    private func failJoin(_ error: GGError) {
        guard let done = joining else { return }
        joining = nil
        isClosed = true
        timer?.cancel()
        drop(.normalClosure, "abort")
        stream.finish()
        clearCallbacks()
        done.resume(throwing: error)
    }

    private func finish(_ code: Int, _ reason: String) {
        isClosed = true
        isReconnecting = false
        queue = []
        timer?.cancel()
        keepAlive?.cancel()
        failPings()
        emit(.close(code: code, reason: reason))
        stream.finish()
        clearCallbacks()
    }

    /// Callbacks often capture the room: let go of them so that it can be freed.
    private func clearCallbacks() {
        onEvent = nil
        onMessage = nil
        onJoin = nil
        onLeave = nil
        onState = nil
        onError = nil
        onClose = nil
    }

    private func failPings() {
        let waiting = pings.values
        pings = [:]
        for ping in waiting { ping.done.resume(throwing: Self.closedError) }
    }

    private func emit(_ event: GGEvent) {
        stream.yield(event)
        onEvent?(event)
        switch event {
        case .message(let data, let from): onMessage?(data, from)
        case .join(let player): onJoin?(player)
        case .leave(let id, let reason): onLeave?(id, reason)
        case .state(let data): onState?(data)
        case .error(let error): onError?(error)
        case .close(let code, let reason): onClose?(code, reason)
        default: break
        }
    }

    /// One frame from the server.
    func handle(_ text: String) {
        guard let frame = GGValue.parse(text) else { return }
        let id = frame["id"].stringValue ?? ""
        let strings = { (value: GGValue) in (value.arrayValue ?? []).compactMap(\.stringValue) }
        switch frame["t"].stringValue {
        case "welcome":
            welcome(frame)
        case "joined":
            let player = GGPlayer(frame["player"])
            players.append(player)
            emit(.join(player))
        case "left":
            players.removeAll { $0.id == id }
            emit(.leave(id: id, reason: frame["reason"].stringValue))
        case "away":
            for i in players.indices where players[i].id == id { players[i].isAway = true }
            emit(.away(id: id))
        case "back":
            for i in players.indices where players[i].id == id { players[i].isAway = false }
            emit(.back(id: id))
        case "host":
            for i in players.indices { players[i].isHost = players[i].id == id }
            me.isHost = me.id == id
            emit(.host(id: id))
        case "msg":
            emit(.message(data: frame["data"], from: frame["from"].stringValue ?? ""))
        case "state":
            state = frame["data"]
            emit(.state(state))
        case "open":
            let open = frame["open"].boolValue ?? false
            isOpen = open
            emit(.open(open))
        case "pong":
            if let ping = pings.removeValue(forKey: frame["n"].intValue ?? 0) {
                ping.done.resume(returning: Int(Date().timeIntervalSince(ping.sent) * 1000))
            }
        case "rolled":
            emit(.rolled(GGRoll(
                from: frame["from"].stringValue ?? "", sides: frame["sides"].intValue ?? 0,
                results: (frame["results"].arrayValue ?? []).compactMap(\.intValue),
                tag: frame["tag"].stringValue, seq: frame["seq"].intValue ?? 0)))
        case "cards":
            emit(.cards(deck: frame["deck"].stringValue ?? "", cards: strings(frame["cards"]), forBot: frame["forBot"].stringValue))
        case "deck":
            emit(.deck(GGDeck(
                deck: frame["deck"].stringValue ?? "", left: frame["left"].intValue ?? 0,
                hands: (frame["hands"].objectValue ?? [:]).compactMapValues(\.intValue), table: strings(frame["table"]))))
        case "turn":
            turnPlayer = frame["player"].stringValue
            emit(.turn(GGTurn(
                player: turnPlayer, number: frame["n"].intValue ?? 0,
                endsAt: frame["endsAt"].doubleValue.map { Date(timeIntervalSince1970: $0 / 1000) },
                reason: frame["reason"].stringValue ?? "")))
        case "kicked":
            kicked = true
        case "error":
            let error = GGError(
                frame["code"].stringValue ?? "error", frame["message"].stringValue ?? "Server error",
                frame["hint"].stringValue ?? "See https://api.gglaunch.dev/llms.txt.", docs: frame["docs"].stringValue)
            if joining != nil { failJoin(error) } else { emit(.error(error)) }
        default:
            break // chat and fast mode are not in this package
        }
    }

    private func welcome(_ frame: GGValue) {
        me = GGPlayer(frame["you"])
        players = (frame["players"].arrayValue ?? []).map(GGPlayer.init)
        state = frame["state"]
        resumeToken = frame["resumeToken"].stringValue ?? ""
        isOpen = frame["open"].boolValue
        turnPlayer = nil // a "turn" frame follows when turns are running
        timer?.cancel()
        startKeepAlive()
        if let done = joining {
            joining = nil
            done.resume()
        } else if isReconnecting {
            isReconnecting = false
            let pending = queue
            queue = []
            for frame in pending { sendFrame(frame) }
            emit(.reconnected)
        }
    }

    /// For tests: cuts the connection the way a lost network does, without leaving.
    @_spi(Testing) public func dropConnectionForTesting() {
        socket?.cancel(with: .goingAway, reason: nil)
    }
}
