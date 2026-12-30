import Foundation

/// One entry of the download menu: a quality with its expected size.
public struct JellyfinDownloadChoice: Equatable, Sendable {
    public let quality: JellyfinDownloadQuality
    public let bytes: Int64
    /// False for an original this device cannot play itself: it would not play offline.
    public let playsOffline: Bool

    public init(quality: JellyfinDownloadQuality, bytes: Int64, playsOffline: Bool) {
        self.quality = quality
        self.bytes = bytes
        self.playsOffline = playsOffline
    }
}

/// Expected sizes and the offered qualities (jellyfin-offline-downloads design C).
public enum JellyfinDownloadEstimate {
    /// Container and stream overhead on top of the bitrates.
    static let overhead = 1.03
    /// A smaller version is offered only below this share of the original's size.
    static let worthIt = 0.8

    /// The audio of a smaller version: copied when the server can copy it, otherwise AAC.
    public static func audioBitrate(_ audio: JFMediaStream?) -> Int {
        if let audio, JellyfinDownloadQuality.copiedAudioCodecs.contains((audio.codec ?? "").lowercased()) {
            return audio.bitRate ?? 384_000
        }
        return (audio?.channels ?? 2) > 2 ? 384_000 : 192_000
    }

    /// The original's size from the server, else from its bitrate and runtime.
    public static func originalBytes(_ source: JFMediaSource, runTimeTicks: Int64?) -> Int64? {
        if let size = source.size, size > 0 { return size }
        guard let bitrate = source.bitrate, let ticks = source.runTimeTicks ?? runTimeTicks else { return nil }
        return Int64(Double(bitrate) / 8 * JellyfinTicks.seconds(ticks))
    }

    /// The expected size of a smaller version.
    public static func bytes(_ quality: JellyfinDownloadQuality, runTimeTicks: Int64?, audio: JFMediaStream?) -> Int64? {
        guard let video = quality.videoBitrate, let ticks = runTimeTicks, ticks > 0 else { return nil }
        let bitsPerSecond = Double(video + audioBitrate(audio))
        return Int64(bitsPerSecond / 8 * JellyfinTicks.seconds(ticks) * overhead)
    }

    /// The menu's choices in order. Smaller versions only when clearly smaller than the original
    /// (or always with `allQualities`, the test switch for the small fixture files); they come
    /// first when this device cannot play the original.
    public static func choices(source: JFMediaSource, runTimeTicks: Int64?, audio: JFMediaStream?,
                               playsOriginal: Bool, allQualities: Bool = false) -> [JellyfinDownloadChoice] {
        let ticks = source.runTimeTicks ?? runTimeTicks
        let original = originalBytes(source, runTimeTicks: ticks)
        let smaller: [JellyfinDownloadChoice] = [JellyfinDownloadQuality.hd1080, .hd720].compactMap { quality in
            guard let bytes = bytes(quality, runTimeTicks: ticks, audio: audio) else { return nil }
            if !allQualities, let original, Double(bytes) >= Double(original) * worthIt { return nil }
            return JellyfinDownloadChoice(quality: quality, bytes: bytes, playsOffline: true)
        }
        let originalChoice = JellyfinDownloadChoice(quality: .original, bytes: original ?? 0, playsOffline: playsOriginal)
        return playsOriginal || smaller.isEmpty ? [originalChoice] + smaller : smaller + [originalChoice]
    }
}
