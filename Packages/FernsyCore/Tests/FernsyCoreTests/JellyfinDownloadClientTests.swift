import Foundation
import Testing
@testable import FernsyCore
@testable import FernsyShared

/// The requests of Jellyfin downloads (jellyfin-offline-downloads 1.1, design C, F, G).
struct JellyfinDownloadClientTests {
    let client = JellyfinClient(base: URL(string: "http://127.0.0.1:8097")!, token: "secret-token")

    @Test func policyDecoding() throws {
        let me = try JellyfinModelsTests.decode(JFUserMe.self, "users_me")
        #expect(me.canDownload)
        let refused = try JellyfinJSON.decoder.decode(JFUserMe.self, from: Data(#"{"Id":"x","Policy":{"EnableContentDownloading":false}}"#.utf8))
        #expect(!refused.canDownload)
        // An older server without the field: allowed.
        let old = try JellyfinJSON.decoder.decode(JFUserMe.self, from: Data(#"{"Id":"x"}"#.utf8))
        #expect(old.canDownload)
    }

    @Test func originalUsesTheDownloadEndpointWithTheHeader() {
        let request = client.originalDownloadRequest(itemId: "abc")
        #expect(request.url?.absoluteString == "http://127.0.0.1:8097/Items/abc/Download")
        #expect(request.url?.query == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret-token\"") == true)
    }

    @Test func smallerVersionBody() throws {
        let body = JellyfinClient.downloadPlaybackInfoBody(userId: "u", mediaSourceId: "m", quality: .hd720, audioIndex: 2)
        #expect(body["AudioStreamIndex"] as? Int == 2)
        #expect(body["SubtitleStreamIndex"] as? Int == -1)
        #expect(body["EnableDirectPlay"] as? Bool == false)
        #expect(body["AllowVideoStreamCopy"] as? Bool == false)
        #expect(body["AllowAudioStreamCopy"] as? Bool == true)
        let profile = try #require(body["DeviceProfile"] as? [String: Any])
        let transcoding = try #require((profile["TranscodingProfiles"] as? [[String: Any]])?.first)
        #expect(transcoding["Container"] as? String == "ts")
        #expect(transcoding["AudioCodec"] as? String == "aac,ac3,eac3")
        let conditions = try #require((profile["CodecProfiles"] as? [[String: Any]])?.first?["Conditions"] as? [[String: Any]])
        #expect(conditions.contains { $0["Property"] as? String == "Height" && $0["Value"] as? String == "720" })
        #expect(conditions.contains { $0["Property"] as? String == "Width" && $0["Value"] as? String == "1280" })
        #expect(conditions.contains { $0["Property"] as? String == "VideoBitrate" && $0["Value"] as? String == "3000000" })
        #expect(conditions.contains { $0["Property"] as? String == "VideoRangeType" })
        // Without an audio choice the server's default is used.
        #expect(JellyfinClient.downloadPlaybackInfoBody(userId: "u", mediaSourceId: "m", quality: .hd1080, audioIndex: nil)["AudioStreamIndex"] == nil)
    }

    @Test func userDataBody() throws {
        let date = try #require(JellyfinDates.date("2026-12-30T10:20:30.1234567Z"))
        let body = JellyfinClient.userDataBody(positionTicks: 24_000_000_000, played: false, lastPlayed: date)
        #expect(body["PlaybackPositionTicks"] as? Int64 == 24_000_000_000)
        #expect(body["Played"] as? Bool == false)
        #expect(body["LastPlayedDate"] as? String == "2026-12-30T10:20:30.123Z")
        #expect(JellyfinClient.userDataBody(positionTicks: -5, played: false, lastPlayed: date)["PlaybackPositionTicks"] as? Int64 == 0)
        // Played: no resume position left behind.
        #expect(JellyfinClient.userDataBody(positionTicks: 24_000_000_000, played: true, lastPlayed: date)["PlaybackPositionTicks"] as? Int64 == 0)
    }

    @Test func jellyfinDates() {
        #expect(JellyfinDates.date("2026-12-30T10:20:30Z") != nil)
        #expect(JellyfinDates.date("2026-12-30T10:20:30.5Z")! < JellyfinDates.date("2026-12-30T10:20:30.6000000Z")!)
        #expect(JellyfinDates.date(nil) == nil)
        #expect(JellyfinDates.date("garbage") == nil)
    }
}
