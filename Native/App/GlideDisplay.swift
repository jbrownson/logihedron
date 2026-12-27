import Foundation
import simd

// The Vision Pro traces show 90 callbacks/s but a long/short/short pattern
// in the UIKit position increments. Resample using the current UIKit speed.
// UIKit still controls deceleration and the final resting position.
struct GlideDisplay {
    private var previousTime: TimeInterval?
    private var lead: TimeInterval = 0
    private var previousSpeed: CGFloat = 0
    private var reference: CGFloat = 0
    private var visible: CGFloat = 0

    mutating func offset(frameInterval dt: TimeInterval, sampleTime: TimeInterval,
                         travel: CGFloat, speed: CGFloat, running: Bool) -> CGFloat {
        guard running else { return travel }
        let velocity = max(0, speed)
        defer {
            previousTime = sampleTime
            previousSpeed = velocity
        }
        guard let previousTime, sampleTime >= previousTime, dt > 0, dt < 0.05 else {
            lead = 0
            reference = travel
            visible = max(visible, travel)
            return visible
        }

        // A render may also fall between two distinct UIKit callbacks.
        lead = min(0.020, max(0, lead + dt - (sampleTime - previousTime)))
        let limit = travel + velocity * 0.020
        let current = travel + velocity * lead
        let advance = (previousSpeed + velocity) * 0.5 * dt
        // Two low-pass stages on position error suppress the 30 Hz ripple
        // without assuming a particular display rate. The 65 ms constant
        // applies only to corrections. Both positions advance immediately.
        let weight = dt / (0.065 + dt)
        reference += advance
        reference = min(limit, reference + weight * (current - reference))
        let predicted = visible + advance
        let estimate = predicted + weight * (reference - predicted)
        visible = max(visible, min(limit, estimate))
        return visible
    }
}

struct GlideStats {
    private(set) var frames = 0
    private(set) var duration: TimeInterval = 0
    private(set) var longest: TimeInterval = 0
    private(set) var samples = 0
    private(set) var repeated = 0
    private var gapStart: TimeInterval = 0
    private var gapSamples = 0
    private var lastSample: Int?
    private var lastOffset: CGFloat?
    private var lastRotation: simd_quatf?
    private var restingTail = 0

    mutating func recordPhysics(interval: TimeInterval, rotation: simd_quatf, speed: Float) {
        defer { lastRotation = rotation }
        guard let lastRotation, interval > 0, interval.isFinite else { return }
        let same = lastRotation.vector == rotation.vector || lastRotation.vector == -rotation.vector
        // Only exclude consecutive zero-speed repeats at the very end.
        // A subsequent moving frame makes any earlier repeat count again.
        restingTail = same && speed == 0 ? restingTail + 1 : 0
        count(interval: interval, updates: 0, same: same)
    }

    mutating func record(interval: TimeInterval, sample: Int, offset: CGFloat) {
        defer {
            lastSample = sample
            lastOffset = offset
        }
        // The first interval includes time before the release.
        guard let lastSample, interval > 0, interval.isFinite else { return }
        count(interval: interval, updates: sample - lastSample, same: lastOffset == offset)
    }

    private mutating func count(interval: TimeInterval, updates: Int, same: Bool) {
        frames += 1
        if interval > longest {
            longest = interval
            gapStart = duration
            gapSamples = updates
        }
        duration += interval
        samples += updates
        if same { repeated += 1 }
    }

    var report: String? {
        guard duration >= 0.25 else { return nil }
        var text = lastRotation == nil
            ? String(format: "RealityKit %.0f Hz  ·  UIKit %.0f Hz", Double(frames) / duration, Double(samples) / duration)
            : String(format: "RealityKit physics  ·  Scene %.0f Hz", Double(frames) / duration)
        text += String(format: "  ·  Longest gap %.1f ms  ·  Repeats %d/%d", longest * 1000, repeated - restingTail, frames - restingTail)
        if longest >= 0.020 {
            text += String(format: "\nGap start %.2f s of %.2f s", gapStart, duration)
            if lastRotation == nil { text += String(format: "  ·  UIKit samples in gap %d", gapSamples) }
        }
        return text
    }
}

#if os(visionOS)
import RealityKit

// Attach only while a flick is active. The rendering condition requests
// scene updates for each render, even when UIKit has no new sample.
struct GlideComponent: Component {
    weak var controller: PuzzleController?
}

struct GlideSystem: System {
    private static let query = EntityQuery(where: .has(GlideComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for shell in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            shell.components[GlideComponent.self]?.controller?.displayGlide(interval: context.deltaTime)
        }
    }
}
#endif
