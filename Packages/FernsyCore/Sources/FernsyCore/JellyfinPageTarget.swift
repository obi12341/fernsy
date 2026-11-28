import Foundation

/// The page a Jellyfin item opens on every device (jellyfin-new-season-to-series): films and
/// series their own page; a season or an episode the page of its series, with that season
/// selected and the episode shown. One rule for the Mac, Apple TV and iOS routers, so no device
/// shows a film page for a season again.
public struct JFPageTarget: Hashable, Sendable {
    /// The film, the series, or the series of a season or episode.
    public let item: JFItem
    /// The season to select on the series page (a season's own id, an episode's season).
    public let seasonId: String?
    /// The episode to show in the list (scrolled to, focused on Apple TV).
    public let episodeId: String?

    public var isSeries: Bool { item.isSeries }

    public init(item: JFItem, seasonId: String? = nil, episodeId: String? = nil) {
        self.item = item
        self.seasonId = seasonId
        self.episodeId = episodeId
    }
}

public extension JFItem {
    /// The page this item opens. `series` finds a series in the cached library; when it has none
    /// (a series that arrived with its new season), a minimal series item from the season's or
    /// episode's series id, name and poster tag stands in – the series pages load the rest by id.
    func pageTarget(series: (String) -> JFItem?) -> JFPageTarget {
        guard type == "Season" || type == "Episode", let seriesId else { return JFPageTarget(item: self) }
        let show = series(seriesId) ?? JFItem.seriesStandIn(id: seriesId, name: seriesName ?? name, posterTag: seriesPrimaryImageTag)
        return type == "Season" ? JFPageTarget(item: show, seasonId: id)
                                : JFPageTarget(item: show, seasonId: seasonId, episodeId: id)
    }

    /// Card title: the series name for a season or episode, otherwise the item's name.
    var cardTitle: String {
        (type == "Season" || type == "Episode") ? (seriesName ?? name) : name
    }

    /// Card second line for a season ("Staffel 2") or an episode ("S2 F4"); nil for films and
    /// series, whose cards keep their year. A season without a number (e.g. "Specials") keeps
    /// its own name.
    var cardDetail: String? {
        switch type {
        case "Season": indexNumber.map { String(localized: "Season \($0)", bundle: .module, comment: "Card line of a Jellyfin season") } ?? name
        case "Episode": episodeCode ?? name
        default: nil
        }
    }

    internal static func seriesStandIn(id: String, name: String, posterTag: String?) -> JFItem {
        var item = JFItem(id: id, name: name, type: "Series")
        if let posterTag { item.imageTags = ["Primary": posterTag] }
        return item
    }
}

public extension JellyfinStore {
    /// The page `item` opens, with series from the cached library when it has them.
    func pageTarget(for item: JFItem) -> JFPageTarget {
        item.pageTarget { id in series.first { $0.id == id } }
    }
}
