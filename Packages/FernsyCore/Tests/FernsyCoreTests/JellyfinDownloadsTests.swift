import Foundation
import Testing
@testable import FernsyCore
@testable import FernsyShared

/// Jellyfin downloads (jellyfin-offline-downloads 2.2, 2.3): queue order, seasons, cancel and
/// remove, space, failures, relaunch, the stored item of a smaller version, the size estimates.
@MainActor
@Suite(.serialized)
struct JellyfinDownloadsTests {
    final class FakeTransfer: CloudDownloadTransfer {
        var onEvent: ((CloudDownloadEvent) -> Void)?
        var started: [(id: String, request: URLRequest, resumeData: Data?)] = []
        var cancelled: [String] = []
        var system: Set<String> = []
        func start(id: String, request: URLRequest, resumeData: Data?) { started.append((id, request, resumeData)); system.insert(id) }
        /// A transfer that ended (finished or failed) is no longer the system's.
        func send(_ event: CloudDownloadEvent) {
            switch event {
            case .finished(let id, _), .failed(let id, _, _, _): system.remove(id)
            case .progress: break
            }
            onEvent?(event)
        }
        func cancel(id: String) { cancelled.append(id); system.remove(id) }
        func running() async -> Set<String> { system }
    }

    final class FakeSource: JellyfinDownloadSource {
        var items: [String: JFItem] = [:]
        var renewed = 0
        var mediaRequests: [(String, JellyfinDownloadQuality, Int?)] = []
        func details(_ itemId: String) async throws -> JFItem {
            guard let item = items[itemId] else { throw JellyfinError.http(404) }
            return item
        }
        func image(_ url: String) async -> Data? { Data("jpg".utf8) }
        func posterURL(_ item: JFItem) -> String? { "http://jf/poster/\(item.id)" }
        func thumbURL(_ item: JFItem) -> String? { "http://jf/thumb/\(item.id)" }
        func subtitle(itemId: String, mediaSourceId: String, index: Int) async throws -> String { "1\n00:00:01,000 --> 00:00:02,000\nHallo \(index)\n" }
        func segments(_ itemId: String) async throws -> [JFMediaSegment] { [JFMediaSegment(type: "Intro", startTicks: 0, endTicks: 100_000_000)] }
        func mediaRequest(item: JFItem, source: JFMediaSource, quality: JellyfinDownloadQuality, audioIndex: Int?) async throws -> URLRequest {
            mediaRequests.append((item.id, quality, audioIndex))
            return URLRequest(url: URL(string: "http://jf/\(item.id)/\(quality.rawValue)")!)
        }
        func renewSession() async -> Bool { renewed += 1; return true }
    }

    static func stream(_ type: String, _ index: Int, codec: String, external: Bool = false, text: Bool = false, language: String? = nil) -> JFMediaStream {
        JFMediaStream(type: type, codec: codec, language: language, displayTitle: language, isExternal: external, index: index,
                      isTextSubtitleStream: text)
    }

