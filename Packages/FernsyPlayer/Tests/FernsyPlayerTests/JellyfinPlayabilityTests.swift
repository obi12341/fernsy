import FernsyCore
import Foundation
import Testing
@testable import FernsyPlayer

/// The shared decision whether the device plays a Jellyfin original itself (jellyfin-offline-downloads 1.3).
struct JellyfinPlayabilityTests {
    static func source(codec: String, range: String? = nil) -> JFMediaSource {
        JFMediaSource(id: "m", name: nil, container: "mkv", mediaStreams: [
            JFMediaStream(type: "Video", codec: codec, language: nil, displayTitle: nil, isExternal: false, index: 0, videoRangeType: range),
            JFMediaStream(type: "Audio", codec: "aac", language: "eng", displayTitle: nil, isExternal: false, index: 1),
        ])
    }

    @Test func commonCodecsPlay() {
        #expect(JellyfinPlayability.playsOriginal(Self.source(codec: "h264")))
        #expect(JellyfinPlayability.playsOriginal(Self.source(codec: "hevc", range: "HDR10")))
    }

    @Test func unknownCodecNeedsTheServer() {
        #expect(JellyfinPlayability.transcodeReason(Self.source(codec: "nosuchcodec")) == "Codec nosuchcodec")
    }

    @Test func dolbyVisionProfile5FollowsTheDecoder() {
        let reason = JellyfinPlayability.transcodeReason(Self.source(codec: "hevc", range: "DOVI"))
        #expect((reason == nil) == DVDecoder.isAvailable)
    }

    @Test func noVideoPlays() {
        #expect(JellyfinPlayability.playsOriginal(JFMediaSource(id: "m", name: nil, container: "mp3", mediaStreams: [])))
    }
}
