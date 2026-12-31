# AGENTS.md: GG Launch kits

Read https://api.gglaunch.dev/llms.txt before you write code.

Pick the folder for the game's engine.

| Engine | Folder |
|---|---|
| Plain JavaScript | `js/` |
| Phaser 3 | `examples/phaser/` |
| Godot 4 | `godot/addons/gglaunch/` |
| three.js | `examples/three/` |
| Babylon.js | `examples/babylon/` |
| PlayCanvas | `examples/playcanvas/` |
| PixiJS | `examples/pixi/` |
| Construct 3 | `examples/construct/` |
| GDevelop | `examples/gdevelop/` |
| Unity | `unity/` (Unity 2021.3 and later. Preview: not yet run in Unity) |
| Unreal Engine 5 | `unreal/GGLaunch/` (Beta: builds with Unreal Engine 5.9; not yet run in a shipped game) |
| No game yet | `starters/` |

Install steps:

These kits, engine examples and starters are public at https://github.com/gglaunch-dev/plugins (MIT).

- Unity: Package Manager, Add package from git URL: `https://github.com/gglaunch-dev/plugins.git?path=/unity`.
- Unreal Engine 5: Copy `unreal/GGLaunch` from the repository into your project's `Plugins/` folder, enable it, add `"GGLaunch"` to your game's `.Build.cs` for C++.
- Godot 4: Copy `godot/addons` from the repository.

Rules:

- Never put a secret key (sk_...), a token or a claim link in game code.
- Use only documented calls. The full reference is at https://api.gglaunch.dev/llms-full.txt.
- Every error has `code`, `message` and `hint`. Follow the hint.
- Say what you tested and what you did not test.
