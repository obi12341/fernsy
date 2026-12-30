import Combine
import FernsyCore
import FernsyPlayer
import Foundation
import Network
import UIKit

/// Everything the Apple TV screens read: the account, the live catalog with its guide, and
/// playback. Screens call only this; the provider, guide and playback logic come from
/// FernsyCore and FernsyPlayer, as in the Mac app.
@MainActor
final class TVModel: ObservableObject {
    enum SignIn: Equatable {
        case signedOut
        case signingIn
        case signedIn
        case failed(String)
        /// iPad and iPhone: the stored account could not be checked for lack of a connection; the
        /// tabs show what is cached and it is tried again when the network returns
        /// (offline-recording-downloads design F).
        case offline
    }

    @Published private(set) var signIn: SignIn = .signedOut
    @Published private(set) var credentials: XtreamCredentials?
    @Published private(set) var maxConnections = 1
    /// The provider server's time zone, for archive requests (catch-up design 2).
    private(set) var serverTimeZone: TimeZone?
    @Published private(set) var categories: [XCategory] = [] {
        didSet { adultCategoryIDs = Set(categories.filter(isAdultCategory).map(\.id)) }
    }
    /// Kept with `categories`: every visible-channel filter asks it once per channel, and with
    /// 12,000 channels and 300 categories working it out per call froze Live TV.
    private(set) var adultCategoryIDs: Set<String> = []
    @Published private(set) var channels: [LiveChannel] = []
    /// The live channel in the player, nil when the player is closed.
    @Published private(set) var playing: LiveChannel?
    /// The channel playing in Live TV's pane (muted unless its sound was turned on), sharing the
    /// player's engine and connection, so clicking it continues full screen (design E).
    @Published private(set) var previewing: LiveChannel?
    private var previewSound = false
    /// The recording in the player (TVModel+Recordings.swift), nil when none plays.
    @Published var playingRecording: Recording?

