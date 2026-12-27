# Logihedron

A spatial logic puzzle for desktop, Vision Pro and Quest 3. The three headset boards have 642, 1,002 and 1,442 faces. The six original boards and their saved progress remain available as Classic puzzles. Progress is saved separately for each puzzle in the current browser and origin.

[Play Logihedron](https://jbrownson.github.io/logihedron/)

The [native Vision Pro prototype](Native/) uses SwiftUI gestures, RealityKit and Metal. It includes the three headset boards, optional glide after a flick, and separate on-device saves. The browser version below is still available for comparison and for Quest.

## Play

Each number counts **lit faces sharing an edge with it**. Numbered faces never light up. Click a number to inspect its neighbors. Start with a zero. All their blank neighbors must stay dark. If a clue needs three more lights and has three blanks left, all three must light up.

- Click a hollow diamond to place a light. Click again to clear it. Outlined crystals and circled crosses are fixed.
- Right-click to mark a face dark. Marks are optional. Red numbers indicate too many lights or too few remaining spaces.
- Drag to rotate, even from inside. Choose **Go inside** to compare views.
- Use **Hint** for a deduction or to identify a mistaken entry. Choose the puzzle title to change or restart a board.
- Keyboard shortcuts are L for Light, M for Mark, Z for Undo, H for Hint and V for changing views.

## Headsets

Open [Logihedron](https://jbrownson.github.io/logihedron/) in Safari on Vision Pro or Quest Browser and choose **Enter VR**. Look at a face and pinch on Vision Pro, or aim and pull the trigger on Quest.

- Use your right hand to light and your left to mark. Repeat the same action to clear. When the browser does not identify the hand, each selection cycles from blank to light to mark and back to blank.
- Drag with either hand to turn the puzzle. Release while moving to coast, or pause before releasing to stop. Catch a moving board with a pinch or trigger press without changing a face.
- Choose a puzzle before entering VR to try different cell sizes. The typical spacings between neighboring centers are 8.6°, 6.9° and 5.7°.

After solving a board, select again for the next puzzle.

## Optional local HTTPS server

Use a Mac with Python 3.9 or later and OpenSSL. On a private Wi-Fi network shared with the headset, run the following from the project directory.

```sh
python3 serve.py
```

The Mac launcher Launch.command runs the same command. If automatic address selection picks the wrong interface, add `--ip` followed by the Mac's Wi-Fi IPv4 address. Use `--port 9443` if port 8843 is busy. The server only serves game assets on the selected LAN address. Anyone on that network who can reach the port can play. Stop it with Control-C.

Open the printed HTTPS URL directly on your headset and use the same controls as above.

### Certificate trust

WebXR requires a secure context. The default launcher makes a temporary self-signed certificate. A headset may reject it or keep WebXR disabled. The launcher makes no trust changes. For a reliable setup, supply a PEM certificate chain already trusted by the headset and the matching private key, both stored outside docs.

```sh
python3 serve.py --cert /path/to/fullchain.pem --key /path/to/key.pem
```

Use a URL matching the certificate's subject alternative name. For a DNS certificate, use the matching hostname that resolves to the Mac's LAN address in place of the printed IP. Alternatively, the entire docs directory works on a trusted static HTTPS host. No network dependencies or build step are required. The initial build ran on Vision Pro. The revised gestures still need a hardware test.

## Development

GitHub Pages automatically deploys the root of `gh-pages`. Edit `docs/` on `main`, push to GitHub, then run `./publish.sh` to test and publish the exact contents of `origin/main:docs`. The script leaves your working branch untouched.

The local server serves live files under docs. Refresh after editing. No npm install is needed. Three.js r184 is included under its MIT license.

- docs/puzzle.mjs builds the dual of a subdivided icosahedron. Its topology, clue counts and constraint propagation are independent of the display.
- docs/visual.mjs draws the board in a single mesh and keeps digits upright.
- docs/main.mjs handles desktop input, hints and progress.
- docs/vr.mjs handles the XR session, transient pinch rays and tracked pointers.

Run the solver and simulated input tests with Node 22+ and the in-memory TLS test with Python.

```sh
node test.mjs
node interaction-test.mjs
python3 serve.py --check
```

The interaction tests use the real scene geometry and raycaster with stand-ins for browser UI, GPU rendering and XR hardware.
