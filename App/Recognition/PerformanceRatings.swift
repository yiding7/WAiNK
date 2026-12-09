import Foundation

struct PerformanceRatings: Codable, Equatable {
    // Integer tenths keep the meter and its displayed decimal in sync.
    let speed: Int
    let acceleration: Int
    let road: Int
    let offRoad: Int
    let strength: Int
    let basis: Basis

    enum Basis: String, Codable {
        case archive, segment, generic

        var label: String {
            switch self {
            case .archive: "车型资料估算"
            case .segment: "同级车型估算"
            case .generic: "通用乘用车估算"
            }
        }
    }

    var overall: Int {
        (speed + acceleration + road + offRoad + strength + 2) / 5
    }
}

struct PerformanceIndex: Decodable {
    let byClass: [String: PerformanceRatings]
    let bySeries: [String: [String: PerformanceRatings]]

    func ratings(for series: Series, generation: String? = nil) -> PerformanceRatings? {
        if let generation, let match = byClass[generation] { return match }
        return bySeries[series.make]?[series.name]
    }
}
