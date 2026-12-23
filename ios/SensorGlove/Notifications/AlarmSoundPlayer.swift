import AVFoundation
import Foundation

/// Loops the emergency sound while the app is in the foreground.
/// The `.playback` category keeps it audible with the silent switch on.
final class AlarmSoundPlayer {
    private var player: AVAudioPlayer?

    var isPlaying: Bool {
        player?.isPlaying ?? false
    }

    func start() {
        if isPlaying { return }
        guard let url = Bundle.main.url(forResource: "glove_emergency", withExtension: "wav") else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = -1
        player?.play()
    }

    func stop() {
        // Nothing was started, so leave the shared audio session alone.
        guard let current = player else { return }
        current.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
