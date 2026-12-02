import FernsyCore
import FernsyPlayer
import Foundation

/// A film, an episode, a Jellyfin item or a past show from a channel's archive to play
/// (tvos-library, catch-up).
enum VODItem: Equatable {
    case movie(Movie)
    case episode(Episode, Series)
    case jellyfin(JFItem)
    case archive(EPGEntry, LiveChannel)
    /// A recording in Fernsy Cloud (add-recording-cloud), streamed and decrypted.
    case cloud(CloudRecordingItem)

    static func == (a: VODItem, b: VODItem) -> Bool {
        switch (a, b) {
        case let (.movie(x), .movie(y)): x == y
        case let (.episode(x, _), .episode(y, _)): x == y
        case let (.jellyfin(x), .jellyfin(y)): x == y
        case let (.archive(x, c), .archive(y, d)): x.start == y.start && c.id == d.id
        case let (.cloud(x), .cloud(y)): x.id == y.id
        default: false
        }
    }

    var title: String {
        switch self {
        case .movie(let movie): movie.name
        case .episode(_, let series): series.name
        case .jellyfin(let item): item.seriesName ?? item.name
        case .archive(let show, _): show.title
        case .cloud(let item): item.meta?.title ?? "Fernsy Cloud"
        }
    }

    var subtitle: String? {
        switch self {
        case .archive(let show, let channel):
            ItemText.channelAndTime(channel.displayName, show.start)
        case .cloud(let item):
            item.meta.map { ItemText.channelAndTime($0.channel, $0.recordStart) }
        case .movie: nil
        case .episode(let episode, _): "\(episode.code) · \(episode.title)"
        case .jellyfin(let item): StartBuilder.episodeLine(item)
        }
    }

    /// The resume key of IPTV items (Jellyfin keeps positions on the server).
    var resumeKey: String? {
        switch self {
        case .movie(let movie): ResumeStore.movieKey(movie.id)
        case .episode(let episode, _): ResumeStore.episodeKey(episode.id)
        case .cloud(let item): ResumeStore.cloudKey(item.id)
        case .jellyfin, .archive: nil   // archives expire within days
        }
    }
}

/// Films and series of the IPTV account and Jellyfin, resume positions, Start's rows and
/// on-demand playback on Apple TV, with the Mac's rules (FernsyCore, FernsyPlayer).
extension TVModel {
    // MARK: IPTV catalog

    /// Loads the provider's film and series lists (cached in Caches like the live catalog); a
    /// kind that is switched off is neither downloaded nor kept (stored as `[]`).
    func loadLibraryCatalog() async {
        guard let client, let credentials, !libraryLoading else { return }
        libraryLoading = true
        defer { libraryLoading = false }
        let url = Self.libraryCacheURL(credentials.accountKey)
        if movies.isEmpty, series.isEmpty, let data = try? Data(contentsOf: url), let cache = try? JSONDecoder().decode(LibraryCache.self, from: data) {
            apply(cache)
        }
        do {
            let films = showsIPTVMovies, shows = showsIPTVSeries
            let cache = LibraryCache(movieCategories: films ? try await client.catalog(.vodCategories) : LibraryCache.none,
                                     movies: films ? try await client.catalog(.vodStreams) : LibraryCache.none,
                                     seriesCategories: shows ? try await client.catalog(.seriesCategories) : LibraryCache.none,
                                     series: shows ? try await client.catalog(.series) : LibraryCache.none)
            apply(cache)
            write(cache, to: url)
            AppLog.info(.catalog, "\(movies.count) films, \(series.count) series")
        } catch {
            AppLog.error(.catalog, "films and series failed: \(error.localizedDescription)")
        }
        await loadStartedSeries()
    }

    /// Opened without a connection: the films and series as last loaded.
    func applyCachedLibrary() {
        guard movies.isEmpty, series.isEmpty, let credentials,
              let data = try? Data(contentsOf: Self.libraryCacheURL(credentials.accountKey)),
              let cache = try? JSONDecoder().decode(LibraryCache.self, from: data) else { return }
        apply(cache)
    }

