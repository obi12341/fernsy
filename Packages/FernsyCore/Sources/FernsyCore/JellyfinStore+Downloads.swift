import Foundation

/// The download store's way to the server: through the Jellyfin store, so a rejected token is
/// renewed and an unreachable server marks the store offline (jellyfin-offline-downloads).
@MainActor
final class JellyfinDownloadServer: JellyfinDownloadSource {
    weak var store: JellyfinStore?

    init(store: JellyfinStore) { self.store = store }

    private func call<T>(_ body: (JellyfinClient, String) async throws -> T) async throws -> T {
        guard let store else { throw JellyfinError.unauthorized }
        return try await store.call(body)
    }

    func details(_ itemId: String) async throws -> JFItem {
        try await call { try await $0.item(userId: $1, id: itemId) }
    }

    func image(_ url: String) async -> Data? {
        guard let url = URL(string: url), let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    func posterURL(_ item: JFItem) -> String? { store?.posterURL(item, height: 600) }
    func thumbURL(_ item: JFItem) -> String? { store?.thumbURL(item, height: 360) }

    func subtitle(itemId: String, mediaSourceId: String, index: Int) async throws -> String {
        try await call { client, _ in try await client.subtitleSRT(itemId: itemId, mediaSourceId: mediaSourceId, index: index) }
    }

    func segments(_ itemId: String) async throws -> [JFMediaSegment] {
        try await call { client, _ in try await client.mediaSegments(itemId: itemId) }
    }

    func mediaRequest(item: JFItem, source: JFMediaSource, quality: JellyfinDownloadQuality, audioIndex: Int?) async throws -> URLRequest {
        if quality == .original {
            guard let client = store?.client else { throw JellyfinError.unauthorized }
            return client.originalDownloadRequest(itemId: item.id)
        }
        return try await call {
            try await $0.downloadTranscodeRequest(userId: $1, itemId: item.id, mediaSourceId: source.id ?? item.id,
                                                  quality: quality, audioIndex: audioIndex)
        }
    }

    func renewSession() async -> Bool { await store?.renewSession() ?? false }
}

extension JellyfinStore {
    /// Downloads exist on the Mac, iPhone and iPad; not on the Apple TV, whose storage tvOS may clear.
    public static var downloadsAvailable: Bool {
        #if os(tvOS)
        false
        #else
        true
        #endif
    }

    /// `JF_DOWNLOAD_ALLQUALITIES=1` (debug): the smaller versions also for the small fixture files.
    public static var offersAllQualities: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["JF_DOWNLOAD_ALLQUALITIES"] == "1"
        #else
        false
        #endif
    }

    /// Free space for downloads; `JF_FREESPACE=<bytes>` in debug runs.
    static func freeSpace() -> Int64? {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["JF_FREESPACE"].flatMap(Int64.init) { return value }
        #endif
        return CloudDownloads.availableCapacity(at: JellyfinDownloads.root.deletingLastPathComponent())
            ?? CloudDownloads.availableCapacity(at: FileManager.default.temporaryDirectory)
    }

    #if DEBUG
    nonisolated(unsafe) static var downloadsReset = false
    #endif

    private static func canDownloadKey(_ session: JFSession) -> String { "jellyfin.canDownload.\(session.cacheKey)" }

    /// The account's downloads follow the session: a store per account, none without one.
    func sessionChanged() {
        guard Self.downloadsAvailable else { return }
        guard let session else {
            downloads = nil
            pending = nil
            return
        }
        canDownload = UserDefaults.standard.object(forKey: Self.canDownloadKey(session)) as? Bool ?? true
        let directory = JellyfinDownloads.directory(for: session)
        guard downloads?.directory != directory else { return }
        #if DEBUG
        // JF_DOWNLOADS_RESET=1: every UI test run starts without downloads.
        if ProcessInfo.processInfo.environment["JF_DOWNLOADS_RESET"] == "1", !Self.downloadsReset {
            Self.downloadsReset = true
            try? FileManager.default.removeItem(at: JellyfinDownloads.root)
        }
        #endif
        let server = JellyfinDownloadServer(store: self)
        let store = JellyfinDownloads(directory: directory, transfer: BackgroundDownloadTransfer.jellyfin, source: server,
                                      freeSpace: { Self.freeSpace() },
                                      chooseAudio: { [weak self] streams in self?.chooseDownloadAudio(streams) })
        store.onRefused = { [weak self] in self?.setCanDownload(false) }
        downloads = store
        let pending = JellyfinPendingState(directory: directory)
        self.pending = pending
        // Shown at once, also before the server has them (design F).
        apply(Dictionary(uniqueKeysWithValues: pending.entries.map { ($0.key, $0.value.userData) }))
        Task { await store.resume() }
    }

