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
| Unity | `unity/` (Unity 2021.3 and later; not tested yet) |
| No game yet | `starters/` |

Rules:

- Never put a secret key (sk_...), a token or a claim link in game code.
- Use only documented calls. The full reference is at https://api.gglaunch.dev/llms-full.txt.
- Every error has `code`, `message` and `hint`. Follow the hint.
- Say what you tested and what you did not test.
