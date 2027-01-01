// GG Launch for Swift: rooms, quick match, shared game data, dice, cards and turns, leaderboards and cloud saves.
// Docs: https://api.gglaunch.dev/llms-full.txt
import Foundation

/// The client. Make one with your public key (pk_...), never the secret key. Use it from the main actor.
@MainActor
public final class GGLaunch {
    public nonisolated static let defaultBaseURL = URL(string: "https://api.gglaunch.dev")!

    public let key: String
    let base: String
    let session: URLSession
    /// The anonymous id of this player: it owns their scores, saves and seat. Never show or share it.
    let playerId: String

    /// - Parameters:
    ///   - key: your public key.
    ///   - baseURL: change only to use another server, such as a local one.
    ///   - playerId: 8 to 64 characters from A-Z a-z 0-9 _ -. By default a random one kept in UserDefaults.
    public init(key: String, baseURL: URL = GGLaunch.defaultBaseURL, playerId: String? = nil) {
        self.key = key
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        self.base = base
        self.session = URLSession(configuration: .default)
        self.playerId = playerId ?? GGLaunch.storedPlayerId()
    }

    static func storedPlayerId() -> String {
        let store = "ggph_pid"
        if let saved = UserDefaults.standard.string(forKey: store), !saved.isEmpty { return saved }
        let fresh = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        UserDefaults.standard.set(fresh, forKey: store)
        return fresh
    }

    // MARK: Keys and rooms

    /// No signup: creates a dev project and returns its keys. Call once while you build and keep `publicKey`.
    public static func createDevKey(baseURL: URL = GGLaunch.defaultBaseURL) async throws -> GGDevKey {
        let client = GGLaunch(key: "", baseURL: baseURL, playerId: "devkey-request")
        let made = try await client.request("POST", GGWire.devKeyPath)
        return GGDevKey(
            projectId: made["projectId"].stringValue ?? "",
            publicKey: made["publicKey"].stringValue ?? "",
            secretKey: made["secretKey"].stringValue ?? "",
            claimURL: made["claimUrl"].stringValue ?? "",
            expiresAt: made["expiresAt"].stringValue ?? "")
    }

    /// `maxPlayers` 2 to 8, capped by your plan. A lasting room keeps its code and state when everyone leaves.
    public func createRoom(maxPlayers: Int = 8, lasting: Bool = false) async throws -> GGRoomInfo {
        let body = GGWire.fill(GGWire.createRoomBody, [
            "key": try quotedKey(), "maxPlayers": String(maxPlayers), "lasting": String(lasting),
        ])
        let room = try await request("POST", GGWire.roomsPath, body: body, asPlayer: true)
        return GGRoomInfo(code: room["code"].stringValue ?? "", inviteURL: room["inviteUrl"].stringValue ?? "")
    }

    /// Joins with a nickname (1 to 16 characters). Set callbacks in `configure` so that no early event is missed.
    public func joinRoom(_ code: String, name: String, configure: ((GGRoom) -> Void)? = nil) async throws -> GGRoom {
        _ = try quotedKey()
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let parts = ["code": GGWire.encode(code), "key": GGWire.encode(key), "pid": GGWire.encode(playerId), "name": GGWire.encode(name)]
        // Looking the room up first gets not_found, room_full and plan_limit back with their hints.
        let info = try await request("GET", GGWire.fill(GGWire.roomInfoPath, parts))
        if info["open"].boolValue != true {
            let full = "Room is full (max \(info["maxPlayers"].intValue ?? 0))"
            throw GGError("room_full", full, "\(full). Create a new room with createRoom(), or one with a higher maxPlayers (2-8).")
        }
        // http becomes ws, https wss.
        let socket = "ws" + base.dropFirst(4) + GGWire.fill(GGWire.joinPath, parts)
        let room = GGRoom(code: code, url: socket, session: session)
        configure?(room)
        try await room.connect()
        return room
    }

    /// Joins an open room with the same mode and size, or makes one: no code to share. See `GGRoom.matched`.
    public func quickMatch(name: String, mode: String = "default", maxPlayers: Int = 8, configure: ((GGRoom) -> Void)? = nil) async throws -> GGRoom {
        let body = GGWire.fill(GGWire.matchBody, [
            "key": try quotedKey(), "mode": GGValue.string(mode).json, "maxPlayers": String(maxPlayers),
        ])
        var retried = false
        while true {
            let found = try await request("POST", GGWire.matchPath, body: body, asPlayer: true)
            do {
                let room = try await joinRoom(found["code"].stringValue ?? "", name: name, configure: configure)
                room.matched = found["matched"].boolValue ?? false
                return room
            } catch let error as GGError where !retried && ["room_full", "not_found", "connection_failed"].contains(error.code) {
                retried = true // the seat went or the room ended before we got there: ask once more
            }
        }
    }

    // MARK: Leaderboards and saves

    public func submitScore(_ board: String, score: Int, name: String, order: GGScoreOrder = .descending) async throws -> GGScoreResult {
        let body = GGWire.fill(GGWire.scoreBody, [
            "score": String(score), "name": GGValue.string(name).json, "order": GGValue.string(order.rawValue).json,
        ])
        let ranking = try await keyed("POST", GGWire.fill(GGWire.scorePath, ["board": GGWire.encode(board)]), body: body)
        return GGScoreResult(
            board: ranking["board"].stringValue ?? board,
            order: GGScoreOrder(rawValue: ranking["order"].stringValue ?? "") ?? order,
            rank: ranking["rank"].intValue,
            best: ranking["best"].intValue,
            improved: ranking["improved"].boolValue ?? false)
    }

