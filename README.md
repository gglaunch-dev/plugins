# GG Launch kits

GG Launch is a backend for games: rooms with room codes, realtime messages, leaderboards, cloud saves and shared game data.
The GG Launch service decides rooms, scores, saves and limits, so you run no server.
These kits are the client code: they send and receive, and need the service to work.

## Engines

| Engine | Folder | Status | Install in one step |
|---|---|---|---|
| Plain JavaScript | `js/` | Tested | `import { createClient } from "https://api.gglaunch.dev/sdk/v1.js"` |
| Phaser 3 | `examples/phaser/` | Tested in headless Chrome with Phaser 3.90.0 | Copy `examples/phaser/main.js` next to your page |
| Godot 4 | `godot/addons/gglaunch/` | Tested in Godot 4.4.1 | Copy `godot/addons` from the repository |
| three.js | `examples/three/` | Tested in headless Chrome with three 0.170.0 | Copy `examples/three/main.js` next to your page |
| Babylon.js | `examples/babylon/` | Tested in headless Chrome with @babylonjs/core 7.0.0 | Copy `examples/babylon/main.js` next to your page |
| PlayCanvas | `examples/playcanvas/` | Tested in headless Chrome with playcanvas 2.3.0 | Copy `examples/playcanvas/main.js` next to your page |
| PixiJS | `examples/pixi/` | Tested in headless Chrome with pixi.js 8.6.6 | Copy `examples/pixi/main.js` next to your page |
| Construct 3 | `examples/construct/` | Not tested in the engine's own editor yet | Add `examples/construct/main.js` as a script file |
| GDevelop | `examples/gdevelop/` | Not tested in the engine's own editor yet | Paste `examples/gdevelop/event.js` into a JavaScript code event |
| Unity | `unity/` | Unity 2021.3 and later. Preview: not yet run in Unity | Package Manager, Add package from git URL: `https://github.com/gglaunch-dev/plugins.git?path=/unity` |
| Unreal Engine 5 | `unreal/GGLaunch/` | Tested in Unreal Engine 5.9 from C++ in the editor; not yet in a packaged game | Copy `unreal/GGLaunch` from the repository into your project's `Plugins/` folder, enable it, add `"GGLaunch"` to your game's `.Build.cs` for C++ |
| GameMaker | `gamemaker/` | Preview: not yet run in GameMaker | Create Script assets `gg_wire`, `gg_http` and `gg_room` and paste in the files from `gamemaker/`; call `gg_async_networking(async_load)` and `gg_async_http(async_load)` from a persistent object's Async events |
| Swift (SpriteKit) | `swift/` | Tested with Swift 6.2.1 on the command line; not yet in a shipped app | Copy `swift` from the repository into your project and add it as a local package (Xcode: File, Add Package Dependencies, Add Local), product `GGLaunch` |

Complete games to start from are in `starters/`: `turns`, `quiz`, `realtime` and `cards`.

## Install from the repository

These kits, engine examples and starters are public at https://github.com/gglaunch-dev/plugins (MIT).

- Unity: Package Manager, Add package from git URL: `https://github.com/gglaunch-dev/plugins.git?path=/unity`.
- Unreal Engine 5: Copy `unreal/GGLaunch` from the repository into your project's `Plugins/` folder, enable it, add `"GGLaunch"` to your game's `.Build.cs` for C++.
- Godot 4: Copy `godot/addons` from the repository.
- GameMaker: Create Script assets `gg_wire`, `gg_http` and `gg_room` and paste in the files from `gamemaker/`; call `gg_async_networking(async_load)` and `gg_async_http(async_load)` from a persistent object's Async events.
- Swift: Copy `swift` from the repository into your project and add it as a local package (Xcode: File, Add Package Dependencies, Add Local), product `GGLaunch`.

## Paste this into your AI tool

```text
Add GG Launch multiplayer to my game. Read https://api.gglaunch.dev/llms.txt first, then start from the kit
for my engine in https://github.com/gglaunch-dev/plugins. Use only the public key (pk_...) in game code.
```

## Keys

Get a public key (pk_...): run createDevKey() once while you build, or open https://gglaunch.dev/key. Never put a secret key (sk_...) in game code.

MIT licence: see `LICENSE`.
