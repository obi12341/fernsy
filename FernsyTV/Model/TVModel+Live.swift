import FernsyCore
import FernsyPlayer
import Foundation

/// The live lists of Apple TV, with the Mac's rules (LiveRules): favourites, recently watched,
/// hidden and adult categories and channels, and the categories pinned into Live TV's column.
/// Favourites and the history use the Mac's UserDefaults keys; the per-account values live in
/// UserDefaults too, because tvOS keeps nothing else for sure (design D of tvos-live).
extension TVModel {
    /// What Live TV's category column can show (FernsyCore, with its stored form).
    typealias LiveSource = FernsyCore.LiveSource

    /// Live TV's two views over one source.
    enum LiveView: String { case list, guide }

    // MARK: Loading and storing

    private var accountKey: String? { credentials?.accountKey }

    private func key(_ name: String) -> String? { accountKey.map { "\(name).\($0)" } }

    /// Reads the stored lists for the signed-in account. Test runs without the keychain keep
    /// everything in memory (they share the defaults with nothing, but stay repeatable).
    func loadLiveState() {
        let defaults = UserDefaults.standard
        if let view = liveKey("live.view").flatMap({ defaults.string(forKey: $0) }).flatMap(LiveView.init(rawValue:)) { liveView = view }
        chosenLiveSource = liveKey("live.source").flatMap { defaults.string(forKey: $0) }.flatMap(LiveSource.init(rawValue:))
        guard !Self.skipKeychain else { return }
        favorites = Set(defaults.stringArray(forKey: LiveRules.favoritesKey) ?? [])
        recentChannels = defaults.array(forKey: LiveRules.recentKey) as? [Int] ?? []
        visibility = ChannelVisibility.decoded(key("live.visibility").flatMap { defaults.data(forKey: $0) })
        pinned = PinnedCategories.decoded(key("live.pinned").flatMap { defaults.data(forKey: $0) })
        pullLiveValues()
    }

