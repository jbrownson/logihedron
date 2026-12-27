import Foundation
import simd

@main struct Tests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Native/App/Boards.json"))
        let suite = "LogihedronTest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        for i in 0..<3 {
            var board = try Board(data:data,index:i,defaults:defaults)
            assert(!board.complete && board.cells.count == [642,1002,1442][i])
            assert(board.vertices.count == 18 * board.cells.count - 36)
            assert(board.vertices.count <= Int(UInt16.max))
            var solidAngle: Float = 0
            var edges = [V3: Set<V3>]()
            for triangle in stride(from: 0, to: board.vertices.count, by: 3) {
                let a = simd_normalize(board.vertices[triangle].surface)
                let b = board.vertices[triangle + 1].surface
                let c = board.vertices[triangle + 2].surface
                edges[b, default: []].insert(c)
                let determinant = simd_dot(a, simd_cross(b, c))
                assert(determinant < 0, "Outward or degenerate input triangle")
                solidAngle += 2 * atan2(-determinant, 1 + simd_dot(a,b) + simd_dot(b,c) + simd_dot(c,a))
            }
            for (start, ends) in edges {
                assert(ends.count == 3)
                for end in ends { assert(edges[end]!.contains(start)) }
            }
            assert(abs(solidAngle - 4 * Float.pi) < 0.002)
            let flags = board.flags()
            var first = 0
            let given = board.states
            for (j,c) in board.cells.enumerated() {
                assert(board.cell(at:c.direction) == j)
                for hand in [-1, 0, 1] {
                    let origin = Tile.origin(flags[j], sides: c.neighbors.count, pressed: hand, won: false)
                    let slot = floor(origin * Tile.scale)
                    for vertex in board.vertices[first..<(first + 3*c.neighbors.count)] {
                        let uv = origin + vertex.uvOffset
                        assert(uv.min() > 0 && uv.max() < 1)
                        assert(floor(uv * Tile.scale) == slot)
                    }
                }
                first += 3*c.neighbors.count
                assert(c.neighbors.allSatisfy { board.cells[$0].neighbors.contains(j) })
                if c.clue >= 0 {
                    assert(c.neighbors.filter { board.cells[$0].answer == 1 }.count == c.clue)
                } else if c.given != 0 {
                    board.select(j,hand:-c.given,defaults:defaults)
                    assert(board.states[j] == given[j])
                } else {
                    board.select(j,hand:c.answer,defaults:defaults)
                }
            }
            assert(board.complete)
            assert(!board.flags().contains { $0.w == -1 })
            let saved = try Board(data:data,index:i,defaults:defaults)
            assert(saved.complete && saved.states == board.states)
            print("Verified geometry, clues, picking, completion and persistence on",board.cells.count,"faces")
        }
    }
}
