#if DEBUG
import Foundation
import simd

// A short in-memory trace of the fast part of a coast. No formatting,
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

    private var frames: [Frame] = []
    private let release: Double
    private var physics = false

    init(release: Double) {
        self.release = release
        frames.reserveCapacity(150)
    }

    mutating func recordPhysics(now: Double, interval: Double, rotation: simd_quatf, speed: Float) {
        physics = true
        record(now: now, interval: interval, sample: 0, sampleTime: 0, raw: 0, visible: 0,
               rotation: rotation, speed: CGFloat(speed))
    }

    mutating func record(now: Double, interval: Double, sample: Int, sampleTime: Double,
                         raw: CGFloat, visible: CGFloat, rotation: simd_quatf, speed: CGFloat = 0) {
        guard now - release <= 1, frames.count < 150 else { return }
        frames.append(Frame(wall: now - release, scene: interval, sample: sample,
                            clock: sampleTime, travel: raw, visible: visible, speed: speed, rotation: rotation))
    }

    struct Step {
        let dt, wall, clock: Double
        let updates: Int
        let input, output, degrees, speed: Double

        init(_ a: Frame, _ b: Frame) {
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
        zip(frames, frames.dropFirst()).map { Step($0, $1) }.filter { $0.dt > 0 && $0.dt.isFinite }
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
        var timing = String(format: "Max scene %.1f ms | max callback %.1f ms",
                            rows.map(\.dt).max()! * 1000, rows.map(\.wall).max()! * 1000)
        if !physics {
            let raw = Self.changes(rows, \.input)
            speeds += String(format: " | UIKit %.1f%% / %.1f%%", p95(raw), raw.max()!)
            timing += String(format: " | no sample %d | multiple %d",
                             rows.filter { $0.updates == 0 }.count, rows.filter { $0.updates > 1 }.count)
        }
        speeds += String(format: " | shell %.1f%% / %.1f%%", p95(shown), shown[worst - 1])
        let columns = physics ? "degrees, body rad/s" : "UIKit ms, samples, raw pt, shown pt, degrees, UIKit pt/s"
        lines += [speeds, timing, "Around largest change | step, scene ms, wall ms, " + columns]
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
