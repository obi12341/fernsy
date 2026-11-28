import Foundation
import Testing
@testable import FernsyCore

/// The page of a Jellyfin item and its card texts (jellyfin-new-season-to-series): seasons and
/// episodes open their series with the season selected, also when the series is not cached.
struct JellyfinPageTargetTests {
    func item(_ json: String) throws -> JFItem { try JSONDecoder().decode(JFItem.self, from: Data(json.utf8)) }

    let andor = try! JSONDecoder().decode(JFItem.self, from: Data(#"{"id":"s1","name":"Andor","type":"Series","productionYear":2022}"#.utf8))

    @Test func seasonOpensItsSeriesWithTheSeasonSelected() throws {
        let season = try item(#"{"id":"se2","name":"Staffel 2","type":"Season","indexNumber":2,"seriesId":"s1","seriesName":"Andor"}"#)
        let target = season.pageTarget { $0 == "s1" ? andor : nil }
        #expect(target.item == andor)
        #expect(target.isSeries)
        #expect(target.seasonId == "se2")
        #expect(target.episodeId == nil)
    }

    @Test func episodeOpensItsSeriesWithSeasonAndEpisode() throws {
        let episode = try item(#"{"id":"e4","name":"Rix Road","type":"Episode","indexNumber":4,"parentIndexNumber":2,"seasonId":"se2","seriesId":"s1","seriesName":"Andor"}"#)
        let target = episode.pageTarget { $0 == "s1" ? andor : nil }
        #expect(target.item == andor)
        #expect(target.seasonId == "se2")
        #expect(target.episodeId == "e4")
    }

    @Test func filmsAndSeriesOpenTheirOwnPage() throws {
        let film = try item(#"{"id":"m1","name":"Sintel","type":"Movie"}"#)
        #expect(film.pageTarget { _ in nil } == JFPageTarget(item: film))
        #expect(andor.pageTarget { _ in nil } == JFPageTarget(item: andor))
    }

    @Test func seriesMissingFromTheCacheGetsAStandIn() throws {
        let season = try item(#"{"id":"se1","name":"Season 1","type":"Season","indexNumber":1,"seriesId":"s9","seriesName":"New Show","seriesPrimaryImageTag":"tag9"}"#)
        let target = season.pageTarget { _ in nil }
        #expect(target.item.id == "s9")
        #expect(target.item.name == "New Show")
        #expect(target.item.isSeries)
        #expect(target.item.imageTags?["Primary"] == "tag9")
        #expect(target.seasonId == "se1")
    }

    @Test func cardTexts() throws {
        let season = try item(#"{"id":"se2","name":"Staffel 2","type":"Season","indexNumber":2,"seriesId":"s1","seriesName":"Andor"}"#)
        #expect(season.cardTitle == "Andor")
        #expect(season.cardDetail == String(localized: "Season \(2)", bundle: .module))
        let specials = try item(#"{"id":"se0","name":"Specials","type":"Season","seriesId":"s1","seriesName":"Andor"}"#)
        #expect(specials.cardDetail == "Specials")
        let episode = try item(#"{"id":"e4","name":"Rix Road","type":"Episode","indexNumber":4,"parentIndexNumber":2,"seriesId":"s1","seriesName":"Andor"}"#)
        #expect(episode.cardTitle == "Andor")
        #expect(episode.cardDetail == ItemText.episodeCode(season: 2, episode: 4))
        #expect(andor.cardTitle == "Andor")
        #expect(andor.cardDetail == nil)
    }
}
