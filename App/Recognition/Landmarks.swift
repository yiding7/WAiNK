import Accelerate
import CoreML
import Foundation
import Vision

struct BilingualText: Codable, Equatable {
    let zh: String
    let en: String
    var display: String { AppLanguage.isEnglish ? en : zh }
}

struct Landmark: Codable, Identifiable, Equatable {
    let id: String
    let name: BilingualText
    let city: BilingualText
    let intro: BilingualText
    let aliases: [String]
}

final class LandmarkRecognizer {
    private struct Group: Decodable {
        let id: String
        let count: Int
    }

    let places: [Landmark]
    private let model: VNCoreMLModel
    private let groups: [Group]
    private let vectors: [Float]
    private let dimension = 64

    init(resources: URL, compiledModel: URL? = nil, computeUnits: MLComputeUnits = .all) throws {
        places = try loadJSON("landmarks", in: resources)
        groups = try loadJSON("landmark-index", in: resources)
        let bytes = try Data(contentsOf: resources.appendingPathComponent("landmark-vectors.bin"))
        let ids = Set(places.map(\.id))
        guard !ids.isEmpty, Set(groups.map(\.id)) == ids.union(["_other"]), groups.count == ids.count + 1,
              groups.allSatisfy({ $0.count > 0 }), bytes.count == groups.reduce(0, { $0 + $1.count }) * 64 * 4
        else { throw RecognitionError.invalidResources }
        vectors = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits
        let url = compiledModel ?? resources.appendingPathComponent("landmark_encoder.mlmodelc")
        model = try VNCoreMLModel(for: MLModel(contentsOf: url, configuration: config))
    }

    /// The focus crop retains detail, while the wider view can recover a cut-off roof or spire.
    func identify(_ focus: CGImage, context: CGImage? = nil) throws -> Landmark? {
        try Task.checkCancellation()
        let handler = VNImageRequestHandler(cgImage: focus)
        let close = try match(handler)
        var wide: Landmark?
        if let context, context !== focus {
            try Task.checkCancellation()
            wide = try match(VNImageRequestHandler(cgImage: context))
        }
        if let close, let wide, close.id != wide.id { return nil }
        if let visual = close ?? wide { return visual }

        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        try handler.perform([request])
        let words = (request.results ?? []).compactMap { $0.topCandidates(1).first }
            .filter { $0.confidence >= 0.75 }.map { Catalog.key($0.string) }
        let matches = places.filter { place in
            ([place.name.zh, place.name.en] + place.aliases).contains { words.contains(Catalog.key($0)) }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private func match(_ handler: VNImageRequestHandler) throws -> Landmark? {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        try handler.perform([request])
        guard let observation = request.results?.first as? VNCoreMLFeatureValueObservation,
              let features = observation.featureValue.multiArrayValue, features.count == dimension
        else { throw RecognitionError.invalidResources }
        var query = (0..<dimension).map { features[$0].floatValue }
        let norm = sqrt(vDSP.sumOfSquares(query))
        guard norm.isFinite, norm > 0 else { return nil }
        vDSP.divide(query, norm, result: &query)
        let rows = vectors.count / dimension
        var scores = [Float](repeating: 0, count: rows)
        vDSP_mmul(vectors, 1, query, 1, &scores, 1, vDSP_Length(rows), 1, vDSP_Length(dimension))
        var offset = 0
        let ranked = groups.map { group -> (String, Float) in
            defer { offset += group.count }
            return (group.id, scores[offset..<(offset + group.count)].max() ?? -1)
        }.sorted { $0.1 > $1.1 }
        let (id, score) = ranked[0]
        let gap = score - ranked[1].1
        guard (score >= 0.72 && gap >= 0.035) || (score >= 0.65 && gap >= 0.14),
              let place = places.first(where: { $0.id == id }) else { return nil }
        return place
    }
}
