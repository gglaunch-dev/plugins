# GG Launch kits

GG Launch is a backend for games: rooms with room codes, realtime messages, leaderboards, cloud saves and shared game data.
The GG Launch service decides rooms, scores, saves and limits, so you run no server.
These kits are the client code: they send and receive, and need the service to work.

## Engines

| Engine | Folder | Status | Install in one step |
|---|---|---|---|
| Plain JavaScript | `js/` | Tested | `import { createClient } from "https://api.gglaunch.dev/sdk/v1.js"` |
| Phaser 3 | `examples/phaser/` | Not tested in the engine's own editor yet | Copy `examples/phaser/main.js` next to your page |
| Godot 4 | `godot/addons/gglaunch/` | Tested in Godot 4.4.1 | Copy `godot/addons` from the repository |
| three.js | `examples/three/` | Not tested in the engine's own editor yet | Copy `examples/three/main.js` next to your page |
| Babylon.js | `examples/babylon/` | Not tested in the engine's own editor yet | Copy `examples/babylon/main.js` next to your page |
| PlayCanvas | `examples/playcanvas/` | Not tested in the engine's own editor yet | Copy `examples/playcanvas/main.js` next to your page |
| PixiJS | `examples/pixi/` | Not tested in the engine's own editor yet | Copy `examples/pixi/main.js` next to your page |
| Construct 3 | `examples/construct/` | Not tested in the engine's own editor yet | Add `examples/construct/main.js` as a script file |
| GDevelop | `examples/gdevelop/` | Not tested in the engine's own editor yet | Paste `examples/gdevelop/event.js` into a JavaScript code event |
| Unity | `unity/` | Unity 2021.3 and later. Preview: not yet run in Unity | Package Manager, Add package from git URL: `https://github.com/gglaunch-dev/plugins.git?path=/unity` |
| Unreal Engine 5 | `unreal/GGLaunch/` | Beta: builds with Unreal Engine 5.9; not yet run in a shipped game | Copy `unreal/GGLaunch` from the repository into your project's `Plugins/` folder, enable it, add `"GGLaunch"` to your game's `.Build.cs` for C++ |

Complete games to start from are in `starters/`: `turns`, `quiz` and `realtime`.

## Install from the repository

These kits, engine examples and starters are public at https://github.com/gglaunch-dev/plugins (MIT).

- Unity: Package Manager, Add package from git URL: `https://github.com/gglaunch-dev/plugins.git?path=/unity`.
- Unreal Engine 5: Copy `unreal/GGLaunch` from the repository into your project's `Plugins/` folder, enable it, add `"GGLaunch"` to your game's `.Build.cs` for C++.
- Godot 4: Copy `godot/addons` from the repository.

## Paste this into your AI tool

```text
Add GG Launch multiplayer to my game. Read https://api.gglaunch.dev/llms.txt first, then start from the kit
for my engine in https://github.com/gglaunch-dev/plugins. Use only the public key (pk_...) in game code.
```

## Keys

Get a public key (pk_...): run createDevKey() once while you build, or open https://gglaunch.dev/key. Never put a secret key (sk_...) in game code.

MIT licence: see `LICENSE`.
