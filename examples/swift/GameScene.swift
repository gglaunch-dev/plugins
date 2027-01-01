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
