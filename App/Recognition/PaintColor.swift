import Vision

enum PaintColor {
    /// Restrict votes to a central foreground instance. Mixed paint, heavy shadow,
    /// tiny subjects and multiple prominent foreground objects get no label.
    static func estimate(_ image: CGImage, handler: VNImageRequestHandler) -> String? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([request])) != nil, let foreground = request.results?.first,
              foreground.allInstances.count == 1 else { return nil }
        let mask = foreground.instanceMask
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8 else { return nil }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let ids = address.assumingMemoryBound(to: UInt8.self)
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask)
        let side = 64
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var counts = [String: Int]()
        var foregroundSamples = 0
        // Middle/lower body panels; skip sky, tires and the frame edges.
        for y in 27..<48 {
            for x in 10..<54 where ids[(y * height / side) * stride + x * width / side] != 0 {
                foregroundSamples += 1
                let i = 4 * (y * side + x)
                if let name = label(Double(rgba[i]), Double(rgba[i + 1]), Double(rgba[i + 2])) {
                    counts[name, default: 0] += 1
                }
            }
        }
        guard foregroundSamples > 400, let winner = counts.max(by: { $0.value < $1.value }),
              Double(winner.value) / Double(foregroundSamples) > 0.67 else { return nil }
        return winner.key
    }

    private static func label(_ r: Double, _ g: Double, _ b: Double) -> String? {
        let hi = max(r, g, b), lo = min(r, g, b), delta = hi - lo
        guard hi > 25, lo < 245 else { return nil }
        if delta / hi < 0.14 {
            if hi > 188 { return "白色" }
            if hi < 60 { return "黑色" }
            return "灰色"
        }
        guard delta / hi > 0.27, hi > 75 else { return nil }
        var hue: Double
        if hi == r { hue = (g - b) / delta }
        else if hi == g { hue = 2 + (b - r) / delta }
        else { hue = 4 + (r - g) / delta }
        hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
        switch hue {
        case 0..<15, 345..<360: return "红色"
        case 15..<44: return "橙色"
        case 44..<68: return "黄色"
        case 68..<165: return "绿色"
        case 165..<255: return "蓝色"
        case 255..<345: return "紫色"
        default: return nil
        }
    }
}