    public func leaderboard(_ board: String, limit: Int = 10) async throws -> GGLeaderboard {
        let top = try await keyed("GET", GGWire.fill(GGWire.boardPath, ["board": GGWire.encode(board), "limit": String(limit)]))
        func entry(_ row: GGValue) -> GGScoreEntry {
            GGScoreEntry(id: row["id"].stringValue, rank: row["rank"].intValue ?? 0, name: row["name"].stringValue ?? "", score: row["score"].intValue ?? 0)
        }
        return GGLeaderboard(
            board: top["board"].stringValue ?? board,
            order: GGScoreOrder(rawValue: top["order"].stringValue ?? "") ?? .descending,
            total: top["total"].intValue ?? 0,
            entries: (top["entries"].arrayValue ?? []).map(entry),
            me: top["me"].isNull ? nil : entry(top["me"]))
    }

    public func save(_ slot: String, _ data: GGValue) async throws {
        _ = try await keyed("PUT", GGWire.fill(GGWire.savePath, ["slot": GGWire.encode(slot)]), body: GGWire.fill(GGWire.saveBody, ["data": data.json]))
    }

    /// The saved data, or nil when the slot is empty.
    public func load(_ slot: String) async throws -> GGValue? {
        let saved = try await keyed("GET", GGWire.fill(GGWire.loadPath, ["slot": GGWire.encode(slot)]))
        return saved.isNull ? nil : saved["data"]
    }

    // MARK: Shared game data

    /// Data every player reads. nil when the key does not exist.
    public func getData(_ key: String) async throws -> GGData? {
        do {
            let entry = try await keyed("GET", dataPath(key))
            return Self.data(entry, key: key)
        } catch let error as GGError where error.code == "not_found" {
            return nil
        }
    }

    /// The last write wins unless `ifVersion` is sent (0: only create). Any player can write an unlocked key.
    public func setData(_ key: String, _ data: GGValue, ifVersion: Int? = nil) async throws -> GGData {
        let body = ifVersion.map { GGWire.fill(GGWire.dataIfBody, ["data": data.json, "version": String($0)]) }
            ?? GGWire.fill(GGWire.dataBody, ["data": data.json])
        let written = try await keyed("PUT", dataPath(key), body: body)
        return GGData(key: key, data: data, version: written["version"].intValue ?? 0, locked: written["locked"].boolValue ?? false)
    }

    public func listData(prefix: String = "", limit: Int = 50, after: String? = nil) async throws -> GGDataPage {
        var path = GGWire.fill(GGWire.dataListPath, ["prefix": GGWire.encode(prefix), "limit": String(limit)])
        if let after { path += GGWire.fill(GGWire.afterSuffix, ["after": GGWire.encode(after)]) }
        let page = try await keyed("GET", path)
        return GGDataPage(keys: (page["keys"].arrayValue ?? []).map { Self.data($0, key: "") }, next: page["next"].stringValue)
    }

    private static func data(_ entry: GGValue, key: String) -> GGData {
        GGData(key: entry["key"].stringValue ?? key, data: entry["data"], version: entry["version"].intValue ?? 0, locked: entry["locked"].boolValue ?? false)
    }

    /// "." and ".." would be removed from the path; "..." reaches the server, which refuses it as a key.
    private func dataPath(_ key: String) -> String {
        GGWire.fill(GGWire.dataPath, ["key": GGWire.encode(key == "." || key == ".." ? "..." : key)])
    }

    // MARK: HTTP

    private func quotedKey() throws -> String {
        if key.isEmpty {
            throw GGError("missing_key", "API key required", "Pass your project's public key, GGLaunch(key: \"pk_...\"); get a free dev key with GGLaunch.createDevKey().")
        }
        return GGValue.string(key).json
    }

    private func keyed(_ method: String, _ path: String, body: String? = nil) async throws -> GGValue {
        _ = try quotedKey()
        return try await request(method, path, body: body, asPlayer: true, withKey: true)
    }

    /// The parsed reply; `.null` for an empty one.
    private func request(_ method: String, _ path: String, body: String? = nil, asPlayer: Bool = false, withKey: Bool = false) async throws -> GGValue {
        guard let url = URL(string: base + path) else {
            throw GGError("network", "Bad server address", "Check the baseURL you passed to GGLaunch.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if withKey { request.setValue(key, forHTTPHeaderField: "X-GG-Key") }
        if asPlayer { request.setValue(playerId, forHTTPHeaderField: "X-GG-Player") }
        request.httpBody = body.map { Data($0.utf8) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw GGError("network", "Could not reach the server", "Check your connection and the baseURL, then retry.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let reply = GGValue.parse(String(decoding: data, as: UTF8.self)) ?? .null
        if (200..<300).contains(status) { return reply }
        let failure = reply["error"]
        throw GGError(
            failure["code"].stringValue ?? "http_\(status)",
            failure["message"].stringValue ?? "Request failed (\(status))",
            failure["hint"].stringValue ?? "Check the request against https://api.gglaunch.dev/llms.txt.",
            docs: failure["docs"].stringValue)
    }
}
