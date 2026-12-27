#if DEBUG
import Foundation
import simd

// A bounded in-memory trace of a coast. No formatting,
// sorting, or logging on the render path. No head or hand poses are logged.
struct GlideTrace: Sendable {
    struct Frame: Sendable {
        let wall: Double
        let scene: Double
        let sample: Int
        let clock: Double
        let travel: Double
        let visible: Double
        let speed: Double
        let rotation: simd_quatf
    }

    // Over five seconds at 120 Hz, with no growing buffer during motion.
    private static let limit = 640
    private var frames: [Frame] = []
    private let release: Double
    private var physics = false

    init(release: Double) {
        self.release = release
        frames.reserveCapacity(Self.limit)
    }

    mutating func recordPhysics(now: Double, interval: Double, rotation: simd_quatf, speed: Float) {
        physics = true
        record(now: now, interval: interval, sample: 0, sampleTime: 0, raw: 0, visible: 0,
               rotation: rotation, speed: CGFloat(speed))
    }

    mutating func record(now: Double, interval: Double, sample: Int, sampleTime: Double,
                         raw: CGFloat, visible: CGFloat, rotation: simd_quatf, speed: CGFloat = 0) {
        guard frames.count < Self.limit else { return }
        frames.append(Frame(wall: now - release, scene: interval, sample: sample,
                            clock: sampleTime, travel: raw, visible: visible, speed: speed, rotation: rotation))
    }

    struct Step {
        let dt, wall, clock, time: Double
        let updates: Int
        let input, output, degrees, speed: Double

        init(_ a: Frame, _ b: Frame) {
            time = b.wall
            dt = b.scene
            wall = b.wall - a.wall
            clock = b.clock - a.clock
            updates = b.sample - a.sample
            speed = b.speed
            input = b.travel - a.travel
            output = b.visible - a.visible
            // atan2 keeps small turns measurable even when the dot product
            // of two nearby unit quaternions rounds to one.
            let delta = b.rotation * a.rotation.inverse
            degrees = 360 / .pi * atan2(Double(simd_length(delta.imag)), abs(Double(delta.real)))
        }
    }

    var steps: [Step] {
        var active = frames[...]
        if physics {
            // Keep isolated zeros during motion. Only trim the stationary
            // samples at startup and while the controller confirms rest.
            while active.first?.speed == 0 { active = active.dropFirst() }
            while active.last?.speed == 0 { active = active.dropLast() }
        }
        return zip(active, active.dropFirst()).map { Step($0, $1) }.filter { $0.dt > 0 && $0.dt.isFinite }
    }

    // Compare adjacent speeds, not distances. A steady 90 Hz glide with
    // normal deceleration changes speed by a few percent each step.
    static func changes(_ steps: [Step], _ distance: KeyPath<Step, Double>) -> [Double] {
        let rates = steps.map { $0[keyPath: distance] / $0.dt }
        return zip(rates, rates.dropFirst()).map { a, b in
            let peak = max(abs(a), abs(b))
            return peak > 1e-6 ? 100 * abs(b - a) / peak : 0
        }
    }

    // Measure elapsed scene time to half speed after the glide ends. Skip
    // startup zeros and a sudden stop before the crossing (sleep or catch).
    var halfSpeedTime: Double? {
        let moving = frames.drop(while: { $0.speed <= 0 })
        guard let first = moving.first else { return nil }
        let half = first.speed / 2
        var elapsed = 0.0
        var previous = first.speed
        for frame in moving.dropFirst() {
            guard frame.speed > 0, frame.scene > 0 else { return nil }
            if frame.speed <= half {
                return elapsed + frame.scene * (previous - half) / (previous - frame.speed)
            }
            elapsed += frame.scene
            previous = frame.speed
        }
        return nil
    }

    func summary() -> String? {
        let rows = steps
        guard rows.count >= 5, let first = frames.first else { return nil }
        let shown = Self.changes(rows, \.degrees)
        func p95(_ values: [Double]) -> Double {
            values.sorted()[Int(ceil(0.95 * Double(values.count))) - 1]
        }
        let worst = shown.indices.max { shown[$0] < shown[$1] }! + 1
        let engine = physics ? "RealityKit physics" : "UIKit"
        var lines = [String(format: "Logihedron glide trace | \(engine) | first %.0f ms | %d intervals | release to first %.1f ms",
                            frames.last!.wall * 1000, rows.count, first.wall * 1000)]
        if let halfSpeedTime {
            lines.append(String(format: "Time to half speed | %.1f ms", halfSpeedTime * 1000))
        }
        var speeds = "Speed change p95 / max"
        let scene = rows.max { $0.dt < $1.dt }!
        let callback = rows.max { $0.wall < $1.wall }!
        var timing = String(format: "Max scene %.1f ms at %.3f s | max callback %.1f ms at %.3f s",
                            scene.dt * 1000, scene.time, callback.wall * 1000, callback.time)
        if !physics {
            let raw = Self.changes(rows, \.input)
            speeds += String(format: " | UIKit %.1f%% / %.1f%%", p95(raw), raw.max()!)
            timing += String(format: " | no sample %d | multiple %d",
                             rows.filter { $0.updates == 0 }.count, rows.filter { $0.updates > 1 }.count)
        }
        speeds += String(format: " | shell %.1f%% / %.1f%%", p95(shown), shown[worst - 1])
        if physics {
            // Compare actual angular travel to the body's reported speed.
            // Use absolute degrees so a tiny near-rest change can't hide a
            // larger hitch. This comparison never feeds back into motion.
            func discrepancy(_ step: Step) -> Double {
                abs(step.degrees - step.speed * step.dt * 180 / .pi)
            }
            let peak = rows.max { discrepancy($0) < discrepancy($1) }!
            lines.append(String(format: "Max pose vs spin difference %.4f deg at %.3f s | step %.4f deg | body %.4f rad/s",
                                discrepancy(peak), peak.time, peak.degrees, peak.speed))
        }
        let columns = physics ? "degrees, body rad/s" : "UIKit ms, samples, raw pt, shown pt, degrees, UIKit pt/s"
        let when = String(format: "%.3f s", rows[worst].time)
        lines += [speeds, timing, "Around largest change at " + when + " | step, scene ms, wall ms, " + columns]
        for i in max(0, worst - 4)...min(rows.count - 1, worst + 3) {
            let s = rows[i]
            if physics {
                lines.append(String(format: "%d %.2f %.2f %.4f %.4f",
                                    i + 1, s.dt * 1000, s.wall * 1000, s.degrees, s.speed))
            } else {
                lines.append(String(format: "%d %.2f %.2f %.2f %d %.3f %.3f %.4f %.1f",
                                    i + 1, s.dt * 1000, s.wall * 1000, s.clock * 1000,
                                    s.updates, s.input, s.output, s.degrees, s.speed))
            }
        }
        return lines.joined(separator: "\n")
    }
}
#endif
