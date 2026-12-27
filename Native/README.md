# Logihedron for Vision Pro

Open `Logihedron.xcodeproj` in Xcode with the visionOS SDK and Metal Toolchain installed. Select the Logihedron scheme and a paired Vision Pro running visionOS 2 or later. Choose a development team under Signing & Capabilities if needed, then press ⌘R. You can also set `DEVELOPMENT_TEAM = YOURTEAMID` in a local, ignored `Local.xcconfig`.

## Try the drag

Start with the 642-face board and set **Glide** to **Off**. Look at a face, pinch and move your hand sideways. Look elsewhere while dragging. The shell should keep following your hand. Adjust **Drag sensitivity** to set how far the board turns with a comfortable wrist movement.

Try **Glide** at **240 ms**. Release mid-sweep to let the shell coast. Pause before releasing to stop, or pinch again to catch it without editing a cell. The slider sets the time for the speed to fall to about 37% of its initial value.

## Solve a board

Each dot stands for one lit neighbor sharing an edge with the clue. A hollow ring means zero. The dots stay fixed to their faces as you turn the shell. Pinch a clue to highlight its neighbors. A red clue has too many lights or too few spaces left.

- Pinch with your right hand to light a face with a hollow diamond or your left to mark it dark. Repeat to clear. If the hand is unknown, successive pinches cycle through light, dark and clear.
- Outlined crystals and circled crosses are fixed. Dark marks are optional.
- When all edges glow mint, pinch to return to the board picker. Press the Digital Crown to leave early. Native progress saves separately for each board, independently of the browser.

## Implementation and tests

SwiftUI hosts the picker. Compositor Services supplies spatial events, stereo views and display timing. The initial selection ray picks a face. With a tracked grip, the C motion code projects hand displacement onto the tangent plane at that contact point. It smooths rotation on the display clock. A ray-only fallback supports pointers without a grip pose.

The Metal renderer draws the shell from a static vertex buffer and updates face states on edits. The app includes the three generated boards and runs offline.

From the repository root on a Mac with Xcode and Node 22 or later, run `Native/test.sh` to check board data, geometry, picking, saves, gestures and release motion. Run `node Native/export.mjs` to refresh the bundled layouts after editing the web puzzle generator. Node is only needed for development checks and regeneration.
