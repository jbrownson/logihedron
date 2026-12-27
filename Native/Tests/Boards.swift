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
            assert(board.vertices.count == 18 * board.cells.count)
            let given = board.states
            for (j,c) in board.cells.enumerated() {
                assert(board.cell(at:c.direction) == j)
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
