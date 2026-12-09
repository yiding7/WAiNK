import CoreGraphics
import ImageIO
import Foundation
#if canImport(UIKit)
@testable import WAiNK
#endif

struct LandmarkTrial {
    let filename: String
    let expected: String?
    let identified: String?
}

func evaluateLandmarks(_ engine: LandmarkRecognizer, files: [URL]) throws -> [LandmarkTrial] {
    let supported: Set<String> = ["heaven", "canton", "pearl", "pisa", "whitehouse"]
    var results = [LandmarkTrial]()
    for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "jpg" {
        let name = url.deletingPathExtension().lastPathComponent
        let id = String(name.prefix { $0 != "_" })
        guard supported.contains(id) || ["leifeng", "tokyo"].contains(id) else { continue }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RecognitionError.invalidResources }
        let size = CGSize(width: image.width, height: image.height)
        let target = ViewfinderGeometry(size: size).imageRects(in: size).target
        guard let focus = image.cropping(to: target) else { throw RecognitionError.invalidResources }
        let actual = try engine.identify(focus, context: image)?.id
        results.append(LandmarkTrial(filename: name, expected: supported.contains(id) ? id : nil, identified: actual))
        print("LANDMARK \(name) -> \(actual ?? "unknown")")
    }
    return results
}
