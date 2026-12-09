import Foundation

enum ScanMode: String, CaseIterable { case vehicle, landmark }

/// A transient overlay while the camera is already ready for another scan.
enum ScanNotice: Equatable {
    case vehicle(ScanResult)
    case landmark(Landmark)
    case toast(String)

    init(result: ScanResult) {
        if result.identified {
            self = .vehicle(result)
        } else {
            self = .toast("\(result.displayTitle) · \(result.displayDetail)")
        }
    }

    var discovery: Discovery? {
        switch self {
        case .vehicle(let result): .vehicle(result)
        case .landmark(let place): .landmark(place)
        case .toast: nil
        }
    }

    var duration: Duration {
        switch self {
        case .vehicle, .landmark: .seconds(4)
        case .toast: .milliseconds(2500)
        }
    }
}
