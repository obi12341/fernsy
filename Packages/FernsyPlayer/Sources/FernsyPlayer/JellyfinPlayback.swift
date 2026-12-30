import CFFShim
import Combine
import FernsyCore
import Foundation
import VideoToolbox

/// Plays one Jellyfin film or episode in the player engine: direct play from the original file
/// when Fernsy can play it, otherwise (or when opening fails) a progressive transcode by the
/// server. Reports start, progress and stop to Jellyfin.
@MainActor
public final class JellyfinPlayback: ObservableObject {
    public enum Method { case direct, transcode }

    public let item: JFItem
    @Published public private(set) var nextEpisode: JFItem? {
        didSet { refreshCard() }
    }
    /// The next-episode card (at the final credits or the end), nil while none shows.
    @Published public private(set) var card: NextCardState?
    /// When the next episode starts (the countdown), nil while none runs.
    @Published public private(set) var autoplayAt: Date?
    /// The card was closed for this item (Watch Credits, Cancel, Back): no card again at the end.
    @Published public private(set) var autoplayCancelled = false
    /// The intro or recap playing now, while its skip button shows.
    @Published public private(set) var activeSkip: SegmentMarks.Skip?
    /// Automatic skipping just jumped over this part (shown for a few seconds).
    @Published public private(set) var skippedNotice: SegmentMarks.SkipKind?
    /// Starts an episode in the app's player: Play Now, Continue Watching and the countdown.
    public var playItem: ((JFItem) -> Void)?
    /// Episodes the countdown started in a row without input, across playbacks (one player per app).
    public static var streak = AutoplayStreak(limit: stillWatchingLimit)
    private var tracker = SegmentTracker()
    private var autoplayTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    public private(set) var method: Method = .direct
    public static let autoplayDelay: TimeInterval = 10

    private let store: JellyfinStore
    private let engine: PlayerEngine
    private let source: JFMediaSource
    /// A downloaded item's file (jellyfin-offline-downloads design E): played from the device,
    /// with the stored subtitles and segments.
    public let localFile: URL?
    public var isDownloaded: Bool { localFile != nil }
    private var playSessionId: String?
    /// Jellyfin stream indices of the current choice (nil audio = the player's default).
    private var audioIndex: Int?
    public private(set) var subtitleIndex: Int?
    private var fellBack = false
    /// Text subtitles fetched from the server, kept for stream restarts.
    private var loadedCues: (index: Int, cues: [SubtitleCue])?
    private var reportedStart = false
    /// The end was reported as a stop; closing the player does not report again.
    private var endReported = false
    private var stopped = false
    private var timer: Timer?
    private var observers: Set<AnyCancellable> = []

    /// Container of the progressive transcode.
    public static var transcodeContainer = "mkv"
    /// Track ids for files the stream does not contain: external text and bitmap subtitles.
    private static let externalTextBase: Int32 = 10_000
    private static let externalBitmapBase: Int32 = 20_000

    private init(item: JFItem, source: JFMediaSource, store: JellyfinStore, engine: PlayerEngine, localFile: URL? = nil) {
        self.item = item
        self.source = source
        self.store = store
        self.engine = engine
        self.localFile = localFile
    }

    private static var stillWatchingLimit: Int {
        #if DEBUG
        // JF_TESTSTILLWATCHING=<n>: ask after n auto-started episodes.
        if let n = ProcessInfo.processInfo.environment["JF_TESTSTILLWATCHING"].flatMap(Int.init) { return n }
        #endif
        return 3
    }

    /// Details (and segments) of the next episode loaded while its card showed, by item id.
    private static var prefetched: [String: (at: Date, segments: [JFMediaSegment]?)] = [:]
    private static let prefetchLifetime: TimeInterval = 120

    /// Loads the item's media information and prepares playback.
    public static func make(itemId: String, store: JellyfinStore, engine: PlayerEngine) async -> JellyfinPlayback? {
        // A download plays from the device, online too: its stored item describes the file.
        if let downloads = store.downloads, var stored = downloads.storedItem(itemId), let source = stored.mediaSources?.first,
           let file = downloads.mediaURL(itemId), FileManager.default.fileExists(atPath: file.path) {
            if let fresh = store.details[itemId]?.userData { stored.userData = fresh }
            AppLog.info(.jellyfin, "playing the download of \(itemId.prefix(8)) (\(downloads.download(for: itemId)?.quality.rawValue ?? "?"))")
            return JellyfinPlayback(item: stored, source: source, store: store, engine: engine, localFile: file)
        }
        if let entry = prefetched[itemId], Date().timeIntervalSince(entry.at) < prefetchLifetime, store.details[itemId] != nil {
            AppLog.detail(.jellyfin, "using the prefetched details of the next episode")
        } else {
            await store.loadDetail(itemId)
        }
        guard let item = store.details[itemId], let source = item.mediaSources?.first else { return nil }
        return JellyfinPlayback(item: item, source: source, store: store, engine: engine)
    }

