import CoreGraphics
import Foundation
import simd

@main struct InputTests {
    static func checkFlicks() {
        let drag = ShellDrag(base: ShellDrag.initialOrientation, contact: [0, 0, -3])
        let release = V3(0.17, -0.09, 0)
        let held = drag.orientation(translation: release)
        // A slow and a fast release in the same direction. Supply offsets
        // to the adapter directly, leaving the time evolution to the OS.
        for points: CGFloat in [20, 350] {
            let step = V3(0.0006, 0.0008, 0)
            let flick = ShellFlick(drag: drag, release: release, prediction: release + step * Float(points),
                                   projectedPoints: points,
                                   planarProjection: CGSize(width: 0.6 * points, height: 0.8 * points),
                                   velocity: CGSize(width: 2.4 * points, height: 3.2 * points))!
            assert(abs(flick.speed - 4 * points) < 0.001)
            assert(simd_distance(flick.orientation(travel: 0).vector, held.vector) < 1e-6)
            for offset in [points / 3, points, points * 2] {
                let expected = drag.orientation(translation: release + step * Float(offset))
                assert(simd_distance(flick.orientation(travel: offset).vector, expected.vector) < 1e-5)
            }
        }
        assert(ShellFlick(drag: drag, release: release, prediction: release,
                          projectedPoints: 0, planarProjection: .zero, velocity: .zero) == nil)
        assert(ShellFlick(drag: drag, release: release, prediction: release + V3(0,0,1),
                          projectedPoints: 100, planarProjection: .zero, velocity: .zero) == nil)
        let side = ShellDrag(base: drag.base, contact: [3, 0, 0])
        let depth = ShellFlick(drag: side, release: .zero, prediction: [0, 0, -0.1],
                               projectedPoints: 100, planarProjection: .zero, velocity: .zero)!
        assert(depth.speed == 400)
        assert(simd_distance(depth.angularVelocity, [0, 0.4 / 3, 0]) < 1e-6)
        // Check the instantaneous spin against the held pose on either
        // side of release, including curved drags and nonidentity bases.
        for start in [drag, side, ShellDrag(base: drag.base, contact: [1, 2, -2])] {
            for delta: V3 in [.zero, [0.001, 0, 0], release, [1, -2, 0.5], [-3, 0.4, 0.1]] {
                let spin = ShellFlick(drag: start, release: delta, prediction: delta + V3(0.2, 0.3, -0.1),
                                      projectedPoints: 300, planarProjection: CGSize(width: 200, height: 100),
                                      velocity: CGSize(width: 800, height: 400))!
                let dt: CGFloat = 0.001
                let before = spin.orientation(travel: -dt * spin.speed)
                let after = spin.orientation(travel: dt * spin.speed)
                let observed = (after * before.inverse).imag / Float(dt)
                assert(simd_distance(spin.angularVelocity, observed) < 0.0003)
            }
        }
        assert(simd_distance(depth.orientation(travel: 200).vector,
                             side.orientation(translation: [0, 0, -0.2]).vector) < 1e-6)
        print("Verified slow, fast, stationary and depth-only release handoffs")
    }

    static func checkPacing() {
        // A synthetic slowing trajectory, sampled by a 60 Hz source.
        // Compare displaying positions verbatim with rendering between samples.
        for hz in [60, 90, 96, 120] {
            var display = GlideDisplay()
            var stats = GlideStats()
            var previous = 0.0
            var previousSample = -1
            var rawRepeats = 0
            let frame = 1.0 / Double(hz)
            for i in 0...hz {
                let sample = i * 60 / hz
                if sample == previousSample { rawRepeats += 1 }
                previousSample = sample
                let t = Double(sample) / 60
                let position = 500 * (1 - exp(-2 * t))
                let speed = 1000 * exp(-2 * t)
                let offset = display.offset(frameInterval: frame, sampleTime: t, travel: position,
                                            speed: speed, running: true)
                stats.record(interval: frame, sample: sample, offset: offset)
                if i > 0 {
                    let expected = 500 * (exp(-2 * frame * Double(i-1)) - exp(-2 * frame * Double(i)))
                    assert(abs((offset - previous) / expected - 1) < 0.04)
                }
                previous = offset
            }
            assert(stats.frames == hz && stats.samples == 60 && stats.repeated == 0)
            assert(stats.report != nil && abs(stats.longest - frame) < 1e-6)
            print("Synthetic 60 Hz coast at", hz, "Hz – repeats before", rawRepeats, "after", stats.repeated)
        }

        var display = GlideDisplay()
        var stats = GlideStats()
        var last = 0.0
        for dt in [0.01, 0.01, 0.01, 0.01, 0.1] {
            last = display.offset(frameInterval: dt, sampleTime: 0, travel: 10, speed: 100, running: true)
            stats.record(interval: dt, sample: 1, offset: last)
        }
        assert(last == 12 && stats.repeated == 2 && stats.longest == 0.1)
        let rest = display.offset(frameInterval: 0.01, sampleTime: 0.2, travel: 13, speed: 0, running: false)
        assert(rest == 13)

        // A long scene interval can occur even with no repeated offsets.
        var gap = GlideStats()
        for i in 0...162 {
            let interval = i == 91 ? 11.0 / 90 : 1.0 / 90
            gap.record(interval: interval, sample: i < 91 ? i : i - 1, offset: CGFloat(i))
        }
        let report = gap.report!
        assert(report.contains("RealityKit 85 Hz") && report.contains("UIKit 84 Hz"))
        assert(report.contains("122.2 ms") && report.contains("0/162"))
        assert(report.contains("1.00 s of 1.91 s") && report.contains("UIKit samples in gap 0"))
        print(report)
    }

