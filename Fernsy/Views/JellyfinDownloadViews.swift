import AppKit
import FernsyCore
import FernsyPlayer
import SwiftUI

// Jellyfin downloads on the Mac (jellyfin-offline-downloads design H): the Download menu on the
// film page and in episode rows, Download Season, the context menu entries, the Downloads page.

/// "Original · 38 GB", "720p · about 3 GB" and, for an original this Mac cannot play, the reason.
struct JellyfinDownloadChoiceLabel: View {
    let choice: JellyfinDownloadChoice

    var body: some View {
        Text(verbatim: "\(JellyfinDownloadOptions.qualityName(choice.quality)) · \(JellyfinDownloadOptions.sizeText(choice))")
        if !choice.playsOffline {
            Text("This Mac cannot play the original offline")
        }
    }
}

/// The download control of a film or an episode: the quality menu, progress with cancel, the
/// downloaded state with remove, a failure with retry, or disabled with the server's reason.
struct JellyfinDownloadButton: View {
    @EnvironmentObject private var jellyfin: JellyfinStore
    let item: JFItem
    /// Episode rows: an icon only.
    var compact = false
    @State private var spaceError: JellyfinDownloads.NotEnoughSpace?

    var body: some View {
        if let downloads = jellyfin.downloads {
            control(downloads)
                .menuIndicator(compact ? .hidden : .visible)
                .fixedSize()
                .accessibilityIdentifier("jellyfin.download.\(item.id)")
                .alert("Not Enough Space", isPresented: Binding(get: { spaceError != nil }, set: { if !$0 { spaceError = nil } })) {
                    Button("OK") { spaceError = nil }
                } message: {
                    if let spaceError {
                        Text("The download needs about \(ByteCountFormatter.string(fromByteCount: spaceError.needed, countStyle: .file)) of free space.")
                    }
                }
        }
    }