    /// Settings › IPTV Account, here or synced from another device. Off: the kind is emptied and
    /// dropped from the cache. On: it is downloaded at once, after a download that is running.
    func librarySwitched(movies kind: Bool, on: Bool) {
        AppLog.info(.catalog, "\(kind ? "films" : "series") switched \(on ? "on" : "off")")
        guard on else {
            if kind {
                movieCategories = []; movies = []; movieInfo = [:]
            } else {
                seriesCategories = []; series = []; seriesInfo = [:]; freshSeriesInfo = []
                seriesInfoStore?.removeAll()
            }
            updateLibraryCache { cache in
                if kind { cache.movieCategories = LibraryCache.none; cache.movies = LibraryCache.none } else { cache.seriesCategories = LibraryCache.none; cache.series = LibraryCache.none }
            }
            return
        }
        Task {
            while libraryLoading { try? await Task.sleep(for: .milliseconds(200)) }
            guard let client, kind ? showsIPTVMovies : showsIPTVSeries else { return }
            libraryLoading = true
            defer { libraryLoading = false }
            do {
                let categories = try await client.catalog(kind ? .vodCategories : .seriesCategories)
                let items = try await client.catalog(kind ? .vodStreams : .series)
                guard kind ? showsIPTVMovies : showsIPTVSeries else { return }
                if let cache = updateLibraryCache({ cache in
                    if kind { cache.movieCategories = categories; cache.movies = items } else { cache.seriesCategories = categories; cache.series = items }
                }) { apply(cache) }
                AppLog.info(.catalog, "\(kind ? "films" : "series") downloaded: \(kind ? movies.count : series.count)")
            } catch {
                AppLog.error(.catalog, "download after switching on failed: \(error.localizedDescription)")
            }
        }
    }