    func setCanDownload(_ value: Bool) {
        canDownload = value
        if let session { UserDefaults.standard.set(value, forKey: Self.canDownloadKey(session)) }
    }

    /// Signing out removes the account's downloads (the confirmation said so).
    func removeDownloads(of session: JFSession) {
        downloads?.cancelAll()
        downloads = nil
        pending?.removeAll()
        pending = nil
        JellyfinDownloads.removeAccount(session)
        UserDefaults.standard.removeObject(forKey: Self.canDownloadKey(session))
        let gone = !FileManager.default.fileExists(atPath: JellyfinDownloads.directory(for: session).path)
        AppLog.info(.jellyfin, "signed out: the account's downloads \(gone ? "are removed" : "could not be removed")")
    }

    /// After a refresh reached the server: the account's permission, and downloads that waited
    /// for the server go on.
    func serverReached() async {
        guard Self.downloadsAvailable, downloads != nil else { return }
        if let me = try? await call({ client, _ in try await client.me() }) {
            if me.canDownload != canDownload { AppLog.info(.jellyfin, "downloads allowed: \(me.canDownload)") }
            setCanDownload(me.canDownload)
        }
        if downloads?.downloads.contains(where: { $0.waitsForServer || $0.state == .downloading }) == true {
            await downloads?.resume()
        }
        await flushPending()
    }

    /// A finished download's stored item with the newest watched state Fernsy knows: an offline
    /// playback not yet sent, else the lists' state, else the one stored with the download.
    public func downloadedItem(_ id: String) -> JFItem? {
        guard var item = downloads?.storedItem(id) else { return nil }
        if let entry = pending?.entries[id] {
            item.userData = entry.userData
        } else if let listed = (films + resume + nextUp + episodes.values.joined()).first(where: { $0.id == id })?.userData {
            item.userData = listed
        }
        return item
    }

    /// A playback the server could not hear about (it was unreachable): kept and shown now, sent
    /// once the server is back (design F). `played` at the end or in the final credits.
    public func recordOfflinePlayback(itemId: String, positionSeconds: Double, played: Bool) {
        guard let pending else { return }
        let entry = JellyfinPendingEntry(itemId: itemId, positionTicks: JellyfinTicks.ticks(max(0, positionSeconds)),
                                         played: played, at: Date())
        pending.record(entry)
        apply([itemId: entry.userData])
        AppLog.info(.jellyfin, "offline playback of \(itemId.prefix(8)) kept for the server (\(played ? "played" : "at \(Int(positionSeconds)) s"))")
    }

    /// Sends the offline states, unless the item was played later elsewhere, then reloads the
    /// rows that depend on them (Continue Watching, Next Up).
    func flushPending() async {
        guard let pending, !pending.isEmpty else { return }
        let done = await pending.flush(
            lastPlayed: { id in
                let item = try await self.call { try await $0.item(userId: $1, id: id) }
                return JellyfinDates.date(item.userData?.lastPlayedDate)
            },
            write: { entry in
                try await self.call {
                    try await $0.setUserData(userId: $1, itemId: entry.itemId, positionTicks: entry.positionTicks,
                                             played: entry.played, lastPlayed: entry.at)
                }
            })
        for (id, outcome) in done {
            AppLog.info(.jellyfin, "offline playback of \(id.prefix(8)) \(outcome == .sent ? "sent to the server" : "dropped: played later elsewhere")")
        }
        if !done.isEmpty {
            await refreshUserData()
            await refreshHome()
        }
    }
}

#if DEBUG
extension JellyfinStore {
    /// JF_TESTDOWNLOAD=<item id>:<original|1080p|720p>,…: queues downloads after the debug
    /// sign-in, as the download menu does (jellyfin-offline-downloads tests before the views).
    func debugDownloads(_ spec: String) async {
        for part in spec.split(separator: ",") {
            let bits = part.split(separator: ":").map(String.init)
            guard bits.count == 2, let quality = JellyfinDownloadQuality(rawValue: bits[1]) else { continue }
            guard let item = try? await call({ try await $0.item(userId: $1, id: bits[0]) }), let source = item.mediaSources?.first else {
                debugLog("[test] download: no item \(bits[0])")
                continue
            }
            let bytes = quality == .original ? JellyfinDownloadEstimate.originalBytes(source, runTimeTicks: item.runTimeTicks)
                : JellyfinDownloadEstimate.bytes(quality, runTimeTicks: item.runTimeTicks, audio: nil)
            do {
                try downloads?.add(item, quality: quality, expectedBytes: bytes ?? 0)
                debugLog("[test] download queued: \(item.name) \(quality.rawValue)")
            } catch {
                debugLog("[test] download refused: \(error)")
            }
        }
    }
}
#endif