    @ViewBuilder
    private func control(_ downloads: JellyfinDownloads) -> some View {
        if let entry = downloads.download(for: item.id) {
            switch entry.state {
            case .downloaded:
                Menu {
                    Button("Remove Download", role: .destructive) { downloads.remove(item.id) }
                } label: {
                    label(String(localized: "Downloaded"), icon: "arrow.down.circle.fill")
                }
                .help("Downloaded: plays without a connection")
            case .waiting, .downloading:
                Menu {
                    Button("Cancel Download", role: .destructive) { downloads.remove(item.id) }
                } label: {
                    label(entry.state == .waiting ? (entry.waitsForServer ? String(localized: "Waiting for the Server") : String(localized: "Waiting"))
                          : String(localized: "Downloading \(entry.progress.formatted(.percent.precision(.fractionLength(0))))"), icon: "arrow.down.circle.dotted")
                }
            case .failed:
                Menu {
                    if let message = entry.message { Text(message) }
                    Button("Try Again") { downloads.retry(item.id) }
                    Button("Remove Download", role: .destructive) { downloads.remove(item.id) }
                } label: {
                    label(String(localized: "Download Failed"), icon: "exclamationmark.circle")
                }
            }
        } else if !jellyfin.canDownload {
            HStack(spacing: 8) {
                Button {} label: { label(String(localized: "Download"), icon: "arrow.down.circle") }
                    .disabled(true)
                    .help(JellyfinDownloads.refusedMessage)
                if !compact {
                    Text(JellyfinDownloads.refusedMessage).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            let choices = JellyfinDownloadOptions.choices(for: item, store: jellyfin)
            Menu {
                ForEach(choices, id: \.quality) { choice in
                    Button { start(choice) } label: { JellyfinDownloadChoiceLabel(choice: choice) }
                }
            } label: {
                label(String(localized: "Download"), icon: "arrow.down.circle")
            }
            .disabled(choices.isEmpty)
        }
    }

    @ViewBuilder
    private func label(_ title: String, icon: String) -> some View {
        if compact {
            Label(title, systemImage: icon).labelStyle(.iconOnly)
        } else {
            Label(title, systemImage: icon)
        }
    }

    private func start(_ choice: JellyfinDownloadChoice) {
        do {
            try JellyfinDownloadOptions.download(item, choice: choice, store: jellyfin)
        } catch let error as JellyfinDownloads.NotEnoughSpace {
            spaceError = error
        } catch {}
    }
}

/// "Download Season" on the series page, or removing the season's downloads.
struct JellyfinSeasonDownloadButton: View {
    @EnvironmentObject private var jellyfin: JellyfinStore
    let season: JFItem
    let episodes: [JFItem]
    @State private var spaceError: JellyfinDownloads.NotEnoughSpace?

    var body: some View {
        if let downloads = jellyfin.downloads, !episodes.isEmpty {
            let choices = JellyfinDownloadOptions.seasonChoices(episodes, store: jellyfin)
            Group {
                if choices.isEmpty {
                    Menu("Season Downloaded") {
                        Button("Remove Season Downloads", role: .destructive) {
                            downloads.removeSeason(seriesId: season.seriesId ?? "", season: season.indexNumber)
                        }
                    }
                } else {
                    Menu("Download Season") {
                        ForEach(choices, id: \.quality) { choice in
                            Button { start(choice.quality) } label: { JellyfinDownloadChoiceLabel(choice: choice) }
                        }
                    }
                    .disabled(!jellyfin.canDownload)
                    .help(jellyfin.canDownload ? "" : JellyfinDownloads.refusedMessage)
                }
            }
            .fixedSize()
            .accessibilityIdentifier("jellyfin.downloadSeason")
            .alert("Not Enough Space", isPresented: Binding(get: { spaceError != nil }, set: { if !$0 { spaceError = nil } })) {
                Button("OK") { spaceError = nil }
            } message: {
                if let spaceError {
                    Text("The download needs about \(ByteCountFormatter.string(fromByteCount: spaceError.needed, countStyle: .file)) of free space.")
                }
            }
        }
    }

    private func start(_ quality: JellyfinDownloadQuality) {
        do {
            try JellyfinDownloadOptions.downloadSeason(episodes, quality: quality, store: jellyfin)
        } catch let error as JellyfinDownloads.NotEnoughSpace {
            spaceError = error
        } catch {}
    }
}

/// The context menu's download entries of a film or an episode.
struct JellyfinDownloadMenuItems: View {
    @EnvironmentObject private var jellyfin: JellyfinStore
    let item: JFItem

    var body: some View {
        if let downloads = jellyfin.downloads, item.type == "Movie" || item.type == "Episode" {
            if let entry = downloads.download(for: item.id) {
                Button(entry.isFinished ? "Remove Download" : "Cancel Download", role: .destructive) { downloads.remove(item.id) }
            } else if jellyfin.canDownload {
                // The detail (with its media) may not be loaded from a grid: sizes only when known.
                let detailed = jellyfin.details[item.id] ?? item
                let choices = JellyfinDownloadOptions.choices(for: detailed, store: jellyfin)
                Menu("Download") {
                    if choices.isEmpty {
                        ForEach(JellyfinDownloadQuality.allCases, id: \.self) { quality in
                            Button(JellyfinDownloadOptions.qualityName(quality)) {
                                Task { try? await JellyfinDownloadOptions.download(itemId: item.id, quality: quality, store: jellyfin) }
                            }
                        }
                    } else {
                        ForEach(choices, id: \.quality) { choice in
                            Button { try? JellyfinDownloadOptions.download(detailed, choice: choice, store: jellyfin) } label: {
                                JellyfinDownloadChoiceLabel(choice: choice)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The downloaded mark on posters and rows.
struct JellyfinDownloadedMark: View {
    var body: some View {
        Image(systemName: "arrow.down.circle.fill")
            .font(.body)
            .foregroundStyle(.white, Color.accentColor)
            .shadow(radius: 2)
            .accessibilityLabel("Downloaded")
    }
}

// MARK: - Downloads page

private let downloadColumns = [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 20, alignment: .top)]

/// Downloads in the sidebar's Jellyfin group: films, series with their episodes by season, and
/// what is still loading. Everything comes from the device, so it shows and plays offline.
struct JellyfinDownloadsView: View {
    @EnvironmentObject private var jellyfin: JellyfinStore
    @EnvironmentObject private var app: AppModel

    var body: some View {
        if let downloads = jellyfin.downloads {
            let finished = downloads.finished
            let films = finished.filter { !$0.isEpisode }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let episodes = finished.filter(\.isEpisode)
            let series = Dictionary(grouping: episodes) { $0.seriesId ?? "" }
                .sorted { ($0.value.first?.seriesName ?? "").localizedStandardCompare($1.value.first?.seriesName ?? "") == .orderedAscending }
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if !downloads.pending.isEmpty {
                        section(Text("Downloading")) {
                            ForEach(downloads.pending) { entry in pendingRow(entry, downloads) }
                        }
                    }
                    if !films.isEmpty {
                        section(Text("Movies")) {
                            LazyVGrid(columns: downloadColumns, spacing: 24) {
                                ForEach(films) { entry in filmCard(entry, downloads) }
                            }
                        }
                    }
                    ForEach(series, id: \.key) { seriesId, list in
                        section(Text(verbatim: list.first?.seriesName ?? "")) {
                            let seasons = Dictionary(grouping: list) { $0.seasonNumber ?? 0 }.sorted { $0.key < $1.key }
                            ForEach(seasons, id: \.key) { number, entries in
                                HStack {
                                    Text("Season \(number)").font(.headline)
                                    Spacer()
                                    Button("Remove Season Downloads", role: .destructive) { downloads.removeSeason(seriesId: seriesId, season: number) }
                                        .buttonStyle(.borderless)
                                }
                                ForEach(entries.sorted { ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0) }) { entry in
                                    episodeRow(entry, downloads)
                                }
                            }
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay {
                if downloads.downloads.isEmpty {
                    ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle",
                                           description: Text("Download movies and episodes on their pages to watch them without a connection."))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { JellyfinStatusBanner() }
            .navigationTitle("Downloads")
            .navigationSubtitle(ByteCountFormatter.string(fromByteCount: downloads.usedBytes, countStyle: .file))
        }
    }

    private func section(_ title: Text, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title.font(.title2.weight(.semibold))
            content()
        }
    }

    private func play(_ entry: JellyfinDownload) {
        if let item = jellyfin.downloadedItem(entry.id) { app.play(jellyfin: item) }
    }

    private func details(_ entry: JellyfinDownload) -> String {
        [JellyfinDownloadOptions.qualityName(entry.quality), ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file)]
            .joined(separator: " · ")
    }

    private func filmCard(_ entry: JellyfinDownload, _ downloads: JellyfinDownloads) -> some View {
        let item = jellyfin.downloadedItem(entry.id)
        return Button { play(entry) } label: {
            VStack(alignment: .leading, spacing: 6) {
                // A fixed 2:3 frame decides the size; other artwork fills it and is clipped.
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay { LocalImage(url: downloads.posterFile(entry.id), title: entry.name) }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topTrailing) {
                        if item?.isPlayed == true {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, Color.accentColor).padding(6)
                                .accessibilityLabel("Watched")
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let progress = item?.progress, item?.isPlayed != true { ProgressView(value: progress).padding(6) }
                    }
                Text(verbatim: entry.name).font(.headline).lineLimit(2)
                Text(verbatim: details(entry)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("downloads.item.\(entry.id)")
        .contextMenu {
            Button("Play") { play(entry) }
            Button("Remove Download", role: .destructive) { downloads.remove(entry.id) }
        }
    }

    private func episodeRow(_ entry: JellyfinDownload, _ downloads: JellyfinDownloads) -> some View {
        let item = jellyfin.downloadedItem(entry.id)
        return HStack(alignment: .top, spacing: 14) {
            Color.clear
                .frame(width: 160, height: 90)
                .overlay { LocalImage(url: downloads.thumbFile(entry.id), title: entry.name) }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottom) {
                    if let progress = item?.progress, item?.isPlayed != true { ProgressView(value: progress).padding(4) }
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(verbatim: entry.episodeNumber.map { "\($0). \(entry.name)" } ?? entry.name).font(.headline).lineLimit(1)
                    if item?.isPlayed == true {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("Watched")
                    }
                }
                Text(verbatim: details(entry)).font(.caption).foregroundStyle(.secondary)
                if let overview = item?.overview { Text(overview).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer()
            Button { downloads.remove(entry.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Remove Download")
        }
        .contentShape(Rectangle())
        .onTapGesture { play(entry) }
        .accessibilityIdentifier("downloads.item.\(entry.id)")
        .contextMenu {
            Button("Play") { play(entry) }
            Button("Remove Download", role: .destructive) { downloads.remove(entry.id) }
        }
    }

    private func pendingRow(_ entry: JellyfinDownload, _ downloads: JellyfinDownloads) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.seriesName.map { "\($0) · \(entry.name)" } ?? entry.name).font(.headline).lineLimit(1)
                switch entry.state {
                case .failed:
                    Text(entry.message ?? String(localized: "Download Failed")).font(.caption).foregroundStyle(.orange)
                case .downloading:
                    ProgressView(value: entry.progress).frame(maxWidth: 360)
                default:
                    Text(entry.waitsForServer ? "Waiting for the Server" : "Waiting").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(verbatim: "\(JellyfinDownloadOptions.qualityName(entry.quality)) · \(ByteCountFormatter.string(fromByteCount: entry.expectedBytes, countStyle: .file))")
                .font(.caption).foregroundStyle(.secondary)
            if entry.state == .failed {
                Button("Try Again") { downloads.retry(entry.id) }
            }
            Button { downloads.remove(entry.id) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .help("Cancel Download")
        }
        .accessibilityIdentifier("downloads.pending.\(entry.id)")
    }
}

/// An image stored with a download.
private struct LocalImage: View {
    let url: URL
    let title: String

    var body: some View {
        if let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                Rectangle().fill(.quaternary)
                Text(verbatim: title).font(.caption).multilineTextAlignment(.center).padding(6)
            }
        }
    }
}
