import Foundation

/// One Jellyfin film or episode kept on this device (jellyfin-offline-downloads design A).
public struct JellyfinDownload: Codable, Identifiable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case waiting, downloading, downloaded, failed }

    /// The item id.
    public let id: String
    public var quality: JellyfinDownloadQuality
    /// The size the menu showed (exact for an original, an estimate for a smaller version).
    public var expectedBytes: Int64
    /// The finished file's size.
    public var bytes: Int64 = 0
    public var state: State = .waiting
    public var progress: Double = 0
    public var message: String?
    /// From an interrupted transfer of an original (a smaller version starts over).
    public var resumeData: Data?
    /// Waits for the server to be reachable again (the connection was lost), not only for its turn.
    public var waitsForServer = false
    public var addedAt: Date
    public var completedAt: Date?
    /// The media file's extension: the original's container, or `ts` for a smaller version.
    public var mediaExtension: String

    /// For lists without opening the stored item.
    public var name: String
    public var type: String
    public var seriesId: String?
    public var seriesName: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var runTimeTicks: Int64?

    public init(item: JFItem, quality: JellyfinDownloadQuality, expectedBytes: Int64, addedAt: Date = Date()) {
        id = item.id
        self.quality = quality
        self.expectedBytes = expectedBytes
        self.addedAt = addedAt
        mediaExtension = quality == .original ? (item.mediaSources?.first?.container?.split(separator: ",").first.map(String.init) ?? "mkv")
            : JellyfinDownloadQuality.transcodeContainer
        name = item.name
        type = item.type
        seriesId = item.seriesId
        seriesName = item.seriesName
        seasonNumber = item.parentIndexNumber
        episodeNumber = item.indexNumber
        runTimeTicks = item.runTimeTicks
    }

    public var isEpisode: Bool { type == "Episode" }
    public var isFinished: Bool { state == .downloaded }
}

/// What the store needs from the server while a download starts (a protocol, so tests run
/// without one).
@MainActor
public protocol JellyfinDownloadSource: AnyObject {
    /// The item with its media sources and streams.
    func details(_ itemId: String) async throws -> JFItem
    func image(_ url: String) async -> Data?
    /// The poster (films, series) and thumbnail (episodes) URLs of an item.
    func posterURL(_ item: JFItem) -> String?
    func thumbURL(_ item: JFItem) -> String?
    func subtitle(itemId: String, mediaSourceId: String, index: Int) async throws -> String
    func segments(_ itemId: String) async throws -> [JFMediaSegment]
    func mediaRequest(item: JFItem, source: JFMediaSource, quality: JellyfinDownloadQuality, audioIndex: Int?) async throws -> URLRequest
    /// After a 401: a new token (the transfer then starts again with it).
    func renewSession() async -> Bool
}

/// Downloads of Jellyfin films and episodes on the Mac, iPhone and iPad
/// (jellyfin-offline-downloads): one directory per account, one transfer at a time in a
/// background session, sidecars (item, images, subtitles, segments) before the media file, kept
/// outside backups until the user removes them or signs out.
@MainActor
@Observable
public final class JellyfinDownloads {
    public private(set) var downloads: [JellyfinDownload] = []
    /// The stored items (with the media source that describes the file) and their series.
    public private(set) var items: [String: JFItem] = [:]
    public private(set) var seriesItems: [String: JFItem] = [:]

    public struct NotEnoughSpace: Error, Equatable {
        public let needed: Int64
        public let free: Int64
    }

    /// Kept free besides a download, as for cloud downloads.
    public static let spaceMargin: Int64 = 1 << 30

    /// The server refused the download (403): the account may not download (design G).
    @ObservationIgnored public var onRefused: (() -> Void)?

    @ObservationIgnored public let directory: URL
    @ObservationIgnored private let transfer: CloudDownloadTransfer
    /// Held strongly: the live source holds the Jellyfin store only weakly.
    @ObservationIgnored private let source: JellyfinDownloadSource?
    @ObservationIgnored private let freeSpace: () -> Int64?
    @ObservationIgnored private let chooseAudio: ([JFMediaStream]) -> Int?
    @ObservationIgnored private var starting = false

