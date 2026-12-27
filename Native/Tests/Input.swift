import Foundation
import simd

@main struct InputTests {
    static func main() throws {
        let suite="LogihedronInput-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        var board=try Board(data:Data(contentsOf:URL(fileURLWithPath:"Native/App/Boards.json")),index:0,defaults:defaults)
        var controls=Controls(gain:4,coast:0.24)
        let i=board.cells.firstIndex { $0.given == 0 && $0.clue < 0 }!
        let ray=controls.orientation.act(board.cells[i].direction)
        let tangent=simd_normalize(simd_cross(ray,V3(0,1,0)))
        let head=V3(0.15,1.62,-0.3)
        let origin=head+V3(0.02,0.005,0.01)
        let grip=origin+V3(0.2,-0.3,-0.45)
        func send(_ phase:Sample.Phase, _ t:Double, _ p:V3?, _ hand:Int=1, aim:V3?=nil){
            let sample=Sample(phase:phase,time:t,origin:origin,ray:aim ?? ray,grip:p,hand:hand)
            _=controls.process(sample,center:head,board:&board,defaults:defaults)
            controls.update(t)
        }
        send(.begin,0,grip)
        assert(controls.feedback.x==i)
        send(.move,0.15,grip+ray*0.1,aim:tangent)
        send(.release,1,nil)
        assert(board.states[i]==1)
        send(.begin,2,grip,-1)
        send(.release,2.1,nil)
        assert(board.states[i] == -1)
        let initial=controls.orientation
        send(.begin,3,grip)
        for k in 1...10 {
            send(.move,3+Double(k)*0.01,grip+tangent*(0.01*Float(k)),aim:-ray)
        }
        send(.release,3.11,nil)
        assert(board.states[i] == -1)
        let moved=controls.orientation.act(board.cells[i].direction)
        assert(simd_dot(moved,tangent)>0.2)
        controls.update(3.16)
        let drift=controls.orientation
        assert(simd_distance(drift.act(ray),initial.act(ray))>0.1 || simd_length(drift.vector-initial.vector)>0.1)
        let before=board.states
        send(.begin,3.17,grip)
        send(.release,3.18,nil)
        controls.update(3.22)
        assert(before==board.states && simd_length(controls.orientation.vector-drift.vector)<0.00001)
        send(.begin,4,nil)
        send(.cancel,4.02,nil)
        assert(before==board.states)
        print("Passed off-center picking, two hands, gaze independence, drag, catch and cancellation")
    }
}
