import FernsyCore
import FernsyPlayer
import SwiftUI
import UIKit

// Jellyfin downloads on iPhone and iPad (jellyfin-offline-downloads design H): the Download
// control on film pages and episode rows, Download Season, the Downloads list in the Jellyfin tab.

/// "Original · 38 GB", "720p · about 3 GB" and, for an original this device cannot play, the reason.
struct JellyfinDownloadChoiceLabel: View {
    let choice: JellyfinDownloadChoice

    var body: some View {
        Text(verbatim: "\(JellyfinDownloadOptions.qualityName(choice.quality)) · \(JellyfinDownloadOptions.sizeText(choice))")
        if !choice.playsOffline {
            Text("This device cannot play the original offline")
        }
    }
}

/// The space message of a refused download.
private struct SpaceAlert: ViewModifier {
    @Binding var error: JellyfinDownloads.NotEnoughSpace?

    func body(content: Content) -> some View {
        content.alert("Not Enough Space", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            if let error {
                Text("The download needs about \(ByteCountFormatter.string(fromByteCount: error.needed, countStyle: .file)) of free space.")
            }
        }
    }
}

/// The download control of a film (a full-width button) or an episode (an icon): the quality
/// menu, progress with cancel, downloaded with remove, a failure with retry, or disabled with the
/// server's reason.
struct JellyfinDownloadControl: View {
    @ObservedObject var store: JellyfinStore
    let item: JFItem
    var iconOnly = false
    @State private var spaceError: JellyfinDownloads.NotEnoughSpace?

    var body: some View {
        if let downloads = store.downloads {
            Group {
                if iconOnly { control(downloads) } else {
                    VStack(alignment: .leading, spacing: 6) {
                        control(downloads)
                        if !store.canDownload && downloads.download(for: item.id) == nil {
                            Text(JellyfinDownloads.refusedMessage).font(.caption).foregroundStyle(TVTheme.tertiary)
                                .accessibilityIdentifier("download.refused")
                        }
                        if let entry = downloads.download(for: item.id), entry.state == .failed, let message = entry.message {
                            Text(verbatim: message).font(.caption).foregroundStyle(TVTheme.warning)
                        }
                    }
                }
            }
            .modifier(SpaceAlert(error: $spaceError))
        }
    }

    @ViewBuilder
    private func control(_ downloads: JellyfinDownloads) -> some View {
        let entry = downloads.download(for: item.id)
        Menu {
            if let entry {
                switch entry.state {
                case .downloaded:
                    Button("Remove Download", role: .destructive) { downloads.remove(item.id) }
                        .accessibilityIdentifier("download.remove")
                case .waiting, .downloading:
                    Button("Cancel Download", role: .destructive) { downloads.remove(item.id) }
                        .accessibilityIdentifier("download.cancel")
                case .failed:
                    Button("Try Again") { downloads.retry(item.id) }
                    Button("Remove Download", role: .destructive) { downloads.remove(item.id) }
                }
            } else {
                ForEach(JellyfinDownloadOptions.choices(for: item, store: store), id: \.quality) { choice in
                    Button { start(choice) } label: { JellyfinDownloadChoiceLabel(choice: choice) }
                        .accessibilityIdentifier("download.choice.\(choice.quality.rawValue)")
                }
            }
        } label: {
            label(entry)
        }
        .disabled(entry == nil && (!store.canDownload || item.mediaSources?.first == nil))
        .accessibilityIdentifier(iconOnly ? "download.\(item.id)" : "film.download")
        .accessibilityValue(entry.map { $0.state.rawValue } ?? "")
    }

    @ViewBuilder
    private func label(_ entry: JellyfinDownload?) -> some View {
        let (title, icon): (String, String) = switch entry?.state {
        case .downloaded?: (String(localized: "Downloaded"), "arrow.down.circle.fill")
        case .downloading?: (String(localized: "Downloading \((entry?.progress ?? 0).formatted(.percent.precision(.fractionLength(0))))"), "arrow.down.circle.dotted")
        case .waiting?: (entry?.waitsForServer == true ? String(localized: "Waiting for the Server") : String(localized: "Waiting"), "arrow.down.circle.dotted")
        case .failed?: (String(localized: "Download Failed"), "exclamationmark.circle")
        case nil: (String(localized: "Download"), "arrow.down.circle")
        }
        if iconOnly {
            Group {
                if entry?.state == .downloading {
                    ProgressView(value: entry?.progress ?? 0).progressViewStyle(.circular).frame(width: 22, height: 22)
                } else {
                    Image(systemName: icon).font(.title3)
                }
            }
            .frame(width: 44, height: 44)
            .foregroundStyle(entry?.state == .downloaded ? TVTheme.accentLight : TVTheme.text)
            .accessibilityLabel(title)
        } else {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
                .font(.headline)
                .padding(.vertical, 12)
                .background(TVTheme.tile, in: .rect(cornerRadius: 12))
                .foregroundStyle(TVTheme.text)
        }
    }

