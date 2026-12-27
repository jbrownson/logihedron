import Foundation
import simd

@main struct InputTests {
    static func main() throws {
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
