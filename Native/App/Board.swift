import Foundation
import simd

typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

struct Vertex {
    var point: V4 // xyz in shell space, w = distance to the edge (0 at center, 1 at rim)
    var center: V4 // xyz face center, w = face radius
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
    private(set) var revision = 0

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
        // Each face occupies six triangle slots. Degenerate padding for the
        // twelve pentagons lets the vertex shader derive cell ID from vertex ID.
        var result = [Vertex]()
        result.reserveCapacity(cells.count * 18)
        for c in cells {
            let n = c.neighbors
            let ring = n.indices.map { j in
                simd_normalize(c.direction + cells[n[j]].direction + cells[n[(j+1)%n.count]].direction)
            }
            let center = ring.reduce(V3.zero,+) / Float(ring.count)
            let size = ring.reduce(Float(0)) { $0 + simd_distance(center,$1) } / Float(ring.count)
            let base = V4(center,size)
            let middle = Vertex(point: V4(center,0), center: base)
            for j in 0..<6 {
                result.append(middle)
                if j == ring.count {
                    result += [middle,middle]
                } else {
                    for p in [ring[j],ring[(j+1)%ring.count]] {
                        let inset = center + (p-center) * 0.953
                        result.append(Vertex(point: V4(inset,1), center: base))
                    }
                }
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
        revision += 1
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
