import AudioToolbox
import AVFoundation
import Foundation
import UserNotifications

/// The sound for each kind of alert, picked in Settings › Notifications ›
/// Sounds. Our own sounds ship in Resources/Sounds; custom sounds are copied
/// into Library/Sounds (where iOS looks for notification sounds).
/// Only SOS and crash alerts can break through silent mode and Focus, and
/// only when "Bypass Focus and silent mode" is on.
enum AlertSounds {
    struct Sound: Identifiable, Hashable {
        let id: String      // file name ("gt-chime.wav") or "default"
        let name: String
    }

    enum Kind: String, CaseIterable, Identifiable {
        case sos, crash, places, lowBattery, ring, speeding, other
        var id: String { rawValue }

        var title: String {
            switch self {
            case .sos: return "SOS"
            case .crash: return "Crash"
            case .places: return "Arrivals and departures"
            case .lowBattery: return "Low battery"
            case .ring: return "Ring phone"
            case .speeding: return "Speeding"
            case .other: return "Everything else"
            }
        }

        var symbol: String {
            switch self {
            case .sos: return "sos"
            case .crash: return "car.side.rear.and.collision.and.car.side.front"
            case .places: return "mappin.and.ellipse"
            case .lowBattery: return "battery.25percent"
            case .ring: return "iphone.radiowaves.left.and.right"
            case .speeding: return "gauge.with.dots.needle.67percent"
            case .other: return "bell.fill"
            }
        }

        /// SOS and crash are the only alerts that may bypass silent mode.
        var isCritical: Bool { self == .sos || self == .crash }

        var defaultSound: String {
            switch self {
            case .sos: return "gt-siren.wav"
            case .crash: return "gt-urgent-alarm.wav"
            case .places: return "gt-chime.wav"
            case .lowBattery: return "gt-power-down.wav"
            case .ring: return "gt-radar.wav"
            case .speeding: return "gt-rapid-beeps.wav"
            case .other: return "default"
            }
        }

        var choices: [Sound] {
            switch self {
            case .sos, .crash: return AlertSounds.urgent + [AlertSounds.systemDefault]
            case .lowBattery: return AlertSounds.falling + [AlertSounds.systemDefault]
            case .speeding: return AlertSounds.fast + [AlertSounds.systemDefault]
            default: return AlertSounds.gentle + [AlertSounds.systemDefault]
            }
        }

        /// The alert kind for an activity item's category.
        static func forCategory(_ category: String) -> Kind {
            switch category {
            case "places": return .places
            case "low_battery": return .lowBattery
            case "ring": return .ring
            case "speeding": return .speeding
            case "safety": return .sos
            default: return .other
            }
        }
    }

    static let systemDefault = Sound(id: "default", name: "iPhone default")

    static let urgent: [Sound] = [
        Sound(id: "gt-siren.wav", name: "Siren"),
        Sound(id: "gt-urgent-alarm.wav", name: "Urgent alarm"),
        Sound(id: "gt-klaxon.wav", name: "Klaxon"),
        Sound(id: "gt-pulse.wav", name: "Pulse"),
        Sound(id: "gt-rising.wav", name: "Rising"),
        Sound(id: "gt-beacon.wav", name: "Beacon"),
        Sound(id: "gt-red-alert.wav", name: "Red alert"),
        Sound(id: "gt-emergency.wav", name: "Emergency"),
    ]

    static let gentle: [Sound] = [
        Sound(id: "gt-chime.wav", name: "Chime"),
        Sound(id: "gt-soft-ping.wav", name: "Soft ping"),
        Sound(id: "gt-double-beep.wav", name: "Double beep"),
        Sound(id: "gt-radar.wav", name: "Radar"),
        Sound(id: "gt-bell.wav", name: "Bell"),
        Sound(id: "gt-marimba.wav", name: "Marimba"),
        Sound(id: "gt-ripple.wav", name: "Ripple"),
        Sound(id: "gt-glass.wav", name: "Glass"),
        Sound(id: "gt-harp.wav", name: "Harp"),
        Sound(id: "gt-pop.wav", name: "Pop"),
        Sound(id: "gt-tri-tone.wav", name: "Tri-tone"),
        Sound(id: "gt-bubble.wav", name: "Bubble"),
    ]

    /// Low battery: sounds that fall, like something running down.
    static let falling: [Sound] = [
        Sound(id: "gt-power-down.wav", name: "Power down"),
        Sound(id: "gt-falling-chime.wav", name: "Falling chime"),
        Sound(id: "gt-slide-down.wav", name: "Slide down"),
        Sound(id: "gt-fading-beeps.wav", name: "Fading beeps"),
        Sound(id: "gt-deflate.wav", name: "Deflate"),
        Sound(id: "gt-drop.wav", name: "Drop"),
        Sound(id: "gt-wind-down.wav", name: "Wind down"),
        Sound(id: "gt-sinking.wav", name: "Sinking"),
        Sound(id: "low-battery.wav", name: "Battery chime"),
    ]

