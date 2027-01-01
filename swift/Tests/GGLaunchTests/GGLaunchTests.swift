import XCTest
@testable import GGLaunch

@MainActor
final class GGLaunchTests: XCTestCase {
    private func room() -> GGRoom {
        GGRoom(code: "BCDF", url: "ws://127.0.0.1:1/none", session: .shared)
    }

    private let welcome = #"{"t":"welcome","you":{"id":"a","name":"Ann","host":true,"ref":"r"},"players":[{"id":"a","name":"Ann","host":true}],"state":null,"resumeToken":"x"}"#

    func testFillNeverScansValuesAgain() {
        let frame = GGWire.fill(GGWire.toFrame, ["target": #""$data""#, "data": #"{"a":"$target"}"#])
        XCTAssertEqual(frame, #"{"t":"to","target":"$data","data":{"a":"$target"}}"#)
        XCTAssertEqual(GGWire.encode("a b&c/é"), "a%20b%26c%2F%C3%A9")
    }

    func testValuesRoundTrip() throws {
        let value: GGValue = ["x": 10, "y": 1.5, "ok": true, "name": "Ann", "list": [1, .null]]
        XCTAssertEqual(GGValue.parse(value.json), value)
        XCTAssertEqual(GGValue.number(10).json, "10")
        XCTAssertEqual(GGValue.number(.nan).json, "null")
        XCTAssertEqual(GGValue.parse("1")?.boolValue, nil)
        struct Move: Codable, Equatable { let x: Int }
        XCTAssertEqual(try GGValue(encoding: Move(x: 3)).decode(Move.self), Move(x: 3))
    }

    func testFramesChangeTheRoomAndRaiseEvents() async {
        let room = room()
        var messages: [String] = []
        room.onMessage = { data, from in messages.append("\(from) \(data.json)") }
        room.handle(welcome)
        room.handle(#"{"t":"joined","player":{"id":"b","name":"Bo","host":false}}"#)
        room.handle(#"{"t":"msg","from":"b","data":{"x":1}}"#)
        room.handle(#"{"t":"away","id":"b"}"#)
        XCTAssertEqual(room.players.map(\.isAway), [false, true])
        room.handle(#"{"t":"host","id":"b"}"#)
        XCTAssertFalse(room.me.isHost)
        room.handle(#"{"t":"state","data":{"day":2}}"#)
        room.handle(#"{"t":"turn","player":"b","n":1,"endsAt":2000,"reason":"start"}"#)
        XCTAssertEqual(room.turnPlayer, "b")
        XCTAssertEqual(room.state["day"].intValue, 2)
        XCTAssertEqual(messages, [#"b {"x":1}"#])

        var errors: [String] = []
        room.onError = { errors.append($0.code) }
        room.setState(["no": true])
        room.ban("a")
        XCTAssertEqual(errors, ["forbidden", "not_host"])

        room.leave()
        var names: [String] = []
        for await event in room.events { names.append(String("\(event)".prefix { $0 != "(" })) }
        XCTAssertEqual(names, ["join", "message", "away", "host", "state", "turn", "error", "error", "close"])
    }

    func testAMissingKeyHasACodeAndAHint() async {
        do {
            _ = try await GGLaunch(key: "", playerId: "test-player-1").createRoom()
            XCTFail("no error")
        } catch {
            XCTAssertEqual((error as? GGError)?.code, "missing_key")
        }
    }

    func testAnUnreachableServerIsANetworkError() async {
        let gg = GGLaunch(key: "pk_test", baseURL: URL(string: "http://127.0.0.1:1")!, playerId: "test-player-1")
        do {
            _ = try await gg.joinRoom("bcdf", name: "Ann")
            XCTFail("no error")
        } catch {
            XCTAssertEqual((error as? GGError)?.code, "network")
        }
    }

    func testARefusedSocketFailsTheJoin() async {
        let room = room()
        do {
            try await room.connect()
            XCTFail("no error")
        } catch {
            XCTAssertEqual((error as? GGError)?.code, "connection_failed")
        }
    }
}
