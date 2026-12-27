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

#if os(visionOS)
import SwiftUI
import RealityKit

@MainActor final class PuzzleController: ObservableObject {
    private(set) var renderer: Renderer?
    private var drag: ShellDrag?
    private var glide: AnimationPlaybackController?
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

    @discardableResult private func stopGlide() -> Bool {
        guard let glide, let entity = renderer?.shell else { return false }
        self.glide = nil
        guard !glide.isComplete else { return false }
        let visible = entity.orientation
        glide.stop()
        entity.orientation = visible
        return true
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
        var target = shell.transform
        target.rotation = drag.orientation(translation: predicted)
        if simd_angle(target.rotation * shell.orientation.inverse) > 0.0001 {
            glide = shell.move(to: target, relativeTo: shell.parent, duration: 0.4, timingFunction: .easeOut)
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
        game.running = false
        openWindow(id: "home")
    }

    private func exit() async {
        returnHome()
        await dismissSpace()
    }
}
#endif
