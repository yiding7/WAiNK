import Foundation
import Vision
import ImageIO

enum Failure: Error { case unexpected(String) }
var checks = 0
func expect(_ value: Bool, _ message: String) throws {
    guard value else { throw Failure.unexpected(message) }
    checks += 1
}

func readImage(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unexpected(url.lastPathComponent) }
    return image
}

func run() throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let engine = try VehicleRecognizer(resources: root.appendingPathComponent("App/Resources"),
                                       compiledModel: URL(fileURLWithPath: CommandLine.arguments[1]), computeUnits: .cpuOnly)
    let catalog = engine.catalog
    try expect(engine.appearance.classes.count == 897, "class count")
    try expect(catalog.badge(in: ["ＳＵ７"]) == .model(Series(make: "Xiaomi", name: "SU7")), "full-width badge")
    try expect(catalog.badge(in: ["京ASU712"]) == .none, "plate substring")
    try expect(catalog.badge(in: ["北京小米"]) == .brand("Xiaomi"), "brand only")
    try expect(catalog.badge(in: ["L7"]) == .none, "ambiguous model without make")
    try expect(catalog.badge(in: ["理想汽车", "L7"]) == .model(Series(make: "Li Auto", name: "L7")), "split badge")
    try expect(catalog.badge(in: ["小米SU7","理想"]) == .conflict, "conflicting text")
    let class3 = engine.appearance.classes.first { $0.class_name == "tesla_model_3_original" }!
    try expect(catalog.resolve(.vehicle(class3), .brand("Xiaomi"), vehicleScene: true) == .conflict, "conflicting appearance")
    try expect(catalog.resolve(.uncertain, .brand("Xiaomi"), vehicleScene: true).title == "小米", "brand result")
    try expect(catalog.resolve(.background, .brand("Xiaomi"), vehicleScene: false) == .unclear, "text on non-vehicle")

    let audi = engine.appearance.classes.first { $0.class_name == "audi_a3_8v" }!
    try expect(catalog.resolve(.vehicle(audi), .none, vehicleScene: true).detail.contains("8V"), "distinct catalog generations")

    let index: PerformanceIndex = try loadJSON("performance", in: root.appendingPathComponent("App/Resources"))
    let modelClasses = engine.appearance.classes.filter { $0.make != "_background" }
    try expect(Set(index.byClass.keys) == Set(modelClasses.map(\.class_name)), "performance covers the visual taxonomy")
    let ratings = Array(index.byClass.values) + index.bySeries.values.flatMap { $0.values }
    try expect(ratings.allSatisfy { rating in
        [rating.speed, rating.acceleration, rating.road, rating.offRoad, rating.strength, rating.overall].allSatisfy { (0...100).contains($0) }
    }, "performance meter range")
    try expect(modelClasses.allSatisfy { index.ratings(for: catalog.series(for: $0)) != nil }, "localized series lookup")
    try expect(catalog.resolve(.uncertain, .brand("Xiaomi"), vehicleScene: true).performance == nil, "no performance for brand alone")
    try expect(catalog.resolve(.vehicle(class3), .brand("Xiaomi"), vehicleScene: true).performance == nil, "no performance for conflicting results")
    try expect(index.ratings(for: Series(make: "Unknown", name: "SU7")) == nil, "no cross-brand score")

    let now = ContinuousClock.now
    var hold = ScanPress()
    let deadline = hold.begin(at: now)
    try expect(deadline == now.advanced(by: .milliseconds(800)), "deadline anchored to touch-down")
    try expect(!hold.takeLock(at: now.advanced(by: .milliseconds(799))), "early press")
    hold.cancel()
    try expect(!hold.takeLock(at: now.advanced(by: .seconds(1))), "cancelled press")
    hold.begin(at: now)
    try expect(hold.takeLock(at: now.advanced(by: .milliseconds(800))), "lock at 0.8 s")
    try expect(!hold.takeLock(at: now.advanced(by: .seconds(1))), "long hold produces one frame")
    for size in [CGSize(width: 380, height: 570), CGSize(width: 350, height: 360)] {
        let finder = ViewfinderGeometry(size: size)
        let rects = finder.imageRects(in: CGSize(width: 1080, height: 1920))
        try expect(rects.visible.contains(rects.target), "crop inside preview")
        try expect(abs(rects.target.midX - 540) < 1 && abs(rects.target.midY - 960) < 1, "upright crop center")
        try expect(abs(rects.target.width / rects.visible.width - finder.target.width / size.width) < 0.005, "aspect-fill crop")
    }

    try expect(catalog.badge(in: ["阿维塔", "07"]) == .model(Series(make: "AVATR", name: "07")), "new brand and numeric badge")
    try expect(catalog.badge(in: ["07"]) == .none, "ambiguous numeric badge stays unknown")
    try expect(catalog.badge(in: ["小鹏P7+"]) == .model(Series(make: "XPeng", name: "P7+")), "plus trim distinct")
    let newModel = catalog.resolve(.uncertain, catalog.badge(in: ["岚图梦想家"]), vehicleScene: true)
    try expect(newModel.title == "岚图 梦想家" && newModel.englishTitle == "Voyah Dreamer" && newModel.performance != nil, "bilingual name and scores")
    let center = CGRect(x: 0.45, y: 0.45, width: 0.2, height: 0.2)
    try expect(VehicleDetector.select([CGRect(x: 0, y: 0, width: 0.4, height: 0.4), center]) == center, "select aimed vehicle")
    let landmarks = try LandmarkRecognizer(resources: root.appendingPathComponent("App/Resources"), compiledModel: URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appendingPathComponent("landmark_encoder.mlmodelc"), computeUnits: .cpuOnly)
    let fixtureRoot = root.appendingPathComponent("Tests/Fixtures")
    try expect(landmarks.places.count >= 40, "expanded landmark catalog")
    for place in landmarks.places where ["pearl","canton","goose","heaven","buddha"].contains(place.id) {
        let picture = try readImage(fixtureRoot.appendingPathComponent("Landmarks/" + place.id + ".jpg"))
        let hit = try landmarks.identify(picture)
        try expect(hit?.id == place.id, "held-out photo for " + place.id)
        let side = min(picture.width, picture.height)
        let crop = CGRect(x: (picture.width-side)/2, y: (picture.height-side)/2, width: side, height: side)
        try expect(try landmarks.identify(picture.cropping(to: crop)!)?.id == place.id, "camera framing for " + place.id)
    }
    for other in ["tokyo", "leifeng"] {
        let photo = try readImage(fixtureRoot.appendingPathComponent("Landmarks/" + other + ".jpg"))
        try expect(try landmarks.identify(photo) == nil, "unlisted landmark " + other)
    }
    let trialFiles = try FileManager.default.contentsOfDirectory(at: fixtureRoot.appendingPathComponent("Landmarks"), includingPropertiesForKeys: nil)
    let trials = try evaluateLandmarks(landmarks, files: trialFiles)
    let known = trials.filter { $0.expected != nil }
    let hits = known.filter { $0.expected == $0.identified }
    print("LANDMARK SUMMARY \(hits.count)/\(known.count)")
    try expect(trials.filter { $0.identified != nil }.allSatisfy { $0.expected == $0.identified }, "no landmark swaps")
    try expect(Set(hits.compactMap(\.identified)).count == 5 && hits.count * 5 >= known.count * 4, "five-place trial")
    let car = try readImage(fixtureRoot.appendingPathComponent("model3.jpg"))
    try expect(try engine.detector.target(in: car) != nil, "bundled YOLO detects fixture car")
    let secondCar = try readImage(fixtureRoot.appendingPathComponent("prius.jpg"))
    let street = CGContext(data: nil, width: 1200, height: 900, bitsPerComponent: 8, bytesPerRow: 4800,
                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    street.setFillColor(gray: 0.48, alpha: 1)
    street.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
    street.draw(secondCar, in: CGRect(x: 0, y: 350, width: 290, height: 290))
    street.draw(car, in: CGRect(x: 300, y: 150, width: 600, height: 600))
    let twoCars = street.makeImage()!
    try expect(try engine.detector.target(in: twoCars).map { $0.width < twoCars.width } == true, "YOLO crops the aimed vehicle")
    try expect(try engine.scan(twoCars).title == "特斯拉 Model 3", "two vehicles, centered Tesla selected")
    for (language, title, history) in [("en", "WAiNK", "Scan history"), ("zh-Hans", "AI 爽窥", "扫描历史")] {
        let folder = root.appendingPathComponent("App/Resources/" + language + ".lproj")
        let bundle = Bundle(url: folder)!
        try expect(bundle.localizedString(forKey: "AI 爽窥", value: "", table: nil) == title, "title in " + language)
        try expect(bundle.localizedString(forKey: "扫描历史", value: "", table: nil) == history, "history in " + language)
    }
    try expect(try landmarks.identify(car) == nil, "car is not a landmark")
    let fixtures = root.appendingPathComponent("Tests/Fixtures")
    for (file, title, source) in [("model3", "特斯拉 Model 3", "外观识别"), ("prius", "丰田 普锐斯", "外观识别"),
                                  ("distant-su7", "未能识别", "重新取景"), ("badge-su7", "小米 SU7", "尾标识别")] {
        let result = try engine.scan(readImage(fixtures.appendingPathComponent(file + ".jpg")))
        print("\(file) → \(result.title) · \(result.source) \(result.detail)")
        try expect(result.title == title && result.source == source, file + " unexpected result")
        try expect((result.performance != nil) == result.identified, file + " performance visibility")
        if file == "badge-su7" { try expect(result.performance?.basis == .segment, "Chinese EV fallback") }
        if file == "model3" { try expect(result.performance?.basis == .archive, "Model 3 archive match") }
        if file == "prius" { try expect(result.detail.isEmpty, "unverified generation") }
        if file == "model3" { try expect(result.detail.contains("2017–2023"), "reference years") }
    }
    let context = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 512 * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(gray: 0.45, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
    try expect(try engine.scan(context.makeImage()!) == .unclear, "empty scene")

}

do {
    try run()
    try await checkScanFlow(root: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    print("\(checks) checks passed")
} catch {
    FileHandle.standardError.write(Data("FAIL: \(error)\n".utf8))
    exit(1)
}
