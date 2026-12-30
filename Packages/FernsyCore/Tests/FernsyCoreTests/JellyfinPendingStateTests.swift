import Foundation
import Testing
@testable import FernsyCore
@testable import FernsyShared

/// Watched states of offline playbacks (jellyfin-offline-downloads 2.5, design F).
@MainActor
struct JellyfinPendingStateTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "jf-pending-\(UUID())", directoryHint: .isDirectory)
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func lastEntryWinsAndSurvivesARelaunch() {
        let state = JellyfinPendingState(directory: dir)
        state.record(JellyfinPendingEntry(itemId: "a", positionTicks: 100, played: false, at: t0))
        state.record(JellyfinPendingEntry(itemId: "a", positionTicks: 900, played: false, at: t0.addingTimeInterval(60)))
        // An older state arriving late does not replace the newer one.
        state.record(JellyfinPendingEntry(itemId: "a", positionTicks: 50, played: false, at: t0.addingTimeInterval(10)))
        #expect(state.entries["a"]?.positionTicks == 900)
        #expect(JellyfinPendingState(directory: dir).entries["a"]?.positionTicks == 900)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func laterPlaybackElsewhereWins() async {
        let state = JellyfinPendingState(directory: dir)
        // Stopped at 40 min offline; watched to 1:10 h on the Apple TV an hour later.
        state.record(JellyfinPendingEntry(itemId: "film", positionTicks: JellyfinTicks.ticks(2400), played: false, at: t0))
        state.record(JellyfinPendingEntry(itemId: "ep", positionTicks: 0, played: true, at: t0))
        var written: [String] = []
        let done = await state.flush(lastPlayed: { id in id == "film" ? self.t0.addingTimeInterval(3600) : self.t0.addingTimeInterval(-86400) },
                                     write: { written.append($0.itemId) })
        #expect(done == ["film": .dropped, "ep": .sent])
        #expect(written == ["ep"])
        #expect(state.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func serverGoneAgainKeepsTheRest() async {
        let state = JellyfinPendingState(directory: dir)
        state.record(JellyfinPendingEntry(itemId: "a", positionTicks: 1, played: false, at: t0))
        state.record(JellyfinPendingEntry(itemId: "b", positionTicks: 2, played: false, at: t0.addingTimeInterval(1)))
        state.record(JellyfinPendingEntry(itemId: "gone", positionTicks: 3, played: false, at: t0.addingTimeInterval(-1)))
        let done = await state.flush(lastPlayed: { id in
            if id == "gone" { throw JellyfinError.http(404) }
            if id == "b" { throw URLError(.notConnectedToInternet) }
            return nil
        }, write: { _ in })
        #expect(done == ["gone": .dropped, "a": .sent])
        #expect(Set(state.entries.keys) == ["b"])
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func userDataOfAnEntry() {
        let played = JellyfinPendingEntry(itemId: "a", positionTicks: 500, played: true, at: t0).userData
        #expect(played.played == true && played.playbackPositionTicks == 0)
        let stopped = JellyfinPendingEntry(itemId: "a", positionTicks: 500, played: false, at: t0).userData
        #expect(stopped.played == false && stopped.playbackPositionTicks == 500)
        #expect(JellyfinDates.date(stopped.lastPlayedDate) == t0)
    }

    @Test func legacyRouteOn404() async throws {
        var calls: [String] = []
        try await JellyfinClient.withLegacyRoute({ calls.append("new"); throw JellyfinError.http(404) }, legacy: { calls.append("old") })
        #expect(calls == ["new", "old"])
        calls = []
        try await JellyfinClient.withLegacyRoute({ calls.append("new") }, legacy: { calls.append("old") })
        #expect(calls == ["new"])
        await #expect(throws: JellyfinError.http(500)) {
            try await JellyfinClient.withLegacyRoute({ throw JellyfinError.http(500) }, legacy: { calls.append("old") })
        }
    }
}
