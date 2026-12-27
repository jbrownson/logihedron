import SwiftUI
import RealityKit
import os

@MainActor final class PuzzleController: ObservableObject {
    private(set) var renderer: Renderer?
    private var drag: ShellDrag?
    private let signposter = OSSignposter(subsystem: "com.jbrownson.Logihedron", category: "Motion")
    private var glideInterval: OSSignpostIntervalState?
    private var glide: ShellGlide?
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

    private func startGlide(_ flick: ShellFlick, on shell: ModelEntity, mode: GlideMode) {
        guard let motion = ShellGlide(flick: flick, shell: shell, mode: mode) else { return }
        glide = motion
        glideInterval = signposter.beginInterval("Shell glide")
        shell.components.set(GlideComponent(controller: self))
    }

    func displayGlide(interval: TimeInterval) {
        guard let glide else { return }
        if !glide.frame(interval: interval) { stopGlide() }
    }

    @discardableResult func stopGlide() -> Bool {
        guard let motion = glide else { return false }
        renderer?.shell.components.remove(GlideComponent.self)
        let moving = motion.stop()
        glide = nil
        if let glideInterval {
            signposter.endInterval("Shell glide", glideInterval)
            self.glideInterval = nil
        }
        #if DEBUG
        Task.detached(priority: .utility) { [trace = motion.trace] in
            if let summary = trace.summary() { print(summary) }
        }
        #endif
        if let report = motion.stats.report {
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

    func turn(_ value: EntityTargetValue<DragGesture.Value>, ended: Bool, mode: GlideMode) {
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
        guard mode != .off else { return }
        let predicted = value.convert(value.predictedEndTranslation3D, from: .local, to: .scene)
        let remaining = value.predictedEndTranslation3D.vector - value.translation3D.vector
        let planar = CGSize(width: value.predictedEndTranslation.width - value.translation.width,
                            height: value.predictedEndTranslation.height - value.translation.height)
        if let flick = ShellFlick(drag: drag, release: delta, prediction: predicted,
                                  projectedPoints: CGFloat(simd_length(remaining)),
                                  planarProjection: planar, velocity: value.velocity) {
            startGlide(flick, on: shell, mode: mode)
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
                .onChanged { controller.turn($0, ended: false, mode: game.glideMode) }
                .onEnded { controller.turn($0, ended: true, mode: game.glideMode) }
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