    func store(_ data: Data?, as name: String) {
        guard !Self.skipKeychain, let key = key(name) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Live TV's source and view. Test runs keep them in memory too, unless `IPTV_KEEPLIVE=1`
    /// (a UI test that relaunches) keeps them under their own keys.
    private func liveKey(_ name: String) -> String? {
        guard !Self.skipKeychain || ProcessInfo.processInfo.environment["IPTV_KEEPLIVE"] == "1" else { return nil }
        return key(name).map { Self.skipKeychain ? "uitest.\($0)" : $0 }
    }

    func storeLive(_ value: String, as name: String) {
        guard let key = liveKey(name) else { return }
        UserDefaults.standard.set(value, forKey: key)
    }

    /// The source both views show: the chosen one while it can be shown, otherwise Favourites
    /// when there are any, else All Channels.
    var liveSource: LiveSource {
        LiveSource.resolved(chosenLiveSource, hasFavorites: { !channels(for: .favorites).isEmpty },
                            isVisibleCategory: { id in visibleCategories.contains { $0.id == id } })
    }

    /// A click on an entry of the category column (or a tile of All Categories).
    func chooseLiveSource(_ source: LiveSource) {
        chosenLiveSource = source
        storeLive(source.rawValue, as: "live.source")
    }

    // MARK: Favourites and history

    func isFavorite(_ channel: LiveChannel) -> Bool { favorites.contains(LiveRules.favoriteKey(channel: channel.id)) }

    func toggleFavorite(_ channel: LiveChannel) {
        let key = LiveRules.favoriteKey(channel: channel.id)
        if favorites.contains(key) { favorites.remove(key) } else { favorites.insert(key) }
        if !Self.skipKeychain { UserDefaults.standard.set(Array(favorites), forKey: LiveRules.favoritesKey) }
    }

    func noteRecent(_ channelId: Int) {
        recentChannels = LiveRules.noting(channelId, in: recentChannels)
        if !Self.skipKeychain { UserDefaults.standard.set(recentChannels, forKey: LiveRules.recentKey) }
    }

    // MARK: Hiding and pinning

    func isHidden(_ channel: LiveChannel) -> Bool {
        visibility.isHidden(channel) || (!showAdult && isAdult(channel))
    }

    func setHidden(_ channel: LiveChannel, _ hidden: Bool) {
        var value = visibility
        if hidden { value.hiddenChannels.insert(channel.id) } else { value.hiddenChannels.remove(channel.id) }
        value.modifiedAt = Date()
        visibility = value
        store(value.encoded, as: "live.visibility")
        pushLiveValue(value, "visibility", value.modifiedAt)
    }

    func isCategoryHidden(_ category: XCategory) -> Bool { visibility.hiddenCategories.contains(category.id) }

    func setHidden(_ category: XCategory, _ hidden: Bool) {
        var value = visibility
        if hidden { value.hiddenCategories.insert(category.id) } else { value.hiddenCategories.remove(category.id) }
        value.modifiedAt = Date()
        visibility = value
        store(value.encoded, as: "live.visibility")
        pushLiveValue(value, "visibility", value.modifiedAt)
        if hidden && pinned.contains(category.id) { setPinned(category, false) }
    }

    func isPinned(_ category: XCategory) -> Bool { pinned.contains(category.id) }

    func setPinned(_ category: XCategory, _ value: Bool) {
        var list = pinned
        list.set(category.id, pinned: value)
        pinned = list
        store(list.encoded, as: "live.pinned")
        pushLiveValue(list, "pinned", list.modifiedAt)
    }

    /// Marked as adult by the provider or in a category detected as adult; hidden unless
    /// Jugendschutz shows adult categories (tv-ios-hidden-and-youth-protection).
    func isAdult(_ channel: LiveChannel) -> Bool {
        channel.isAdult || adultCategoryIDs.contains(channel.categoryId ?? "")
    }

    // MARK: Lists

    /// Categories the user can see (not hidden; adult ones only while Jugendschutz shows them),
    /// in the provider's order.
    var visibleCategories: [XCategory] {
        categories.filter { (showAdult || !adultCategoryIDs.contains($0.id)) && !isCategoryHidden($0) }
    }

    // MARK: Ausgeblendet (tv-ios-hidden-and-youth-protection)

    /// The account's hidden categories the catalog still has, in the provider's order.
    var hiddenCategories: [XCategory] {
        categories.filter { visibility.hiddenCategories.contains($0.id) }
    }

    /// The account's hidden channels the catalog still has, by name; channels hidden only through
    /// their category come back with it and are not listed.
    var hiddenChannels: [LiveChannel] {
        channels.filter { visibility.hiddenChannels.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// "Alle einblenden": every hidden category and channel at once.
    func showAllHidden() {
        var value = visibility
        value.hiddenCategories.removeAll()
        value.hiddenChannels.removeAll()
        value.modifiedAt = Date()
        visibility = value
        store(value.encoded, as: "live.visibility")
        pushLiveValue(value, "visibility", value.modifiedAt)
    }

    var pinnedCategories: [XCategory] {
        pinned.categories.compactMap { id in visibleCategories.first { $0.id == id } }
    }

    /// The visible channels of a source, in its order.
    func channels(for source: LiveSource) -> [LiveChannel] {
        switch source {
        case .favorites: channels.filter { isFavorite($0) && !isHidden($0) }
        // Adult channels in Zuletzt gesehen only when both Jugendschutz settings are on (Mac rule).
        case .recent: recentChannels.compactMap { id in channels.first { $0.id == id } }
            .filter { !isHidden($0) && (showAdultInRecent || !isAdult($0)) }
        case .all: channels.filter { !isHidden($0) }
        case .category(let id): channels.filter { $0.categoryId == id && !isHidden($0) }
        }
    }

    /// The strip's channels: the zap source's visible ones, starting at the playing channel
    /// (the whole list if the source has none left, as zapping on the Mac).
    var zapChannels: [LiveChannel] {
        var list = channels(for: zapSource)
        if list.isEmpty { list = channels(for: .all) }
        guard let playing, let index = list.firstIndex(where: { $0.id == playing.id }) else { return list }
        return Array(list[index...] + list[..<index])
    }

    /// Zapping to `channel`: when a recording holds the connection it needs, asks first, as the
    /// Mac does; the recording stops only if the user agrees.
    func zap(to channel: LiveChannel) async {
        let held = tuners.blockers(for: channel.id, as: .player).flatMap(\.owners).compactMap { owner -> Recording? in
            guard case .recording(let id) = owner else { return nil }
            return recorder.recordings.first { $0.id == id && $0.status == .recording }
        }
        if let recording = held.first {
            let stop = await ask(
                title: String(localized: "“\(recording.title)” Is Being Recorded"),
                message: String(localized: "Your account allows \(maxConnections) stream(s) at a time. Switching to \(channel.displayName) stops the recording."),
                confirm: String(localized: "Stop Recording and Switch"), cancel: String(localized: "Keep Recording"),
                timeout: 60, timeoutAnswer: false)
            guard stop else { return }
            for recording in held { recorder.stop(recording.id) }
        } else if let order = cloud.server.blockingOrder(for: channel.id, local: Set(recorder.recordings.filter { $0.status == .recording }.map(\.channelId)),
                                                         limit: maxConnections) {
            // The server's recording cannot be stopped from here: watching may cut into it.
            let watch = await ask(
                title: String(localized: "Recording on Fernsy Server"),
                message: String(localized: "Fernsy Server is recording “\(order.order.title)”. Your account allows only \(maxConnections) stream(s) at a time, so watching \(channel.displayName) now can interrupt that recording."),
                confirm: String(localized: "Watch Anyway"), cancel: String(localized: "Cancel"),
                timeout: 60, timeoutAnswer: false)
            guard watch else { return }
        }
        play(channel)
    }

    /// A past show from the channel's archive (catch-up): it takes a connection like a channel, so
    /// when recordings hold all of them it asks first, as zapping does.
    func playArchive(_ show: EPGEntry, on channel: LiveChannel) async {
        guard Archive.isPlayable(show, on: channel) else { return }
        let held = tuners.archiveBlockers().flatMap(\.owners).compactMap { owner -> Recording? in
            guard case .recording(let id) = owner else { return nil }
            return recorder.recordings.first { $0.id == id && $0.status == .recording }
        }
        if let recording = held.first {
            let stop = await ask(
                title: String(localized: "“\(recording.title)” Is Being Recorded"),
                message: String(localized: "Your account allows \(maxConnections) stream(s) at a time. Playing “\(show.title)” from the archive stops the recording."),
                confirm: String(localized: "Stop Recording and Play"), cancel: String(localized: "Keep Recording"),
                timeout: 60, timeoutAnswer: false)
            guard stop else { return }
            for recording in held { recorder.stop(recording.id) }
        }
        AppLog.info(.player, "archive \(show.title) on \(channel.displayName)")
        play(.archive(show, channel))
    }

    /// "Next Channel" on the player's failure card: the channel after the playing one in the
    /// zap list, with the same question when a recording holds the connection.
    func zapToNext() async {
        guard let next = zapChannels.dropFirst().first else { return }
        await zap(to: next)
    }

    /// The upcoming shows after the current one, once the guide is loaded.
    func nextShows(on channel: LiveChannel, count: Int = 2, at date: Date = Date()) -> [EPGEntry] {
        Array((guide.guide(channel.id).entries ?? []).filter { $0.start > date }.prefix(count))
    }
}
