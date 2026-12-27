import CoreGraphics
import Foundation
import simd

@main struct InputTests {
    static func checkFlicks() {
        let drag = ShellDrag(base: ShellDrag.initialOrientation, contact: [0, 0, -3])
        let release = V3(0.17, -0.09, 0)
        let held = drag.orientation(translation: release)
        // A slow and a fast release in the same direction. Supply offsets
        // to the adapter directly, leaving the time evolution to UIKit.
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
        assert(simd_distance(depth.orientation(travel: 200).vector,
                             side.orientation(translation: [0, 0, -0.2]).vector) < 1e-6)
        print("Verified slow, fast, stationary and depth-only release handoffs")
    }

    static func main() throws {
        checkFlicks()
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
