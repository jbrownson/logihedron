import Foundation

// RealityKit can request several frames between UIKit Dynamics steps.
// Match the two clocks using their elapsed times. Only the displayed offset
// gets a short look-ahead. UIKit remains the source of speed, travel and rest.
struct GlideDisplay {
    private var previousTime: TimeInterval?
    private var lead: TimeInterval = 0
    private var visible: CGFloat = 0

    mutating func offset(frameInterval: TimeInterval, sampleTime: TimeInterval,
                         travel: CGFloat, speed: CGFloat, running: Bool) -> CGFloat {
        guard running else { return travel }
        if let previousTime, sampleTime >= previousTime, frameInterval < 0.05 {
            let elapsed = sampleTime - previousTime
            lead = min(0.020, max(0, lead + frameInterval - elapsed))
        } else {
            // Never extrapolate across a pause, clock reset or long stall.
            lead = 0
        }
        previousTime = sampleTime
        // The item travels in the positive direction until caught. Prevent
        // a small step back when a late sample replaces a projected position.
        visible = max(visible, travel + max(0, speed) * lead)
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

    mutating func record(interval: TimeInterval, sample: Int, offset: CGFloat) {
        defer {
            lastSample = sample
            lastOffset = offset
        }
        // The first interval includes time before the release.
        guard let lastSample, interval > 0, interval.isFinite else { return }
        frames += 1
        if interval > longest {
            longest = interval
            gapStart = duration
            gapSamples = sample - lastSample
        }
        duration += interval
        samples += sample - lastSample
        if lastOffset == offset { repeated += 1 }
    }

    var report: String? {
        guard duration >= 0.25 else { return nil }
        var text = String(format: "RealityKit %.0f Hz  ·  UIKit %.0f Hz  ·  Longest gap %.1f ms  ·  Repeats %d/%d",
                      Double(frames) / duration, Double(samples) / duration, longest * 1000, repeated, frames)
        if longest >= 0.020 {
            text += String(format: "\nGap start %.2f s of %.2f s  ·  UIKit samples in gap %d",
                           gapStart, duration, gapSamples)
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
