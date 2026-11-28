import FernsyCore
import FernsyPlayer
import SwiftUI

/// The page for a target: film page or series page.
struct DetailScreen: View {
    @EnvironmentObject private var model: TVModel
    let target: DetailTarget

    var body: some View {
        switch target {
        case .movie(let movie): FilmScreen(film: .iptv(movie))
        case .series(let series): SeriesScreen(show: .iptv(series))
        case .jellyfin(let item):
            // A season or an episode opens its series (jellyfin-new-season-to-series).
            let page = model.jellyfin.pageTarget(for: item)
            if page.isSeries {
                SeriesScreen(show: .jellyfin(page.item), initialSeason: page.seasonId, focusEpisode: page.episodeId)
            } else {
                FilmScreen(film: .jellyfin(item))
            }
        }
    }
}

/// The long-press menu of a card in Weiterschauen and Nächste Folge, on Start and Übersicht
/// (tv-continue-to-series design 3): play or resume, play from the start for a started item,
/// the series of an episode or a film's page. Symbols let the UI tests find the entries.
struct ContinueCardMenu: View {
    let target: LibraryEntry.Target
    let started: Bool
    let play: (_ fromStart: Bool) -> Void
    /// Opens the series of an episode or a film's page.
    let page: () -> Void

    var body: some View {
        Button(started ? "Resume" : "Play", systemImage: "play.fill") { play(false) }
        if started { Button("Play from Start", systemImage: "backward.end.fill") { play(true) } }
        if DetailTarget.isEpisode(target) {
            Button("Go to Series", systemImage: "rectangle.stack") { page() }
        } else if DetailTarget.of(target) != nil {
            Button("Details", systemImage: "info.circle") { page() }
        }
    }
}

/// A poster (200×300 in the design) with its title, a rating and the "Neu" mark.
struct PosterCard: View {
    let title: String
    let image: URL?
    var rating: Double?
    var isNew = false
    var badge: String?
    var badgeColor: Color = Color(hex: 0x0F0E12, opacity: 0.62)
    var count: Int?
    var progress: Double?
    var watched = false
    var width: CGFloat = 200
    /// Focused, the lifted poster would cover the title: it moves down with it, as in Apple's apps.
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                RemoteImage(url: image, maxPixel: Int(width * 2)) { ArtPlaceholder(seed: title) }
                    .frame(width: width, height: width * 1.5)
                    .clipped()
                if isNew { Tag(text: Text("New"), background: Color(hex: 0x6C65F0)).padding(10) }
                if let badge { Tag(text: Text(verbatim: badge), background: badgeColor).padding(10) }
                if let count, count > 0 {
                    Text(verbatim: "\(count)").font(.system(size: 17, weight: .bold))
                        .frame(minWidth: 34, minHeight: 34).background(Color(hex: 0x6C65F0), in: .circle)
                        .frame(maxWidth: .infinity, alignment: .topTrailing).padding(10)
                }
                if watched {
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .heavy))
                        .frame(width: 34, height: 34).background(Color(hex: 0x6C65F0), in: .circle)
                        .frame(maxWidth: .infinity, alignment: .topTrailing).padding(10)
                }
                VStack {
                    Spacer()
                    HStack {
                        if let rating, rating > 0 {
                            Tag(text: Text("★ \(rating.formatted(.number.precision(.fractionLength(1))))"),
                                background: Color(hex: 0x0F0E12, opacity: 0.62))
                        }
                        Spacer()
                    }
                    if let progress { ProgressBar(value: progress) }
                }
                .padding(10)
            }
            .frame(width: width, height: width * 1.5)
            .clipShape(.rect(cornerRadius: 14))
            // The focus effect on the whole poster, badges included: left to the borderless style,
            // it zoomed each image on its own (artwork inside its frame, the checkmark out of
            // proportion; tvos-poster-focus).
            .hoverEffect(.highlight)
            Text(verbatim: title).font(.system(size: 21, weight: .semibold)).lineLimit(1).frame(width: width, alignment: .leading)
                .offset(y: focused ? 14 : 0)
                .animation(.easeOut(duration: 0.2), value: focused)
        }
    }
}

