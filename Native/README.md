# Logihedron for Vision Pro

Open `Logihedron.xcodeproj` in Xcode with the visionOS SDK and Metal Toolchain installed. Select the Logihedron scheme and a paired Vision Pro running visionOS 2 or later. Choose a development team under Signing & Capabilities if needed, then press ⌘R. You can also set `DEVELOPMENT_TEAM = YOURTEAMID` in a local, ignored `Local.xcconfig`.

## Try the drag

Choose **RealityKit** (the default), **UIKit** or **Off** under **Glide**. Look at a face, pinch and drag sideways. Release mid-sweep to coast, or pause before releasing to stop. Pinch again to catch the moving board without editing a cell. **Off** disables coasting.

To compare on Vision Pro, use the same board in both modes. Try a slow sweep, a fast flick that comes to rest, then a flick followed by a catch. Watch the dots throughout each coast.

## Check glide smoothness

After a flick, press the Digital Crown to return to the picker. **Last glide** reports the most recent coast lasting at least a quarter second. Pinch anywhere on **Last glide** to copy the report, then paste it into chat. The same report appears in the Xcode console.

- **RealityKit physics** reports scene updates per second. In the comparison mode, **RealityKit** counts scene updates and **UIKit** counts position changes from UIKit Dynamics.
- **Longest gap** is the largest interval between scene updates. The report includes timing for gaps of at least 20 ms.
- **Repeats** counts unchanged shell orientations in RealityKit mode and unchanged displayed offsets in UIKit mode. The RealityKit count excludes trailing repeats at zero speed while the controller confirms the shell has stopped.

In Debug builds, each flick records up to 640 samples in memory (about seven seconds at 90 Hz). After the glide ends, look for `Logihedron glide trace` in the Xcode console. Both modes report changes in shell speed between consecutive scene updates and the times of the longest scene and callback intervals. RealityKit also reports the largest difference between measured rotation and the angle implied by the reported spin rate over that interval. The table shows steps around the largest change, alongside angular velocity from RealityKit or raw samples from UIKit. Large alternating steps can produce judder even with zero repeated positions.

These are app-side measurements. They cannot establish how many frames the headset actually presented. For a device profile, use the RealityKit Trace template in Instruments and check the RealityKit Frames track for missed deadlines. The app emits a `Shell glide` signpost interval for each coast.

## Solve a board

Each dot stands for one lit neighbor sharing an edge with the clue. A hollow ring means zero. The dots stay fixed to their faces as you turn the shell. Pinch a clue to highlight its neighbors. A red clue has too many lights or too few spaces left.

- Pinch with your right hand to light a face with a hollow diamond or your left to mark it dark. Repeat to clear. If the hand is unknown, successive pinches cycle through light, dark and clear.
- Outlined crystals and circled crosses are fixed. Dark marks are optional.
- When all edges glow mint, pinch to return to the board picker. Press the Digital Crown to leave early. Native progress saves separately for each board, independently of the browser.

## Implementation and tests

SwiftUI recognizes a drag or a spatial tap on a stationary RealityKit hit surface that spans the seams between cells. A simultaneous spatial event supplies the pinching hand, press highlight and early catch. The gesture recognizers decide whether to rotate or edit.

`ShellMotion.swift` converts 3D drag travel to rotation on a three-meter shell. It uses the release velocity and predicted displacement to compute the instantaneous spin, including for curved drags. `GlideDrivers.swift` contains the platform-specific handoff.

- **RealityKit** applies one angular impulse to the shell. Translation is locked, gravity is disabled and the physics shape ignores collisions. RealityKit controls rotation and damping on its engine clock. The app observes the pose for diagnostics and removes the body at rest or on a catch.
- **UIKit** moves a dynamic item along the flick direction. The display uses the average of successive UIKit velocities over each scene interval and smooths corrections toward the measured position. Projection is limited to 20 ms of travel. UIKit determines the resting position.

UIKit uses the normal scroll view deceleration rate. At 90 Hz on Vision Pro, the same numeric damping value in RealityKit reduced speed by about 11.12% per frame, compared with UIKit’s 2.18% average. RealityKit uses a separate angular damping value of 0.393 to target UIKit’s roughly 350 ms time to half speed. The debug trace reports this time when the glide lasts long enough to measure it.

RealityKit renders one rotating mesh. Metal prepares a texture atlas of the face designs at startup. Edits change the texture coordinates for the affected visual states. The app includes all three generated boards and runs offline.

From the repository root on a Mac with Xcode and Node 22 or later, run `Native/test.sh` to check board data, geometry, hit-surface seams, rotation, picking, saves and clue masks. Check gesture recognition, flicks and catches on a Vision Pro. Run `node Native/export.mjs` to refresh the bundled layouts after editing the web puzzle generator. Node is only needed for development checks and regeneration.
