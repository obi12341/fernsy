import FernsyCore
import Foundation

/// What the download menus on the Mac, iPhone and iPad offer and do (jellyfin-offline-downloads
/// design C, H): the choices with sizes for an item or a season on this device, and queuing them.
@MainActor
public enum JellyfinDownloadOptions {
    /// The audio track a smaller version would carry, by the language settings.
    static func audio(of source: JFMediaSource, store: JellyfinStore) -> JFMediaStream? {
        let streams = source.mediaStreams ?? []
        let index = store.chooseDownloadAudio(streams)
        return streams.first { $0.type == "Audio" && $0.index == index } ?? streams.first { $0.type == "Audio" }
    }

    /// The menu's choices for a film or an episode (empty without media information).
    public static func choices(for item: JFItem, store: JellyfinStore) -> [JellyfinDownloadChoice] {
        guard let source = item.mediaSources?.first else { return [] }
        return JellyfinDownloadEstimate.choices(source: source, runTimeTicks: item.runTimeTicks, audio: audio(of: source, store: store),
                                                playsOriginal: JellyfinPlayability.playsOriginal(source),
                                                allQualities: JellyfinStore.offersAllQualities)
    }

    /// A season's choices: the qualities its first episode offers, with the sizes of the episodes
    /// not downloaded yet added up.
    public static func seasonChoices(_ episodes: [JFItem], store: JellyfinStore) -> [JellyfinDownloadChoice] {
        let missing = episodes.filter { store.downloads?.download(for: $0.id) == nil }
        guard let first = missing.first else { return [] }
        return choices(for: first, store: store).map { choice in
            let total = missing.reduce(Int64(0)) { $0 + bytes(of: $1, quality: choice.quality, store: store) }
            let playable = choice.quality != .original || missing.allSatisfy { $0.mediaSources?.first.map(JellyfinPlayability.playsOriginal) ?? true }
            return JellyfinDownloadChoice(quality: choice.quality, bytes: total, playsOffline: playable)
        }
    }

    static func bytes(of item: JFItem, quality: JellyfinDownloadQuality, store: JellyfinStore) -> Int64 {
        guard let source = item.mediaSources?.first else { return 0 }
        if quality == .original { return JellyfinDownloadEstimate.originalBytes(source, runTimeTicks: item.runTimeTicks) ?? 0 }
        return JellyfinDownloadEstimate.bytes(quality, runTimeTicks: source.runTimeTicks ?? item.runTimeTicks, audio: audio(of: source, store: store)) ?? 0
    }

    /// Queues a film or an episode. Throws `JellyfinDownloads.NotEnoughSpace`.
    public static func download(_ item: JFItem, choice: JellyfinDownloadChoice, store: JellyfinStore) throws {
        try store.downloads?.add(item, quality: choice.quality, expectedBytes: choice.bytes)
    }

    /// From a menu where the item's media is not loaded yet (a grid's context menu): loads the
    /// details, then queues it with the size of that quality.
    public static func download(itemId: String, quality: JellyfinDownloadQuality, store: JellyfinStore) async throws {
        await store.loadDetail(itemId)
        guard let item = store.details[itemId] else { return }
        let choice = JellyfinDownloadChoice(quality: quality, bytes: bytes(of: item, quality: quality, store: store), playsOffline: true)
        try download(item, choice: choice, store: store)
    }

    /// Queues a season's missing episodes with one quality; returns how many.
    @discardableResult
    public static func downloadSeason(_ episodes: [JFItem], quality: JellyfinDownloadQuality, store: JellyfinStore) throws -> Int {
        try store.downloads?.addSeason(episodes, quality: quality, expectedBytes: { bytes(of: $0, quality: quality, store: store) }) ?? 0
    }

    /// "38 GB", "about 7 GB": sizes of smaller versions are estimates.
    public static func sizeText(_ choice: JellyfinDownloadChoice) -> String {
        let size = ByteCountFormatter.string(fromByteCount: choice.bytes, countStyle: .file)
        return choice.quality == .original ? size : String(localized: "about \(size)", bundle: .module)
    }

    /// "Original", "1080p", "720p".
    public static func qualityName(_ quality: JellyfinDownloadQuality) -> String {
        quality == .original ? String(localized: "Original", bundle: .module) : quality.rawValue
    }
}
