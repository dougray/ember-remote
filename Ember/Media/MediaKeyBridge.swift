import MediaPlayer
import EmberCore

/// Routes the Mac's play/pause, next and previous keys to the TV by making
/// Ember the "now playing" app. Volume keys stay with the Mac: catching them
/// would need an event tap and Accessibility permission.
@MainActor
final class MediaKeyBridge {
    private let model: AppModel
    private var targets: [Any] = []

    init(model: AppModel) {
        self.model = model
    }

    var isRunning: Bool { !targets.isEmpty }

    func start() {
        guard !isRunning else { return }
        let center = MPRemoteCommandCenter.shared()
        let map: [(MPRemoteCommand, RemoteKey)] = [
            (center.togglePlayPauseCommand, .playPause),
            (center.playCommand, .play),
            (center.pauseCommand, .pause),
            (center.nextTrackCommand, .fastForward),
            (center.previousTrackCommand, .rewind),
        ]
        for (command, key) in map {
            command.isEnabled = true
            targets.append(command.addTarget { [weak self] _ in
                Task { @MainActor in self?.model.press(key) }
                return .success
            })
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Ember",
            MPMediaItemPropertyArtist: model.current?.name ?? "TV",
        ]
        MPNowPlayingInfoCenter.default().playbackState = .playing
    }

    func stop() {
        let center = MPRemoteCommandCenter.shared()
        for command in [center.togglePlayPauseCommand, center.playCommand, center.pauseCommand,
                        center.nextTrackCommand, center.previousTrackCommand] {
            command.removeTarget(nil)
        }
        targets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    func apply(enabled: Bool) {
        enabled ? start() : stop()
    }
}
