import CoreGraphics
import Foundation

// The macOS runner uses the app's scanner and recognizer with fixture frames.
enum CameraProblem: Error { case noFrame }

struct LockedFrame {
    let visible: CGImage
    let target: CGImage
}

final class CameraFeed {
    var image: CGImage?
    func requestAccess() async -> Bool { true }
    func start() async throws {}
    func stop() {}
    func snapshot(_ geometry: ViewfinderGeometry) async throws -> LockedFrame {
        guard let image else { throw CameraProblem.noFrame }
        return LockedFrame(visible: image, target: image)
    }
}

@MainActor final class ScanFeedback {
    var isMuted = false
    func prepare() {}
    func suspend() {}
    func toggle() { isMuted.toggle() }
    func charge() {}
    func lock() {}
    func success() {}
    func endReading() {}
    func cancelCharge() {}
    func stop() {}
}

@MainActor private func waitFor(_ description: String, until predicate: () -> Bool) async throws {
    let limit = ContinuousClock.now.advanced(by: .seconds(15))
    while !predicate() {
        guard ContinuousClock.now < limit else { throw Failure.unexpected(description) }
        try await Task.sleep(for: .milliseconds(15))
    }
}

@MainActor func checkScanFlow(root: URL) async throws {
    let historyFile = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("history.json")
    defer { try? FileManager.default.removeItem(at: historyFile.deletingLastPathComponent()) }
    let scanner = Scanner(history: ScanHistory(file: historyFile))
    let finder = ViewfinderGeometry(size: CGSize(width: 360, height: 600))
    scanner.activate()
    defer { scanner.deactivate() }
    try await waitFor("camera ready") { scanner.phase == .ready }

    scanner.press(finder)
    try await waitFor("capture error") { scanner.notice != nil }
    guard case .toast? = scanner.notice else { throw Failure.unexpected("capture error must use toast") }
    try expect(scanner.phase == .ready && scanner.frozen == nil, "live scan available during error toast")
    let shown = ContinuousClock.now
    try await waitFor("toast dismissed") { scanner.notice == nil }
    let elapsed = shown.duration(to: .now)
    try expect(elapsed >= .milliseconds(2400) && elapsed < .milliseconds(2900), "toast visible for 2.5 seconds")

    for (name, identified) in [("distant-su7", false), ("model3", true)] {
        scanner.camera.image = try readImage(root.appendingPathComponent("Tests/Fixtures/" + name + ".jpg"))
        scanner.press(finder)
        try expect(scanner.phase == .charging && scanner.notice == nil, "rescan dismisses previous notice")
        try await waitFor(name + " scan completes") { scanner.notice != nil }
        try expect(scanner.phase == .ready && scanner.frozen == nil, "live view resumes immediately")
        switch scanner.notice {
        case .vehicle(let vehicle) where identified: try expect(vehicle.identified, "success card")
        case .toast(let message) where !identified: try expect(message.contains(ScanResult.unclear.displayTitle), "no-match toast")
        default: throw Failure.unexpected("incorrect overlay for " + name)
        }
        scanner.release(finder)
    }
    try await Task.sleep(for: .milliseconds(2600))
    try expect(scanner.notice != nil, "previous toast timeout cannot erase new result")
    try await waitFor("success card expires") { scanner.notice == nil }
    try expect(scanner.phase == .ready, "ready after success card expires")
    try expect(scanner.history.entries.count == 1, "only successful vehicles saved")
    scanner.setMode(.landmark)
    scanner.camera.image = try readImage(root.appendingPathComponent("Tests/Fixtures/Landmarks/heaven.jpg"))
    scanner.press(finder)
    try await waitFor("landmark card") { scanner.notice != nil }
    guard case .landmark(let place)? = scanner.notice else { throw Failure.unexpected("landmark result") }
    try expect(place.id == "heaven", "landmark through scanner")
    let restored = ScanHistory(file: historyFile)
    try expect(restored.entries == scanner.history.entries && restored.entries.count == 2, "newest discoveries survive relaunch")
    scanner.press(finder)
    scanner.setMode(.vehicle)
    try await Task.sleep(for: .seconds(1))
    try expect(scanner.notice == nil && scanner.phase == .ready && scanner.history.entries.count == 2, "mode switch cancels pending scan")
    try expect(ScanNotice(result: .conflict).duration == .milliseconds(2500), "conflict uses toast timing")
}
