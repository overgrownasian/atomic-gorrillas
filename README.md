# Atomic Gorillas

A pixel-art rooftop artillery game by Overgrownasian Studios, built in Godot 4.5.1. Play solo against Easy, Normal, or Hard AI, or hand the screen back and forth in local versus.

- Play in portrait or landscape. Drag anywhere on the arena, pull back and down to aim, and release to throw. Use **Manual Aim** for Angle and Power sliders. On a keyboard, use Tab for the interface and the arrow keys and Space to aim and throw.
- Wind shifts every round. The wind indicator shows which way it pushes your shot. Each fighter keeps their last angle, power, and shot path for follow-up shots.
- Ride the updraft and lob over the cooling stacks at Reactor Row. Shoot through the stepped canyon at Fallout Flats or around the elevated neon stronghold at Gamma City. At Cryo Harbor, hit the marked seam to crack the bulkhead and hit it again to open a lane. Blast a support to drop a fighter from a raised perch onto a lower roof. Intact cover shields fighters from blasts.
- Airborne crates and cyan **×2** gates move to new locations each round. Fly through a gate to split a shot. Hit a gold **M** crate for bigger blasts or a pink **C** crate for three-banana throws. Both upgrades can stack and stay active for the rest of the round.
- Each gorilla starts a level with three hearts. Each banana that hits takes one heart, including bananas from Split and Cluster throws. A gorilla falls when it loses its footing and loses the level if it falls off-screen.
- Earn 100 points per solo level win. The run continues until the CPU wins a level. Enter three initials if you place in the local Top 10. The High Scores board saves on this browser or device.
- Local and online versus are best of five levels, with the first player to win three taking the match.
- Bananas trigger a tight slow-motion close-up when they fly toward a nearby gorilla. Settings let you turn off bullet time and the last-shot trail or mute the arcade sound effects.

## Online versus

Open the web game on two devices that can reach each other, usually on the same Wi-Fi network. The host chooses **Online VS → Host match**. The guest scans the invite QR with their phone camera and opens the link. When the guest's reply QR appears, the host chooses **Scan reply QR** and scans it to start the match.

For desktop or mixed-device play, the host can copy the invite link or invite code. The guest opens the link or pastes the code in **Join match**, then copies the reply code for the host to paste and connect. Both players choose **Next Level** between levels.

The host plays Pink and runs the match. The guest plays Cyan. The browsers exchange turns and updates over a direct WebRTC data channel. To add six-character rooms, deploy the optional [room-code service](signaling/README.md) and set `ATOMIC_GORILLAS_SIGNALING_URL` for the web export.

## Run locally

Open `project.godot` in Godot 4.5.1 and run the main scene. For a browser build, install the matching Godot export templates and run `scripts/export-web.sh`. Serve the resulting `build/web` directory over HTTP. Run `godot --headless --path . --script res://tests/arena_layouts.gd` to check arena geometry and impact events.

## GitHub Pages

Set the repository’s Pages source to **GitHub Actions**. The deployment workflow builds the game on pushes to `main` and can also be started manually. The single-threaded Web export runs without cross-origin isolation headers.

The startup image is the original Overgrownasian Studios splash from [Level Climber](https://github.com/overgrownasian/Level-climber/blob/79aff989acd22aa65683fffa7b3a48a31c54ad54/index.png). Font licenses are included in `assets/`.
