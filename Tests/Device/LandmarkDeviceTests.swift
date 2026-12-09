import XCTest
@testable import WAiNK

final class LandmarkDeviceTests: XCTestCase {
    func testCameraFramingAcrossFiveLandmarks() throws {
        let engine = try LandmarkRecognizer(resources: XCTUnwrap(Bundle.main.resourceURL))
        let bundle = Bundle(for: Self.self)
        let files = try XCTUnwrap(bundle.urls(forResourcesWithExtension: "jpg", subdirectory: "Landmarks"))
        let trials = try evaluateLandmarks(engine, files: files)
        let positives = trials.filter { $0.expected != nil }
        let hits = positives.filter { $0.expected == $0.identified }
        for test in trials where test.identified != nil { XCTAssertEqual(test.expected, test.identified, test.filename) }
        XCTAssertEqual(Set(hits.compactMap(\.identified)), ["heaven", "canton", "pearl", "pisa", "whitehouse"])
        XCTAssertEqual(trials.count - positives.count, 2)
        XCTAssertGreaterThanOrEqual(positives.count, 15)
        XCTAssertGreaterThanOrEqual(Double(hits.count) / Double(max(1, positives.count)), 0.8)
        print("LANDMARK SUMMARY \(hits.count)/\(positives.count), \(trials.count - positives.count) outside catalog")
    }
}