    private func start(_ choice: JellyfinDownloadChoice) {
        do {
            try JellyfinDownloadOptions.download(item, choice: choice, store: store)
        } catch let error as JellyfinDownloads.NotEnoughSpace {
            spaceError = error
        } catch {}
    }
}

/// "Download Season" on the series page, or removing the season's downloads.
struct JellyfinSeasonDownloadControl: View {
    @ObservedObject var store: JellyfinStore
    let episodes: [JFItem]
    @State private var spaceError: JellyfinDownloads.NotEnoughSpace?

    var body: some View {
        if let downloads = store.downloads, let first = episodes.first {
            let choices = JellyfinDownloadOptions.seasonChoices(episodes, store: store)
            Menu {
                if choices.isEmpty {
                    Button("Remove Season Downloads", role: .destructive) {
                        downloads.removeSeason(seriesId: first.seriesId ?? "", season: first.parentIndexNumber)
                    }
                } else {
                    ForEach(choices, id: \.quality) { choice in
                        Button { start(choice.quality) } label: { JellyfinDownloadChoiceLabel(choice: choice) }
                            .accessibilityIdentifier("download.choice.\(choice.quality.rawValue)")
                    }
                }
            } label: {
                Label(choices.isEmpty ? "Season Downloaded" : "Download Season",
                      systemImage: choices.isEmpty ? "arrow.down.circle.fill" : "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(!choices.isEmpty && !store.canDownload)
            .accessibilityIdentifier("series.downloadSeason")
            .modifier(SpaceAlert(error: $spaceError))
        }
    }

    private func start(_ quality: JellyfinDownloadQuality) {
        do {
            try JellyfinDownloadOptions.downloadSeason(episodes, quality: quality, store: store)
        } catch let error as JellyfinDownloads.NotEnoughSpace {
            spaceError = error
        } catch {}
    }
}

/// The download entries of an episode's context menu.
struct JellyfinDownloadMenuEntries: View {
    @ObservedObject var store: JellyfinStore
    let item: JFItem

    var body: some View {
        if let downloads = store.downloads {
            if let entry = downloads.download(for: item.id) {
                Button(entry.isFinished ? "Remove Download" : "Cancel Download", role: .destructive) { downloads.remove(item.id) }
            } else if store.canDownload {
                ForEach(JellyfinDownloadOptions.choices(for: item, store: store), id: \.quality) { choice in
                    Button { try? JellyfinDownloadOptions.download(item, choice: choice, store: store) } label: {
                        Label { JellyfinDownloadChoiceLabel(choice: choice) } icon: { Image(systemName: "arrow.down.circle") }
                    }
                }
            }
        }
    }
}

// MARK: - Downloads list

/// The Downloads row at the top of the Jellyfin tab while downloads exist.
struct JellyfinDownloadsRow: View {
    @ObservedObject var store: JellyfinStore

    var body: some View {
        if let downloads = store.downloads, !downloads.downloads.isEmpty {
            NavigationLink { JellyfinDownloadsPage(store: store) } label: {
                HStack {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(TVTheme.accentLight)
                    Text("Downloads")
                    Spacer()
                    if !downloads.pending.isEmpty {
                        Text("\(downloads.pending.count) loading").foregroundStyle(TVTheme.tertiary)
                    }
                    Text(verbatim: "\(downloads.finished.count)").foregroundStyle(TVTheme.tertiary)
                    Image(systemName: "chevron.right").foregroundStyle(TVTheme.tertiary)
                }
                .padding(14)
                .background(TVTheme.tile, in: .rect(cornerRadius: 12))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("jellyfin.downloads")
        }
    }
}

/// Downloaded films, series with their episodes by season, and what is still loading; from the
/// device, so it shows and plays offline.
struct JellyfinDownloadsPage: View {
    @EnvironmentObject private var model: TVModel
    @ObservedObject var store: JellyfinStore

    var body: some View {
        List {
            if let downloads = store.downloads {
                if store.isOffline {
                    Text("No connection to the Jellyfin server. Downloads play on this device.")
                        .font(.subheadline).foregroundStyle(TVTheme.warning)
                        .accessibilityIdentifier("downloads.offline")
                }
                if !downloads.pending.isEmpty {
                    Section("Downloading") {
                        ForEach(downloads.pending) { entry in pendingRow(entry, downloads) }
                    }
                }
                let films = downloads.finished.filter { !$0.isEpisode }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                if !films.isEmpty {
                    Section("Movies") {
                        ForEach(films) { entry in itemRow(entry, downloads, image: downloads.posterFile(entry.id), poster: true) }
                    }
                }
                let series = Dictionary(grouping: downloads.finished.filter(\.isEpisode)) { $0.seriesId ?? "" }
                    .sorted { ($0.value.first?.seriesName ?? "").localizedStandardCompare($1.value.first?.seriesName ?? "") == .orderedAscending }
                ForEach(series, id: \.key) { _, list in
                    let seasons = Dictionary(grouping: list) { $0.seasonNumber ?? 0 }.sorted { $0.key < $1.key }
                    ForEach(seasons, id: \.key) { number, entries in
                        Section {
                            ForEach(entries.sorted { ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0) }) { entry in
                                itemRow(entry, downloads, image: downloads.thumbFile(entry.id), poster: false)
                            }
                        } header: {
                            Text(verbatim: "\(list.first?.seriesName ?? "") · \(String(localized: "Season \(number)"))")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("Downloads")
        .overlay {
            if store.downloads?.downloads.isEmpty ?? true {
                ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle",
                                       description: Text("Download movies and episodes on their pages to watch them without a connection."))
            }
        }
    }

    private func details(_ entry: JellyfinDownload) -> String {
        [JellyfinDownloadOptions.qualityName(entry.quality), ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file)]
            .joined(separator: " · ")
    }

    private func itemRow(_ entry: JellyfinDownload, _ downloads: JellyfinDownloads, image: URL, poster: Bool) -> some View {
        let item = store.downloadedItem(entry.id)
        return Button {
            if let item { model.play(.jellyfin(item)) }
        } label: {
            HStack(spacing: 12) {
                StoredImage(url: image, seed: entry.name)
                    .frame(width: poster ? 54 : 96, height: poster ? 81 : 54)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: entry.episodeNumber.map { "\($0). \(entry.name)" } ?? entry.name)
                        .font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(verbatim: details(entry)).font(.caption).foregroundStyle(TVTheme.tertiary)
                    if let progress = item?.progress, item?.isPlayed != true {
                        ProgressBar(value: progress).frame(width: 90, height: 3)
                    }
                }
                Spacer(minLength: 0)
                if item?.isPlayed == true {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(TVTheme.accentLight).accessibilityLabel("Watched")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("downloads.item.\(entry.id)")
        .swipeActions {
            Button("Remove", role: .destructive) { downloads.remove(entry.id) }
        }
        .contextMenu {
            Button("Remove Download", role: .destructive) { downloads.remove(entry.id) }
        }
    }

    private func pendingRow(_ entry: JellyfinDownload, _ downloads: JellyfinDownloads) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.seriesName.map { "\($0) · \(entry.name)" } ?? entry.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                switch entry.state {
                case .failed: Text(verbatim: entry.message ?? String(localized: "Download Failed")).font(.caption).foregroundStyle(TVTheme.warning)
                case .downloading: ProgressView(value: entry.progress)
                default: Text(entry.waitsForServer ? "Waiting for the Server" : "Waiting").font(.caption).foregroundStyle(TVTheme.tertiary)
                }
            }
            Spacer(minLength: 0)
            if entry.state == .failed {
                Button("Try Again") { downloads.retry(entry.id) }.buttonStyle(.borderless)
            }
            Button { downloads.remove(entry.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(TVTheme.tertiary) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Cancel Download")
        }
        .accessibilityIdentifier("downloads.pending.\(entry.id)")
    }
}

/// An image stored with a download.
private struct StoredImage: View {
    let url: URL
    let seed: String

    var body: some View {
        if let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ArtPlaceholder(seed: seed)
        }
    }
}

/// Settings › Jellyfin Server: the storage downloads take, and removing them all.
struct JellyfinDownloadsSettings: View {
    @ObservedObject var store: JellyfinStore
    @State private var confirm = false

    var body: some View {
        if let downloads = store.downloads, !downloads.downloads.isEmpty {
            Section("Downloads") {
                LabeledContent("Storage Used", value: ByteCountFormatter.string(fromByteCount: downloads.usedBytes, countStyle: .file))
                Button("Remove All Downloads", role: .destructive) { confirm = true }
                    .accessibilityIdentifier("settings.removeDownloads")
            }
            .confirmationDialog("Remove all downloads?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Remove All Downloads", role: .destructive) { downloads.removeAll() }
            } message: {
                Text("The movies and episodes downloaded from Jellyfin are removed from this device. They stay on the server.")
            }
        }
    }
}
