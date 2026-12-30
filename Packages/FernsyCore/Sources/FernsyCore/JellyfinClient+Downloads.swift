import Foundation

/// How a Jellyfin item is downloaded (jellyfin-offline-downloads design C): the original file, or
/// a smaller version the server converts while it sends it.
public enum JellyfinDownloadQuality: String, Codable, CaseIterable, Sendable {
    case original
    case hd1080 = "1080p"
    case hd720 = "720p"

    /// The video limits of a smaller version; nil for the original.
    public var maxHeight: Int? {
        switch self {
        case .original: nil
        case .hd1080: 1080
        case .hd720: 720
        }
    }

    /// Jellyfin scales a progressive transcode by width only: the height alone is ignored
    /// (seen on the test server, 1.2), so both go into the profile.
    public var maxWidth: Int? {
        switch self {
        case .original: nil
        case .hd1080: 1920
        case .hd720: 1280
        }
    }

    public var videoBitrate: Int? {
        switch self {
        case .original: nil
        case .hd1080: 7_000_000
        case .hd720: 3_000_000
        }
    }

    /// The container of a smaller version: a finished MPEG-TS file seeks by timestamps (design C).
    public static let transcodeContainer = "ts"
    /// Audio codecs the server copies into a smaller version; others become AAC.
    public static let copiedAudioCodecs: Set<String> = ["aac", "ac3", "eac3"]
}

extension JellyfinClient {
    /// The signed-in user with the server's policy (design G).
    public func me() async throws -> JFUserMe {
        try await get("Users/Me")
    }

