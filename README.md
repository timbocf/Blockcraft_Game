# Blockcraft — Godot slice

A tiny original pixel-art survival sandbox, rebuilt as a runnable Godot 4 project from the HTML prototype in `prototype/game.html` and its generated assets.

## Run it

Clone or download this repository, open the repository root as a Godot 4 project (in Godot or Xogot), and run the main scene: `main/main.tscn`.

## Controls

- Move: A/D or Left/Right arrows, or the on-screen ◀ ▶ buttons
- Jump: Space, W, or Up arrow, or the on-screen ▲ button
- Mine: tap/click a block within reach
- Build: tap the ⛏/🧱 button to toggle build mode, tap the block button to cycle the selected block, then tap/click an empty space next to a solid block
- Cycle selected block: Q or Tab

## What's in this slice

- Procedural 160×64 tile world: hills, trees, sand, water, stone, bedrock
- Player with gravity, tile collision, walk/idle/jump sprites, camera follow
- Mining and building with a small resource inventory
- Day/night cycle, sun/moon/clouds, slimes that spawn at night and hurt on touch
- Health, respawn, and the generated jump/mine/build/hurt sounds
- Touch buttons for iPad/Xogot play

## Layout

- `project.godot` — project settings (mobile renderer, nearest-neighbor pixel art)
- `main/main.tscn` — main scene (single Node2D)
- `main/main.gd` — the whole game: world gen, physics, rendering, HUD, input
- `assets/tiles`, `assets/sprites`, `assets/beeps` — generated art and sounds
- `prototype/game.html` — the original HTML prototype
- `tools/gen_assets.py` — the asset generator from the original project

The world is drawn directly from the tile grid each frame (visible tiles only), and player/slime physics is simple AABB-vs-tile collision, mirroring the HTML prototype's approach. That keeps the whole game in one readable script with no TileMap setup to break on import.
