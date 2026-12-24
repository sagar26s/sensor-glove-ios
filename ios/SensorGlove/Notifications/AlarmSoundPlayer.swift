import AudioToolbox
import AVFoundation
import Foundation

/// Loops the emergency sound and vibrates while the app is in the foreground.
/// The `.playback` category keeps it audible with the silent switch on.
final class AlarmSoundPlayer {
    private var player: AVAudioPlayer?
    private var vibrationTimer: Timer?

    /// True only while sound is coming out: false when stopped, interrupted or failed to start.
    /// Like `start()` and `stop()`, read it on the main thread.
    var isPlaying: Bool {
        player?.isPlaying ?? false
    }

    func start() {
        if isPlaying { return }
        // Before the sound, so the phone still vibrates if audio cannot start.
        startVibrating()
        guard let url = Bundle.main.url(forResource: "glove_emergency", withExtension: "wav") else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = -1
        player?.play()
    }

    func stop() {
        vibrationTimer?.invalidate()
        vibrationTimer = nil
        // Nothing was started, so leave the shared audio session alone.
        guard let current = player else { return }
        current.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Vibrates now and then every 2 s, restarting an interrupted sound on each tick. Call on the main thread (the timer needs its run loop).
    private func startVibrating() {
        if vibrationTimer != nil { return }
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        vibrationTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            // A call can stop the sound while the app stays active; fails harmlessly during the call.
            if let player = self.player, !player.isPlaying {
                try? AVAudioSession.sharedInstance().setActive(true)
                player.play()
            }
        }
    }
}
