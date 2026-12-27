import CoreGraphics
import Metal

enum ClueAtlas {
    static let height = 128
    static let width = 8 * height

    // One byte of coverage per pixel. The eighth slot is unused.
    static func rasterize() -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height)
        let ok = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            // Each slot spans 1.25 face radii. Keep a generous gutter for mipmaps.
            let unit = CGFloat(height)
            context.scaleBy(x: unit, y: unit)
            context.translateBy(x: 0.5, y: 0.5)
            context.setFillColor(gray: 1, alpha: 1)
            func pip(_ clue: Int, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
                context.fillEllipse(in: CGRect(x: CGFloat(clue) + x - radius, y: y - radius,
                                               width: 2 * radius, height: 2 * radius))
            }

            // A ring means zero. The smaller hollow diamond is a playable cell.
            context.setStrokeColor(gray: 1, alpha: 1)
            context.setLineWidth(0.078)
            context.strokeEllipse(in: CGRect(x: -0.17, y: -0.17, width: 0.34, height: 0.34))
            pip(1, 0, 0, 0.142)
            pip(3, 0, 0.21, 0.112)
            pip(5, 0, 0, 0.10)
            for x: CGFloat in [-1, 1] {
                pip(2, 0.17 * x, 0, 0.12)
                pip(3, 0.182 * x, -0.105, 0.112)
                pip(6, 0.30 * x, 0, 0.098)
                for y: CGFloat in [-1, 1] {
                    pip(4, 0.17 * x, 0.17 * y, 0.108)
                    pip(5, 0.21 * x, 0.21 * y, 0.10)
                    pip(6, 0.15 * x, 0.26 * y, 0.098)
                }
            }
            return true
        }
        return ok ? pixels : nil
    }

    static func makeTexture(queue: MTLCommandQueue) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: true)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        guard let pixels = rasterize(), let texture = queue.device.makeTexture(descriptor: descriptor),
              let command = queue.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder()
        else { return nil }
        pixels.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: bytes.baseAddress!, bytesPerRow: width)
        }
        // Frames use this same queue, so the mipmaps finish before the first draw.
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        command.commit()
        return texture
    }
}