    static func checkUnevenCoasting() {
        // Three excerpts from the 90 Hz device traces. These recorded distance
        // but not speed. Approximate speed from the short steps, assuming a
        // long step covers two 1/120 s substeps. Production reads UIKit speed.
        let recordings = [
            [30.540, 14.896, 14.650, 28.584, 13.941, 13.712, 26.753, 13.048],
            [52.930, 25.815, 25.392, 49.540, 24.162, 23.766, 46.367, 22.615],
            [68.508, 33.413, 32.864, 64.121, 31.273, 30.760, 60.014, 29.271]
        ]
        func peakChange(_ steps: [Double]) -> Double {
            zip(steps, steps.dropFirst()).map { abs($0 - $1) / max($0, $1) }.max()!
        }
        for steps in recordings {
            var display = GlideDisplay()
            let dt = 1.0 / 90
            let ratio = steps[2] / steps[1]
            var speed = steps[1] * 120 / pow(ratio, 3)
            var position = 0.0
            var last = display.offset(frameInterval: dt, sampleTime: 0, travel: 0, speed: speed, running: true)
            var shown = [Double]()
            for (i, step) in steps.enumerated() {
                position += step
                speed *= i % 3 == 0 ? ratio * ratio : ratio
                let offset = display.offset(frameInterval: dt, sampleTime: Double(i + 1) * dt,
                                            travel: position, speed: speed, running: true)
                shown.append(offset - last)
                last = offset
            }
            assert(peakChange(steps) > 0.50 && peakChange(shown) < 0.04)
            print(String(format: "Trace replay with estimated velocities, peak change %.1f%% -> %.1f%%",
                         100 * peakChange(steps), 100 * peakChange(shown)))
        }

        // Sweep the relative phase between 120 simulation steps/s and the
        // display. Callbacks have the correct frame times, even on long steps.
        for hz in [60, 90, 96, 100, 120] {
            for phase in [0.0, 0.34, 0.67] {
                var display = GlideDisplay()
                let dt = 1.0 / Double(hz)
                var previous = 0.0
                var steps = [Double]()
                for i in 0...hz {
                    let t = Double(i) * dt
                    let tick = floor(t * 120 + phase + 1e-9)
                    let speed = 1000 * exp(-2 * tick / 120)
                    let travel = (1000 - speed) / 2
                    let offset = display.offset(frameInterval: dt, sampleTime: t,
                                                travel: travel, speed: speed, running: true)
                    if i > 0 { steps.append(offset - previous) }
                    assert(abs(offset - travel) < speed * 0.02)
                    previous = offset
                }
                assert(peakChange(steps) < 0.05)
            }
        }
    }

