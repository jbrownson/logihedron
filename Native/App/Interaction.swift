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

// UIKit moves a point along the flick direction. Extend the same drag
// through that distance so even an off-axis release starts at the held pose.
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

    func orientation(travel: CGFloat) -> simd_quatf {
        drag.orientation(translation: release + displacementPerPoint * Float(travel))
    }
}

#if os(visionOS)
import SwiftUI
import RealityKit
import UIKit
import QuartzCore
import os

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
    var stats = GlideStats()
    #if DEBUG
    var trace = GlideTrace(release: CACurrentMediaTime())
    #endif
    let flick: ShellFlick

    init(flick: ShellFlick, animator: UIDynamicAnimator) {
        self.animator = animator
        sampleTime = animator.elapsedTime
        self.flick = flick
    }
}

@MainActor final class PuzzleController: ObservableObject {
    private(set) var renderer: Renderer?
    private var drag: ShellDrag?
    private let animator = UIDynamicAnimator()
    private let signposter = OSSignposter(subsystem: "com.jbrownson.Logihedron", category: "Motion")
    private var glideInterval: OSSignpostIntervalState?
    private var glide: (item: ScrollItem, behavior: UIDynamicItemBehavior)?
    private(set) var lastReport: String?
    private var owner: SpatialEventCollection.Event.ID?
    private var hand = 0
    private var caught = false

    func install(_ renderer: Renderer) {
        self.renderer = renderer
    }

    // SpatialTapGesture doesn't carry chirality. Read only press metadata
    // here, leaving tap/drag recognition and motion entirely to SwiftUI.
    func press(_ value: EntityTargetValue<SpatialEventCollection>) {
        guard let renderer else { return }
        for event in value.gestureValue {
            switch event.phase {
            case .active:
                guard owner == nil else { continue }
                owner = event.id
                hand = event.chirality == .left ? -1 : event.chirality == .right ? 1 : 0
                caught = stopGlide()
                if !caught && drag == nil {
                    let point = value.convert(event.location3D, from: .local, to: .scene)
                    renderer.highlight(point, hand: hand)
                }
            case .ended, .cancelled:
                guard owner == event.id else { continue }
                owner = nil
                renderer.clearHighlight()
                if event.phase == .cancelled { cancelDrag() }
            @unknown default: continue
            }
        }
    }

    private func startGlide(_ flick: ShellFlick, on shell: ModelEntity) {
        let point = ScrollItem(flick: flick, animator: animator)
        let behavior = UIDynamicItemBehavior(items: [point])
        behavior.allowsRotation = false
        // Convert the scroll view's per-millisecond velocity multiplier
        // into a per-second resistance for UIKit Dynamics.
        behavior.resistance = -1000 * log(UIScrollView.DecelerationRate.normal.rawValue)
        behavior.addLinearVelocity(CGPoint(x: flick.speed, y: 0), for: point)
        glide = (point, behavior)
        glideInterval = signposter.beginInterval("Shell glide")
        animator.addBehavior(behavior)
        shell.components.set(GlideComponent(controller: self))
    }

    func displayGlide(interval: TimeInterval) {
        guard let (item, behavior) = glide, let shell = renderer?.shell else { return }
        let running = animator.isRunning
        let speed = behavior.linearVelocity(for: item).x
        let offset = item.display.offset(frameInterval: interval, sampleTime: item.sampleTime,
                                         travel: item.center.x, speed: speed,
                                         running: running)
        let rotation = item.flick.orientation(travel: offset)
        shell.orientation = rotation
        #if DEBUG
        item.trace.record(now: CACurrentMediaTime(), interval: interval, sample: item.sample,
                          sampleTime: item.sampleTime, raw: item.center.x, visible: offset, rotation: rotation, speed: speed)
        #endif
        item.stats.record(interval: interval, sample: item.sample, offset: offset)
        if !running { stopGlide() }
    }