    public init(directory: URL, transfer: CloudDownloadTransfer, source: JellyfinDownloadSource?,
                freeSpace: @escaping () -> Int64? = { nil }, chooseAudio: @escaping ([JFMediaStream]) -> Int? = { _ in nil }) {
        self.directory = directory
        self.transfer = transfer
        self.source = source
        self.freeSpace = freeSpace
        self.chooseAudio = chooseAudio
        if let data = try? Data(contentsOf: indexURL), let saved = try? JSONDecoder().decode([JellyfinDownload].self, from: data) {
            downloads = saved
        }
        loadItems()
        transfer.onEvent = { [weak self] event in self?.handle(event) }
    }

    // MARK: Places

    /// Application Support/Fernsy/JellyfinDownloads (the Mac's container, the iOS app's sandbox);
    /// `JF_DOWNLOADS_DIR` in debug runs.
    public static var root: URL {
        #if DEBUG
        if let path = ProcessInfo.processInfo.environment["JF_DOWNLOADS_DIR"] { return URL(filePath: path, directoryHint: .isDirectory) }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "Fernsy/JellyfinDownloads", directoryHint: .isDirectory)
    }

    public static func directory(for session: JFSession) -> URL { root.appending(path: session.cacheKey, directoryHint: .isDirectory) }

    /// Sign-out: the account's downloads go (jellyfin-downloads "Downloads end with the sign-out").
    public static func removeAccount(_ session: JFSession) {
        try? FileManager.default.removeItem(at: directory(for: session))
    }

    public func itemDirectory(_ id: String) -> URL { directory.appending(path: id, directoryHint: .isDirectory) }
    public func mediaURL(_ id: String) -> URL? {
        download(for: id).map { itemDirectory(id).appending(path: "media.\($0.mediaExtension)") }
    }
    public func posterFile(_ id: String) -> URL { itemDirectory(id).appending(path: "poster.jpg") }
    public func thumbFile(_ id: String) -> URL { itemDirectory(id).appending(path: "thumb.jpg") }
    public func subtitleFile(_ id: String, index: Int) -> URL { itemDirectory(id).appending(path: "subtitles/\(index).srt") }
    private func itemFile(_ id: String) -> URL { itemDirectory(id).appending(path: "item.json") }
    private func seriesFile(_ id: String) -> URL { itemDirectory(id).appending(path: "series.json") }
    private func segmentsFile(_ id: String) -> URL { itemDirectory(id).appending(path: "segments.json") }
    private var indexURL: URL { directory.appending(path: "downloads.json") }

    // MARK: Lookups

    public func download(for id: String) -> JellyfinDownload? { downloads.first { $0.id == id } }
    public func isDownloaded(_ id: String) -> Bool { download(for: id)?.state == .downloaded }
    public var finished: [JellyfinDownload] { downloads.filter(\.isFinished) }
    public var pending: [JellyfinDownload] { downloads.filter { !$0.isFinished } }
    /// Bytes the finished downloads take.
    public var usedBytes: Int64 { finished.reduce(0) { $0 + $1.bytes } }

    /// The stored item of a finished download, with the media source that describes its file.
    public func storedItem(_ id: String) -> JFItem? { isDownloaded(id) ? items[id] : nil }

    public func storedSegments(_ id: String) -> [JFMediaSegment] {
        (try? Data(contentsOf: segmentsFile(id))).flatMap { try? JSONDecoder().decode([JFMediaSegment].self, from: $0) } ?? []
    }

    /// The next downloaded episode of the same series after `id`, by season and episode number
    /// (the next-episode card offline, design E).
    public func nextDownloadedEpisode(after id: String) -> JellyfinDownload? {
        guard let current = download(for: id), let series = current.seriesId else { return nil }
        let key = { (d: JellyfinDownload) in (d.seasonNumber ?? 0, d.episodeNumber ?? 0) }
        return finished.filter { $0.seriesId == series && $0.id != id && key($0) > key(current) }.min { key($0) < key($1) }
    }

    // MARK: Adding

    /// Queues a film or an episode with one quality. Refused without its size plus the margin.
    public func add(_ item: JFItem, quality: JellyfinDownloadQuality, expectedBytes: Int64) throws {
        guard download(for: item.id) == nil else { return }
        try checkSpace(adding: expectedBytes)
        downloads.append(JellyfinDownload(item: item, quality: quality, expectedBytes: expectedBytes))
        AppLog.info(.jellyfin, "download of \(item.id.prefix(8)) queued (\(quality.rawValue), about \(expectedBytes) bytes)")
        save()
        startNext()
    }

    /// A season: its episodes in episode order, those already queued or downloaded skipped. The
    /// space check covers the whole season. Returns how many were queued.
    @discardableResult
    public func addSeason(_ episodes: [JFItem], quality: JellyfinDownloadQuality, expectedBytes: (JFItem) -> Int64) throws -> Int {
        let missing = episodes.filter { download(for: $0.id) == nil }
            .sorted { ($0.parentIndexNumber ?? 0, $0.indexNumber ?? 0) < ($1.parentIndexNumber ?? 0, $1.indexNumber ?? 0) }
        guard !missing.isEmpty else { return 0 }
        try checkSpace(adding: missing.reduce(0) { $0 + expectedBytes($1) })
        for episode in missing {
            downloads.append(JellyfinDownload(item: episode, quality: quality, expectedBytes: expectedBytes(episode)))
        }
        AppLog.info(.jellyfin, "season download queued: \(missing.count) episodes (\(quality.rawValue))")
        save()
        startNext()
        return missing.count
    }

    private func checkSpace(adding bytes: Int64) throws {
        let waiting = pending.reduce(0) { $0 + max(0, $1.expectedBytes - Int64(Double($1.expectedBytes) * $1.progress)) }
        if let free = freeSpace(), free < waiting + bytes + Self.spaceMargin {
            throw NotEnoughSpace(needed: bytes + Self.spaceMargin, free: max(0, free - waiting))
        }
    }

    // MARK: Removing

    /// Cancels a download, or removes a finished one, with its files.
    public func remove(_ id: String) {
        guard let entry = download(for: id) else { return }
        if entry.state == .downloading { transfer.cancel(id: id) }
        downloads.removeAll { $0.id == id }
        items[id] = nil
        try? FileManager.default.removeItem(at: itemDirectory(id))
        save()
        AppLog.info(.jellyfin, "download of \(id.prefix(8)) removed")
        startNext()
    }

    public func removeSeason(seriesId: String, season: Int?) {
        for entry in downloads where entry.seriesId == seriesId && entry.seasonNumber == season { remove(entry.id) }
    }

    public func removeAll() {
        for entry in downloads { remove(entry.id) }
    }

    /// Every transfer stops (sign-out); the files are removed by `removeAccount`.
    public func cancelAll() {
        for entry in downloads where entry.state == .downloading { transfer.cancel(id: entry.id) }
        downloads = []
        items = [:]
        seriesItems = [:]
    }

    /// A failed download, again.
    public func retry(_ id: String) {
        update(id) { $0.state = .waiting; $0.message = nil; $0.waitsForServer = false }
        save()
        startNext()
    }

    // MARK: Continuing

    /// Launch, server reachable again, foreground: downloads the system no longer runs and those
    /// that waited for the server continue.
    public func resume() async {
        let running = await transfer.running()
        for index in downloads.indices {
            // The system still transfers it (the app was closed meanwhile): it stays the running one.
            if running.contains(downloads[index].id) && [.waiting, .downloading].contains(downloads[index].state) {
                downloads[index].state = .downloading
            } else if downloads[index].state == .downloading {
                downloads[index].state = .waiting
                if downloads[index].quality != .original { downloads[index].resumeData = nil; downloads[index].progress = 0 }
            }
            downloads[index].waitsForServer = false
        }
        save()
        startNext()
    }

    // MARK: Transfer

    private func startNext() {
        guard !starting, !downloads.contains(where: { $0.state == .downloading }),
              let next = downloads.first(where: { $0.state == .waiting && !$0.waitsForServer }) else { return }
        starting = true
        update(next.id) { $0.state = .downloading }
        save()
        Task {
            defer { starting = false }
            do {
                let request = try await prepare(next)
                guard download(for: next.id)?.state == .downloading else { return }
                transfer.start(id: next.id, request: request, resumeData: download(for: next.id)?.resumeData)
                AppLog.info(.jellyfin, "downloading \(next.id.prefix(8)) (\(next.quality.rawValue))")
            } catch {
                failed(next.id, error: error)
            }
        }
    }

    /// The sidecars (once), then the request for the media file.
    private func prepare(_ entry: JellyfinDownload) async throws -> URLRequest {
        guard let source else { throw JellyfinError.unauthorized }
        try FileManager.default.createDirectory(at: itemDirectory(entry.id), withIntermediateDirectories: true)
        try protect(directory)
        let item = try await source.details(entry.id)
        guard let media = item.mediaSources?.first else { throw JellyfinError.http(404) }
        let audio = entry.quality == .original ? nil : chooseAudio(media.mediaStreams ?? [])
        if !FileManager.default.fileExists(atPath: itemFile(entry.id).path) {
            try await writeSidecars(item, media: media, quality: entry.quality, audioIndex: audio, source: source)
        }
        return try await source.mediaRequest(item: item, source: media, quality: entry.quality, audioIndex: audio)
    }

    private func writeSidecars(_ item: JFItem, media: JFMediaSource, quality: JellyfinDownloadQuality, audioIndex: Int?,
                               source: JellyfinDownloadSource) async throws {
        let id = item.id
        // Text subtitles the file does not hold: external ones for the original, all for a
        // smaller version (its stream has none).
        let streams = media.mediaStreams ?? []
        let texts = streams.filter { $0.type == "Subtitle" && $0.isTextSubtitleStream == true && (quality != .original || $0.isExternal == true) }
        var stored: [(JFMediaStream, String)] = []
        for stream in texts {
            guard let index = stream.index else { continue }
            if let text = try? await source.subtitle(itemId: id, mediaSourceId: media.id ?? id, index: index) { stored.append((stream, text)) }
        }
        let fileSource = quality == .original ? Self.originalSource(media, subtitles: stored.map(\.0))
            : Self.smallerSource(media, audioIndex: audioIndex, subtitles: stored.map(\.0))
        // The subtitle files carry the index the stored source gives them.
        let indexOf = Dictionary(fileSource.renumbered.map { ($0.old, $0.new) }, uniquingKeysWith: { a, _ in a })
        for (stream, text) in stored {
            guard let old = stream.index, let new = indexOf[old] else { continue }
            try write(Data(text.utf8), to: subtitleFile(id, index: new))
        }
        let segments = (try? await source.segments(id)) ?? []
        try write(try JSONEncoder().encode(segments), to: segmentsFile(id))
        if let url = source.posterURL(item), let data = await source.image(url) { try write(data, to: posterFile(id)) }
        if item.type == "Episode", let url = source.thumbURL(item), let data = await source.image(url) { try write(data, to: thumbFile(id)) }
        if let seriesId = item.seriesId, seriesItems[seriesId] == nil, let series = try? await source.details(seriesId) {
            try write(try JSONEncoder().encode(series), to: seriesFile(id))
            seriesItems[seriesId] = series
        }
        var storedItem = item
        storedItem.mediaSources = [fileSource.source]
        try write(try JSONEncoder().encode(storedItem), to: itemFile(id))
        items[id] = storedItem
    }

    /// The original as the server describes it, with the stored external subtitles kept and the
    /// others (image files Fernsy does not store) left out.
    static func originalSource(_ media: JFMediaSource, subtitles: [JFMediaStream]) -> (source: JFMediaSource, renumbered: [(old: Int, new: Int)]) {
        let keep = Set(subtitles.compactMap(\.index))
        let streams = (media.mediaStreams ?? []).filter { $0.isExternal != true || keep.contains($0.index ?? -1) }
        let source = JFMediaSource(id: media.id, name: media.name, container: media.container, mediaStreams: streams,
                                   runTimeTicks: media.runTimeTicks, size: media.size, bitrate: media.bitrate)
        return (source, streams.compactMap(\.index).map { ($0, $0) })
    }

    /// A smaller version's file: Jellyfin's numbering with the external files first (the stored
    /// subtitles), then the file's own streams in its order (video, the one audio track), so
    /// playback maps tracks as for any Jellyfin item (design C).
    static func smallerSource(_ media: JFMediaSource, audioIndex: Int?, subtitles: [JFMediaStream]) -> (source: JFMediaSource, renumbered: [(old: Int, new: Int)]) {
        let streams = media.mediaStreams ?? []
        let video = streams.first { $0.type == "Video" }
        let audio = streams.first { $0.type == "Audio" && (audioIndex == nil || $0.index == audioIndex) } ?? streams.first { $0.type == "Audio" }
        var result: [JFMediaStream] = []
        var renumbered: [(old: Int, new: Int)] = []
        for subtitle in subtitles {
            let s = JFMediaStream(type: "Subtitle", codec: "srt", language: subtitle.language, displayTitle: subtitle.displayTitle,
                              isExternal: true, index: result.count, isTextSubtitleStream: true, isDefault: subtitle.isDefault,
                              isForced: subtitle.isForced, title: subtitle.title)
            if let old = subtitle.index { renumbered.append((old, result.count)) }
            result.append(s)
        }
        if let video {
            result.append(JFMediaStream(type: "Video", codec: "h264", language: video.language, displayTitle: video.displayTitle,
                                        isExternal: false, index: result.count, videoRangeType: "SDR"))
        }
        if let audio {
            let copied = JellyfinDownloadQuality.copiedAudioCodecs.contains((audio.codec ?? "").lowercased())
            result.append(JFMediaStream(type: "Audio", codec: copied ? audio.codec : "aac", language: audio.language,
                                        displayTitle: audio.displayTitle, isExternal: false, index: result.count,
                                        isDefault: true, title: audio.title, channels: audio.channels))
        }
        let source = JFMediaSource(id: media.id, name: media.name, container: JellyfinDownloadQuality.transcodeContainer,
                                   mediaStreams: result, runTimeTicks: media.runTimeTicks)
        return (source, renumbered)
    }

    private func handle(_ event: CloudDownloadEvent) {
        switch event {
        case .progress(let id, let written, let expected):
            guard let entry = download(for: id) else { return }
            let total = expected > 0 ? expected : entry.expectedBytes
            // A smaller version has no length: the estimate, held below 100 % until it ends.
            let cap = expected > 0 ? 1.0 : 0.99
            update(id) { $0.progress = total > 0 ? min(cap, Double(written) / Double(total)) : 0 }
        case .finished(let id, let file):
            finish(id, file: file)
        case .failed(let id, let message, let status, let resumeData):
            guard download(for: id) != nil else { return }
            switch status {
            case 401?:
                update(id) { $0.state = .waiting; $0.resumeData = resumeData }
                AppLog.info(.jellyfin, "download of \(id.prefix(8)) rejected (401), renewing the session")
                Task {
                    if await source?.renewSession() != true { update(id) { $0.waitsForServer = true } }
                    save()
                    startNext()
                }
                return
            case 403?:
                update(id) { $0.state = .failed; $0.message = Self.refusedMessage; $0.resumeData = nil }
                onRefused?()
                AppLog.warning(.jellyfin, "download of \(id.prefix(8)) refused by the server (403)")
            case let status?:
                update(id) { $0.state = .failed; $0.message = message; $0.resumeData = nil }
                AppLog.warning(.jellyfin, "download of \(id.prefix(8)) failed: HTTP \(status)")
            case nil:
                // No answer: the connection was lost. Wait for the server, then go on (an original
                // from where it stopped, a smaller version from the start).
                let keep = download(for: id)?.quality == .original ? resumeData : nil
                update(id) { $0.state = .waiting; $0.waitsForServer = true; $0.resumeData = keep; if keep == nil { $0.progress = 0 } }
                AppLog.info(.jellyfin, "download of \(id.prefix(8)) waits for the server: \(message)")
            }
            save()
            startNext()
        }
    }

    public static var refusedMessage: String {
        String(localized: "The Jellyfin server does not allow downloads for this account.", bundle: .module)
    }

    private func failed(_ id: String, error: Error) {
        if let urlError = error as? URLError, Self.connectionCodes.contains(urlError.code) {
            update(id) { $0.state = .waiting; $0.waitsForServer = true }
            AppLog.info(.jellyfin, "download of \(id.prefix(8)) waits for the server: \(error.localizedDescription)")
        } else if case JellyfinError.http(403) = error {
            update(id) { $0.state = .failed; $0.message = Self.refusedMessage }
            onRefused?()
        } else {
            update(id) { $0.state = .failed; $0.message = error.localizedDescription }
            AppLog.warning(.jellyfin, "download of \(id.prefix(8)) not started: \(error.localizedDescription)")
        }
        save()
        startNext()
    }

    static let connectionCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                                      .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed]

    private func finish(_ id: String, file: URL) {
        guard let entry = download(for: id) else { try? FileManager.default.removeItem(at: file); return }
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? 0
        // An original must be complete; a smaller version has no known length.
        let complete = entry.quality == .original ? (size > 0 && (entry.expectedBytes <= 0 || size == entry.expectedBytes)) : size > 0
        guard complete, let target = mediaURL(id) else {
            try? FileManager.default.removeItem(at: file)
            update(id) { $0.state = .failed; $0.resumeData = nil; $0.message = String(localized: "The download is incomplete. Please try again.", bundle: .module) }
            save()
            AppLog.warning(.jellyfin, "download of \(id.prefix(8)) has \(size) bytes, expected \(entry.expectedBytes)")
            startNext()
            return
        }
        do {
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: file, to: target)
            try protect(target)
            update(id) { $0.state = .downloaded; $0.progress = 1; $0.bytes = size; $0.completedAt = Date(); $0.resumeData = nil; $0.message = nil }
            AppLog.info(.jellyfin, "downloaded \(id.prefix(8)) (\(size) bytes)")
        } catch {
            update(id) { $0.state = .failed; $0.message = error.localizedDescription }
        }
        save()
        startNext()
    }

    // MARK: Files

    private func loadItems() {
        let decoder = JSONDecoder()
        for entry in downloads {
            if let data = try? Data(contentsOf: itemFile(entry.id)), let item = try? decoder.decode(JFItem.self, from: data) {
                items[entry.id] = item
            }
            if let seriesId = entry.seriesId, seriesItems[seriesId] == nil,
               let data = try? Data(contentsOf: seriesFile(entry.id)), let series = try? decoder.decode(JFItem.self, from: data) {
                seriesItems[seriesId] = series
            }
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    /// Not in backups: downloads are large and the server holds them (design A).
    private func protect(_ url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private func update(_ id: String, _ change: (inout JellyfinDownload) -> Void) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&downloads[index])
    }

    private func save() {
        do {
            try protect(directory)
            try write(try JSONEncoder().encode(downloads), to: indexURL)
        } catch {
            AppLog.warning(.jellyfin, "could not save the downloads: \(error.localizedDescription)")
        }
    }
}
