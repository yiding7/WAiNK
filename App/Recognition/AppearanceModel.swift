import CoreML
import Vision

enum RecognitionError: Error { case invalidResources }

func loadJSON<T: Decodable>(_ name: String, in directory: URL) throws -> T {
    try JSONDecoder().decode(T.self, from: Data(contentsOf: directory.appendingPathComponent(name + ".json")))
}

final class AppearanceModel {
    private struct Thresholds: Decodable {
        let ood_threshold: Double
        let confidence_thresholds: [String: Double]
        let confusion_pair_margin: Double
        let temperature: Double
    }
    private struct Pair: Decodable {
        let class_a: String
        let class_b: String
        let margin_threshold: Double
    }

    let classes: [VehicleClass]
    private let thresholds: Thresholds
    private let pairs: [Pair]
    private let model: VNCoreMLModel

    init(resources: URL, compiled: URL, computeUnits: MLComputeUnits = .all) throws {
        classes = try loadJSON("class_mapping", in: resources)
        thresholds = try loadJSON("model_manifest", in: resources)
        pairs = try loadJSON("confusion_pairs", in: resources)
        guard classes.count == 897, classes.enumerated().allSatisfy({ $0.offset == $0.element.index }) else {
            throw RecognitionError.invalidResources
        }
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits
        model = try VNCoreMLModel(for: MLModel(contentsOf: compiled, configuration: config))
    }

    func classify(_ image: CGImage) throws -> Appearance {
        let first = try prediction(image)
        guard case .vehicle(let full) = first else { return first }
        // A closed classifier can be very confident about an unseen lookalike.
        // Ask for the same class from a second, slightly tighter view.
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let inset = bounds.insetBy(dx: bounds.width * 0.12, dy: bounds.height * 0.12)
        guard let closer = image.cropping(to: inset),
              case .vehicle(let second) = try prediction(closer),
              second.index == full.index else { return .uncertain }
        return first
    }

    private func prediction(_ image: CGImage) throws -> Appearance {
        let request = VNCoreMLRequest(model: model)
        // The Core ML image input handles its own scaling/bias.
        request.imageCropAndScaleOption = .centerCrop
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let observation = request.results?.first as? VNCoreMLFeatureValueObservation,
              let scores = observation.featureValue.multiArrayValue, scores.count == classes.count else {
            throw RecognitionError.invalidResources
        }
        return interpret(logits: (0..<scores.count).map { scores[$0].doubleValue })
    }

    func interpret(logits: [Double]) -> Appearance {
        guard logits.count == classes.count, logits.allSatisfy(\.isFinite) else { return .uncertain }
        let best = logits.indices.sorted { logits[$0] > logits[$1] }.prefix(2)
        let first = best[best.startIndex], second = best[best.index(after: best.startIndex)]
        let row = classes[first]
        guard row.make != "_background" else { return .background }
        let weights = logits.map { exp(($0 - logits[first]) / thresholds.temperature) }
        let total = weights.reduce(0, +)
        let score = weights[first] / total
        guard score >= thresholds.ood_threshold,
              score >= (thresholds.confidence_thresholds[row.rarity] ?? 1) else { return .uncertain }
        let other = classes[second].class_name
        let pair = pairs.first { ($0.class_a == row.class_name && $0.class_b == other) || ($0.class_b == row.class_name && $0.class_a == other) }
        guard score - weights[second] / total >= (pair?.margin_threshold ?? thresholds.confusion_pair_margin) else { return .uncertain }
        return .vehicle(row)
    }
}