/// A wide card (400×225): source tag, progress, title and a detail line under it.
struct WideCard: View {
    let title: String
    let detail: String
    let image: URL?
    var source: String?
    var progress: Double?
    var topRight: AnyView?
    var topLeft: AnyView?
    var width: CGFloat = 400
    /// The image is a channel logo (a recording): whole on a plate, as in the channel list.
    var logo = false
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                if logo {
                    Color(hex: 0x2C2B33)
                        .overlay { RemoteImage(url: image, maxPixel: Int(width * 2), fit: true) { EmptyView() }.padding(width * 0.12) }
                        .frame(width: width, height: width * 9 / 16)
                } else {
                    RemoteImage(url: image, maxPixel: Int(width * 2)) { ArtPlaceholder(seed: title) }
                        .frame(width: width, height: width * 9 / 16)
                        .clipped()
                }
                if let source { Tag(text: Text(verbatim: source), background: Color(hex: 0x0F0E12, opacity: 0.6)).padding(14) }
                if let topLeft { topLeft.padding(14) }
                if let topRight { topRight.frame(maxWidth: .infinity, alignment: .topTrailing).padding(14) }
                if let progress { ProgressBar(value: progress).padding(16).frame(maxHeight: .infinity, alignment: .bottom) }
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(.rect(cornerRadius: 16))
            // As PosterCard: one focus effect for the card with its tags, the text below moves down.
            .hoverEffect(.highlight)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(.system(size: 24, weight: .semibold)).lineLimit(1)
                Text(verbatim: detail).font(.system(size: 20)).foregroundStyle(TVTheme.text.opacity(0.6)).lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
            .offset(y: focused ? 14 : 0)
            .animation(.easeOut(duration: 0.2), value: focused)
        }
    }
}

struct Tag: View {
    let text: Text
    let background: Color
    var foreground: Color = .white

    var body: some View {
        text.font(.system(size: 16, weight: .bold))
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(background, in: .rect(cornerRadius: 8))
            .foregroundStyle(foreground)
    }
}

struct ProgressBar: View {
    let value: Double
    var fill: Color = .white

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.3))
                Capsule().fill(fill).frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
    }
}

/// A row title with an optional note ("Zuletzt hinzugefügt · IPTV und Jellyfin").
struct RowTitle: View {
    let title: LocalizedStringKey
    var note: LocalizedStringKey?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).font(.system(size: 30, weight: .bold))
            if let note { Text(note).font(.system(size: 21)).foregroundStyle(TVTheme.text.opacity(0.55)) }
        }
    }
}

/// A horizontal row of cards that keeps the focused card's scale visible. A focus section, so
/// Up and Down move one row: without it Down from a card past a shorter row's end went to the
/// card below it further down (tvos-row-by-row-focus).
struct CardRow<Content: View>: View {
    /// The page's side margin: the row reaches past it to the screen edges and keeps its first
    /// card aligned with the page, so cards scroll out (and are dropped) off-screen, not at the
    /// margin (tvos-edge-scrolling).
    var margin: CGFloat = 90
    @ViewBuilder let content: Content

    var body: some View {
        EdgeToEdgeRow(margin: margin) {
            LazyHStack(alignment: .top, spacing: 40) { content }
                .padding(.vertical, 24)
                .padding(.horizontal, 4)
        }
        .focusSection()
    }
}

/// A horizontal scroll view that reaches past the page margin to the screen's edges, also into
/// the safe area where the page stops short of it, keeping its first card where the page starts.
/// A lazy row whose scroll view ends at the safe area does not create the cards starting past it
/// until scrolled, so the next card was missing at the right edge (tvos-rows-edge-cards).
struct EdgeToEdgeRow<Content: View>: View {
    /// The page's margin on each side (tvos-edge-scrolling).
    var margin: CGFloat
    @ViewBuilder let content: Content
    /// The width the page gives the row, and the scroll view's width after reaching out: their
    /// difference is how far it reached into the safe area (sizes, unlike positions, hold still
    /// during transitions).
    @State private var given: CGFloat = 0
    @State private var reached: CGFloat = 0

    var body: some View {
        let side = given > 0 ? max(0, (reached - given - 2 * margin) / 2) : 0
        ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { given = $0 }
            ScrollView(.horizontal) { content }
                .contentMargins(.horizontal, margin + side, for: .scrollContent)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { reached = $0 }
                .scrollClipDisabled()
                .padding(.horizontal, -margin)
                .ignoresSafeArea(.container, edges: .horizontal)
        }
    }
}

/// The design's round icon buttons and wide action buttons on detail pages.
struct ActionButtonStyle: ButtonStyle {
    var round = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, round: round)
    }

    private struct Pill: View {
        let configuration: Configuration
        let round: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 29, weight: .semibold))
                .padding(.horizontal, round ? 0 : 40)
                .frame(minWidth: 84, minHeight: 84)
                .foregroundStyle(focused ? TVTheme.focusedText : TVTheme.text)
                .background(focused ? Color.white : Color.white.opacity(0.16), in: .capsule)
                .scaleEffect(focused ? 1.06 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 20, y: 20)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