    private var streams: [JFMediaStream] { source.mediaStreams ?? [] }

    /// Jellyfin numbers external files first and the file's own streams after them; FFmpeg
    /// numbers only the file's streams, from 0. The n-th embedded stream is FFmpeg stream n.
    private var embeddedIndices: [Int] { streams.filter { $0.isExternal != true }.compactMap(\.index).sorted() }

    private func jellyfinIndex(ofStream id: Int32) -> Int? {
        let embedded = embeddedIndices
        return embedded.indices.contains(Int(id)) ? embedded[Int(id)] : nil
    }

    private func streamId(ofJellyfin index: Int) -> Int32? {
        embeddedIndices.firstIndex(of: index).map(Int32.init)
    }
    private var mediaSourceId: String { source.id ?? item.id }
    private var duration: Double? { (source.runTimeTicks ?? item.runTimeTicks).map(JellyfinTicks.seconds) }

    // MARK: Decision

    /// Why Fernsy cannot play the original itself, or nil.
    public var transcodeReason: String? { JellyfinPlayability.transcodeReason(source) }

    // MARK: Start and stop

    /// The language rules over all of the item's streams, external files included (the player
    /// only sees the file's own streams). Sets the Jellyfin indices the playback starts with.
    private func chooseTracks() {
        let audio = streams.filter { $0.type == "Audio" }.compactMap { s in s.index.map { s.track(id: Int32($0)) } }
        let subtitles = streams.filter { $0.type == "Subtitle" }.compactMap { s in s.index.map { s.track(id: Int32($0)) } }
        let choice = TrackChooser.choose(audio: audio, subtitles: subtitles, preferences: engine.trackPreferences)
        audioIndex = choice.audio.map(Int.init)
        subtitleIndex = choice.subtitle.map(Int.init)
        AppLog.detail(.jellyfin, "tracks: audio \(audioIndex.map(String.init) ?? "-"), subtitle \(subtitleIndex.map(String.init) ?? "-")")
    }

