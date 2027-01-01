SpriteKit example for GG Launch (`GameScene.swift`): two players see each other move. Status of the kit: Tested with Swift 6.2.1
on the command line; not yet in a shipped app. This scene compiles; it has not been run on a screen.

For an AI adding it to a game:

1. Add the package in `swift/` of https://github.com/gglaunch-dev/plugins (product `GGLaunch`) as a local package.
2. Add `GameScene.swift` to the app and present it: `view.presentScene(GameScene(size: view.bounds.size))`.
3. Set the public key (pk_...). Never put a secret key (sk_...) in game code.
4. Run two copies. Give the second one the room code the first one shows, in `roomCode`.
5. Keep sends to about 15 a second and check what other players send.

Docs: https://api.gglaunch.dev/llms.txt. The API is listed in `swift/README.md`.