    /// A request with Fernsy's authorization header, for transfers outside this client's session
    /// (the background download session). Never log the request: the header holds the token.
    public func authorizedRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        return request
    }

    /// The original file through Jellyfin's download endpoint, which honours the account's
    /// download permission and answers ranges (design C).
    public func originalDownloadRequest(itemId: String) -> URLRequest {
        authorizedRequest(base.appendingPathComponent("Items/\(itemId)/Download"))
    }

    /// A smaller version: asks the server for a transcode with the download profile and returns
    /// the request for its stream. The response has no length; the server converts while it sends.
    public func downloadTranscodeRequest(userId: String, itemId: String, mediaSourceId: String,
                                         quality: JellyfinDownloadQuality, audioIndex: Int?) async throws -> URLRequest {
        let body = Self.downloadPlaybackInfoBody(userId: userId, mediaSourceId: mediaSourceId, quality: quality, audioIndex: audioIndex)
        let data = try await request("POST", "Items/\(itemId)/PlaybackInfo", query: ["userId": userId],
                                     body: try JSONSerialization.data(withJSONObject: body))
        let info = try Self.decoder.decode(JFPlaybackInfo.self, from: data)
        guard let path = info.mediaSources.first?.transcodingUrl,
              let url = URL(string: path, relativeTo: base.appendingPathComponent("/"))?.absoluteURL else {
            throw JellyfinError.http(422)
        }
        // The server puts the token into the URL too; the header is enough, and the URL stays in
        // the system's session store for as long as the transfer runs.
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = components?.queryItems?.filter { !["apikey", "api_key"].contains($0.name.lowercased()) }
        components?.queryItems = query
        return authorizedRequest(components?.url ?? url)
    }

    /// The `PlaybackInfo` body of a smaller version: one audio track, no subtitles in the stream
    /// (they are stored beside it), video re-encoded within the quality's height and bitrate,
    /// Dolby Vision excluded so the server tone-maps it as when streaming.
    static func downloadPlaybackInfoBody(userId: String, mediaSourceId: String, quality: JellyfinDownloadQuality,
                                         audioIndex: Int?) -> [String: Any] {
        let height = quality.maxHeight ?? 2160
        let width = quality.maxWidth ?? 3840
        let videoBitrate = quality.videoBitrate ?? 120_000_000
        let maxBitrate = videoBitrate + 1_000_000
        let profile: [String: Any] = [
            "Name": "Fernsy Download",
            "MaxStreamingBitrate": maxBitrate,
            "DirectPlayProfiles": [] as [Any],
            "TranscodingProfiles": [[
                "Container": JellyfinDownloadQuality.transcodeContainer, "Type": "Video", "VideoCodec": "h264,hevc",
                "AudioCodec": JellyfinDownloadQuality.copiedAudioCodecs.sorted().joined(separator: ","),
                "Protocol": "http", "Context": "Streaming", "MaxAudioChannels": "6", "CopyTimestamps": false,
            ]],
            "CodecProfiles": [[
                "Type": "Video",
                "Conditions": [
                    ["Condition": "EqualsAny", "Property": "VideoRangeType", "Value": "SDR|HDR10|HLG", "IsRequired": true],
                    ["Condition": "LessThanEqual", "Property": "Width", "Value": String(width), "IsRequired": true],
                    ["Condition": "LessThanEqual", "Property": "Height", "Value": String(height), "IsRequired": true],
                    ["Condition": "LessThanEqual", "Property": "VideoBitrate", "Value": String(videoBitrate), "IsRequired": true],
                ],
            ]],
            "SubtitleProfiles": [["Format": "srt", "Method": "External"], ["Format": "subrip", "Method": "External"]],
        ]
        var body: [String: Any] = [
            "UserId": userId, "MediaSourceId": mediaSourceId, "DeviceProfile": profile, "MaxStreamingBitrate": maxBitrate,
            "StartTimeTicks": 0, "EnableDirectPlay": false, "EnableDirectStream": false, "EnableTranscoding": true,
            "AllowVideoStreamCopy": false, "AllowAudioStreamCopy": true, "AutoOpenLiveStream": false,
            "SubtitleStreamIndex": -1,
        ]
        if let audioIndex { body["AudioStreamIndex"] = audioIndex }
        return body
    }

    /// Writes the watched state of an offline playback (design F). Servers before 10.9 only know
    /// the older route; a 404 tries that one.
    public func setUserData(userId: String, itemId: String, positionTicks: Int64, played: Bool, lastPlayed: Date) async throws {
        let body = try JSONSerialization.data(withJSONObject: Self.userDataBody(positionTicks: positionTicks, played: played,
                                                                               lastPlayed: lastPlayed))
        try await Self.withLegacyRoute(
            { _ = try await request("POST", "UserItems/\(itemId)/UserData", query: ["userId": userId], body: body) },
            legacy: { _ = try await request("POST", "Users/\(userId)/Items/\(itemId)/UserData", body: body) })
    }

    /// The newer route first; a 404 (a server before 10.9) tries the older one.
    static func withLegacyRoute(_ current: () async throws -> Void, legacy: () async throws -> Void) async throws {
        do {
            try await current()
        } catch JellyfinError.http(404) {
            try await legacy()
        }
    }

    static func userDataBody(positionTicks: Int64, played: Bool, lastPlayed: Date) -> [String: Any] {
        // A played item has no resume position, as when the server marks it itself.
        ["PlaybackPositionTicks": played ? Int64(0) : max(0, positionTicks), "Played": played,
         "LastPlayedDate": JellyfinDates.string(lastPlayed)]
    }
}

/// Jellyfin's dates: UTC ISO 8601 with up to seven fractional digits.
public enum JellyfinDates {
    private static func formatter(fractional: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return f
    }

    public static func string(_ date: Date) -> String {
        formatter(fractional: true).string(from: date)
    }

    public static func date(_ string: String?) -> Date? {
        guard var text = string else { return nil }
        // Foundation reads at most three fractional digits; Jellyfin writes seven.
        if let dot = text.firstIndex(of: ".") {
            let digits = text[text.index(after: dot)...].prefix { $0.isNumber }
            if digits.count > 3 { text.replaceSubrange(text.index(dot, offsetBy: 4)..<digits.endIndex, with: "") }
        }
        return formatter(fractional: true).date(from: text) ?? formatter(fractional: false).date(from: text)
    }
}