    // Films and series (TVModel+Library.swift).
    @Published var movieCategories: [XCategory] = []
    @Published var movies: [Movie] = [] {
        didSet {
            moviesByID = Dictionary(movies.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            newestMovies = Array(movies.sorted { $0.added > $1.added }.prefix(12))
        }
    }
    @Published var seriesCategories: [XCategory] = []
    @Published var series: [Series] = [] {
        didSet {
            seriesByID = Dictionary(series.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            newestSeries = Array(series.sorted { $0.lastModified > $1.lastModified }.prefix(8))
        }
    }
    /// Kept with the lists (tvos-start-scrolling): Start looks items up by id and takes the
    /// newest without sorting 30,000 films per call.
    private(set) var moviesByID: [Int: Movie] = [:]
    private(set) var seriesByID: [Int: Series] = [:]
    private(set) var newestMovies: [Movie] = []
    private(set) var newestSeries: [Series] = []
    /// Bumped when resume positions arrive from another device: Start rebuilds Continue Watching.
    @Published var resumeRevision = 0
    @Published var movieInfo: [Int: MovieDetails] = [:]
    @Published var seriesInfo: [Int: SeriesInfo] = [:]
    /// Series whose episode list came from the provider in this run; the others in `seriesInfo`
    /// came from the device and are asked for again when their page opens (continue-watching-fresh).
    var freshSeriesInfo: Set<Int> = []
    var loadingStartedSeries = false
    /// Jellyfin's rows when the app comes to the front: at most once a minute.
    var jellyfinHomeThrottle = RefreshThrottle(interval: 60)
    /// The provider's films and series (Settings › IPTV Account), app-wide with the Mac's keys
    /// and synced (tvos-vod-switch). Off: neither downloaded, cached nor shown; favourites and
    /// resume positions stay.
    @Published var showsIPTVMovies = TVModel.librarySwitch(LibraryRules.moviesSwitchKey, env: "IPTV_SHOWMOVIES") {
        didSet {
            guard showsIPTVMovies != oldValue else { return }
            storeLibrarySwitch(showsIPTVMovies, LibraryRules.moviesSwitchKey)
            librarySwitched(movies: true, on: showsIPTVMovies)
        }
    }
    @Published var showsIPTVSeries = TVModel.librarySwitch(LibraryRules.seriesSwitchKey, env: "IPTV_SHOWSERIES") {
        didSet {
            guard showsIPTVSeries != oldValue else { return }
            storeLibrarySwitch(showsIPTVSeries, LibraryRules.seriesSwitchKey)
            librarySwitched(movies: false, on: showsIPTVSeries)
        }
    }
    /// Settings › Jugendschutz (tv-ios-hidden-and-youth-protection): the Mac's settings and keys,
    /// on this device only (not synced, so a child's device stays filtered). Showing adult
    /// categories re-applies the cached library at once.
    @Published var showAdult = TVModel.youthSetting(TVModel.showAdultKey, env: "IPTV_SHOWADULT") {
        didSet {
            guard showAdult != oldValue else { return }
            storeYouthSetting(showAdult, Self.showAdultKey)
            if let lastLibraryCache { apply(lastLibraryCache) }
        }
    }
    @Published var showAdultInRecent = TVModel.youthSetting(TVModel.showAdultInRecentKey, env: "IPTV_ADULTRECENT") {
        didSet { if showAdultInRecent != oldValue { storeYouthSetting(showAdultInRecent, Self.showAdultInRecentKey) } }
    }
    /// The film and series categories as the provider sends them, adult ones included, for the
    /// list of detected categories; and the library as last applied, for re-applying it.
    @Published var allMovieCategories: [XCategory] = []
    @Published var allSeriesCategories: [XCategory] = []
    var lastLibraryCache: LibraryCache?
    /// A film and series download is running; switching a kind on waits for it.
    var libraryLoading = false
    /// The film, episode or Jellyfin item in the player, nil when none plays.
    @Published var playingVOD: VODItem?
    /// Counts the player cover's dismissals, once it is fully gone: pages the library screens
    /// open after playback are pushed then (a page pushed while the cover is up or still sliding
    /// out is never built, tv-continue-to-series design 1).
    @Published var playerDismissals = 0
    /// Fernsy Cloud (add-recording-cloud): subscription, account and cloud recordings.
    let cloud = CloudModel()
    /// The in-app assistant (cloud-assistant, TVModel+Assistant.swift).
    private(set) lazy var assistant = makeAssistant()
    /// The assistant's overlay (Apple TV) or sheet (iPad, iPhone) shows.
    @Published var showsAssistant = false
    #if os(iOS)
    /// Downloaded cloud recordings (offline-recording-downloads), iPad and iPhone only.
    private(set) lazy var downloads: CloudDownloads? = CloudFeature.isEnabled ? CloudDownloads.live(client: cloud.client, keys: cloud.keys) : nil
    /// Downloaded Jellyfin films and episodes (jellyfin-offline-downloads): the account's store,
    /// kept by the Jellyfin store with its session.
    var jellyfinDownloads: JellyfinDownloads? { jellyfin.downloads }
    #endif
    /// The players read its card, countdown and skip button straight from here: its changes are
    /// passed on as the model's (they are rare: a card, a skip range, a notice).
    @Published var jellyfinPlayback: JellyfinPlayback? {
        didSet {
            jellyfinPlaybackChanges = jellyfinPlayback?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        }
    }
    private var jellyfinPlaybackChanges: AnyCancellable?
    var archivePlayback: ArchivePlayback?
    /// Resume positions and watched marks with the Mac's keys; test runs keep them in memory
    /// (IPTV_TESTSYNC: in a suite of their own, synced with a stand-in for iCloud).
    let resume = ResumeStore(defaults: TestSync.defaults ?? (TVModel.skipKeychain ? nil : .standard))
    /// Where the playing channel was started from: the player's channel strip zaps through it.
    var zapSource: LiveSource = .all
    /// The engine's mute state outside the preview (debug builds start muted).
    private var baseMuted = false
    /// Launched with stored credentials: the sign-in at launch shows progress, not the welcome screen.
    private(set) var startedWithAccount = false

    // Live lists, as on the Mac (LiveRules); see TVModel+Live.swift.
    @Published var favorites: Set<String> = []
    @Published var recentChannels: [Int] = []
    @Published var visibility = ChannelVisibility()
    @Published var pinned = PinnedCategories()
    /// Live TV's source as chosen in the category column (`liveSource` resolves it) and its
    /// view, for the signed-in account (tvos-live-and-guide).
    @Published var chosenLiveSource: LiveSource?
    @Published var liveView: LiveView = .list { didSet { storeLive(liveView.rawValue, as: "live.view") } }

    // iCloud sync (icloud-sync, FernsyCore SyncStore and LoginSync; TVModel+Sync.swift).
    let sync = SyncStore(backing: TestSync.backing ?? (TVModel.syncAllowed ? NSUbiquitousKeyValueStore.default : nil),
                         defaults: TestSync.defaults ?? .standard, keys: TVModel.syncedKeys)
    let logins = TVModel.makeLogins()
    /// Logins found in iCloud while this Apple TV has none: the welcome screen offers them.
    @Published var syncedXtream: XtreamCredentials?
    @Published var syncedJellyfin: LoginSync.JellyfinLogin?
    @Published var iCloudAvailable = false
    /// Launched without an account while logins may be in iCloud: "Anmelden …" shows until they
    /// are tried (icloud-auto-signin); then why none worked, if so.
    @Published var signingInFromICloud = false
    /// The launch screen's lines while `signingInFromICloud`.
    @Published var iCloudSteps: [ICloudSignInStep] = []
    @Published var iCloudSignInError: String?

    let engine = PlayerEngine()
    /// Whether the Apple TV has a network path; the player names it as the cause of a stall
    /// (tvos-player-status design 4, as `AppModel.isNetworkAvailable` on the Mac).
    @Published private(set) var isNetworkAvailable = true
    private let pathMonitor = NWPathMonitor()
    /// "IPTV only with VPN" refused this sign-in: it runs when the VPN connects (vpn-guard design 8).
    private(set) var refusedSignIn: (credentials: XtreamCredentials, remember: Bool)?
    private var vpnGuardReopened: AnyCancellable?
    let guide = EPGStore()
    let tuners = TunerPool()
    let recorder = Recorder()
    /// The Jellyfin account (FernsyCore), as on the Mac; created after its device name is set.
    let jellyfin: JellyfinStore
    /// A question of the recorder, shown as an alert (TVModel+Recordings.swift).
    @Published var question: RecorderQuestion?
    /// A message about a recording just planned (refused, or padding shortened).
    @Published var notice: String?
    private(set) var client: XtreamClient?

    static let shared = TVModel()

    /// Timeshift buffer on Apple TV: Caches, which tvOS may need back (design F).
    static let timeshiftSeconds: Double = 30 * 60

    private var recorderChanges: AnyCancellable?
    private var jellyfinChanges: AnyCancellable?
    private var nowPlayingChanges: AnyCancellable?
    #if DEBUG
    private var testSubtitleTracks: AnyCancellable?
    #endif
    #if os(tvOS)
    /// Asks tvOS for the shown video's frame rate and dynamic range (tvos-match-content).
    private var displayMode: DisplayModeController?
    /// The Top Shelf snapshot (TVModel+TopShelf.swift): its pending write, whether inputs changed
    /// since, and the last file written.
    var topShelfWrite: Task<Void, Never>?
    var topShelfDirty = false
    var topShelfWritten: Data?
    private var topShelfChanges: AnyCancellable?
    #endif
    /// A deep link waiting for sign-in and the catalog (TVModel+Links.swift).
    var linkTask: Task<Void, Never>?
    /// A page to open on Start, from a deep link; Start shows it and clears it.
    @Published var pageRequest: PageRequest?

    private init() {
        #if DEBUG
        TestOffline.installShared()
        // IPTV_FRESHCATALOG=1: start with empty Caches, as after iOS cleared them (catalog,
        // guide, artwork, cloud details); downloads in Application Support stay.
        if ProcessInfo.processInfo.environment["IPTV_FRESHCATALOG"] == "1" {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            for item in (try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: item)
            }
        }
        #endif
        // The server lists this Apple TV by its name; debug builds are a device of their own.
        #if DEBUG
        JellyfinClient.deviceName = UIDevice.current.name + " (Debug)"
        #else
        JellyfinClient.deviceName = UIDevice.current.name
        #endif
        JellyfinStore.cacheBase = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        jellyfin = JellyfinStore(skipKeychain: Self.skipKeychain)
        tuners.keepSeconds = Self.timeshiftSeconds
        recorder.host = self
        #if os(iOS)
        cloud.downloads = downloads
        #endif
        #if DEBUG
        // IPTV_TESTRESUME: resume positions for this run, as on the Mac.
        for item in DebugEnv.resumePositions { resume.save(item.key, position: item.position, duration: item.duration) }
        for (episode, series) in DebugEnv.resumeSeries { resume.setSeries(series, forEpisode: episode) }
        // IPTV_TESTWATCHED: watched items for this run, as on the Mac.
        resume.markWatched(DebugEnv.watchedKeys)
        #endif
        // Screens observe the model: the recorder's list changes are the model's changes too.
        recorderChanges = recorder.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        jellyfinChanges = jellyfin.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        NowPlaying.shared.attach(engine)
        // Every 30 s too: live, the second line is the show on now.
        nowPlayingChanges = Publishers.CombineLatest3($playing, $playingRecording, $playingVOD).map { _ in }
            .merge(with: Timer.publish(every: 30, on: .main, in: .common).autoconnect().map { _ in })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.showNowPlaying() }
        if let credentials = Self.debugCredentials ?? (Self.skipKeychain ? nil : CredentialStore.load()) {
            startedWithAccount = true
            Task { await signIn(credentials, remember: false) }
        } else if jellyfin.session == nil && logins.isActive {
            signingInFromICloud = true
        }
        startSync()
        if CloudFeature.isEnabled { Task { await cloud.start() } }
        #if os(iOS)
        if let downloads { Task { await downloads.resume() } }
        #endif
        startPathMonitor()
        startVPNGuard()
        #if os(tvOS)
        displayMode = DisplayModeController(model: self)
        // Start's inputs are the model's (and the recorder's and Jellyfin's) changes.
        topShelfChanges = objectWillChange.sink { [weak self] _ in self?.topShelfInputsChanged() }
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.environment["IPTV_FRAMESTATS"] == "1" { FrameStats.shared.start() }
        #endif
    }

