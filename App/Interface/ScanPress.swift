import Foundation

struct ScanPress {
    static let duration: Duration = .milliseconds(800)
    private var deadline: ContinuousClock.Instant?

    @discardableResult
    mutating func begin(at now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        let end = now.advanced(by: Self.duration)
        deadline = end
        return end
    }
    mutating func cancel() { deadline = nil }
    func isDue(at now: ContinuousClock.Instant) -> Bool { deadline.map { $0 <= now } ?? false }

    mutating func takeLock(at now: ContinuousClock.Instant) -> Bool {
        guard isDue(at: now) else { return false }
        deadline = nil
        return true
    }
}
