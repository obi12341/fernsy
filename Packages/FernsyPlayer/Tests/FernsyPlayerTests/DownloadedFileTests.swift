import CFFShim
import Foundation
import Testing
@testable import FernsyPlayer

/// Downloaded Jellyfin files (jellyfin-offline-downloads 1.2): the original and a smaller version
/// the server converted to MPEG-TS open with the right duration and seek quickly to a
/// keyframe near the target. The files come from the test
/// Jellyfin (`scripts/jellyfin-test-server.sh`, the 8-minute Fixture Film) into
/// build/jellyfin-test/downloads; the tests are skipped without them.
@Suite(.serialized) struct DownloadedFileTests {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../build/jellyfin-test/downloads").standardized
    static let original = folder.appending(path: "Fixture Film original.mkv")
    static let smaller = folder.appending(path: "Fixture Film 480p.ts")
    static let haveFiles = FileManager.default.fileExists(atPath: smaller.path) && FileManager.default.fileExists(atPath: original.path)

    struct Opened {
        var duration: Double
        /// The keyframe at or before the target that seeking reached (stream time from the start),
        /// and how long seeking and decoding it took.
        var landedAt: Double
        var seekSeconds: Double
    }

    /// Through the player's own file source and FFmpeg callbacks (the vendored FFmpeg has no
    /// file protocol), seeking as the stills do: the keyframe at or before the target.
    static func open(_ url: URL, seekTo target: Double) throws -> Opened {
        let grabber = FrameGrabber(source: FileByteSource(url: url, isGrowing: { false }), tileWidth: 320)
        try grabber.open()
        defer { grabber.close() }
        let start = Date()
        let still = try #require(grabber.still(atStreamTime: grabber.startTime + target))
        return Opened(duration: grabber.duration ?? 0, landedAt: still.streamTime - grabber.startTime,
                      seekSeconds: Date().timeIntervalSince(start))
    }

    @Test(.enabled(if: haveFiles)) func smallerVersionSeeksByTimestamp() throws {
        // MPEG-TS has no index: seeking lands on the first keyframe after the target (up to 5 s
        // late with the server's keyframe every 5 s). Seeking 6 s earlier reaches the keyframe
        // before it, from which the player decodes on to the target (design E, "As built").
        let late = try Self.open(Self.smaller, seekTo: 240)
        #expect(late.landedAt > 240 && late.landedAt < 246, "landed at \(late.landedAt)")
        let file = try Self.open(Self.smaller, seekTo: 240 - 6)
        #expect(abs(file.duration - 480) < 1)
        #expect(file.landedAt <= 240.1 && file.landedAt > 234, "landed at \(file.landedAt)")
        #expect(file.seekSeconds < 0.5, "seeking took \(file.seekSeconds) s")
    }

    @Test(.enabled(if: haveFiles)) func originalSeeks() throws {
        let file = try Self.open(Self.original, seekTo: 240)
        #expect(abs(file.duration - 480) < 1)
        // x264's default keyframe distance: 250 frames, 10 s at 25 fps.
        #expect(file.landedAt <= 240.1 && file.landedAt > 229, "landed at \(file.landedAt)")
        #expect(file.seekSeconds < 0.5, "seeking took \(file.seekSeconds) s")
    }
}
