import Foundation
import simd
#if os(visionOS)
import SwiftUI
import QuartzCore
#endif

// Only value samples cross from the main actor to the render thread.
struct Sample: Sendable {
    enum Phase { case begin, move, release, cancel }
    var phase: Phase
    var time: Double
    var origin, ray, grip: V3?
    var hand: Int
}

#if os(visionOS)
final class InputQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Sample] = []
    @MainActor private var owner: SpatialEventCollection.Event.ID?

    @MainActor func accept(_ events: SpatialEventCollection) {
        for e in events {
            let phase: Sample.Phase
            switch e.phase {
            case .active:
                guard owner == nil || owner == e.id else { continue }
                phase = owner == nil ? .begin : .move
                owner = e.id
            case .ended, .cancelled:
                guard owner == e.id else { continue }
                owner = nil
                phase = e.phase == .ended ? .release : .cancel
            @unknown default: continue
            }
            let ray = e.selectionRay
            let grip = e.inputDevicePose?.pose3D.position
            let now = CACurrentMediaTime()
            let time = abs(e.timestamp-now) < 1 ? e.timestamp : now
            let sample = Sample(phase:phase, time:time,
                                origin:ray.map { V3($0.origin.vector) },
                                ray:ray.map { V3($0.direction.vector) },
                                grip:grip.map { V3($0.vector) },
                                hand:e.chirality == .left ? -1 : e.chirality == .right ? 1 : 0)
            lock.withLock { samples.append(sample) }
        }
    }

    func drain() -> [Sample] {
        lock.withLock {
            let result=samples
            samples=[]
            return result
        }
    }
}

#endif

extension LGVector {
    init(_ v: V3) { self.init(x:v.x,y:v.y,z:v.z) }
}

struct Controls {
    let gain, coast: Float
    private var motion = LGMotion()
    private var base: simd_quatf
    private(set) var orientation: simd_quatf
    private var gripMode = false
    private var down = false
    private var selection = -1
    private var hand = 0

    init(gain: Float, coast: Float) {
        self.gain=gain
        self.coast=coast
        // Same orientation as the web game's inside view.
        let q = simd_quatf(angle:.pi,axis:[0,1,0]) * simd_quatf(angle:-0.09,axis:[1,0,0])
            * simd_quatf(angle:-1.35,axis:[0,1,0]) * simd_quatf(angle:0.08,axis:[0,0,1])
        orientation=q
        base=q
    }

    var feedback: SIMD2<Int32> {
        guard down && !motion.dragged && !motion.caught else { return [-1,0] }
        return [Int32(selection),hand < 0 ? -1 : 1]
    }

    mutating func cancel() {
        down=false
        motion=LGMotion()
        base=orientation
    }

    mutating func process(_ sample: Sample, center: V3, board: inout Board, defaults: UserDefaults = .standard) -> Bool {
        switch sample.phase {
        case .begin:
            guard let ray=sample.ray, simd_length_squared(ray)>0.01 else { return false }
            let r = simd_normalize(ray)
            let offset=(sample.origin ?? center)-center
            let along=simd_dot(offset,r)
            let t = -along + sqrt(max(0,along*along+9-simd_length_squared(offset)))
            let contact=simd_normalize(offset + r*t)
            selection=board.cell(at:orientation.inverse.act(contact))
            hand=sample.hand
            base=orientation
            down=true
            gripMode=sample.grip != nil
            // A simulator pointer may provide only a ray. Treat its angular
            // excursion as displacement at the equivalent grip distance.
            lg_begin(&motion,LGVector(contact),LGVector(sample.grip ?? r/gain),sample.time,gain,coast)
        case .move:
            guard down else { return false }
            if let position = gripMode ? sample.grip : sample.ray.map({ simd_normalize($0)/gain }) {
                lg_move(&motion,LGVector(position),sample.time)
            }
        case .release,.cancel:
            guard down else { return false }
            down=false
            if lg_release(&motion,sample.time,sample.phase == .cancel) {
                if board.complete { return true }
                board.select(selection,hand:hand,defaults:defaults)
            }
        }
        return false
    }

    mutating func update(_ time: Double) {
        let q=lg_frame(&motion,time)
        orientation=simd_normalize(simd_quatf(ix:q.x,iy:q.y,iz:q.z,r:q.w)*base)
    }
}
