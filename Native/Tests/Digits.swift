import Metal

@main struct DigitTests {
    static func main() {
        guard let pixels = DigitAtlas.rasterize() else { fatalError("Could not draw digits") }
        let size = DigitAtlas.height
        var masks = Set<[UInt8]>()
        for i in 0..<8 {
            var mask = [UInt8]()
            for y in 0..<size {
                let offset = y * DigitAtlas.width + i * size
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
            if i == 2 {
                // A two has a wide flat baseline in its bottom third.
                let widest = (size * 2 / 3..<size).map { y in
                    mask[(y * size)..<((y + 1) * size)].filter { $0 > 127 }.count
                }.max()!
                assert(widest > size / 4)
            }
        }
        print("Verified seven distinct, upright, padded clue masks")
        guard let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory else {
            print("Metal readback skipped without a unified-memory device")
            return
        }
        guard let queue = device.makeCommandQueue(), let texture = DigitAtlas.makeTexture(queue: queue),
              let fence = queue.makeCommandBuffer() else { fatalError("Could not upload digits") }
        fence.commit()
        fence.waitUntilCompleted()
        assert(texture.pixelFormat == .r8Unorm && texture.mipmapLevelCount > 1)
        var result = [UInt8](repeating: 0, count: pixels.count)
        texture.getBytes(&result, bytesPerRow: DigitAtlas.width,
                         from: MTLRegionMake2D(0, 0, DigitAtlas.width, size), mipmapLevel: 0)
        assert(result == pixels)
        print("Verified Metal clue texture upload")
    }
}