    static func checkTrace() {
        let dt = 1.0 / 90.0
        func makeTrace(jitter: Bool, corrected: Bool = false) -> GlideTrace {
            var trace = GlideTrace(release: 0)
            for i in 0...180 {
                let t = Double(i) * dt
                let raw = Double(i) + (jitter && i.isMultiple(of: 2) ? 0.4 : 0)
                let shown = corrected ? Double(i) : raw
                let angle = Float(shown * 0.001)
                let q = simd_quatf(angle: angle, axis: [0, 1, 0]) * ShellDrag.initialOrientation
                trace.record(now: t, interval: dt, sample: i, sampleTime: t,
                             raw: raw, visible: shown, rotation: q)
            }
            return trace
        }

        var direct = GlideTrace(release: 0)
        var stats = GlideStats()
        for i in 0...90 {
            let t = Double(i) * dt
            let q = simd_quatf(angle: Float(t), axis: [0, 1, 0])
            direct.recordPhysics(now: t, interval: dt, rotation: q, speed: 1)
            stats.recordPhysics(interval: dt, rotation: q, speed: 1)
        }
        assert(stats.frames == 90 && stats.repeated == 0)
        let end = simd_quatf(angle: 1, axis: [0, 1, 0])
        stats.recordPhysics(interval: 0.025, rotation: simd_quatf(vector: -end.vector), speed: 1)
        assert(stats.repeated == 1 && stats.report!.contains("RealityKit physics"))
        assert(!stats.report!.contains("UIKit") && !direct.summary()!.contains("UIKit"))
        assert(direct.summary()!.contains("body rad/s"))
        assert(GlideTrace.changes(direct.steps, \.degrees).max()! < 0.01)
        assert(direct.halfSpeedTime == nil)
        // Replay measured 90 Hz spin decay and the UIKit target. Startup
        // and rest samples must not affect the measured half-speed time.
        for (retained, expected) in [(0.8888, 0.0653), (0.97818, 0.3491)] {
            var coast = GlideTrace(release: 0)
            for i in 0...60 {
                let speed: Float = i == 0 || i == 60 ? 0 : Float(pow(retained, Double(i - 1)))
                coast.recordPhysics(now: Double(i) * dt, interval: dt, rotation: end, speed: speed)
            }
            assert(abs(coast.halfSpeedTime! - expected) < 0.001)
        }
        // A single held frame 1.5 s into a coast, followed by a catch-up.
        // Four stationary frames at the end should not mask it.
        var late = GlideTrace(release: 0)
        var lateStats = GlideStats()
        for i in 0...229 {
            let step = i == 135 ? 134 : min(i, 225)
            let q = simd_quatf(angle: Float(Double(step) * dt), axis: [0, 1, 0])
            let speed: Float = i == 135 || i > 225 ? 0 : 1
            let now = Double(i) * dt + (i == 135 ? 0.008 : 0)
            late.recordPhysics(now: now, interval: dt, rotation: q, speed: speed)
            lateStats.recordPhysics(interval: dt, rotation: q, speed: speed)
        }
        assert(late.steps.count == 225 && late.steps[134].degrees < 0.0001)
        assert(late.summary()!.contains("max callback 19.1 ms at 1.508 s"))
        assert(lateStats.report!.contains("Repeats 1/225"))
        let smooth = makeTrace(jitter: false)
        let uneven = makeTrace(jitter: true)
        let corrected = makeTrace(jitter: true, corrected: true)
        assert(smooth.steps.count == 180 && smooth.summary() != nil)
        assert(GlideTrace.changes(smooth.steps, \.degrees).max()! < 0.2)
        assert(uneven.steps.allSatisfy { $0.updates == 1 && $0.output > 0 })
        assert(GlideTrace.changes(uneven.steps, \.degrees).min()! > 55)
        assert(GlideTrace.changes(corrected.steps, \.input).min()! > 55)
        assert(GlideTrace.changes(corrected.steps, \.degrees).max()! < 0.2)
        print("Detected alternating step sizes at 90 Hz with zero repeated positions")
    }

    static func main() throws {
        checkTrace()
        checkUnevenCoasting()
        checkFlicks()
        checkPacing()
        let suite = "LogihedronInput-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = try Data(contentsOf: URL(fileURLWithPath: "Native/App/Boards.json"))
        var board = try Board(data: data, index: 0, defaults: defaults)
        let base = ShellDrag.initialOrientation
        for (i, cell) in board.cells.enumerated() {
            let ray = base.act(cell.direction)
            let drag = ShellDrag(base: base, contact: ray * ShellDrag.radius)
            let axis: V3 = abs(ray.y) > 0.98 ? [1,0,0] : [0,1,0]
            let tangent = simd_normalize(simd_cross(ray, axis))
            let stationary = drag.orientation(translation: ray * 0.8)
            assert(simd_distance(stationary.act(cell.direction), ray) < 0.00001)
            for distance: Float in [-1.5, -0.2, 0, 0.2, 1.5] {
                let rotation = drag.orientation(translation: tangent * distance)
                let angle = distance / ShellDrag.radius
                let expected = cos(angle) * ray + sin(angle) * tangent
                assert(simd_distance(rotation.act(cell.direction), expected) < 0.00001)
                assert(board.cell(at: rotation.inverse.act(expected)) == i)
                let reverse = ShellDrag(base: rotation, contact: expected * ShellDrag.radius)
                let turnedTangent = cos(angle) * tangent - sin(angle) * ray
                let restored = reverse.orientation(translation: -distance * turnedTangent)
                assert(abs(simd_dot(restored.vector, base.vector)) > 0.99999)
            }
        }
        let i = board.cells.firstIndex { $0.given == 0 && $0.clue < 0 }!
        for (hand, expected) in [(1,1), (-1,-1), (-1,0), (0,1), (0,-1), (0,0)] {
            board.select(i, hand: hand, defaults: defaults)
            assert(board.states[i] == expected)
        }
        print("Verified drag direction, surface travel, reversal, rotated picking and handed edits")
    }
}
