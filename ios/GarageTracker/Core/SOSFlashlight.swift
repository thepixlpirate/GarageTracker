import AVFoundation
import Foundation

/// "Flash my light": blinks the flashlight in the SOS pattern (three short,
/// three long, three short) so people nearby can spot you. iOS only lets an
/// app use the flashlight while it's open, so it stops if the app is closed
/// or the phone locks.
@MainActor @Observable
final class SOSFlashlight {
    static let shared = SOSFlashlight()
    private(set) var isOn = false
    private var task: Task<Void, Never>?

    var isAvailable: Bool { AVCaptureDevice.default(for: .video)?.hasTorch == true }

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard isAvailable, !isOn else { return }
        isOn = true
        task = Task { @MainActor in
            let dot = 0.22, dash = 0.66, gap = 0.22, letterGap = 0.66, wordGap = 1.5
            while !Task.isCancelled {
                for letter in [[dot, dot, dot], [dash, dash, dash], [dot, dot, dot]] {
                    for mark in letter {
                        light(true)
                        try? await Task.sleep(for: .seconds(mark))
                        light(false)
                        try? await Task.sleep(for: .seconds(gap))
                        if Task.isCancelled { return }
                    }
                    try? await Task.sleep(for: .seconds(letterGap))
                }
                try? await Task.sleep(for: .seconds(wordGap))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        light(false)
        isOn = false
    }

    private func light(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if on { try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel) } else { device.torchMode = .off }
            device.unlockForConfiguration()
        } catch {}
    }
}