    @discardableResult func stopGlide() -> Bool {
        guard let (item, _) = glide else { return false }
        let moving = animator.isRunning
        renderer?.shell.components.remove(GlideComponent.self)
        animator.removeAllBehaviors()
        glide = nil
        if let glideInterval {
            signposter.endInterval("Shell glide", glideInterval)
            self.glideInterval = nil
        }
        #if DEBUG
        Task.detached(priority: .utility) { [trace = item.trace] in
            if let summary = trace.summary() { print(summary) }
        }
        #endif
        if let report = item.stats.report {
            lastReport = report
            print("Logihedron glide – " + report)
        }
        return moving
    }

    func tap(_ value: EntityTargetValue<SpatialTapGesture.Value>) -> Bool {
        guard let renderer else { return false }
        defer { caught = false }
        if stopGlide() || caught { return false }
        let point = value.convert(value.location3D, from: .local, to: .scene)
        return renderer.tap(point, hand: hand)
    }

    func turn(_ value: EntityTargetValue<DragGesture.Value>, ended: Bool, momentum: Bool) {
        guard let renderer else { return }
        let shell = renderer.shell
        if drag == nil {
            stopGlide()
            renderer.clearHighlight()
            let start = value.convert(value.startLocation3D, from: .local, to: .scene)
            drag = ShellDrag(base: shell.orientation, contact: start - renderer.center)
        }
        guard let drag else { return }
        let delta = value.convert(value.translation3D, from: .local, to: .scene)
        shell.orientation = drag.orientation(translation: delta)
        guard ended else { return }
        self.drag = nil
        caught = false
        guard momentum else { return }
        let predicted = value.convert(value.predictedEndTranslation3D, from: .local, to: .scene)
        let remaining = value.predictedEndTranslation3D.vector - value.translation3D.vector
        let planar = CGSize(width: value.predictedEndTranslation.width - value.translation.width,
                            height: value.predictedEndTranslation.height - value.translation.height)
        if let flick = ShellFlick(drag: drag, release: delta, prediction: predicted,
                                  projectedPoints: CGFloat(simd_length(remaining)),
                                  planarProjection: planar, velocity: value.velocity) {
            startGlide(flick, on: shell)
        }
    }

    func endPress() {
        owner = nil
        renderer?.clearHighlight()
    }

    func cancelDrag() {
        drag = nil
        renderer?.clearHighlight()
    }
}

struct PuzzleSpace: View {
    @ObservedObject var game: GameSession
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissImmersiveSpace) private var dismissSpace
    @StateObject private var controller = PuzzleController()
    @GestureState private var dragging = false

    var body: some View {
        RealityView { content in
            do {
                let renderer = try await Renderer(board: game.load())
                guard !Task.isCancelled else { return }
                controller.install(renderer)
                content.add(renderer.root)
            } catch {
                guard !Task.isCancelled else { return }
                game.error = error.localizedDescription
                await exit()
            }
        }
        .gesture(
            DragGesture().targetedToAnyEntity()
                .updating($dragging) { _, active, _ in active = true }
                .onChanged { controller.turn($0, ended: false, momentum: game.momentum) }
                .onEnded { controller.turn($0, ended: true, momentum: game.momentum) }
                .exclusively(before: SpatialTapGesture().targetedToAnyEntity().onEnded {
                    if controller.tap($0) { Task { await exit() } }
                })
        )
        .simultaneousGesture(
            SpatialEventGesture().targetedToAnyEntity()
                .onChanged { controller.press($0) }
                .onEnded { _ in controller.endPress() }
        )
        .onChange(of: dragging) { _, active in
            if !active { controller.cancelDrag() }
        }
        .onDisappear { returnHome() }
    }

    private func returnHome() {
        guard game.running else { return }
        controller.stopGlide()
        game.glideReport = controller.lastReport
        game.running = false
        openWindow(id: "home")
    }

    private func exit() async {
        returnHome()
        await dismissSpace()
    }
}
#endif
