import AVFAudio
import OSLog
import UIKit

@MainActor
final class ScanFeedback {
    private enum Cue: String, CaseIterable { case charge, reading, confirm }

    private let audio = AVAudioSession.sharedInstance()
    private let log = Logger(subsystem: "app.waink.scanner", category: "audio")
    private var sounds = [Cue: AVAudioPlayer]()
    private var fadeOut: Task<Void, Never>?
    private var sessionActive = false
    private let impact = UIImpactFeedbackGenerator(style: .medium)
    private let outcome = UINotificationFeedbackGenerator()
    private var muted = UserDefaults.standard.bool(forKey: "muteScanner")
    var isMuted: Bool { muted }

    init() {
        for cue in Cue.allCases {
            guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav") else {
                log.error("Missing scan sound: \(cue.rawValue, privacy: .public)")
                continue
            }
            do { sounds[cue] = try AVAudioPlayer(contentsOf: url) }
            catch { log.error("Could not load \(cue.rawValue, privacy: .public): \(error.localizedDescription)") }
        }
    }

    func prepare() {
        guard !muted else { return }
        do {
            try audio.setCategory(.ambient, mode: .default)
            try audio.setActive(true)
            sessionActive = true
            for sound in sounds.values { sound.prepareToPlay() }
        } catch {
            sessionActive = false
            log.error("Could not prepare scan audio: \(error.localizedDescription)")
        }
    }

    func suspend() {
        stop()
        guard sessionActive else { return }
        do {
            try audio.setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        } catch { log.error("Could not release scan audio: \(error.localizedDescription)") }
    }

    func toggle() {
        muted.toggle()
        UserDefaults.standard.set(muted, forKey: "muteScanner")
        if muted { suspend() } else { prepare() }
    }

    func charge() {
        // Let the previous confirmation finish over a quick rescan.
        impact.prepare()
        play(.charge)
    }
    func lock() {
        impact.impactOccurred()
        outcome.prepare()
        guard !muted, let bed = sounds[.reading] else { return }
        fadeOut?.cancel()
        bed.numberOfLoops = -1
        bed.volume = 0
        play(.reading)
        bed.setVolume(0.15, fadeDuration: 0.11)
    }

    func success() {
        outcome.notificationOccurred(.success)
        play(.confirm)
        endReading()
    }

    func endReading() {
        guard let bed = sounds[.reading], bed.isPlaying else { return }
        fadeOut?.cancel()
        bed.setVolume(0, fadeDuration: 0.16)
        fadeOut = Task {
            do { try await Task.sleep(for: .milliseconds(170)) } catch { return }
            bed.pause()
            bed.currentTime = 0
        }
    }

    func cancelCharge() {
        guard let sound = sounds[.charge], sound.isPlaying else { return }
        sound.pause()
        sound.currentTime = 0
    }

    func stop() {
        fadeOut?.cancel()
        fadeOut = nil
        // Pausing preserves the audio buffers prepared when the viewfinder opened.
        for sound in sounds.values where sound.isPlaying {
            sound.pause()
            sound.currentTime = 0
        }
    }

    private func play(_ cue: Cue) {
        guard !muted, let sound = sounds[cue] else { return }
        if !sessionActive { prepare() }
        guard sessionActive else { return }
        sound.currentTime = 0
        if !sound.play() {
            // The output route can be interrupted while the app stays in front.
            prepare()
            if !sound.play() { log.error("Could not play scan sound: \(cue.rawValue, privacy: .public)") }
        }
    }
}
