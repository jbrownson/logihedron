import ARKit
import RealityKit
import Metal
import QuartzCore

enum LaunchFailure: String, LocalizedError {
    case data = "The puzzle data is missing."
    case gpu = "Metal could not prepare the board."
    case tracking = "Vision Pro could not locate the center of the puzzle."
    var errorDescription: String? { rawValue }
}

@MainActor final class Renderer {
    let root = Entity()
    let shell: ModelEntity
    let center: V3
    private let mesh: LowLevelMesh
    private var board: Board
    private var highlighted: Int?

    init(board: Board) async throws {
        self.board = board
        center = try await Self.headPosition()
        let count = board.vertices.count
        mesh = try LowLevelMesh(descriptor: .init(
            vertexCapacity: count,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
                .init(semantic: .uv0, format: .float2, layoutIndex: 1, offset: 0)
            ],
            vertexLayouts: [
                .init(bufferIndex: 0, bufferStride: MemoryLayout<V3>.stride),
                .init(bufferIndex: 1, bufferStride: MemoryLayout<V2>.stride)
            ], indexCapacity: count, indexType: .uint16))
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { bytes in
            let positions = bytes.bindMemory(to: V3.self)
            for i in 0..<count { positions[i] = board.vertices[i].position * ShellDrag.radius }
        }
        let indices = (0..<count).map { UInt16($0) }
        mesh.withUnsafeMutableIndices { bytes in indices.withUnsafeBytes { bytes.copyMemory(from: $0) } }
        let extent = V3(repeating: ShellDrag.radius)
        mesh.parts.replaceAll([.init(indexCount: count, bounds: .init(min: -extent, max: extent))])
        Self.updateTiles(mesh: mesh, board: board)
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: .white, texture: .init(try await Self.tiles()))
        material.faceCulling = .none
        let resource = try await MeshResource(from: mesh)
        shell = ModelEntity(mesh: resource, materials: [material])
        shell.orientation = ShellDrag.initialOrientation
        root.position = center
        root.addChild(shell)

        // Keep the hit surface stationary, independent of the animated shell.
        let shape = try await ShapeResource.generateStaticMesh(
            positions: board.vertices.map { $0.surface * ShellDrag.radius }, faceIndices: indices)
        let target = Entity()
        target.components.set(CollisionComponent(shapes: [shape], isStatic: true))
        target.components.set(InputTargetComponent())
        root.addChild(target)
    }

    private static func headPosition() async throws -> V3 {
        #if targetEnvironment(simulator)
        if !WorldTrackingProvider.isSupported { return [0, 1.6, 0] }
        #endif
        let session = ARKitSession()
        let tracking = WorldTrackingProvider()
        try await session.run([tracking])
        defer { session.stop() }
        for _ in 0..<120 {
            if tracking.state == .running, let pose = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
                let p = pose.originFromAnchorTransform.columns.3
                return [p.x, p.y, p.z]
            }
            try await Task.sleep(for: .milliseconds(16))
        }
        throw LaunchFailure.tracking
    }

    private func face(_ point: V3) -> Int {
        board.cell(at: shell.orientation.inverse.act(point - center))
    }

    func tap(_ point: V3, hand: Int) -> Bool {
        if board.complete { return true }
        board.select(face(point), hand: hand)
        highlighted = nil
        Self.updateTiles(mesh: mesh, board: board)
        return false
    }

    func highlight(_ point: V3, hand: Int) {
        highlighted = face(point)
        Self.updateTiles(mesh: mesh, board: board, selected: highlighted, hand: hand)
    }

    func clearHighlight() {
        guard highlighted != nil else { return }
        highlighted = nil
        Self.updateTiles(mesh: mesh, board: board)
    }

    private static func updateTiles(mesh: LowLevelMesh, board: Board, selected: Int? = nil, hand: Int = 0) {
        let flags = board.flags()
        mesh.withUnsafeMutableBytes(bufferIndex: 1) { bytes in
            let uv = bytes.bindMemory(to: V2.self)
            var i = 0
            for (index, cell) in board.cells.enumerated() {
                let sides = cell.neighbors.count
                let origin = Tile.origin(flags[index], sides: sides,
                                         pressed: selected == index ? (hand < 0 ? -1 : 1) : 0, won: board.complete)
                for _ in 0..<(3 * sides) {
                    uv[i] = origin + board.vertices[i].uvOffset
                    i += 1
                }
            }
        }
    }

    private static func tiles() async throws -> TextureResource {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(), let clues = ClueAtlas.makeTexture(queue: queue),
              let command = queue.makeCommandBuffer() else { throw LaunchFailure.gpu }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "shellVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "shellFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb
        let pipeline = try await device.makeRenderPipelineState(descriptor: descriptor)
        let texture = try LowLevelTexture(descriptor: .init(
            pixelFormat: .rgba8Unorm_srgb, width: 160 * Tile.columns, height: 160 * Tile.rows,
            mipmapLevelCount: 5, textureUsage: [.shaderRead, .renderTarget]))
        let target = texture.replace(using: command)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw LaunchFailure.gpu }
        var grid = SIMD2<UInt32>(UInt32(Tile.columns), UInt32(Tile.rows))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&grid, length: MemoryLayout.size(ofValue: grid), index: 0)
        encoder.setFragmentTexture(clues, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                               instanceCount: Tile.columns * Tile.rows)
        encoder.endEncoding()
        guard let blit = command.makeBlitCommandEncoder() else { throw LaunchFailure.gpu }
        blit.generateMipmaps(for: target)
        blit.endEncoding()
        command.commit()
        await command.completed()
        if let error = command.error { throw error }
        return try await TextureResource(from: texture)
    }
}