    /// The switch as stored; test runs (no keychain) and IPTV_SHOWMOVIES / IPTV_SHOWSERIES=0|1
    /// keep it in memory.
    static func librarySwitch(_ key: String, env: String) -> Bool {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment[env] { return value == "1" }
        #endif
        return skipKeychain ? true : UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    func storeLibrarySwitch(_ value: Bool, _ key: String) {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["IPTV_SHOWMOVIES"] != nil || env["IPTV_SHOWSERIES"] != nil { return }
        #endif
        if !Self.skipKeychain { UserDefaults.standard.set(value, forKey: key) }
    }

    /// Films and series from the cache; adult categories and their items only while Jugendschutz
    /// shows them (tv-ios-hidden-and-youth-protection).
    func apply(_ cache: LibraryCache) {
        lastLibraryCache = cache
        #if DEBUG
        let cache = Self.debugEnlarged(cache)
        #endif
        let decoder = JSONDecoder()
        let showAdult = showAdult
        allMovieCategories = showsIPTVMovies ? (try? decoder.decode([XCategory].self, from: cache.movieCategories)) ?? [] : []
        movieCategories = allMovieCategories.filter { showAdult || !isAdultCategory($0) }
        let adultMovies = Set(allMovieCategories.filter(isAdultCategory).map(\.id))
        movies = (showsIPTVMovies ? (try? decoder.decode([Movie].self, from: cache.movies)) ?? [] : [])
            .filter { showAdult || (!$0.isAdult && !adultMovies.contains($0.categoryId ?? "")) }
        allSeriesCategories = showsIPTVSeries ? (try? decoder.decode([XCategory].self, from: cache.seriesCategories)) ?? [] : []
        seriesCategories = allSeriesCategories.filter { showAdult || !isAdultCategory($0) }
        let adultSeries = Set(allSeriesCategories.filter(isAdultCategory).map(\.id))
        series = (showsIPTVSeries ? (try? decoder.decode([Series].self, from: cache.series)) ?? [] : [])
            .filter { showAdult || !adultSeries.contains($0.categoryId ?? "") }
    }

    // MARK: Jugendschutz

    static let showAdultKey = "library.showAdult"
    static let showAdultInRecentKey = "library.showAdultInRecent"

    /// A Jugendschutz setting as stored on this device (off by default); test runs (no keychain)
    /// and IPTV_SHOWADULT / IPTV_ADULTRECENT=0|1 keep it in memory.
    static func youthSetting(_ key: String, env: String) -> Bool {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment[env] { return value == "1" }
        #endif
        return skipKeychain ? false : UserDefaults.standard.bool(forKey: key)
    }

    func storeYouthSetting(_ value: Bool, _ key: String) {
        if !Self.skipKeychain { UserDefaults.standard.set(value, forKey: key) }
    }

    /// A category whose name marks it as adult content (LiveRules); in debug builds also the ids
    /// in IPTV_TESTADULTCATEGORIES, as the demo server has no adult category.
    func isAdultCategory(_ category: XCategory) -> Bool {
        LiveRules.isAdultCategory(category) || Self.debugAdultCategoryIDs.contains(category.id)
    }

    static let debugAdultCategoryIDs: Set<String> = {
        #if DEBUG
        if let list = ProcessInfo.processInfo.environment["IPTV_TESTADULTCATEGORIES"] {
            return Set(list.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
        }
        #endif
        return []
    }()

    /// The categories Jugendschutz lists as detected: live, films and series, by name.
    var detectedAdultCategories: [(kind: String, category: XCategory)] {
        categories.filter(isAdultCategory).map { (String(localized: "Live TV"), $0) }
            + allMovieCategories.filter(isAdultCategory).map { (String(localized: "Movies"), $0) }
            + allSeriesCategories.filter(isAdultCategory).map { (String(localized: "Series"), $0) }
    }

    #if DEBUG
    /// IPTV_TESTBIGCATALOG=<n>: the films and series repeated with new ids up to n each, in memory,
    /// so the simulator has a provider-sized catalog without a real provider (tvos-start-scrolling).
    private static func debugEnlarged(_ cache: LibraryCache) -> LibraryCache {
        guard let target = ProcessInfo.processInfo.environment["IPTV_TESTBIGCATALOG"].flatMap(Int.init) else { return cache }
        var cache = cache
        cache.movies = DebugEnv.enlarged(cache.movies, to: target, id: "stream_id", date: "added")
        cache.series = DebugEnv.enlarged(cache.series, to: target, id: "series_id", date: "last_modified")
        return cache
    }
    #endif

    /// Changes the stored lists of the signed-in account and returns them.
    @discardableResult
    private func updateLibraryCache(_ change: (inout LibraryCache) -> Void) -> LibraryCache? {
        guard let credentials else { return nil }
        let url = Self.libraryCacheURL(credentials.accountKey)
        var cache = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(LibraryCache.self, from: $0) }
            ?? LibraryCache(movieCategories: LibraryCache.none, movies: LibraryCache.none, seriesCategories: LibraryCache.none, series: LibraryCache.none)
        change(&cache)
        write(cache, to: url)
        return cache
    }

    private func write(_ cache: LibraryCache, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(cache).write(to: url, options: .atomic)
    }

    private static func libraryCacheURL(_ accountKey: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Fernsy/\(accountKey)/vod-catalog.json")
    }

    func movieDetails(_ movie: Movie) async -> MovieDetails? {
        if let cached = movieInfo[movie.id] { return cached }
        guard let details = try? await client?.movieDetails(movie.id) else { return nil }
        movieInfo[movie.id] = details
        return details
    }

    /// The series' episode list: from the provider once per run (and kept on the device), the
    /// kept one when the provider does not answer.
    func seriesDetails(_ series: Series) async -> SeriesInfo? {
        if freshSeriesInfo.contains(series.id), let known = seriesInfo[series.id] { return known }
        if let info = await fetchSeriesInfo(series.id) { return info }
        if let known = seriesInfo[series.id] { return known }
        guard let kept = seriesInfoStore?.load(series.id) else { return nil }
        keep(kept, for: series.id)
        return kept
    }

    // MARK: Favourites, resume, watched

    func isFavorite(movie: Movie) -> Bool { favorites.contains(LibraryRules.favoriteKey(movie: movie.id)) }
    func isFavorite(series: Series) -> Bool { favorites.contains(LibraryRules.favoriteKey(series: series.id)) }

    func toggleFavorite(key: String) {
        if favorites.contains(key) { favorites.remove(key) } else { favorites.insert(key) }
        if !Self.skipKeychain { UserDefaults.standard.set(Array(favorites), forKey: LiveRules.favoritesKey) }
    }

    /// The next episode to watch, by the rule all apps share (SeriesInfo.nextEpisode).
    func nextEpisode(of series: Series, in info: SeriesInfo) -> Episode? {
        info.nextEpisode(position: { resume.position(ResumeStore.episodeKey($0.id)) },
                         watched: { resume.isWatched(ResumeStore.episodeKey($0.id)) })
    }

    // MARK: Start

    /// Episodes seen in loaded series, by id, so "Continue Watching" can name them.
    var episodeIndex: [String: (Episode, Series)] {
        SeriesInfo.episodeIndex(seriesInfo) { seriesByID[$0] }
    }

    // MARK: Playback

    /// Plays a film, an episode or a Jellyfin item full screen, from where it stopped unless
    /// `fromStart`.
    func play(_ item: VODItem, fromStart: Bool = false) {
        stop()
        stopPreview()
        playingVOD = item
        switch item {
        case .movie(let movie):
            guard let url = client?.movieURL(movie) else { return }
            engine.load(url: url, isLive: false, startAt: fromStart ? 0 : resume.position(item.resumeKey ?? ""))
        case .episode(let episode, _):
            guard let url = client?.episodeURL(episode) else { return }
            engine.load(url: url, isLive: false, startAt: fromStart ? 0 : resume.position(item.resumeKey ?? ""))
        case .jellyfin(let jfItem):
            PlaybackStart.jellyfin(itemId: jfItem.id, store: jellyfin, engine: engine, startAt: fromStart ? 0 : jfItem.positionSeconds,
                                   stillWanted: { [weak self] in self?.playingVOD == item }, started: { [weak self] playback in
                                       playback.playItem = { next in self?.play(.jellyfin(next), fromStart: true) }
                                       self?.jellyfinPlayback = playback
                                   })
        case .archive(let show, let channel):
            // Its own connection, counted against the account's limit (catch-up design 4).
            tuners.reserveArchive(channel.id)
            archivePlayback = PlaybackStart.archive(channelId: channel.id, start: show.start, end: show.end, client: client,
                                                    timeZone: serverTimeZone, engine: engine)
        case .cloud(let cloudItem):
            PlaybackStart.cloud(id: cloudItem.id, engine: engine, startAt: fromStart ? 0 : resume.position(item.resumeKey ?? ""),
                                source: { [weak self] in
                                    guard let self else { throw CancellationError() }
                                    return try await self.cloudSource(cloudItem)
                                },
                                stillWanted: { [weak self] in self?.playingVOD == item })
        }
        AppLog.info(.player, "play \(item.title)")
    }

    /// Ends on-demand playback: IPTV positions are kept here, Jellyfin reports to the server.
    func stopVOD() {
        guard let item = playingVOD else { return }
        if let key = item.resumeKey {
            if resume.save(key, position: engine.progress.position, duration: engine.progress.duration) {
                AppLog.detail(.player, "watched \(key)")
            }
            noteSeries(of: item)
        }
        jellyfinPlayback?.stop()
        jellyfinPlayback = nil
        if case .archive(_, let channel) = item {
            archivePlayback = nil
            tuners.releaseArchive(channel.id)
        }
        engine.stop()
        playingVOD = nil
        if case .jellyfin(let jfItem) = item {
            Task { await jellyfin.refreshAfterPlayback(jfItem.id) }
        }
    }

    /// What follows the playing episode: Jellyfin's next episode, or the next IPTV episode.
    var nextAfterPlaying: VODItem? {
        switch playingVOD {
        case .jellyfin: return jellyfinPlayback?.nextEpisode.map { .jellyfin($0) }
        case .episode(let episode, let show):
            guard let info = seriesInfo[show.id] else { return nil }
            let all = info.seasons.keys.sorted().flatMap { info.seasons[$0] ?? [] }
            guard let index = all.firstIndex(of: episode), all.index(after: index) < all.count else { return nil }
            return .episode(all[all.index(after: index)], show)
        default: return nil
        }
    }
}

/// The provider's film and series lists as delivered, in Caches.
struct LibraryCache: Codable {
    /// A list of a kind that is switched off.
    static let none = Data("[]".utf8)

    var movieCategories: Data
    var movies: Data
    var seriesCategories: Data
    var series: Data
}