    private func startPathMonitor() {
        #if DEBUG
        // IPTV_TESTNOPATH=1: as if the Apple TV had no network (the no-internet card).
        if ProcessInfo.processInfo.environment["IPTV_TESTNOPATH"] == "1" {
            isNetworkAvailable = false
            return
        }
        // IPTV_TESTOFFLINE=1: no network until the MCP tool `set_offline` ends it.
        if TestOffline.isOn && !TestOffline.keepsPath {
            isNetworkAvailable = false
            return
        }
        #endif
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // A VPN that connects or drops changes the path too.
                    VPNGuardState.shared.update()
                    self?.networkChanged(available)
                }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "tv.path"))
    }

    /// "IPTV only with VPN": the sign-in the guard refused runs when the VPN connects.
    private func startVPNGuard() {
        vpnGuardReopened = VPNGuardState.shared.reopened.sink { [weak self] in
            Task {
                guard let self else { return }
                #if os(iOS)
                if self.signIn == .offline {
                    AppLog.info(.app, "the VPN is connected, signing in")
                    await self.retrySignIn()
                    return
                }
                #endif
                guard let login = self.refusedSignIn else { return }
                AppLog.info(.app, "the VPN is connected, signing in")
                await self.signIn(login.credentials, remember: login.remember)
            }
        }
    }

    func networkChanged(_ available: Bool) {
        guard isNetworkAvailable != available else { return }
        AppLog.info(.network, available ? "network available" : "no network path")
        isNetworkAvailable = available
        guard available else { return }
        #if os(iOS)
        // Opened without a connection: sign in now, and go on with interrupted downloads.
        if signIn == .offline { Task { await retrySignIn() } }
        if let downloads { Task { await downloads.resume() } }
        if CloudFeature.isEnabled { Task { await cloud.refresh() } }
        #endif
    }

    #if os(iOS)
    /// The retry loop while offline (TVModel+Offline.swift in FernsyiOS).
    var offlineRetry: Task<Void, Never>?
    #endif

    /// No connection, as opposed to a server that answers with an error.
    static func isConnectionFailure(_ error: Error) -> Bool {
        // "IPTV only with VPN" held the request back: the provider was not asked.
        if error is ProviderGateError { return true }
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
                .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff].contains(error.code)
    }

    // MARK: Account

    func signIn(_ credentials: XtreamCredentials, remember: Bool = true) async {
        refusedSignIn = nil
        signIn = .signingIn
        let client = XtreamClient(credentials: credentials)
        // Restoring the stored account (`remember` false): the cached catalog shows at once and the
        // server's answer replaces it. A new sign-in shows nothing before the server accepts it.
        if !remember, let cached = CatalogCache.load(accountKey: credentials.accountKey) {
            // The rows load their guide as they appear, so they need the client already.
            self.client = client
            self.credentials = credentials
            loadLiveState()
            apply(cached)
        }
        do {
            let account = try await client.account()
            self.client = client
            self.credentials = credentials
            maxConnections = max(1, account.maxConnections ?? 1)
            serverTimeZone = account.serverTimeZone
            if let zone = account.serverTimeZone { AppLog.detail(.app, "server time zone \(zone.identifier)") }
            #if DEBUG
            // IPTV_MAXCONN=<n>: the account's stream limit for this run (single-stream tests).
            if let value = ProcessInfo.processInfo.environment["IPTV_MAXCONN"].flatMap(Int.init) { maxConnections = max(1, value) }
            #endif
            tuners.limit = maxConnections
            if remember && !Self.skipKeychain { CredentialStore.save(credentials) }
            // To iCloud: a new login, or a stored one from before sync that iCloud lacks.
            syncedXtream = nil
            Task {
                if remember { await logins.save(credentials) } else if await logins.xtream() == nil { await logins.save(credentials) }
            }
            loadLiveState()
            #if DEBUG
            // IPTV_TESTHIDE=category:<id>,channel:<id>,…: hidden for this run (in memory), as on the
            // Mac; "show:" and "wait:" steps apply only there.
            for step in DebugEnv.hideSteps {
                switch step {
                case .category(let id, hidden: true): visibility.hiddenCategories.insert(id)
                case .channel(let id, hidden: true): visibility.hiddenChannels.insert(id)
                default: break
                }
            }
            // IPTV_FRESHRECORDINGS=1: start without the recordings of earlier test runs.
            if ProcessInfo.processInfo.environment["IPTV_FRESHRECORDINGS"] == "1" {
                try? FileManager.default.removeItem(at: Self.recordingsDirectory(accountKey: credentials.accountKey))
            }
            #endif
            recorder.activate(accountKey: credentials.accountKey)
            signIn = .signedIn
            if signingInFromICloud { iCloudSteps.finish(.provider, then: ICloudSignInStep(.channels)) }
            AppLog.info(.app, "signed in, \(maxConnections) stream(s)")
            try await loadCatalog()
            Task { await loadLibraryCatalog() }
            #if DEBUG
            autoplay()
            testRecord()
            addTestSubtitleTracks()
            #endif
        } catch {
            if error is ProviderGateError { refusedSignIn = (credentials, remember) }
            #if os(iOS)
            // The stored account without a connection: keep it and open the tabs anyway (design F).
            if !remember, Self.isConnectionFailure(error) || !isNetworkAvailable {
                self.client = client
                self.credentials = credentials
                loadLiveState()
                // Films and series as last loaded, so Start can name started episodes offline.
                applyCachedLibrary()
                Task { await loadStartedSeries() }
                signIn = .offline
                AppLog.warning(.catalog, "no connection, opened with \(channels.count) cached channels: \(error.localizedDescription)")
                retryWhileOffline()
                return
            }
            #endif
            signIn = channels.isEmpty ? .failed(error.localizedDescription) : .signedIn
            AppLog.error(.catalog, "sign-in or catalog failed: \(error.localizedDescription)")
        }
    }

    func signOut() {
        stop()
        seriesInfoStore?.removeAll()
        seriesInfo = [:]
        freshSeriesInfo = []
        recorder.activate(accountKey: nil)
        if !Self.skipKeychain { CredentialStore.delete() }
        client = nil
        credentials = nil
        categories = []
        channels = []
        signIn = .signedOut
        // The welcome screen offers the iCloud login again, for this session only (icloud-auto-signin).
        Task { syncedXtream = await logins.xtream() }
    }

    // MARK: Catalog and guide

    private func loadCatalog() async throws {
        guard let client, let credentials else { return }
        let categoryData = try await client.catalog(.liveCategories)
        let channelData = try await client.catalog(.liveStreams)
        let catalog = CatalogCache(categories: categoryData, channels: channelData)
        apply(catalog)
        catalog.save(accountKey: credentials.accountKey)
        AppLog.info(.catalog, "\(channels.count) channels in \(categories.count) categories")
    }

    private func apply(_ catalog: CatalogCache) {
        categories = (try? JSONDecoder().decode([XCategory].self, from: Self.debugEnlargedCategories(catalog.categories))) ?? []
        channels = (try? JSONDecoder().decode([LiveChannel].self, from: Self.debugEnlargedChannels(catalog.channels))) ?? []
        // Archive channels keep their past programme (catch-up design 5).
        guide.archiveDays = Dictionary(channels.filter { $0.archiveDays > 0 }.map { ($0.id, $0.archiveDays) }, uniquingKeysWith: { a, _ in a })
    }

    /// IPTV_TESTBIGLIVE=<n> (debug): the live channels repeated with new ids up to n, in memory, so
    /// the simulator has a provider-sized channel list (ios-guide-performance). Copies have no
    /// listings of their own.
    private static func debugEnlargedChannels(_ data: Data) -> Data {
        #if DEBUG
        guard let target = ProcessInfo.processInfo.environment["IPTV_TESTBIGLIVE"].flatMap(Int.init) else { return data }
        return DebugEnv.enlarged(data, to: target, id: "stream_id")
        #else
        return data
        #endif
    }

    /// IPTV_TESTBIGCATEGORIES=<n> (debug): the live categories repeated with new ids up to n, in
    /// memory, so All Categories has enough tiles to scroll. Copies have no channels.
    private static func debugEnlargedCategories(_ data: Data) -> Data {
        #if DEBUG
        guard let target = ProcessInfo.processInfo.environment["IPTV_TESTBIGCATEGORIES"].flatMap(Int.init) else { return data }
        return DebugEnv.enlarged(data, to: target, id: "category_id")
        #else
        return data
        #endif
    }

    func channels(in category: XCategory) -> [LiveChannel] {
        channels.filter { $0.categoryId == category.id }
    }

    /// Loads the channel's programme (call when the channel shows).
    func loadGuide(for channel: LiveChannel) async {
        await guide.load(channel.id, client: client)
    }

    /// What runs now on the channel, once its guide is loaded.
    func currentShow(on channel: LiveChannel, at date: Date = Date()) -> EPGEntry? {
        guide.guide(channel.id).entries?.first { $0.start <= date && date < $0.end }
    }

    // MARK: Playback

    func play(_ channel: LiveChannel) {
        if previewing?.id == channel.id {
            // The preview goes full screen on the same connection.
            previewing = nil
            engine.isMuted = baseMuted
            playing = channel
            noteRecent(channel.id)
            AppLog.info(.player, "play channel \(channel.id) from the preview")
            return
        }
        stopPreview()
        if playingRecording != nil { stopRecordingPlayback() }
        guard let client, let url = client.liveURL(channel.id) else { return }
        if let playing, playing.id != channel.id { tuners.release(playing.id, owner: .player) }
        let tuner = tuners.acquire(channel.id, url: url, owner: .player)
        playing = channel
        noteRecent(channel.id)
        engine.load(tuner: tuner)
        AppLog.info(.player, "play channel \(channel.id): \(channel.displayName)")
    }

    /// "Try Again" on the player's failure card (tvos-player-status design 6): the same item once
    /// more. A live channel gets a fresh connection; a film or recording keeps its saved position
    /// unless playback got further (saving a position near 0 would clear it).
    func retryPlayback() {
        if let recording = playingRecording {
            let key = ResumeStore.recordingKey(recording.id)
            if engine.progress.position > resume.position(key) { resume.save(key, position: engine.progress.position, duration: engine.progress.duration) }
            engine.stop()
            playingRecording = nil
            play(recording)
        } else if let item = playingVOD {
            if let key = item.resumeKey, engine.progress.position > resume.position(key) {
                resume.save(key, position: engine.progress.position, duration: engine.progress.duration)
                noteSeries(of: item)
            }
            jellyfinPlayback?.stop()
            jellyfinPlayback = nil
            engine.stop()
            playingVOD = nil
            play(item)
        } else if let channel = playing {
            AppLog.info(.player, "retry channel \(channel.id)")
            engine.stop()
            tuners.release(channel.id, owner: .player)
            play(channel)
        }
    }

    func stop() {
        if playingRecording != nil { stopRecordingPlayback(); return }
        if playingVOD != nil { stopVOD(); return }
        guard let playing else { return }
        AppLog.info(.player, "stop channel \(playing.id)")
        engine.stop()
        tuners.release(playing.id, owner: .player)
        self.playing = nil
    }

    // MARK: Preview

    /// Plays `channel` muted in Live TV's pane, unless that needs a connection a recording holds.
    func startPreview(_ channel: LiveChannel) {
        guard playing == nil, previewing?.id != channel.id, let client, let url = client.liveURL(channel.id) else { return }
        let blocked = tuners.blockers(for: channel.id, as: .player).contains { $0.owners != [.player] }
        guard !blocked else {
            AppLog.detail(.player, "no preview of \(channel.displayName): the account's streams are in use")
            stopPreview()
            return
        }
        stopPreview()
        baseMuted = engine.isMuted
        previewSound = false
        engine.isMuted = true
        let tuner = tuners.acquire(channel.id, url: url, owner: .player)
        previewing = channel
        engine.load(tuner: tuner)
        AppLog.info(.player, "preview channel \(channel.id): \(channel.displayName)")
    }

    func stopPreview() {
        guard let previewing else { return }
        engine.stop()
        tuners.release(previewing.id, owner: .player)
        self.previewing = nil
        engine.isMuted = baseMuted
    }

    /// Play/Pause on a channel row: the preview's sound on or off (debug builds stay muted).
    func togglePreviewSound() {
        guard previewing != nil else { return }
        previewSound.toggle()
        engine.isMuted = baseMuted || !previewSound
    }

    func togglePause() { engine.togglePause() }
    func skip(by seconds: Double) { engine.seek(by: seconds) }
    func goLive() { engine.goLive() }

    // MARK: Debug

    /// Debug builds never use the keychain with FERNSY_NO_KEYCHAIN=1 (like the Mac app).
    static var skipKeychain: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FERNSY_NO_KEYCHAIN"] == "1"
        #else
        false
        #endif
    }

    /// IPTV_SERVER/IPTV_USER/IPTV_PASS (debug builds): sign in without the keychain.
    static var debugCredentials: XtreamCredentials? {
        #if DEBUG
        DebugEnv.credentials
        #else
        nil
        #endif
    }

    /// Now Playing (now-playing-controls): the player's channel, recording or on-demand item with
    /// the second line the assistant's now_playing uses; not the Live TV preview.
    private func showNowPlaying() {
        if let channel = playing {
            NowPlaying.shared.show(title: channel.displayName, subtitle: currentShow(on: channel)?.title)
        } else if let recording = playingRecording {
            NowPlaying.shared.show(title: recording.title, subtitle: ItemText.channelAndTime(recording.channelName, recording.start))
        } else if let item = playingVOD {
            NowPlaying.shared.show(title: item.title, subtitle: item.subtitle)
        } else {
            NowPlaying.shared.clear()
        }
    }

    #if DEBUG
    /// IPTV_AUTOPLAY=live:<channel id>: plays that channel once the catalog is loaded.
    private func autoplay() {
        guard let spec = ProcessInfo.processInfo.environment["IPTV_AUTOPLAY"], spec.hasPrefix("live:"),
              let id = Int(spec.dropFirst(5)), let channel = channels.first(where: { $0.id == id }), playing == nil else { return }
        play(channel)
    }

    /// IPTV_TESTSUBTRACKS=<n>: every item gets n extra subtitle tracks ("Test 1" …) in its menu,
    /// for long track lists (the demo server's films have few).
    private func addTestSubtitleTracks() {
        guard testSubtitleTracks == nil, let count = ProcessInfo.processInfo.environment["IPTV_TESTSUBTRACKS"].flatMap(Int.init) else { return }
        let tracks = (1...max(1, count)).map { MediaTrack(id: Int32(9000 + $0), title: "Test \($0)") }
        testSubtitleTracks = engine.$media.compactMap { $0 }
            .filter { media in !media.subtitleTracks.contains { $0.id == tracks[0].id } }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.engine.addSubtitleTracks(tracks) }
    }
    #endif
}

/// The live catalog as the server sent it, in Caches: tvOS may delete it, then it loads again.
struct CatalogCache: Codable {
    let categories: Data
    let channels: Data

    private static func url(accountKey: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Fernsy/\(accountKey)/live-catalog.json")
    }

    static func load(accountKey: String) -> CatalogCache? {
        guard let data = try? Data(contentsOf: url(accountKey: accountKey)) else { return nil }
        return try? JSONDecoder().decode(CatalogCache.self, from: data)
    }

    func save(accountKey: String) {
        let url = Self.url(accountKey: accountKey)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
