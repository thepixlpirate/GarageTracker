import AudioToolbox
import AVFoundation
import Foundation

/// Plays a loud repeating sound and buzzes, so a lost phone can be found.
/// Used when someone in the family taps "Ring phone".
@MainActor
final class PhoneRinger {
    static let shared = PhoneRinger()
    private var timer: Timer?
    private var stopAt = Date()

    private var player: AVAudioPlayer?

    /// Ring for a while: the chosen sound on repeat (Settings › Notifications ›
    /// Sounds), or the iPhone alert sound, with buzzing.
    func start(seconds: TimeInterval = 30, sound: String? = nil) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        stopAt = Date().addingTimeInterval(seconds)
        if let sound, let url = AlertSounds.url(of: sound), let player = try? AVAudioPlayer(contentsOf: url) {
            player.numberOfLoops = -1
            player.play()
            self.player = player
        }
        ring()
        timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { _ in
            Task { @MainActor in PhoneRinger.shared.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
    }

    private func tick() {
        if Date() >= stopAt { stop() } else { ring() }
    }

    private func ring() {
        if player == nil { AudioServicesPlayAlertSound(1005) }
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
}
