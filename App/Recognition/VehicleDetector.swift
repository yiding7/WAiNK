import CoreML
import Vision

final class VehicleDetector {
    private let model: VNCoreMLModel

    init(url: URL, computeUnits: MLComputeUnits) throws {
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits
        model = try VNCoreMLModel(for: MLModel(contentsOf: url, configuration: config))
    }

    func target(in image: CGImage) throws -> CGImage? {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFit
        try VNImageRequestHandler(cgImage: image).perform([request])
        let cars = (request.results as? [VNRecognizedObjectObservation] ?? []).filter {
            guard let label = $0.labels.first else { return false }
            return label.identifier == "car" && label.confidence >= 0.38
        }
        guard let box = Self.select(cars.map(\.boundingBox)) else { return nil }
        // Preserve the existing classifier framing for close-ups of one vehicle.
        if cars.count == 1 && max(box.width, box.height) >= 0.80 { return image }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixels = VNImageRectForNormalizedRect(CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height),
                                                   image.width, image.height)
        let padded = pixels.insetBy(dx: -pixels.width * 0.08, dy: -pixels.height * 0.12)
        return image.cropping(to: padded.integral.intersection(bounds))
    }

    static func select(_ boxes: [CGRect]) -> CGRect? {
        let aim = CGPoint(x: 0.5, y: 0.5)
        func distance(_ box: CGRect) -> CGFloat { hypot(box.midX - aim.x, box.midY - aim.y) }
        return boxes.filter { $0.width >= 0.07 && $0.height >= 0.05 }.min { a, b in
            if a.contains(aim) != b.contains(aim) { return a.contains(aim) }
            return distance(a) < distance(b)
        }
    }
}
