import Foundation

/// The watched state of a playback the server could not hear about (jellyfin-offline-downloads
/// design F).
public struct JellyfinPendingEntry: Codable, Equatable, Sendable {
    public let itemId: String
    public var positionTicks: Int64
    public var played: Bool
    /// When it was played: a later playback on another device wins over it.
    public var at: Date

    public init(itemId: String, positionTicks: Int64, played: Bool, at: Date) {
        self.itemId = itemId
        self.positionTicks = positionTicks
        self.played = played
        self.at = at
    }

    /// As user data, for the lists until the server has it.
    public var userData: JFUserData {
        JFUserData(played: played, playbackPositionTicks: played ? 0 : positionTicks, lastPlayedDate: JellyfinDates.string(at))
    }
}

/// Offline playback states, the last one per item, kept in the account's downloads directory
/// (`pending.json`) until the server has them.
@MainActor
public final class JellyfinPendingState {
    public private(set) var entries: [String: JellyfinPendingEntry] = [:]
    private let file: URL

    public init(directory: URL) {
        file = directory.appending(path: "pending.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([JellyfinPendingEntry].self, from: data) {
            entries = Dictionary(saved.map { ($0.itemId, $0) }, uniquingKeysWith: { a, b in a.at > b.at ? a : b })
        }
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// Only the last state of an item is kept.
    public func record(_ entry: JellyfinPendingEntry) {
        if let known = entries[entry.itemId], known.at > entry.at { return }
        entries[entry.itemId] = entry
        save()
    }

    public enum Outcome: Equatable, Sendable {
        /// Written to the server.
        case sent
        /// The server had a later playback (or no longer knows the item): dropped.
        case dropped
    }

    /// Sends the entries oldest first. `lastPlayed` reads the server's last playback of the item;
    /// `write` sets the state there. A failure (the server is gone again) keeps the entry and
    /// stops. Returns what happened to each entry handled.
    @discardableResult
    public func flush(lastPlayed: (String) async throws -> Date?,
                      write: (JellyfinPendingEntry) async throws -> Void) async -> [String: Outcome] {
        var done: [String: Outcome] = [:]
        for entry in entries.values.sorted(by: { $0.at < $1.at }) {
            do {
                if let server = try await lastPlayed(entry.itemId), server > entry.at {
                    done[entry.itemId] = .dropped
                } else {
                    try await write(entry)
                    done[entry.itemId] = .sent
                }
            } catch JellyfinError.http(404) {
                done[entry.itemId] = .dropped
            } catch {
                break
            }
            // Recorded again while this one was on its way: keep the newer one.
            if entries[entry.itemId] == entry { entries[entry.itemId] = nil }
        }
        if !done.isEmpty { save() }
        return done
    }

    public func removeAll() {
        entries = [:]
        try? FileManager.default.removeItem(at: file)
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Array(entries.values)).write(to: file, options: .atomic)
        } catch {
            AppLog.warning(.jellyfin, "could not save the offline playback states: \(error.localizedDescription)")
        }
    }
}
