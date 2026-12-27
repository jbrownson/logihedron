import RealityKit
import UIKit
import QuartzCore

enum GlideMode: String, CaseIterable {
    case realityKit = "RealityKit"
    case uiKit = "UIKit"
    case off = "Off"
}

// No view or timer is needed. UIKit owns the integration and rest decision.
@MainActor private final class ScrollItem: NSObject, UIDynamicItem {
    let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
    var transform = CGAffineTransform.identity
    private weak var animator: UIDynamicAnimator?
    private(set) var sample = 0
    private(set) var sampleTime: TimeInterval
    var center = CGPoint.zero {
        didSet {
            // Timestamp the position when UIKit delivers it, not when a
            // RealityKit frame happens to read it.
            if center.x != oldValue.x, let animator {
                sample += 1
                sampleTime = animator.elapsedTime
            }
        }
    }
    var display = GlideDisplay()
    let flick: ShellFlick

    init(flick: ShellFlick, animator: UIDynamicAnimator) {
        self.animator = animator
        sampleTime = animator.elapsedTime
        self.flick = flick
    }
}

// The controller hands off one flick, observes frames and can catch the shell.
// Only the UIKit comparison has a second clock or writes a pose each frame.
@MainActor final class ShellGlide {
    private enum Driver {
        case physics
        case scroll(UIDynamicAnimator, ScrollItem, UIDynamicItemBehavior)
    }

    private static let sphere = ShapeResource.generateSphere(radius: 1)
    private let driver: Driver
    private let shell: ModelEntity
    private var quietFrames = 0
    private var hasSpun = false
    private(set) var stats = GlideStats()
    #if DEBUG
    private(set) var trace = GlideTrace(release: CACurrentMediaTime())
    #endif

    init?(flick: ShellFlick, shell: ModelEntity, mode: GlideMode) {
        self.shell = shell
        switch mode {
        case .off:
            return nil
        case .realityKit:
            let impulse = flick.angularVelocity
            guard simd_length_squared(impulse).isFinite, simd_length_squared(impulse) > 0 else { return nil }
            driver = .physics
            // A collision shape is required for simulation. Exclude it from
            // all collisions and leave input on the stationary sibling.
            shell.collision = CollisionComponent(shapes: [Self.sphere],
                                                 filter: .init(group: [], mask: []))
            var body = PhysicsBodyComponent(massProperties: .init(mass: 1, inertia: .one), mode: .dynamic)
            body.isAffectedByGravity = false
            body.isTranslationLocked = (true, true, true)
            // Vision Pro at 90 Hz: damping 2.002 lost 11.12% of spin per
            // frame. UIKit averaged 2.18%. Scale once at release to match.
            body.angularDamping = 0.393
            shell.physicsBody = body
            shell.physicsMotion = PhysicsMotionComponent()
            // Isotropic unit inertia makes the impulse numerically equal
            // to the desired initial angular velocity in scene coordinates.
            shell.applyAngularImpulse(impulse, relativeTo: nil)
        case .uiKit:
            let animator = UIDynamicAnimator()
            let item = ScrollItem(flick: flick, animator: animator)
            let behavior = UIDynamicItemBehavior(items: [item])
            behavior.allowsRotation = false
            behavior.resistance = -1000 * log(UIScrollView.DecelerationRate.normal.rawValue)
            behavior.addLinearVelocity(CGPoint(x: flick.speed, y: 0), for: item)
            driver = .scroll(animator, item, behavior)
            animator.addBehavior(behavior)
        }
    }

    func frame(interval: TimeInterval) -> Bool {
        switch driver {
        case .physics:
            let rotation = shell.orientation
            let speed = simd_length(shell.physicsMotion?.angularVelocity ?? .zero)
            stats.recordPhysics(interval: interval, rotation: rotation, speed: speed)
            #if DEBUG
            trace.recordPhysics(now: CACurrentMediaTime(), interval: interval, rotation: rotation, speed: speed)
            #endif
            // Allow for startup and individual repeated frames. Let the
            // engine bring the body to rest before detaching it.
            if speed > 0 {
                hasSpun = true
                quietFrames = 0
            } else {
                quietFrames += 1
            }
            #if DEBUG
            if quietFrames == 4 && !hasSpun {
                print("Logihedron glide – RealityKit reported no spin after the release impulse")
            }
            #endif
            return quietFrames < 4
        case let .scroll(animator, item, behavior):
            let running = animator.isRunning
            let speed = behavior.linearVelocity(for: item).x
            let offset = item.display.offset(frameInterval: interval, sampleTime: item.sampleTime,
                                             travel: item.center.x, speed: speed, running: running)
            let rotation = item.flick.orientation(travel: offset)
            shell.orientation = rotation
            #if DEBUG
            trace.record(now: CACurrentMediaTime(), interval: interval, sample: item.sample,
                         sampleTime: item.sampleTime, raw: item.center.x, visible: offset,
                         rotation: rotation, speed: speed)
            #endif
            stats.record(interval: interval, sample: item.sample, offset: offset)
            return running
        }
    }

    func stop() -> Bool {
        switch driver {
        case .physics:
            shell.physicsBody = nil
            shell.physicsMotion = nil
            shell.collision = nil
            // A pinch before the first physics tick also catches the flick.
            return quietFrames == 0 || (!hasSpun && quietFrames < 4)
        case let .scroll(animator, _, _):
            let moving = animator.isRunning
            animator.removeAllBehaviors()
            return moving
        }
    }
}