    /// Like the fixture film: an external SRT (Jellyfin index 0), video 1, German and English audio 2, 3, an embedded PGS 4.
    static func film(_ id: String = "film", size: Int64 = 1000) -> JFItem {
        var item = try! JellyfinJSON.decoder.decode(JFItem.self, from: Data(#"{"Id":"\#(id)","Name":"Film \#(id)","Type":"Movie","RunTimeTicks":4800000000}"#.utf8))
        item.mediaSources = [JFMediaSource(id: id, name: nil, container: "mkv", mediaStreams: [
            stream("Subtitle", 0, codec: "subrip", external: true, text: true, language: "eng"),
            stream("Video", 1, codec: "h264"),
            stream("Audio", 2, codec: "dts", language: "ger"),
            stream("Audio", 3, codec: "aac", language: "eng"),
            stream("Subtitle", 4, codec: "pgssub", language: "ger"),
        ], runTimeTicks: 4_800_000_000, size: size)]
        return item
    }

    static func episode(_ id: String, season: Int, number: Int, series: String = "show") -> JFItem {
        var item = try! JellyfinJSON.decoder.decode(JFItem.self, from: Data(#"{"Id":"\#(id)","Name":"E\#(number)","Type":"Episode","SeriesId":"\#(series)","SeriesName":"Show","ParentIndexNumber":\#(season),"IndexNumber":\#(number)}"#.utf8))
        item.mediaSources = [JFMediaSource(id: id, name: nil, container: "mkv", mediaStreams: [stream("Video", 0, codec: "h264"), stream("Audio", 1, codec: "aac")], size: 500)]
        return item
    }

    let dir = FileManager.default.temporaryDirectory.appending(path: "jf-downloads-\(UUID())", directoryHint: .isDirectory)

    func make(_ transfer: FakeTransfer, _ source: FakeSource, free: Int64? = nil) -> JellyfinDownloads {
        JellyfinDownloads(directory: dir, transfer: transfer, source: source, freeSpace: { free },
                          chooseAudio: { streams in streams.first { $0.type == "Audio" && $0.language == "ger" }?.index })
    }

    /// Lets the store's start task run.
    func settle() async { for _ in 0..<20 { await Task.yield() } }

    func finish(_ transfer: FakeTransfer, _ id: String, bytes: Int) throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "part-\(UUID())")
        try Data(count: bytes).write(to: file)
        transfer.send(.finished(id: id, file: file))
    }

    @Test func oneAtATimeInOrder() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a"), "b": Self.film("b")]
        let store = make(transfer, source)
        try store.add(Self.film("a"), quality: .original, expectedBytes: 1000)
        try store.add(Self.film("b"), quality: .original, expectedBytes: 1000)
        await settle()
        #expect(transfer.started.map(\.id) == ["a"])
        #expect(store.download(for: "b")?.state == .waiting)
        try finish(transfer, "a", bytes: 1000)
        await settle()
        #expect(store.isDownloaded("a"))
        #expect(transfer.started.map(\.id) == ["a", "b"])
        #expect(FileManager.default.fileExists(atPath: store.mediaURL("a")!.path))
        #expect(store.mediaURL("a")!.lastPathComponent == "media.mkv")
        #expect(store.usedBytes == 1000)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func seasonSkipsWhatIsThere() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        let episodes = (1...8).map { Self.episode("e\($0)", season: 2, number: $0) }
        for e in episodes { source.items[e.id] = e }
        let store = make(transfer, source)
        try store.add(episodes[2], quality: .original, expectedBytes: 500)
        await settle()
        try finish(transfer, "e3", bytes: 500)
        await settle()
        let queued = try store.addSeason(episodes.reversed(), quality: .hd720, expectedBytes: { _ in 300 })
        #expect(queued == 7)
        #expect(store.downloads.map(\.id) == ["e3", "e1", "e2", "e4", "e5", "e6", "e7", "e8"])
        #expect(store.downloads.dropFirst().allSatisfy { $0.quality == .hd720 })
        #expect(try store.addSeason(episodes, quality: .hd720, expectedBytes: { _ in 300 }) == 0)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func cancelRemovesTheDirectoryAndGoesOn() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a"), "b": Self.film("b")]
        let store = make(transfer, source)
        try store.add(Self.film("a"), quality: .original, expectedBytes: 1000)
        try store.add(Self.film("b"), quality: .original, expectedBytes: 1000)
        await settle()
        #expect(FileManager.default.fileExists(atPath: store.itemDirectory("a").path))
        store.remove("a")
        await settle()
        #expect(transfer.cancelled == ["a"])
        #expect(!FileManager.default.fileExists(atPath: store.itemDirectory("a").path))
        #expect(transfer.started.map(\.id) == ["a", "b"])
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func notEnoughSpace() throws {
        let store = make(FakeTransfer(), FakeSource(), free: 5_000_000_000)
        #expect(throws: JellyfinDownloads.NotEnoughSpace.self) {
            try store.add(Self.film(size: 6_000_000_000), quality: .original, expectedBytes: 6_000_000_000)
        }
        #expect(store.downloads.isEmpty)
        do {
            try store.add(Self.film(size: 6_000_000_000), quality: .original, expectedBytes: 6_000_000_000)
        } catch let error as JellyfinDownloads.NotEnoughSpace {
            // "about 7 GB are needed": the size plus the margin.
            #expect(error.needed == 6_000_000_000 + JellyfinDownloads.spaceMargin)
        }
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func failuresRefusalAndConnection() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a"), "b": Self.film("b")]
        let store = make(transfer, source)
        var refused = false
        store.onRefused = { refused = true }
        try store.add(Self.film("a"), quality: .original, expectedBytes: 1000)
        try store.add(Self.film("b"), quality: .hd720, expectedBytes: 300)
        await settle()
        // The connection drops: an original keeps its resume data and waits for the server.
        transfer.send(.failed(id: "a", message: "lost", status: nil, resumeData: Data("resume".utf8)))
        await settle()
        #expect(store.download(for: "a")?.waitsForServer == true)
        #expect(store.download(for: "a")?.resumeData == Data("resume".utf8))
        // The next one starts meanwhile, and is refused by the server.
        #expect(transfer.started.last?.id == "b")
        transfer.send(.failed(id: "b", message: "HTTP 403", status: 403, resumeData: nil))
        await settle()
        #expect(refused)
        #expect(store.download(for: "b")?.state == .failed)
        #expect(store.download(for: "b")?.message == JellyfinDownloads.refusedMessage)
        // The server is back: the original continues with its resume data.
        await store.resume()
        await settle()
        #expect(transfer.started.last?.id == "a")
        #expect(transfer.started.last?.resumeData == Data("resume".utf8))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func expiredTokenRenewsAndStartsAgain() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a")]
        let store = make(transfer, source)
        try store.add(Self.film("a"), quality: .original, expectedBytes: 1000)
        await settle()
        transfer.send(.failed(id: "a", message: "HTTP 401", status: 401, resumeData: nil))
        await settle()
        #expect(source.renewed == 1)
        #expect(transfer.started.map(\.id) == ["a", "a"])
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func relaunchContinues() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a"), "b": Self.film("b")]
        do {
            let store = make(transfer, source)
            try store.add(Self.film("a"), quality: .hd720, expectedBytes: 300)
            await settle()
            transfer.send(.progress(id: "a", written: 150, expected: -1))
            #expect(store.download(for: "a")?.progress == 0.5)
            transfer.send(.progress(id: "a", written: 400, expected: -1))
            #expect(store.download(for: "a")?.progress == 0.99)
        }
        // The app was closed while the system still transfers it: not started a second time.
        let kept = make(transfer, source)
        #expect(kept.download(for: "a")?.state == .downloading)
        await kept.resume()
        await settle()
        #expect(transfer.started.map(\.id) == ["a"])
        // Now the system no longer runs it: a smaller version starts over.
        transfer.system = []
        let again = make(transfer, source)
        await again.resume()
        await settle()
        #expect(transfer.started.map(\.id) == ["a", "a"])
        #expect(transfer.started.last?.resumeData == nil)
        #expect(again.download(for: "a")?.progress == 0)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func incompleteOriginalFails() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a")]
        let store = make(transfer, source)
        try store.add(Self.film("a"), quality: .original, expectedBytes: 1000)
        await settle()
        try finish(transfer, "a", bytes: 999)
        await settle()
        #expect(store.download(for: "a")?.state == .failed)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func smallerVersionSidecars() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        source.items = ["a": Self.film("a")]
        let store = make(transfer, source)
        try store.add(Self.film("a"), quality: .hd720, expectedBytes: 300)
        await settle()
        // The German track was asked for.
        #expect(source.mediaRequests.first?.2 == 2)
        try finish(transfer, "a", bytes: 300)
        await settle()
        let item = try #require(store.storedItem("a"))
        let streams = try #require(item.mediaSources?.first?.mediaStreams)
        // External SRT first (index 0), then the file's video and its one audio track.
        #expect(streams.map(\.type) == ["Subtitle", "Video", "Audio"])
        #expect(streams.map(\.index) == [0, 1, 2])
        #expect(streams[0].isExternal == true)
        #expect(streams[2].language == "ger" && streams[2].codec == "aac")
        #expect(item.mediaSources?.first?.container == "ts")
        #expect(store.mediaURL("a")?.lastPathComponent == "media.ts")
        #expect(FileManager.default.fileExists(atPath: store.subtitleFile("a", index: 0).path))
        #expect(FileManager.default.fileExists(atPath: store.posterFile("a").path))
        #expect(store.storedSegments("a").first?.type == "Intro")
        // Not in backups.
        #expect(try store.directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func nextDownloadedEpisode() async throws {
        let transfer = FakeTransfer(), source = FakeSource()
        let episodes = [Self.episode("s1e1", season: 1, number: 1), Self.episode("s1e2", season: 1, number: 2), Self.episode("s2e1", season: 2, number: 1)]
        for e in episodes { source.items[e.id] = e }
        let store = make(transfer, source)
        for e in [episodes[0], episodes[2]] {
            try store.add(e, quality: .original, expectedBytes: 500)
            await settle()
            try finish(transfer, e.id, bytes: 500)
            await settle()
        }
        #expect(store.nextDownloadedEpisode(after: "s1e1")?.id == "s2e1")
        #expect(store.nextDownloadedEpisode(after: "s2e1") == nil)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Estimates (2.3)

    @Test func fourKFilmChoices() {
        let source = JFMediaSource(id: "m", name: nil, container: "mkv", mediaStreams: [
            JFMediaStream(type: "Video", codec: "hevc", language: nil, displayTitle: nil, isExternal: false, index: 0, height: 2160),
        ], runTimeTicks: 72_000_000_000, size: 38_000_000_000)
        let audio = JFMediaStream(type: "Audio", codec: "eac3", language: "ger", displayTitle: nil, isExternal: false, index: 1, bitRate: 640_000, channels: 6)
        let choices = JellyfinDownloadEstimate.choices(source: source, runTimeTicks: nil, audio: audio, playsOriginal: true)
        #expect(choices.map(\.quality) == [.original, .hd1080, .hd720])
        #expect(choices[0].bytes == 38_000_000_000)
        #expect(abs(Double(choices[1].bytes) / 1e9 - 7) < 0.5, "1080p: \(choices[1].bytes)")
        #expect(abs(Double(choices[2].bytes) / 1e9 - 3) < 0.5, "720p: \(choices[2].bytes)")
    }

    @Test func smallOriginalOnly() {
        let source = JFMediaSource(id: "m", name: nil, container: "mkv", mediaStreams: [], runTimeTicks: 27_000_000_000, size: 400_000_000)
        let choices = JellyfinDownloadEstimate.choices(source: source, runTimeTicks: nil, audio: nil, playsOriginal: true)
        #expect(choices.map(\.quality) == [.original])
        // The test switch offers them anyway.
        #expect(JellyfinDownloadEstimate.choices(source: source, runTimeTicks: nil, audio: nil, playsOriginal: true, allQualities: true).count == 3)
    }

    @Test func unplayableOriginalLast() {
        let source = JFMediaSource(id: "m", name: nil, container: "mkv", mediaStreams: [], runTimeTicks: 72_000_000_000, size: 30_000_000_000)
        let choices = JellyfinDownloadEstimate.choices(source: source, runTimeTicks: nil, audio: nil, playsOriginal: false)
        #expect(choices.map(\.quality) == [.hd1080, .hd720, .original])
        #expect(choices.last?.playsOffline == false)
        #expect(choices.first?.playsOffline == true)
    }
}
