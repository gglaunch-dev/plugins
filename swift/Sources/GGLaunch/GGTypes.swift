import Foundation

/// Every failure has a code, a message and a hint that says what to do. The codes are those of the service.
public struct GGError: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
    public let code: String
    public let message: String
    public let hint: String
    public let docs: String

    init(_ code: String, _ message: String, _ hint: String, docs: String? = nil) {
        self.code = code
        self.message = message
        self.hint = hint
        self.docs = docs ?? "\(GGLaunch.defaultBaseURL.absoluteString)/docs/errors.html#\(code)"
    }

    public var description: String { "\(code): \(message). \(hint)" }
    public var errorDescription: String? { description }
}

public struct GGPlayer: Sendable, Equatable {
    public let id: String
    public let name: String
    public var isHost: Bool
    public var isAway: Bool
    public let isBot: Bool
    /// Only on yourself: the id your leaderboard entry shows.
    public let ref: String?

    init(_ player: GGValue) {
        id = player["id"].stringValue ?? ""
        name = player["name"].stringValue ?? ""
        isHost = player["host"].boolValue ?? false
        isAway = player["away"].boolValue ?? false
        isBot = player["bot"].boolValue ?? false
        ref = player["ref"].stringValue
    }
}

public struct GGRoomInfo: Sendable, Equatable {
    public let code: String
    public let inviteURL: String
}

/// A new dev project (7 days unless claimed). Keep `publicKey`; never ship `secretKey`.
public struct GGDevKey: Sendable {
    public let projectId: String
    public let publicKey: String
    public let secretKey: String
    public let claimURL: String
    public let expiresAt: String
}

/// Dice the server rolled.
public struct GGRoll: Sendable, Equatable {
    public let from: String
    public let sides: Int
    public let results: [Int]
    public let tag: String?
    public let seq: Int
}

/// What everyone knows about a deck.
public struct GGDeck: Sendable, Equatable {
    public let deck: String
    public let left: Int
    /// Cards held, by player id.
    public let hands: [String: Int]
    public let table: [String]
}

/// `player` is nil when turns have stopped. `endsAt` only with a time limit.
public struct GGTurn: Sendable, Equatable {
    public let player: String?
    public let number: Int
    public let endsAt: Date?
    /// "start", "end", "timeout" or "left".
    public let reason: String
}

public enum GGEvent: Sendable {
    case message(data: GGValue, from: String)
    case join(GGPlayer)
    /// `reason` is "banned" when that is why, else nil.
    case leave(id: String, reason: String?)
    case host(id: String)
    case state(GGValue)
    case away(id: String)
    case back(id: String)
    case reconnecting
    case reconnected
    /// Quick match rooms: the host opened or closed the room to new matches.
    case open(Bool)
    case rolled(GGRoll)
    /// Your whole hand in a deck. Only you get it. `forBot`: it is that bot's hand (host only).
    case cards(deck: String, cards: [String], forBot: String?)
    case deck(GGDeck)
    case turn(GGTurn)
    case error(GGError)
    /// The connection is over for good.
    case close(code: Int, reason: String)
}

public enum GGScoreOrder: String, Sendable {
    /// Higher is better.
    case descending = "desc"
    /// Lower is better, for times.
    case ascending = "asc"
}

public struct GGScoreResult: Sendable, Equatable {
    public let board: String
    public let order: GGScoreOrder
    public let rank: Int?
    public let best: Int?
    public let improved: Bool
}

public struct GGScoreEntry: Sendable, Equatable {
    public let id: String?
    public let rank: Int
    public let name: String
    public let score: Int
}

public struct GGLeaderboard: Sendable, Equatable {
    public let board: String
    public let order: GGScoreOrder
    public let total: Int
    public let entries: [GGScoreEntry]
    public let me: GGScoreEntry?
}

/// One key of the shared game data. `data` is `.null` in a list.
public struct GGData: Sendable, Equatable {
    public let key: String
    public let data: GGValue
    public let version: Int
    public let locked: Bool
}

public struct GGDataPage: Sendable, Equatable {
    public let keys: [GGData]
    /// Pass as `after` for the next page; nil on the last.
    public let next: String?
}
