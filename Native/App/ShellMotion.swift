import Foundation
import simd

// The only motion math here maps a native drag on the tangent plane to a
// rotation around the player. SwiftUI supplies both measured and predicted travel.
struct ShellDrag {
    static let radius: Float = 3
    static let initialOrientation =
        simd_quatf(angle: .pi, axis: [0,1,0]) * simd_quatf(angle: -0.09, axis: [1,0,0])
        * simd_quatf(angle: -1.35, axis: [0,1,0]) * simd_quatf(angle: 0.08, axis: [0,0,1])

    let base: simd_quatf
    let contact: V3

    func orientation(translation: V3) -> simd_quatf {
        guard simd_length_squared(contact) > 1e-8 else { return base }
        let axis = simd_cross(simd_normalize(contact), translation)
        let length = simd_length(axis)
        guard length.isFinite, length > 1e-6 else { return base }
        return simd_normalize(simd_quatf(angle: length / Self.radius, axis: axis / length) * base)
    }
}

// Both glide modes start with the same predicted scene-space motion.
struct ShellFlick {
    let drag: ShellDrag
    let release: V3
    let displacementPerPoint: V3
    let speed: CGFloat

    init?(drag: ShellDrag, release: V3, prediction: V3, projectedPoints: CGFloat,
          planarProjection: CGSize, velocity: CGSize) {
        let displacement = prediction - release
        let tangent = simd_cross(drag.contact, displacement)
        guard projectedPoints.isFinite, projectedPoints > 0,
              simd_length_squared(tangent).isFinite, simd_length_squared(tangent) > 1e-12 else { return nil }

        // SwiftUI exposes velocity in 2D and predicted travel in 3D. Use
        // their shared XY projection to get points/second along the full ray.
        // For depth-only flicks use the SDK's DragGesture.Value.velocity
        // conversion (four times the remaining projected displacement).
        let xy = hypot(planarProjection.width, planarProjection.height)
        let factor = xy > 1e-6 ? hypot(velocity.width, velocity.height) / xy : 4
        speed = projectedPoints * factor
        guard speed.isFinite, speed > 0 else { return nil }
        self.drag = drag
        self.release = release
        displacementPerPoint = displacement / Float(projectedPoints)
    }

    // Scene-space angular velocity in radians/sec at release. Differentiate
    // the drag's axis-angle rotation (SO(3) left Jacobian) so a change of
    // direction mid-drag doesn't produce a kink when physics takes over.
    var angularVelocity: V3 {
        let normal = simd_normalize(drag.contact)
        let turn = simd_cross(normal, release) / ShellDrag.radius
        let rate = simd_cross(normal, displacementPerPoint * Float(speed)) / ShellDrag.radius
        let angle = simd_length(turn)
        let a: Float = angle < 0.03 ? 0.5 : (1 - cos(angle)) / (angle * angle)
        let b: Float = angle < 0.03 ? 1.0 / 6 : (angle - sin(angle)) / (angle * angle * angle)
        let cross = simd_cross(turn, rate)
        return rate + a * cross + b * simd_cross(turn, cross)
    }

    func orientation(travel: CGFloat) -> simd_quatf {
        drag.orientation(translation: release + displacementPerPoint * Float(travel))
    }
}
