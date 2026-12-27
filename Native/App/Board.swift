import Foundation
import simd

typealias V3 = SIMD3<Float>
typealias V2 = SIMD2<Float>

// Atlas columns contain the 21 clue states, then the five playable/fixed
// states. Each polygon has six rows for focus, hand feedback and completion.
enum Tile {
    static let columns = 26
    static let rows = 12
    static let scale = V2(Float(columns), Float(rows))

    static func origin(_ state: SIMD4<Int8>, sides: Int, pressed: Int, won: Bool) -> V2 {
        let col = state.x < 0 ? 23 + Int(state.y) : Int(state.x) + 7 * (Int(state.w) + 1)
        let emphasis = won ? 5 : pressed < 0 ? 3 : pressed > 0 ? 4 : Int(state.z)
        return (V2(Float(col), Float(emphasis + (sides == 5 ? 6 : 0))) + 0.5) / scale
    }
}

struct Vertex {
    let position: V3
    let surface: V3
    let uvOffset: V2
}

struct Board {
    struct Cell {
        let direction: V3
        let clue, given, answer: Int
        let neighbors: [Int]
    }

    let cells: [Cell]
    let vertices: [Vertex]
    let key: String
    private(set) var states: [Int]
    private(set) var pinned: Int?
    private(set) var complete = false

    init(data: Data, index: Int, defaults: UserDefaults = .standard) throws {
        let rows = try JSONDecoder().decode([[[Int]]].self, from: data)[index]
        let cells = rows.map { r in
            Cell(direction: simd_normalize(V3(Float(r[0]),Float(r[1]),Float(r[2]))),
                 clue: r[3], given: r[4], answer: r[5], neighbors: Array(r.dropFirst(6)))
        }
        self.cells = cells
        key = "board-1-\(cells.count)"
        var current = cells.map(\.given)
        if let saved = defaults.array(forKey: key) as? [Int], saved.count == cells.count {
            for i in cells.indices where cells[i].given == 0 && cells[i].clue == -1 {
                if (-1...1).contains(saved[i]) { current[i] = saved[i] }
            }
        }
        states = current
        // The visible shell has narrow seams. The stationary input surface
        // uses the same corners without insets so a drag can start on a seam.
        var result = [Vertex]()
        result.reserveCapacity(cells.count * 18)
        for (index, c) in cells.enumerated() {
            let n = c.neighbors
            let ring = n.indices.map { j in
                // Identical summation order gives all three adjoining faces
                // bit-identical corners for the continuous hit surface.
                let ids = [index, n[j], n[(j + 1) % n.count]].sorted()
                return simd_normalize(cells[ids[0]].direction + cells[ids[1]].direction + cells[ids[2]].direction)
            }
            let center = ring.reduce(V3.zero,+) / Float(ring.count)
            let middle = Vertex(position: center, surface: center, uvOffset: .zero)
            let corners = ring.indices.map { j -> Vertex in
                let angle = 2 * Float.pi * Float(j) / Float(n.count)
                let offset = V2(cos(angle), sin(angle)) * 0.44 / Tile.scale
                return Vertex(position: center + (ring[j] - center) * 0.953, surface: ring[j], uvOffset: offset)
            }
            for j in ring.indices {
                // Inward-facing triangles, with the player at the origin.
                result += [middle, corners[(j+1) % n.count], corners[j]]
            }
        }
        vertices = result
        checkWin()
    }

    mutating func checkWin() {
        complete = cells.indices.allSatisfy { (cells[$0].answer == 1) == (states[$0] == 1) }
    }

    func cell(at direction: V3) -> Int {
        var best: Float = -2, index = 0
        for i in cells.indices {
            let d = simd_dot(cells[i].direction,direction)
            if d > best { best = d; index = i }
        }
        return index
    }

    mutating func select(_ i: Int, hand: Int, defaults: UserDefaults = .standard) {
        guard cells[i].clue < 0 else { pinned = pinned == i ? nil : i; return }
        pinned = nil
        guard cells[i].given == 0 else { return }
        let value = hand == 0 ? (states[i] == 0 ? 1 : -1) : hand
        states[i] = states[i] == value ? 0 : value
        checkWin()
        defaults.set(states, forKey:key)
    }

    func flags() -> [SIMD4<Int8>] {
        cells.indices.map { i in
            let c = cells[i]
            var status = 0
            if c.clue >= 0 {
                var lit=0, free=0
                for j in c.neighbors where cells[j].clue < 0 {
                    if states[j] == 1 { lit += 1 }
                    if states[j] == 0 { free += 1 }
                }
                if lit > c.clue || lit+free < c.clue { status = -1 }
                else if lit == c.clue { status = 1 }
            }
            let focus = pinned == i ? 2 : (pinned.map { c.neighbors.contains($0) } == true ? 1 : 0)
            return SIMD4(Int8(c.clue),Int8(states[i]*(c.given == 0 ? 1 : 2)),Int8(focus),Int8(status))
        }
    }
}
