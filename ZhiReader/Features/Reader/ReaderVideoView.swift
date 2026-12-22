import AVKit
import SwiftUI

/// Which answer / article the reader is showing (embedded videos need it to request playback).
private struct ReaderContentRefKey: EnvironmentKey {
    static let defaultValue: ContentRef? = nil
}

extension EnvironmentValues {
    var readerContentRef: ContentRef? {
        get { self[ReaderContentRefKey.self] }
        set { self[ReaderContentRefKey.self] = newValue }
    }
}

/// Keeps one reader video playing at a time and releases the audio session when none is.
@MainActor
final class ReaderVideoCoordinator {
    static let shared = ReaderVideoCoordinator()
    private weak var current: AVPlayer?
    private var statusObservation: NSKeyValueObservation?
    private var audioSessionActive = false
    private var isForegroundActive = UIApplication.shared.applicationState == .active
    private var lifecycleObservers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        let deactivateNames: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIScene.willDeactivateNotification,
            UIScene.didEnterBackgroundNotification,
        ]
        for name in deactivateNames {
            lifecycleObservers.append(
                center.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                    let deactivatingScene = note.object as? UIWindowScene
                    Self.runOnMainSync {
                        guard let self else { return }
                        if let deactivatingScene, ScreenIdleTimerCoordinator.hasOtherForegroundActiveScene(excluding: deactivatingScene) {
                            return
                        }
                        self.setForegroundActive(false)
                    }
                }
            )
        }
        let activateNames: [Notification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIScene.didActivateNotification,
        ]
        for name in activateNames {
            lifecycleObservers.append(
                center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                    Self.runOnMainSync {
                        self?.setForegroundActive(true)
                    }
                }
            )
        }
        lifecycleObservers.append(
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                Self.runOnMainSync {
                    if let raw, AVAudioSession.InterruptionType(rawValue: raw) == .began {
                        self?.pauseForBackground()
                    }
                }
            }
        )
    }

    private static func runOnMainSync(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(work)
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated(work)
            }
        }
    }

    deinit {
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
    }

    func setForegroundActive(_ active: Bool) {
        isForegroundActive = active
        if !active {
            pauseForBackground()
        }
    }

    /// Call right before `player.play()`: pauses the previous video and activates playback audio.
    func willPlay(_ player: AVPlayer) {
        if let current, current !== player {
            current.preventsDisplaySleepDuringVideoPlayback = false
            current.pause()
        }
        player.preventsDisplaySleepDuringVideoPlayback = false
        guard isForegroundActive else {
            player.pause()
            releaseSession()
            return
        }
        current = player
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self, weak player] _, _ in
            Self.runOnMainSync {
                guard let self, let player, self.current === player else { return }
                self.syncPlaybackState(for: player)
            }
        }
        player.preventsDisplaySleepDuringVideoPlayback = (player.timeControlStatus == .playing)
        activateSession()
    }

    private func syncPlaybackState(for player: AVPlayer) {
        guard isForegroundActive else {
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.pause()
            releaseSession()
            return
        }
        if player.timeControlStatus == .playing {
            player.preventsDisplaySleepDuringVideoPlayback = true
            activateSession()
        } else {
            player.preventsDisplaySleepDuringVideoPlayback = false
            if player.timeControlStatus == .paused, player.rate == 0 {
                releaseSession()
            }
        }
    }

    /// Call when playback reaches the end while the player view may remain mounted.
    func didEndPlayback(_ player: AVPlayer) {
        player.preventsDisplaySleepDuringVideoPlayback = false
        if current === player {
            releaseSession()
        }
    }

    /// Call after pausing or when playback ended / the view went away.
    func didStop(_ player: AVPlayer) {
        player.preventsDisplaySleepDuringVideoPlayback = false
        guard current === player else { return }
        statusObservation = nil
        current = nil
        releaseSession()
    }

    /// Pauses any active reader/pin video and deactivates the audio session when backgrounding or interrupted.
    func pauseForBackground() {
        if let current {
            current.preventsDisplaySleepDuringVideoPlayback = false
            current.pause()
        }
        releaseSession()
    }

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        audioSessionActive = true
    }

    private func releaseSession() {
        guard audioSessionActive else { return }
        audioSessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// An embedded video: 16:9 poster with a play button; tapping fetches the stream and plays it in place
/// (the system controls include full screen). Pauses when scrolled away. In long-image export it is
/// drawn as a still poster card.
struct ReaderVideoView: View {
    var videoID: String
    var title: String
    var poster: URL?
    var theme: ReaderTheme

    @Environment(\.zhihu) private var zhihu
    @Environment(\.readerContentRef) private var contentRef
    @Environment(\.readerExport) private var export
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var isLoading = false
    @State private var failure: String?
    @State private var playTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    posterView
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if !title.isEmpty, title != "视频" {
                Text(title)
                    .font(Typo.sans(12.5))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(2)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            playTask?.cancel()
            playTask = nil
            isLoading = false
            if let player {
                player.preventsDisplaySleepDuringVideoPlayback = false
                player.pause()
                ReaderVideoCoordinator.shared.pauseForBackground()
            }
        }
        .onDisappear {
            playTask?.cancel()
            playTask = nil
            isLoading = false
            if let player {
                player.preventsDisplaySleepDuringVideoPlayback = false
                player.pause()
                player.replaceCurrentItem(with: nil)
                ReaderVideoCoordinator.shared.didStop(player)
                self.player = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            if let player, (note.object as? AVPlayerItem) === player.currentItem {
                ReaderVideoCoordinator.shared.didEndPlayback(player)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("视频：\(title)")
    }

    private var posterView: some View {
        ZStack {
            if let poster {
                ReaderRemoteImage(url: poster, placeholder: theme.hairline.opacity(0.45))
            }
            Color.black.opacity(0.18)
            if export == nil {
                Button(action: play) {
                    Group {
                        if isLoading {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                                .offset(x: 2)
                        }
                    }
                    .frame(width: 58, height: 58)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
                .accessibilityLabel("播放视频")
            } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.white.opacity(0.9))
            }
            if let failure {
                VStack {
                    Spacer()
                    Text(failure)
                        .font(Typo.sans(12))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(.bottom, 10)
                }
            }
        }
    }

    private func play() {
        guard !isLoading else { return }
        isLoading = true
        failure = nil
        let ref = contentRef
        playTask = Task {
            defer { isLoading = false }
            do {
                let url = try await zhihu.videoPlayURL(videoID: videoID,
                                                       contentID: ref?.id ?? "",
                                                       contentType: ref?.kind == .article ? "article" : "answer")
                // The view may have gone away while the URL was being fetched.
                guard !Task.isCancelled, scenePhase == .active else { return }
                let player = AVPlayer(url: url)
                player.preventsDisplaySleepDuringVideoPlayback = false
                self.player = player
                ReaderVideoCoordinator.shared.willPlay(player)
                player.play()
            } catch {
                if !Task.isCancelled { failure = "播放失败，点按重试" }
            }
        }
    }
}