    public func start(at position: Double) {
        observeEngine()
        chooseTracks()
        if localFile != nil {
            startLocal(at: position)
        } else if let reason = transcodeReason {
            AppLog.info(.jellyfin, "transcode: \(reason)")
            startTranscode(at: position)
        } else if let subtitleIndex, let stream = streams.first(where: { $0.index == subtitleIndex }),
                  stream.isExternal == true, stream.isTextSubtitleStream != true {
            // An external bitmap file only reaches the picture as a burn-in.
            startTranscode(at: position)
        } else {
            startDirect(at: position)
        }
        #if DEBUG
        if let delay = ProcessInfo.processInfo.environment["JF_TESTRECOVER"].flatMap(Double.init) {
            // JF_TESTRECOVER=<s>: the stream "fails" with HTTP 401 after <s> seconds (recovery path).
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                debugLog("[test] simulated HTTP 401, recovering: \(self?.recover(from: "Server responded with HTTP 401") ?? false)")
            }
        }
        #endif
        if item.type == "Episode", let seriesId = item.seriesId {
            let store = store, itemId = item.id, local = localFile != nil
            Task {
                do {
                    nextEpisode = try await store.call { client, userId in try await client.nextEpisode(userId: userId, seriesId: seriesId, after: itemId) }
                } catch {
                    // Offline: only a next episode that is downloaded too (jellyfin-downloads).
                    guard local else { return }
                    nextEpisode = store.downloads?.nextDownloadedEpisode(after: itemId).flatMap { store.downloads?.storedItem($0.id) }
                }
            }
        }
        if item.type == "Episode" { loadSegments() }
    }

    // MARK: Segments

    /// The episode's segments (or the test list), turned into marks; never delays the stream.
    private func loadSegments() {
        tracker.skipping = SegmentPreferences.settings.skipping
        let store = store, itemId = item.id, chapters = item.chapters ?? [], runtime = duration
        let cached = Self.prefetched.removeValue(forKey: itemId)?.segments
        Task {
            var segments: [JFMediaSegment]
            #if DEBUG
            let test = ProcessInfo.processInfo.environment["JF_TESTSEGMENTS"]
            #else
            let test: String? = nil
            #endif
            if let test {
                segments = JFMediaSegment.parseTestList(test)
            } else if localFile != nil {
                segments = store.downloads?.storedSegments(itemId) ?? []
            } else if let cached {
                segments = cached
            } else {
                segments = (try? await store.call { client, _ in try await client.mediaSegments(itemId: itemId) }) ?? []
            }
            guard !stopped else { return }
            let marks = SegmentMarks.make(segments: segments, chapters: chapters, runtime: runtime)
            AppLog.info(.jellyfin, "segments: \(segments.count), skips \(marks.skips.map { "\($0.kind.rawValue) \(Int($0.start))-\(Int($0.end))" }.joined(separator: " ")), "
                        + "credits \(marks.credits.map { "\(Int($0.start)) s\($0.reachesEnd ? "" : " (more follows)")" } ?? "-")")
            handle(tracker.setMarks(marks), at: engine.progress.position)
            publishSkip()
        }
    }

    private func positionChanged(_ position: Double) {
        guard !stopped else { return }
        handle(tracker.update(position: position), at: position)
        publishSkip()
    }

    private func publishSkip() {
        if activeSkip != tracker.activeSkip { activeSkip = tracker.activeSkip }
    }

    /// `position`: the new one (the progress still holds the old value while it publishes).
    private func handle(_ events: [SegmentTracker.Event], at position: Double) {
        for event in events {
            switch event {
            case .enteredCredits:
                AppLog.info(.jellyfin, "credits at \(Int(position)) s")
                refreshCard()
            case .leftCredits:
                if !endReported { autoplayCancelled = false }
                refreshCard()
            case .autoSkip(let kind, let end):
                AppLog.info(.jellyfin, "skipped the \(kind.rawValue) automatically to \(Int(end)) s")
                engine.seek(to: end)
                showNotice(kind)
            }
        }
    }

    private func showNotice(_ kind: SegmentMarks.SkipKind) {
        skippedNotice = kind
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.skippedNotice = nil
        }
    }

    /// Skip Intro / Skip Recap: on to the end of the part.
    public func skipSegment() {
        guard let skip = activeSkip, !stopped else { return }
        Self.streak.userInput()
        AppLog.info(.jellyfin, "skip \(skip.kind.rawValue) to \(Int(skip.end)) s")
        engine.seek(to: skip.end)
    }

    /// Any input in the player: the still-watching count starts again.
    public static func noteUserInput() {
        streak.userInput()
    }

    // MARK: Next episode

    /// Decides the card and its countdown from the current state.
    private func refreshCard() {
        guard !stopped else { return }
        let state = NextCardState.decide(hasNext: nextEpisode != nil, ended: endReported, inCredits: tracker.inCredits,
                                         creditsReachEnd: tracker.marks.credits?.reachesEnd ?? true, dismissed: autoplayCancelled,
                                         autoplay: SegmentPreferences.settings.autoplayNext, stillWatchingDue: Self.streak.isDue)
        if card != state {
            card = state
            if let state {
                AppLog.info(.jellyfin, "next-episode card (\(state.reason == .credits ? "credits" : "end"))"
                            + (state.counts ? ", countdown" : state.asksStillWatching ? ", still watching?" : ", no countdown"))
            }
        }
        if state?.counts == true {
            if autoplayAt == nil { scheduleAutoplay() }
        } else if autoplayAt != nil {
            autoplayAt = nil
            autoplayTask?.cancel()
        }
        if state != nil { prefetchNext() }
    }

    private func scheduleAutoplay() {
        let at = Date().addingTimeInterval(Self.autoplayDelay)
        autoplayAt = at
        autoplayTask?.cancel()
        autoplayTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.autoplayDelay))
            guard !Task.isCancelled, let self, self.autoplayAt == at else { return }
            self.startNext(automatic: true)
        }
    }

    /// Play Now and Continue Watching.
    public func playNext() {
        startNext(automatic: false)
    }

    private func startNext(automatic: Bool) {
        guard let next = nextEpisode, !stopped else { return }
        if automatic { Self.streak.autoStarted() } else { Self.streak.userInput() }
        autoplayAt = nil
        autoplayTask?.cancel()
        AppLog.info(.jellyfin, "next episode \(automatic ? "by the countdown" : "by the user") (\(Self.streak.count) in a row)")
        playItem?(next)
    }

    /// While the card shows: the next episode's details and segments, so it starts at once.
    private func prefetchNext() {
        guard let next = nextEpisode, Self.prefetched[next.id] == nil else { return }
        Self.prefetched[next.id] = (Date(), nil)
        let store = store, id = next.id
        Task {
            await store.loadDetail(id)
            let segments = try? await store.call { client, _ in try await client.mediaSegments(itemId: id) }
            Self.prefetched[id] = (Date(), segments)
            AppLog.detail(.jellyfin, "prefetched next episode")
        }
    }

    public func stop() {
        guard !stopped else { return }
        stopped = true
        timer?.invalidate()
        observers.removeAll()
        autoplayTask?.cancel()
        noticeTask?.cancel()
        let leavingInCredits = !endReported && tracker.inCredits && item.type == "Episode"
        if leavingInCredits {
            // Below the server's played threshold the stop alone leaves it partly watched.
            let item = item, store = store, position = engine.progress.position
            let send = sender(.stopped, position: position)
            let local = localFile != nil
            Task {
                await send()
                if local && store.isOffline {
                    store.recordOfflinePlayback(itemId: item.id, positionSeconds: position, played: true)
                } else {
                    await store.setPlayed(item, true)
                }
                AppLog.info(.jellyfin, "left in the credits at \(Int(position)) s: marked as played")
            }
        } else if !endReported {
            let ended = engine.status == .ended
            report(.stopped, position: ended ? (duration ?? engine.progress.position) : engine.progress.position)
        }
        if method == .transcode {
            let session = playSessionId, store = store
            Task { try? await store.call { client, _ in try await client.stopTranscode(playSessionId: session) } }
        }
        let store = store, id = item.id
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            await store.refreshAfterPlayback(id)
        }
    }

    /// A download: the file through the same hooks as a direct play, nothing to fall back to.
    private func startLocal(at position: Double) {
        guard let localFile else { return }
        method = .direct
        var external = ExternalPlayback()
        external.contactsProvider = false
        external.methodLabel = String(localized: "Downloaded (on this device)", bundle: .module)
        external.selectSubtitle = { [weak self] track in self?.selectSubtitle(track) ?? false }
        external.onOpened = { [weak self] in self?.tracksOpened() }
        let embeddedSubtitle = subtitleIndex.flatMap { index in streams.first { $0.index == index && $0.isExternal != true } }
        external.tracks = .explicit(audio: audioIndex.flatMap(streamId(ofJellyfin:)),
                                    subtitle: embeddedSubtitle?.index.flatMap(streamId(ofJellyfin:)))
        external.selectAudio = { [weak self] track in
            guard let self else { return false }
            self.audioIndex = self.jellyfinIndex(ofStream: track.id)
            self.report(.progress)
            return false
        }
        engine.load(url: localFile, isLive: false, startAt: position, external: external)
    }

    private func startDirect(at position: Double) {
        guard var url = store.client?.directStreamURL(itemId: item.id, mediaSourceId: mediaSourceId) else { return }
        #if DEBUG
        // Tests the fallback: the altered path answers 404, so opening fails.
        if ProcessInfo.processInfo.environment["JF_BREAKDIRECT"] == "1", !fellBack,
           var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.path += "-broken"
            url = c.url ?? url
        }
        #endif
        method = .direct
        var external = ExternalPlayback()
        external.contactsProvider = false
        external.methodLabel = String(localized: "Direct (original file)", bundle: .module)
        external.onFailedBeforeStart = { [weak self] message in
            guard let self, !self.fellBack else { return false }
            self.fellBack = true
            AppLog.warning(.jellyfin, "direct play failed (\(message)), falling back to a transcode")
            self.startTranscode(at: position)
            return true
        }
        external.selectSubtitle = { [weak self] track in self?.selectSubtitle(track) ?? false }
        external.onOpened = { [weak self] in self?.tracksOpened() }
        external.onFailedAfterStart = { [weak self] message in self?.recover(from: message) ?? false }
        let embeddedSubtitle = subtitleIndex.flatMap { index in streams.first { $0.index == index && $0.isExternal != true } }
        external.tracks = .explicit(audio: audioIndex.flatMap(streamId(ofJellyfin:)),
                                    subtitle: embeddedSubtitle?.index.flatMap(streamId(ofJellyfin:)))
        external.selectAudio = { [weak self] track in
            guard let self else { return false }
            self.audioIndex = self.jellyfinIndex(ofStream: track.id)
            self.report(.progress)
            return false
        }
        engine.load(url: url, isLive: false, startAt: position, external: external)
    }

    private func startTranscode(at position: Double) {
        guard store.session != nil else { return }
        let store = store
        method = .transcode
        let previous = playSessionId
        // Text subtitles are shown by the player (from the server's SRT); only bitmap ones are burnt in.
        let burnIn = subtitleIndex.flatMap { index in streams.first { $0.index == index } }.map { $0.isTextSubtitleStream != true } ?? false
        // Strong on purpose: the task outlives a stopped playback long enough to stop the
        // transcode it started on the server; the callbacks below stay weak.
        Task { [self] in
            if previous != nil { try? await store.call { client, _ in try await client.stopTranscode(playSessionId: previous) } }
            do {
                let itemId = item.id, sourceId = mediaSourceId, audio = audioIndex, subtitle = burnIn ? subtitleIndex : nil
                let result = try await store.call { client, userId in
                    try await client.transcode(userId: userId, itemId: itemId, mediaSourceId: sourceId, startSeconds: position,
                                               audioIndex: audio, subtitleIndex: subtitle, container: Self.transcodeContainer)
                }
                guard !stopped else {
                    try? await store.call { client, _ in try await client.stopTranscode(playSessionId: result.playSessionId) }
                    return
                }
                playSessionId = result.playSessionId
                var external = ExternalPlayback(timelineOffset: position, duration: duration)
                external.contactsProvider = false
                external.methodLabel = String(localized: "Transcoding (Jellyfin)", bundle: .module)
                external.restartAt = { [weak self] target in self?.startTranscode(at: target) }
                external.selectAudio = { [weak self] track in
                    guard let self else { return true }
                    self.audioIndex = Int(track.id)
                    self.startTranscode(at: self.engine.progress.position)
                    return true
                }
                external.selectSubtitle = { [weak self] track in self?.selectSubtitle(track) ?? true }
                external.onOpened = { [weak self] in self?.tracksOpened() }
                external.onFailedAfterStart = { [weak self] message in self?.recover(from: message) ?? false }
                external.tracks = .explicit(audio: nil, subtitle: nil)
                engine.load(url: result.url, isLive: false, startAt: 0, external: external)
            } catch {
                AppLog.error(.jellyfin, "transcode request failed: \(error.localizedDescription)")
                store.lastError = String(localized: "Jellyfin could not transcode the title: \(error.localizedDescription)", bundle: .module)
            }
        }
    }

    // MARK: Tracks

    /// Builds the subtitle menu additions (external files) once the stream is open, and in a
    /// transcode the source's full track lists.
    private func tracksOpened() {
        guard !stopped else { return }
        let externalTracks: [MediaTrack] = streams.filter { $0.type == "Subtitle" && $0.isExternal == true }.compactMap { s in
            guard let index = s.index else { return nil }
            let base = s.isTextSubtitleStream == true ? Self.externalTextBase : Self.externalBitmapBase
            return s.track(id: base + Int32(index), suffix: " · " + String(localized: "external", bundle: .module))
        }
        if method == .direct {
            engine.addSubtitleTracks(externalTracks)
            if audioIndex == nil, let selected = engine.media?.selectedAudio { audioIndex = jellyfinIndex(ofStream: selected) }
        } else {
            let audio = streams.filter { $0.type == "Audio" }.compactMap { s in
                s.index.map { s.track(id: Int32($0)) }
            }
            let subs = streams.filter { $0.type == "Subtitle" && $0.isExternal != true }.compactMap { s in
                s.index.map { s.track(id: Int32($0)) }
            } + externalTracks
            let defaultAudio = streams.first { $0.type == "Audio" && $0.isDefault == true }?.index ?? audio.first.map { Int($0.id) }
            engine.setTracks(audio: audio, subtitles: subs, selectedAudio: (audioIndex ?? defaultAudio).map(Int32.init),
                             selectedSubtitle: currentSubtitleTrackId)
        }
        // A new stream starts without the player's own subtitles: show the fetched ones again,
        // or fetch the chosen text track the stream does not carry (external file, transcode).
        if let subtitleIndex, let trackId = currentSubtitleTrackId,
           let stream = streams.first(where: { $0.index == subtitleIndex }), stream.isTextSubtitleStream == true,
           stream.isExternal == true || method == .transcode {
            loadTextSubtitles(index: subtitleIndex, trackId: trackId)
        }
    }

    private var currentSubtitleTrackId: Int32? {
        guard let subtitleIndex, let stream = streams.first(where: { $0.index == subtitleIndex }) else { return nil }
        if stream.isExternal == true {
            return (stream.isTextSubtitleStream == true ? Self.externalTextBase : Self.externalBitmapBase) + Int32(subtitleIndex)
        }
        // Transcodes list the source's tracks by Jellyfin index, direct play by FFmpeg stream.
        return method == .transcode ? Int32(subtitleIndex) : streamId(ofJellyfin: subtitleIndex)
    }

    /// Returns true when handled here (the engine must not switch the stream's own track).
    private func selectSubtitle(_ track: MediaTrack?) -> Bool {
        guard let track else {
            let wasBurntIn = method == .transcode && burntIn
            subtitleIndex = nil
            if wasBurntIn { startTranscode(at: engine.progress.position); return true }
            report(.progress)
            if method == .transcode {
                engine.clearSubtitleSelection()
                return true
            }
            return false
        }
        let id = track.id
        let jellyfinIndex: Int
        if id >= Self.externalBitmapBase { jellyfinIndex = Int(id - Self.externalBitmapBase) }
        else if id >= Self.externalTextBase { jellyfinIndex = Int(id - Self.externalTextBase) }
        else if method == .transcode { jellyfinIndex = Int(id) }
        else if let index = self.jellyfinIndex(ofStream: id) { jellyfinIndex = index }
        else { return false }
        subtitleIndex = jellyfinIndex
        let stream = streams.first { $0.index == jellyfinIndex }
        let isText = stream?.isTextSubtitleStream == true
        if isText && (stream?.isExternal == true || method == .transcode) {
            loadTextSubtitles(index: jellyfinIndex, trackId: id)
            report(.progress)
            return true
        }
        if !isText && (stream?.isExternal == true || method == .transcode) {
            // Bitmap subtitles the stream does not carry: the server burns them in.
            startTranscode(at: engine.progress.position)
            return true
        }
        report(.progress)
        return false // embedded track of the original file: the player decodes it
    }

    private var burntIn: Bool {
        guard let subtitleIndex, let stream = streams.first(where: { $0.index == subtitleIndex }) else { return false }
        return stream.isTextSubtitleStream != true
    }

    private func loadTextSubtitles(index: Int, trackId: Int32) {
        if let loadedCues, loadedCues.index == index {
            engine.showExternalSubtitles(loadedCues.cues, trackId: trackId)
            return
        }
        let itemId = item.id, sourceId = mediaSourceId, store = store
        let storedFile = localFile != nil ? store.downloads?.subtitleFile(itemId, index: index) : nil
        Task {
            do {
                let srt: String
                if let storedFile {
                    srt = try String(contentsOf: storedFile, encoding: .utf8)
                } else {
                    srt = try await store.call { client, _ in try await client.subtitleSRT(itemId: itemId, mediaSourceId: sourceId, index: index) }
                }
                let cues = SRTParser.parse(srt)
                AppLog.detail(.jellyfin, "subtitles \(index): \(cues.count) cues")
                guard !stopped, subtitleIndex == index else { return }
                loadedCues = (index, cues)
                engine.showExternalSubtitles(cues, trackId: trackId)
            } catch {
                store.lastError = String(localized: "Subtitles could not be loaded: \(error.localizedDescription)", bundle: .module)
            }
        }
    }

    // MARK: Reporting

    private func observeEngine() {
        engine.$status.removeDuplicates().sink { [weak self] status in
            guard let self, !self.stopped else { return }
            if status == .playing && !self.reportedStart {
                self.reportedStart = true
                self.report(.start)
                self.startTimer()
            } else if status == .ended {
                self.reportEnd()
            } else if status == .playing && self.endReported {
                // Played on after the end (seeked back): a new play session on the server.
                self.endReported = false
                self.autoplayCancelled = false
                self.refreshCard()
                self.report(.start)
                AppLog.detail(.jellyfin, "playing again after the end")
            }
        }.store(in: &observers)
        engine.$isPaused.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.report(.progress)
        }.store(in: &observers)
        engine.progress.$position.removeDuplicates().sink { [weak self] position in
            self?.positionChanged(position)
        }.store(in: &observers)
    }

    /// The item played to its end: the server learns it now (played mark, Next Up), not only
    /// when the player closes, and the countdown to the next episode starts.
    private func reportEnd() {
        guard reportedStart, !endReported else { return }
        endReported = true
        report(.stopped, position: duration ?? engine.progress.position)
        AppLog.info(.jellyfin, "ended: stop reported at the end")
        refreshCard()
        #if DEBUG
        // JF_TESTCANCELNEXT=1: the user cancels the countdown right away.
        if ProcessInfo.processInfo.environment["JF_TESTCANCELNEXT"] == "1" { cancelAutoplay() }
        #endif
        let store = store, id = item.id
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            await store.refreshAfterPlayback(id)
        }
    }

    /// Watch Credits, Cancel, Back: the card closes and does not come back for this item.
    public func cancelAutoplay() {
        Self.streak.userInput()
        autoplayCancelled = true
        refreshCard()
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.stopped else { return }
                self.report(.progress)
                if self.method == .transcode, let id = self.playSessionId {
                    let store = self.store
                    Task { try? await store.call { client, _ in try await client.pingTranscode(playSessionId: id) } }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func report(_ event: JellyfinClient.ProgressEvent, position: Double? = nil) {
        let send = sender(event, position: position)
        Task { await send() }
    }

    /// The report with the state of now, to send later (in order with what follows it).
    private func sender(_ event: JellyfinClient.ProgressEvent, position: Double? = nil) -> @MainActor () async -> Void {
        guard store.session != nil, reportedStart || event == .start else { return {} }
        let position = position ?? engine.progress.position
        let item = item.id, source = mediaSourceId, paused = engine.isPaused, transcoding = method == .transcode
        let session = playSessionId, audio = audioIndex, subtitle = subtitleIndex, store = store
        // A download played while the server is unreachable: its state is kept for later
        // (jellyfin-offline-downloads design F). Played from the server's threshold on (90 %), for
        // progress reports too: the last one kept must not undo the end (a report after it).
        let keepsOffline = localFile != nil && event != .start
        let played = endReported || (duration.map { position >= $0 * 0.9 } ?? false)
        // Through the store: a rejected token is renewed and the report sent again.
        return {
            do {
                try await store.call { client, _ in
                    try await client.report(event, itemId: item, mediaSourceId: source, positionSeconds: position, isPaused: paused,
                                            transcoding: transcoding, playSessionId: session, audioIndex: audio, subtitleIndex: subtitle)
                }
            } catch is URLError where keepsOffline {
                store.recordOfflinePlayback(itemId: item, positionSeconds: position, played: played)
            } catch {}
        }
    }

    private var lastRecovery: Date?

    /// The stream broke while playing because the server rejected the token: renew the session
    /// and load again at the same position (at most once per 30 s, so a real outage still fails).
    private func recover(from message: String) -> Bool {
        guard !stopped, message.contains("HTTP 401") || message.contains("HTTP 403"),
              lastRecovery.map({ Date().timeIntervalSince($0) > 30 }) ?? true else { return false }
        lastRecovery = Date()
        let position = engine.progress.position
        Task {
            guard await store.renewSession(), !stopped else {
                engine.reportFailure(String(localized: "The Jellyfin session has expired.", bundle: .module))
                return
            }
            AppLog.warning(.jellyfin, "reloading at \(Int(position)) s after renewing the session")
            if method == .transcode { startTranscode(at: position) } else { startDirect(at: position) }
        }
        return true
    }
}

/// Minimal SRT reader for subtitles delivered by the server.
public enum SRTParser {
    public static func parse(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let timing = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timing].components(separatedBy: "-->")
            guard parts.count == 2, let start = seconds(parts[0]), let end = seconds(parts[1]) else { continue }
            let body = lines[(timing + 1)...].joined(separator: "\n")
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { cues.append(SubtitleCue(start: start, end: end, text: body)) }
        }
        return cues
    }

    private static func seconds(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = s.split(separator: ":")
        guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2].prefix(6)) else { return nil }
        return h * 3600 + m * 60 + sec
    }
}
