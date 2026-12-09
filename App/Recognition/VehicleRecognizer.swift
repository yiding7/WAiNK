import CoreML
import Vision

/// The caller serializes requests on a worker queue; every image is already upright.
final class VehicleRecognizer {
    let appearance: AppearanceModel
    let catalog: Catalog
    let detector: VehicleDetector

    init(resources: URL, compiledModel: URL, computeUnits: MLComputeUnits = .all) throws {
        detector = try VehicleDetector(url: compiledModel.deletingLastPathComponent().appendingPathComponent("yolo11n.mlmodelc"), computeUnits: computeUnits)
        appearance = try AppearanceModel(resources: resources, compiled: compiledModel, computeUnits: computeUnits)
        catalog = try Catalog(dictionary: loadJSON("zh_catalog", in: resources), classes: appearance.classes,
                              performance: try? loadJSON("performance", in: resources))
    }

    func scan(_ frame: CGImage) throws -> ScanResult {
        let selected = try detector.target(in: frame)
        let image = selected ?? frame
        let handler = VNImageRequestHandler(cgImage: image)
        guard try selected != nil || Self.isVehicleScene(handler) else { return .unclear }

        try Task.checkCancellation()
        let shape = try appearance.classify(image)
        var lines = readBadges(handler, languages: ["zh-Hans", "en-US"])
        var badge = catalog.badge(in: lines)
        // Letter-spaced metallic badges are often missed when Vision examines the
        // whole car. Read the trunk band again with its Latin character model.
        if badge == .none || isBrandOnly(badge) {
            let trunk = CGRect(x: 0, y: 0.22, width: 1, height: 0.65)
            lines += readBadges(handler, languages: ["en-US"], region: trunk)
            badge = catalog.badge(in: lines)
        }
        try Task.checkCancellation()
        var result = catalog.resolve(shape, badge, vehicleScene: true)
        if result.identified { result.color = PaintColor.estimate(image, handler: handler) }
        return result
    }

    private static func isVehicleScene(_ handler: VNImageRequestHandler) throws -> Bool {
        let scene = VNClassifyImageRequest()
        try handler.perform([scene])
        let carLabels: Set<String> = ["car", "automobile", "sedan", "sportscar", "sports_car",
                                     "motor_vehicle", "limousine", "taxi", "station_wagon", "jeep", "minivan", "suv", "pickup_truck"]
        return scene.results?.contains { carLabels.contains($0.identifier.lowercased()) && $0.confidence >= 0.20 } ?? false
    }

    private func isBrandOnly(_ badge: Badge) -> Bool {
        if case .brand = badge { return true }
        return false
    }

    private func readBadges(_ handler: VNImageRequestHandler, languages: [String],
                            region: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> [String] {
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = languages
        text.usesLanguageCorrection = false
        text.minimumTextHeight = 0.003
        text.regionOfInterest = region
        try? handler.perform([text])
        return (text.results ?? []).compactMap { item in
            guard let best = item.topCandidates(1).first, best.confidence >= 0.55 else { return nil }
            return best.string
        }
    }
}
