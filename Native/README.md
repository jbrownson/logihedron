# Logihedron for Vision Pro

Open `Logihedron.xcodeproj` in Xcode with the visionOS SDK and Metal Toolchain installed. Select the Logihedron scheme and a paired Vision Pro running visionOS 2 or later. Choose a development team under Signing & Capabilities if needed, then press ⌘R. You can also set `DEVELOPMENT_TEAM = YOURTEAMID` in a local, ignored `Local.xcconfig`.

## Try the drag

Look at a face, pinch and drag sideways. With **Glide after a flick** enabled, release mid-sweep to coast. Pause before releasing to stop, or pinch again to catch the board without editing a cell. Turn the switch off for direct drags only.

## Check glide smoothness

After a flick, press the Digital Crown to return to the picker. **Last glide** reports the most recent coast lasting at least a quarter second. Pinch anywhere on **Last glide** to copy the report, then paste it into chat. The same report appears in the Xcode console.

- **RealityKit** counts scene updates per second. **UIKit** counts changes to the position supplied by UIKit Dynamics per second.
- **Longest gap** is the largest interval between RealityKit updates during that glide. For gaps of 20 ms or more, the report includes when the longest gap started and how many UIKit position changes occurred during it.
- **Repeats** counts intervals where the displayed travel stayed unchanged. Some can occur near rest.

In Debug builds, each flick also records up to one second of motion in memory. After the glide ends, look for `Logihedron glide trace` in the Xcode console. It compares the percentage change in speed between consecutive scene updates for the raw UIKit position and the shell rotation. The short table shows the steps around the largest change in angular speed. A normal, slowing flick should show some change. Large alternating steps can produce judder even with zero repeated positions.

These are app-side measurements. They cannot establish how many frames the headset actually presented. For a device profile, the `Shell glide` signpost marks each coast in Instruments.

## Solve a board

Each dot stands for one lit neighbor sharing an edge with the clue. A hollow ring means zero. The dots stay fixed to their faces as you turn the shell. Pinch a clue to highlight its neighbors. A red clue has too many lights or too few spaces left.

- Pinch with your right hand to light a face with a hollow diamond or your left to mark it dark. Repeat to clear. If the hand is unknown, successive pinches cycle through light, dark and clear.
- Outlined crystals and circled crosses are fixed. Dark marks are optional.
- When all edges glow mint, pinch to return to the board picker. Press the Digital Crown to leave early. Native progress saves separately for each board, independently of the browser.

## Implementation and tests

SwiftUI recognizes a drag or a spatial tap on a stationary RealityKit hit surface that spans the seams between cells. A simultaneous spatial event supplies the pinching hand, press highlight and early catch. The gesture recognizers decide whether to rotate or edit.

The app converts SwiftUI’s 3D drag translation into arc length on a shell with a three-meter radius. On release, the app uses SwiftUI’s velocity and 3D prediction to hand the flick to UIKit Dynamics. A dynamic item travels along the flick direction. Its displacement drives the same rotation as the drag. UIKit determines when it comes to rest. A new pinch detaches the item and keeps the visible orientation.

The resistance uses the normal scroll view deceleration rate as a reference. The board is a RealityKit mesh, so its glide can feel different from a scroll view. To compare on device, try a short slow sweep, a fast flick, then a flick followed by a catch. Check that faster flicks coast longer and that the catch leaves the selected cell unchanged.

During a glide, RealityKit samples UIKit position and velocity at render time. In the Vision Pro traces, UIKit sometimes advanced twice as far on every third update even with a steady 90 Hz callback rate. The display uses the average of successive UIKit velocities over each scene interval, smoothing only the correction toward UIKit’s measured position. Projection is limited to 20 ms of travel. UIKit determines the resting position. Catching the shell preserves the visible pose, and dragging bypasses the correction.

RealityKit renders one rotating mesh. Metal prepares a texture atlas of the face designs at startup. Edits change the texture coordinates for the affected visual states. The app includes all three generated boards and runs offline.

From the repository root on a Mac with Xcode and Node 22 or later, run `Native/test.sh` to check board data, geometry, hit-surface seams, rotation, picking, saves and clue masks. Check gesture recognition, flicks and catches on a Vision Pro. Run `node Native/export.mjs` to refresh the bundled layouts after editing the web puzzle generator. Node is only needed for development checks and regeneration.