    /// Speeding: quick, hurried sounds.
    static let fast: [Sound] = [
        Sound(id: "gt-rapid-beeps.wav", name: "Rapid beeps"),
        Sound(id: "gt-quick-triple.wav", name: "Quick triple"),
        Sound(id: "gt-racing-pulse.wav", name: "Racing pulse"),
        Sound(id: "gt-zip.wav", name: "Zip"),
        Sound(id: "gt-trill.wav", name: "Trill"),
        Sound(id: "gt-fast-tick.wav", name: "Fast tick"),
        Sound(id: "gt-warble.wav", name: "Warble"),
        Sound(id: "gt-quick-alarm.wav", name: "Quick alarm"),
        Sound(id: "gt-double-beep.wav", name: "Double beep"),
    ]

    // MARK: Choices

    private static func key(_ kind: Kind) -> String { "sound.\(kind.rawValue)" }
    static let bypassKey = "sound.bypassSilent"

    static var bypassSilent: Bool { UserDefaults.standard.bool(forKey: bypassKey) }

    static func chosen(_ kind: Kind) -> String {
        UserDefaults.standard.string(forKey: key(kind)) ?? kind.defaultSound
    }

    static func choose(_ id: String, for kind: Kind) {
        UserDefaults.standard.set(id, forKey: key(kind))
    }

    static func name(of id: String) -> String {
        if let sound = (urgent + gentle + falling + fast + [systemDefault]).first(where: { $0.id == id }) { return sound.name }
        return customName(id)
    }

    /// The notification sound for an alert of this kind.
    static func sound(for kind: Kind) -> UNNotificationSound {
        let id = chosen(kind)
        if kind.isCritical && bypassSilent {
            return id == "default"
                ? .defaultCritical
                : .criticalSoundNamed(UNNotificationSoundName(id), withAudioVolume: 1)
        }
        return id == "default" ? .default : UNNotificationSound(named: UNNotificationSoundName(id))
    }

    // MARK: Custom sounds

    /// Library/Sounds: iOS plays notification sounds from here.
    static var folder: URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let url = library.appendingPathComponent("Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var custom: [Sound] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { $0.hasPrefix("custom-") && $0.hasSuffix(".caf") }.sorted()
            .map { Sound(id: $0, name: customName($0)) }
    }

    private static func customName(_ id: String) -> String {
        var name = id
        if name.hasPrefix("custom-") { name.removeFirst(7) }
        if name.hasSuffix(".caf") { name.removeLast(4) }
        return name.replacingOccurrences(of: "_", with: " ")
    }

    /// Turn any audio file into a notification sound: 30 seconds at most,
    /// saved as uncompressed audio (what iOS needs for alerts).
    static func importSound(from source: URL) throws -> Sound {
        let reading = source.startAccessingSecurityScopedResource()
        defer { if reading { source.stopAccessingSecurityScopedResource() } }
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let maxFrames = AVAudioFrameCount(min(Double(input.length), format.sampleRate * 30))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxFrames) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try input.read(into: buffer, frameCount: maxFrames)
        let base = source.deletingPathExtension().lastPathComponent
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined()
            .replacingOccurrences(of: " ", with: "_")
        let id = "custom-\(base.isEmpty ? "Sound" : String(base.prefix(30))).caf"
        let out = folder.appendingPathComponent(id)
        try? FileManager.default.removeItem(at: out)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = try AVAudioFile(forWriting: out, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        try output.write(from: buffer)
        return Sound(id: id, name: customName(id))
    }

    static func deleteCustom(_ id: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id))
        for kind in Kind.allCases where chosen(kind) == id { choose(kind.defaultSound, for: kind) }
    }

    /// Where a sound's file is, for playing it in the app.
    static func url(of id: String) -> URL? {
        if id == "default" { return nil }
        if id.hasPrefix("custom-") { return folder.appendingPathComponent(id) }
        return Bundle.main.url(forResource: id, withExtension: nil)
    }
}

/// Plays a sound once, for the "play" buttons in Settings.
@MainActor
final class SoundPreview {
    static let shared = SoundPreview()
    private var player: AVAudioPlayer?
    private(set) var playing: String?

    func play(_ id: String) {
        stop()
        guard let url = AlertSounds.url(of: id) else {
            AudioServicesPlayAlertSound(1007)
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
        playing = id
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }
}
