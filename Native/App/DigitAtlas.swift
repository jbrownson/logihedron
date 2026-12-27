import CoreGraphics
import CoreText
import Metal

enum DigitAtlas {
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
            let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 96, nil)
            context.setFillColor(gray: 1, alpha: 1)
            // The bitmap context already stores the top row first, as Metal expects.
            context.translateBy(x: 0, y: CGFloat(height) / 2)
            for digit in 0...6 {
                var character = UniChar(48 + digit)
                var glyph = CGGlyph()
                guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1),
                      let path = CTFontCreatePathForGlyph(font, glyph, nil) else { return false }
                let bounds = path.boundingBoxOfPath
                context.saveGState()
                context.translateBy(x: CGFloat(digit * height + height / 2) - bounds.midX, y: -bounds.midY)
                context.addPath(path)
                context.fillPath()
                context.restoreGState()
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
