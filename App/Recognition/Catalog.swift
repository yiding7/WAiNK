import Foundation

struct VehicleClass: Decodable {
    let index: Int
    let class_name: String
    let make: String
    let model: String
    let generation: String?
    let year_start: Int
    let year_end: Int
    let rarity: String
}

struct ScanResult: Codable, Equatable {
    let title: String
    let source: String
    let detail: String
    var color: String?
    let identified: Bool
    var performance: PerformanceRatings?

    var englishTitle: String?
    var englishDetail: String?

    var displayTitle: String { AppLanguage.isEnglish ? (englishTitle ?? localized(title)) : title }
    var displayDetail: String { AppLanguage.isEnglish ? (englishDetail ?? localized(detail)) : detail }

    static let unclear = ScanResult(title: "未能识别", source: "重新取景", detail: "让一辆车占满取景框，或靠近车尾重扫。", identified: false)
    static let conflict = ScanResult(title: "车型待确认", source: "线索有分歧", detail: "请将同一辆车的车身和尾标一起收入框内。", identified: false)
}

struct Series: Hashable {
    let make: String
    let name: String
}

enum Badge: Equatable {
    case none, conflict, brand(String), model(Series)
}

enum Appearance {
    case background, uncertain, vehicle(VehicleClass)
}

struct Catalog {
    struct DictionaryFile: Decodable {
        struct Entry: Decodable {
            let make: String
            let name: String
            let aliases: [String]
            let standalone: Bool
            let english: String?
        }
        let verifiedGenerations: [String]
        let unreliableGenerations: [String]
        let brands: [String: String]
        let brandAliases: [String: [String]]
        let models: [Entry]
    }

    let makes: [String: String]
    private let performance: PerformanceIndex?
    private let reportableGenerations: Set<String>
    private var brands = [String: Set<String>]()
    private var complete = [String: Set<Series>]()
    private var short = [String: Set<Series>]()
    private var independent = Set<String>()
    private var englishNames = [Series: String]()
    private var localized = [Series: String]()

    static func key(_ value: String) -> String {
        value.replacingOccurrences(of: "+", with: " Plus ").replacingOccurrences(of: "＋", with: " Plus ").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    init(dictionary: DictionaryFile, classes: [VehicleClass], performance: PerformanceIndex?) {
        self.performance = performance
        makes = dictionary.brands
        let families = Dictionary(grouping: classes, by: { Series(make: $0.make, name: $0.model) })
        var supported = Set(dictionary.verifiedGenerations)
        for rows in families.values where Set(rows.compactMap(\.generation)).count > 1 {
            supported.formUnion(rows.filter { $0.generation != nil }.map(\.class_name))
        }
        reportableGenerations = supported.subtracting(dictionary.unreliableGenerations)
        for (make, display) in makes {
            for alias in [make, display] + (dictionary.brandAliases[make] ?? []) {
                brands[Self.key(alias), default: []].insert(make)
            }
        }
        for row in dictionary.models {
            englishNames[Series(make: row.make, name: row.name)] = row.english ?? row.name
            for alias in [row.name] + row.aliases {
                localized[Series(make: row.make, name: Self.key(alias))] = row.name
            }
        }
        let brandNames = Dictionary(grouping: brands.flatMap { alias, ids in ids.map { ($0, alias) } }, by: { $0.0 })
        func aliases(for make: String) -> [String] { brandNames[make]?.map(\.1) ?? [] }
        func insert(_ make: String, _ label: String, _ alias: String, _ standalone: Bool) {
            let item = Series(make: make, name: label)
            let key = Self.key(alias)
            short[key, default: []].insert(item)
            if standalone { independent.insert(key) }
            for brand in aliases(for: make) {
                complete[brand + key, default: []].insert(item)
            }
        }
        for row in dictionary.models {
            for alias in [row.name] + row.aliases { insert(row.make, row.name, alias, row.standalone) }
        }
        for row in classes where row.make != "_background" {
            insert(row.make, series(for: row).name, row.model, false)
        }
    }

    func series(for row: VehicleClass) -> Series {
        Series(make: row.make, name: localized[Series(make: row.make, name: Self.key(row.model))] ?? row.model)
    }

    func badge(in lines: [String]) -> Badge {
        let keys = Set(lines.map(Self.key).filter { !$0.isEmpty })
        var seenMakes = Set(keys.flatMap { brands[$0] ?? [] })
        var hits = Set(keys.flatMap { complete[$0] ?? [] })
        seenMakes.formUnion(hits.map(\.make))
        for key in keys {
            let options = short[key] ?? []
            if independent.contains(key), options.count == 1 { hits.formUnion(options) }
            else { hits.formUnion(options.filter { seenMakes.contains($0.make) }) }
        }
        seenMakes.formUnion(hits.map(\.make))
        if seenMakes.count > 1 || hits.count > 1 { return .conflict }
        if let first = hits.first { return .model(first) }
        if let make = seenMakes.first { return .brand(make) }
        return .none
    }

    func resolve(_ appearance: Appearance, _ badge: Badge, vehicleScene: Bool) -> ScanResult {
        // OCR on a poster, sign, or license plate alone is insufficient.
        guard vehicleScene else { return .unclear }
        if case .conflict = badge { return .conflict }
        if case .vehicle(let row) = appearance {
            let visual = series(for: row)
            if case .brand(let make) = badge, make != visual.make { return .conflict }
            if case .model(let read) = badge, read != visual { return .conflict }
            // A series-only label cannot date a vehicle. Suppress known generation confusions.
            let dates = reportableGenerations.contains(row.class_name) && row.year_start > 0 && row.year_end >= row.year_start
                ? "参考生产年份 \(row.year_start)–\(row.year_end)" : ""
            let detail = dates.isEmpty ? "" : [displayGeneration(row.generation), dates].compactMap { $0 }.joined(separator: " · ")
            return ScanResult(title: title(visual), source: badge == .none ? "外观识别" : "外观与尾标吻合", detail: detail, identified: true,
                              performance: performance?.ratings(for: visual, generation: row.class_name),
                              englishTitle: englishTitle(visual), englishDetail: dates.isEmpty ? "" : [row.generation, "Production years \(row.year_start)–\(row.year_end)"].compactMap { $0 }.joined(separator: " · "))
        }
        switch badge {
        case .model(let series):
            return ScanResult(title: title(series), source: "尾标识别", detail: "已匹配车身上的车型文字", identified: true,
                              performance: performance?.ratings(for: series), englishTitle: englishTitle(series))
        case .brand(let make):
            return ScanResult(title: makes[make] ?? make, source: "品牌识别", detail: "仅确认品牌，可对准车型尾标再扫。", identified: true, englishTitle: make)
        default: return .unclear
        }
    }

    private func displayGeneration(_ value: String?) -> String? {
        guard let value else { return nil }
        if value == "Original" { return "初代" }
        if value.hasSuffix(" Gen"), let n = Int(value.prefix(while: { $0.isNumber })) { return "第\(n)代" }
        return value
    }

    private func englishTitle(_ series: Series) -> String {
        "\(series.make) \(englishNames[series] ?? series.name)"
    }

    private func title(_ series: Series) -> String {
        "\(makes[series.make] ?? series.make) \(series.name)"
    }
}
