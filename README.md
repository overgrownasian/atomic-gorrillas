# Atomic Gorillas

A pixel-art rooftop artillery game by Overgrownasian Studios, built in Godot 4.5.1. Play solo against Easy, Normal, or Hard AI, or hand the screen back and forth in local versus.

- Play in portrait or landscape. Start a drag anywhere, pull back and down to aim, and release to throw. Angle and Power sliders are available under **Manual Aim**. On a keyboard, use the arrow keys and Space.
- Wind shifts every round. The wind indicator shows which way it pushes your shot.
- Reactor Row, Fallout Flats, Cryo Harbor, and Gamma City rotate between rounds. Each district has different heights and destructible cover. Lob over cooling stacks, soda cans, ice cargo, and neon banana signs. Impacts bloom into cartoon mushroom clouds.
- Fly through a cyan **×2** gate to split a shot. Hit a gold **M** crate for a bigger blast or a pink **C** crate for a three-banana throw. Crates load the next throw.
- Each gorilla starts a level with three hearts. Each banana that hits takes one heart, including bananas from Split and Cluster throws. A gorilla falls when it loses its footing and loses the level if it falls off-screen.
- Earn 100 points per solo level win. The run continues until the CPU wins a level. Enter three initials if you place in the local Top 10. The High Scores board saves on this browser or device.
- Local versus is best of five levels, with the first player to win three taking the match.
- Bananas trigger a tight slow-motion close-up when they fly toward a nearby gorilla. You can disable bullet time or mute the arcade sound effects in Settings.

## Run locally

Open `project.godot` in Godot 4.5.1 and run the main scene. For a browser build, install the matching Godot export templates and run `scripts/export-web.sh`. Serve the resulting `build/web` directory over HTTP. Run `godot --headless --path . --script res://tests/arena_layouts.gd` to check arena geometry and impact events.

## GitHub Pages

Set the repository’s Pages source to **GitHub Actions**. The deployment workflow builds the game on pushes to `main` and can also be started manually. The single-threaded Web export runs without cross-origin isolation headers.

The startup image is the original Overgrownasian Studios splash from [Level Climber](https://github.com/overgrownasian/Level-climber/blob/79aff989acd22aa65683fffa7b3a48a31c54ad54/index.png). Font licenses are included in `assets/`.
