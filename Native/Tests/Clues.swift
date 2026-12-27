import Metal

@main struct ClueTests {
    static func main() {
        guard let pixels = ClueAtlas.rasterize() else { fatalError("Could not draw clues") }
        let size = ClueAtlas.height
        var masks = Set<[UInt8]>()
        for i in 0..<8 {
            var mask = [UInt8]()
            for y in 0..<size {
                let offset = y * ClueAtlas.width + i * size
                mask += pixels[offset..<(offset + size)]
            }
            if i == 7 {
                assert(mask.allSatisfy { $0 == 0 })
                break
            }
            assert(mask.contains(255) && mask.contains { $0 > 0 && $0 < 255 })
            assert(masks.insert(mask).inserted)
            for p in mask.indices where mask[p] != 0 {
                assert((8..<(size - 8)).contains(p % size) && (8..<(size - 8)).contains(p / size))
            }
            // Count disconnected patches of ink in the actual raster.
            // Zero has a single hollow ring, one has a solid center.
            if i <= 1 { assert(mask[(size * size + size) / 2] == (i == 0 ? 0 : 255)) }
            var patches = 0
            for seed in mask.indices where mask[seed] > 127 {
                patches += 1
                var stack = [seed]
                mask[seed] = 0
                while let p = stack.popLast() {
                    for neighbor in [p-1, p+1, p-size, p+size] where mask[neighbor] > 127 {
                        mask[neighbor] = 0
                        stack.append(neighbor)
                    }
                }
            }
            assert(patches == max(1, i))
        }
        print("Verified a hollow zero and one to six separated dots with padded edges")
        guard let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory else {
            print("Metal readback skipped without a unified-memory device")
            return
        }
        guard let queue = device.makeCommandQueue(), let texture = ClueAtlas.makeTexture(queue: queue),
              let fence = queue.makeCommandBuffer() else { fatalError("Could not upload clues") }
        fence.commit()
        fence.waitUntilCompleted()
        assert(texture.pixelFormat == .r8Unorm && texture.mipmapLevelCount > 1)
        var result = [UInt8](repeating: 0, count: pixels.count)
        texture.getBytes(&result, bytesPerRow: ClueAtlas.width,
                         from: MTLRegionMake2D(0, 0, ClueAtlas.width, size), mipmapLevel: 0)
        assert(result == pixels)
        print("Verified Metal clue texture upload")
    }
}
