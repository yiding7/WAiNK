import SwiftUI
import AVFoundation

private actor RecognitionWorker {
    private var engine: VehicleRecognizer?
    private var landmarks: LandmarkRecognizer?

    func prepare(_ mode: ScanMode) throws {
        guard let resources = Bundle.main.resourceURL else { throw RecognitionError.invalidResources }
        switch mode {
        case .vehicle where engine == nil:
            guard let model = Bundle.main.url(forResource: "car_classifier", withExtension: "mlmodelc") else {
                throw RecognitionError.invalidResources
            }
            engine = try VehicleRecognizer(resources: resources, compiledModel: model)
        case .landmark where landmarks == nil:
            landmarks = try LandmarkRecognizer(resources: resources)
        default: break
        }
    }

    func scan(_ frame: LockedFrame, mode: ScanMode) throws -> ScanNotice {
        try Task.checkCancellation()
        try prepare(mode)
        switch mode {
        case .vehicle:
            guard let engine else { throw RecognitionError.invalidResources }
            return ScanNotice(result: try engine.scan(frame.target))
        case .landmark:
            guard let landmarks else { throw RecognitionError.invalidResources }
            if let place = try landmarks.identify(frame.target, context: frame.visible) { return .landmark(place) }
            return .toast(localized("未能识别地标，请换个角度或对准景点名称。"))
        }
    }
}

@MainActor
final class Scanner: ObservableObject {
    enum Phase: Equatable {
        case starting, ready, charging, reading, denied, unavailable
    }

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var notice: ScanNotice?
    @Published private(set) var frozen: CGImage?
    @Published private(set) var muted: Bool
    @Published private(set) var mode: ScanMode = .vehicle
    let history: ScanHistory
    let camera = CameraFeed()
    private let worker = RecognitionWorker()
    private let feedback = ScanFeedback()
    private var operation: Task<Void, Never>?
    private var attempt = UUID()
    private var pressTimer = ScanPress()
    private var active = false

    init(history: ScanHistory? = nil) {
        self.history = history ?? ScanHistory()
        muted = feedback.isMuted
    }

    func setMode(_ mode: ScanMode) {
        guard self.mode != mode else { return }
        dismissScan()
        self.mode = mode
        if active { warmRecognition() }
    }

    private func warmRecognition() {
        let selected = mode
        Task(priority: .utility) { try? await worker.prepare(selected) }
    }

    func dismissScan() {
        switch phase {
        case .ready, .charging, .reading:
            _ = invalidate()
            feedback.stop()
            phase = .ready
        default: break
        }
    }

    func activate() {
        active = true
        let token = invalidate()
        feedback.stop()
        phase = .starting
        operation = Task {
            let allowed = await camera.requestAccess()
            guard attempt == token, active else { return }
            guard allowed else { phase = .denied; return }
            do {
                try await camera.start()
                if attempt == token {
                    warmRecognition()
                    feedback.prepare()
                    phase = .ready
                }
            } catch {
                if attempt == token { phase = .unavailable }
            }
        }
    }

    func deactivate() {
        active = false
        _ = invalidate()
        phase = .starting
        feedback.suspend()
        camera.stop()
    }

    func interrupted() {
        guard active else { return }
        _ = invalidate()
        feedback.stop()
        phase = .unavailable
    }

    func toggleSound() { feedback.toggle(); muted = feedback.isMuted }

    func press(_ geometry: ViewfinderGeometry) {
        guard active, phase == .ready else { return }
        let token = invalidate()
        let deadline = pressTimer.begin(at: .now)
        phase = .charging
        feedback.charge()
        operation = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard attempt == token, phase == .charging else { return }
            lock(geometry)
        }
    }

    func release(_ geometry: ViewfinderGeometry) {
        guard phase == .charging else { return }
        if pressTimer.isDue(at: .now) {
            lock(geometry)
        } else {
            _ = invalidate()
            feedback.cancelCharge()
            phase = .ready
        }
    }

    /// An explicit VoiceOver activation runs the same timed acquisition.
    func accessibleScan(_ geometry: ViewfinderGeometry) { press(geometry) }

    private func lock(_ geometry: ViewfinderGeometry) {
        let token = attempt
        guard pressTimer.takeLock(at: .now) else { return }
        phase = .reading
        feedback.lock()
        operation = Task {
            do {
                let frame = try await camera.snapshot(geometry)
                guard token == attempt else { return }
                frozen = frame.visible
                let notice = try await worker.scan(frame, mode: mode)
                await finish(notice, attempt: token)
            } catch {
                let message = error is CameraProblem ? "还没有清晰的相机画面，请再试一次。" : "本地识别暂时不可用，请重试。"
                await finish(.toast(localized(message)), attempt: token)
            }
        }
    }

    private func finish(_ outcome: ScanNotice, attempt token: UUID) async {
        guard token == attempt, active else { return }
        frozen = nil
        phase = .ready
        notice = outcome
        if let item = outcome.discovery {
            feedback.success()
            history.record(item)
        } else {
            feedback.endReading()
        }

        do { try await Task.sleep(for: outcome.duration) } catch { return }
        guard token == attempt else { return }
        notice = nil
    }

    @discardableResult private func invalidate() -> UUID {
        operation?.cancel()
        operation = nil
        notice = nil
        frozen = nil
        pressTimer.cancel()
        attempt = UUID()
        return attempt
    }
}
