// Every address and every JSON body or frame this package sends is written here and nowhere else,
// so the service's own tests can read them and check them.
import Foundation

enum GGWire {
    // HTTP and WebSocket paths.
    static let devKeyPath = #"/api/v1/projects/dev"#
    static let roomsPath = #"/api/v1/rooms"#
    static let roomInfoPath = #"/api/v1/rooms/$code?key=$key&pid=$pid"#
    static let joinPath = #"/api/v1/rooms/$code/ws?name=$name&key=$key&pid=$pid"#
    static let resumeSuffix = #"&resume=$token"#
    static let matchPath = #"/api/v1/match"#
    static let scorePath = #"/api/v1/leaderboards/$board/scores"#
    static let boardPath = #"/api/v1/leaderboards/$board?limit=$limit"#
    static let savePath = #"/api/v1/saves/$slot"#
    static let loadPath = #"/api/v1/saves/$slot?empty=1"#
    static let dataPath = #"/api/v1/data/$key"#
    static let dataListPath = #"/api/v1/data?prefix=$prefix&limit=$limit"#
    static let afterSuffix = #"&after=$after"#

    // HTTP bodies.
    static let createRoomBody = #"{"key":$key,"maxPlayers":$maxPlayers,"lasting":$lasting}"#
    static let matchBody = #"{"key":$key,"mode":$mode,"maxPlayers":$maxPlayers}"#
    static let scoreBody = #"{"score":$score,"name":$name,"order":$order}"#
    static let saveBody = #"{"data":$data}"#
    static let dataBody = #"{"data":$data}"#
    static let dataIfBody = #"{"data":$data,"ifVersion":$version}"#

    // WebSocket frames, client to server.
    static let msgFrame = #"{"t":"msg","data":$data}"#
    static let toFrame = #"{"t":"to","target":$target,"data":$data}"#
    static let stateFrame = #"{"t":"state","data":$data}"#
    static let byeFrame = #"{"t":"bye"}"#
    static let kickFrame = #"{"t":"kick","target":$target}"#
    static let banFrame = #"{"t":"ban","id":$id}"#
    static let openFrame = #"{"t":"open","open":$open}"#
    static let pingFrame = #"{"t":"ping","n":$n}"#
    static let rollFrame = #"{"t":"roll","sides":$sides,"count":$count,"tag":$tag}"#
    static let deckPresetFrame = #"{"t":"deck.create","deck":$deck,"preset":$preset,"draw":$draw}"#
    static let deckCardsFrame = #"{"t":"deck.create","deck":$deck,"cards":$cards,"draw":$draw}"#
    static let dealFrame = #"{"t":"deck.deal","deck":$deck,"to":$to,"count":$count}"#
    static let drawFrame = #"{"t":"deck.draw","deck":$deck,"count":$count}"#
    static let playFrame = #"{"t":"deck.play","deck":$deck,"cards":$cards,"to":$to}"#
    static let shuffleFrame = #"{"t":"deck.shuffle","deck":$deck,"collect":$collect}"#
    static let handFrame = #"{"t":"deck.hand","deck":$deck}"#
    static let turnsStartFrame = #"{"t":"turns.start"$order$seconds}"#
    static let turnOrderPart = #","order":$order"#
    static let turnSecondsPart = #","seconds":$seconds"#
    static let turnsEndFrame = #"{"t":"turns.end"}"#
    static let turnsStopFrame = #"{"t":"turns.stop"}"#

    /// Replaces each $word in the template with its value. Values are never scanned again.
    static func fill(_ template: String, _ values: [String: String]) -> String {
        var result = ""
        var rest = Substring(template)
        while let dollar = rest.firstIndex(of: "$") {
            result += rest[..<dollar]
            let after = rest[rest.index(after: dollar)...]
            let name = after.prefix { $0.isLetter }
            result += values[String(name)] ?? ""
            rest = after[name.endIndex...]
        }
        return result + rest
    }

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    /// Percent-encodes one value of a path or query.
    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}
