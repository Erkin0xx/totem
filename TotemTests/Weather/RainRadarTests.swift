import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import Totem

struct RainRadarTests {
    typealias F = WeatherExtrasFixtures

    func catalog() throws -> RadarCatalog {
        try RainViewer.parse(Data(F.catalog.utf8), fetchedAt: F.now)
    }

    func frame(_ minutesAgo: Int, from now: Date = F.latestFrame, forecast: Bool = false) -> RadarFrame {
        RadarFrame(time: now.addingTimeInterval(Double(-minutesAgo) * 60), path: "/v2/radar/\(minutesAgo)", isForecast: forecast)
    }

    // MARK: weather-maps.json

    @Test func parsesTheRealCatalog() throws {
        let value = try catalog()
        #expect(value.host == "https://tilecache.rainviewer.com")
        #expect(value.generated == F.now)
        #expect(value.fetchedAt == F.now)
        #expect(value.past.count == 13)
        #expect(value.nowcast.isEmpty)
        #expect(value.past.last?.time == F.latestFrame)
        #expect(value.past.last?.path == "/v2/radar/aa357df6ac7b")
        #expect(value.past.first?.time == F.latestFrame.addingTimeInterval(-120 * 60))
        #expect(value.past.allSatisfy { !$0.isForecast })
        #expect(zip(value.past, value.past.dropFirst()).allSatisfy { $1.time.timeIntervalSince($0.time) == 600 })
    }

    @Test func sortsFramesKeepsNowcastAndDropsBrokenEntries() throws {
        let json = """
        {"generated":1000,"host":"https://example.org","radar":{
          "past":[{"time":900,"path":"/b"},{"time":300,"path":"/a"},{"time":600},{"time":700,"path":"relatif"}],
          "nowcast":[{"time":1500,"path":"/n2"},{"time":1200,"path":"/n1"}]}}
        """
        let value = try RainViewer.parse(Data(json.utf8), fetchedAt: F.now)
        #expect(value.host == "https://example.org")
        let pastPaths = value.past.map { $0.path }
        let nowcastPaths = value.nowcast.map { $0.path }
        #expect(pastPaths == ["/a", "/b"])
        #expect(nowcastPaths == ["/n1", "/n2"])
        #expect(value.nowcast.allSatisfy { $0.isForecast })
    }

    @Test func unsafeOrMissingHostFallsBackToTheDefault() throws {
        let plain = #"{"host":"http://tilecache.rainviewer.com","radar":{"past":[{"time":600,"path":"/a"}]}}"#
        let missing = #"{"radar":{"past":[{"time":600,"path":"/a"}]}}"#
        #expect(try RainViewer.parse(Data(plain.utf8), fetchedAt: F.now).host == RainViewer.defaultHost)
        let value = try RainViewer.parse(Data(missing.utf8), fetchedAt: F.now)
        #expect(value.host == RainViewer.defaultHost)
        #expect(value.generated == Date(timeIntervalSince1970: 600))
    }

    @Test func rejectsUnreadableOrEmptyCatalogs() {
        #expect(throws: RadarParseError.invalid) { try RainViewer.parse(Data("<html>".utf8), fetchedAt: F.now) }
        #expect(throws: RadarParseError.incomplete) { try RainViewer.parse(Data(#"{"host":"https://a"}"#.utf8), fetchedAt: F.now) }
        #expect(throws: RadarParseError.incomplete) {
            try RainViewer.parse(Data(#"{"radar":{"past":[],"nowcast":[{"time":1,"path":"/n"}]}}"#.utf8), fetchedAt: F.now)
        }
    }

    // MARK: Tuiles

    @Test func tileURLFollowsTheFreeTierFormat() throws {
        let latest = try #require(try catalog().past.last)
        let url = RainViewer.tileURL(host: RainViewer.defaultHost, frame: latest, tile: RadarTilePath(z: 7, x: 64, y: 46))
        #expect(url?.absoluteString == "https://tilecache.rainviewer.com/v2/radar/aa357df6ac7b/512/7/64/46/2/1_1.png")
    }

    @Test func tileURLRefusesZoomsAndTilesOutsideTheServedRange() {
        let frame = frame(0)
        #expect(RainViewer.tileURL(host: RainViewer.defaultHost, frame: frame, tile: RadarTilePath(z: 8, x: 128, y: 92)) == nil)
        #expect(RainViewer.tileURL(host: RainViewer.defaultHost, frame: frame, tile: RadarTilePath(z: -1, x: 0, y: 0)) == nil)
        #expect(RainViewer.tileURL(host: RainViewer.defaultHost, frame: frame, tile: RadarTilePath(z: 2, x: 4, y: 0)) == nil)
        #expect(RainViewer.tileURL(host: RainViewer.defaultHost, frame: frame, tile: RadarTilePath(z: 2, x: 0, y: -1)) == nil)
        #expect(RainViewer.tileURL(host: RainViewer.defaultHost, frame: frame, tile: RadarTilePath(z: 0, x: 0, y: 0)) != nil)
    }

    @Test func tileForAPoint() {
        let toulouse = WeatherFixtures.toulouse
        #expect(RadarTiles.tile(for: toulouse, zoom: 7) == RadarTilePath(z: 7, x: 64, y: 46))
        #expect(RadarTiles.tile(for: toulouse, zoom: 0) == RadarTilePath(z: 0, x: 0, y: 0))
        #expect(RadarTiles.tile(for: Coordinates(latitude: 90, longitude: 180), zoom: 3) == RadarTilePath(z: 3, x: 7, y: 0))
        #expect(RadarTiles.tile(for: Coordinates(latitude: -90, longitude: -180), zoom: 3) == RadarTilePath(z: 3, x: 0, y: 7))
    }

    @Test func tilesUpToTheServedZoomAreAskedAsIs() {
        let tile = RadarTilePath(z: 7, x: 64, y: 46)
        let source = RadarTiles.source(for: tile)
        #expect(source.tile == tile)
        #expect(source.crop == .whole)
    }

    @Test func deeperTilesAreCutFromTheirZoomSevenParent() {
        let source = RadarTiles.source(for: RadarTilePath(z: 9, x: 259, y: 187))
        #expect(source.tile == RadarTilePath(z: 7, x: 64, y: 46))
        #expect(source.crop == RadarCrop(x: 0.75, y: 0.75, size: 0.25))

        let corner = RadarTiles.source(for: RadarTilePath(z: 8, x: 128, y: 93))
        #expect(corner.tile == RadarTilePath(z: 7, x: 64, y: 46))
        #expect(corner.crop == RadarCrop(x: 0, y: 0.5, size: 0.5))
    }

    @Test func cropScalesAPartOfTheParentTile() throws {
        let parent = try #require(RadarImage.render(size: 64) { context in
            context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        })
        let scaled = try #require(RadarImage.crop(parent, crop: RadarCrop(x: 0.5, y: 0.5, size: 0.5), size: 128))
        let source = try #require(CGImageSourceCreateWithData(scaled as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 128)
        #expect(image.height == 128)
        #expect(RadarImage.crop(Data("pas une image".utf8), crop: .whole, size: 128) == nil)
    }

    // MARK: Images animées

    @Test func picksTheSixLatestFramesOfTheRealCatalog() throws {
        let frames = RadarFrameSelection.frames(try catalog(), now: F.now)
        #expect(frames.count == RadarFrameSelection.pastCount)
        #expect(frames.last?.time == F.latestFrame)
        #expect(frames.first?.time == F.latestFrame.addingTimeInterval(-50 * 60))
        #expect(frames.map(\.time) == frames.map(\.time).sorted())
        #expect(!RadarFrameSelection.isStale(frames, now: F.now))
    }

    @Test func denseFramesAreThinnedToTenMinutes() {
        let past = (0..<20).map { frame($0 * 5) }
        let value = RadarCatalog(host: "h", generated: F.latestFrame, past: past, nowcast: [], fetchedAt: F.latestFrame)
        let frames = RadarFrameSelection.frames(value, now: F.latestFrame)
        #expect(frames.count == 6)
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $1.time.timeIntervalSince($0.time) == 600 })
    }

    @Test func framesFromTheFutureAreIgnoredAndNowcastFollows() {
        let future = frame(-30)
        let past = [frame(20), frame(10), frame(0), future]
        let nowcast = [frame(-20, forecast: true), frame(-10, forecast: true), frame(10, forecast: true)]
        let value = RadarCatalog(host: "h", generated: F.latestFrame, past: past, nowcast: nowcast, fetchedAt: F.latestFrame)
        let frames = RadarFrameSelection.frames(value, now: F.latestFrame)
        let paths = frames.map { $0.path }
        #expect(paths == ["/v2/radar/20", "/v2/radar/10", "/v2/radar/0", "/v2/radar/-10", "/v2/radar/-20"])
        #expect(frames.suffix(2).allSatisfy { $0.isForecast })
    }

    @Test func staleWhenTheLatestPastFrameIsOlderThanHalfAnHour() {
        let frames = [frame(40), frame(31), frame(-10, forecast: true)]
        #expect(RadarFrameSelection.isStale(frames, now: F.latestFrame))
        #expect(!RadarFrameSelection.isStale([frame(30)], now: F.latestFrame))
        #expect(RadarFrameSelection.isStale([], now: F.latestFrame))
        #expect(RadarFrameSelection.isStale([frame(-10, forecast: true)], now: F.latestFrame))
    }

    // MARK: Budget et rafraîchissement

    @Test func budgetAllowsSixtyTilesPerMinute() {
        var budget = RadarRequestBudget()
        let start = F.now
        for second in 0..<60 {
            let taken = budget.take(now: start.addingTimeInterval(Double(second) * 0.5))
            #expect(taken)
        }
        let full = start.addingTimeInterval(30)
        let refused = budget.take(now: full)
        #expect(!refused)
        #expect(budget.remaining(now: full) == 0)
        #expect(budget.wait(now: full) == 30)
        let freed = budget.take(now: start.addingTimeInterval(60))
        #expect(freed)
        #expect(budget.remaining(now: start.addingTimeInterval(60)) == 0)
        #expect(budget.remaining(now: start.addingTimeInterval(120)) == 60)
    }

    @Test func budgetWaitIsAtLeastOneSecond() {
        var budget = RadarRequestBudget()
        budget.limit = 1
        #expect(budget.wait(now: F.now) == 1)
        let taken = budget.take(now: F.now)
        #expect(taken)
        #expect(budget.wait(now: F.now.addingTimeInterval(59.5)) == 1)
        #expect(budget.wait(now: F.now) == 60)
    }

    @Test func radarCatalogIsReadOnlyWhenVisibleAndAtMostEveryTenMinutes() {
        let now = F.now
        #expect(!RadarRefreshPolicy.shouldFetch(lastFetch: nil, lastFailure: nil, now: now, isVisible: false, force: true))
        #expect(RadarRefreshPolicy.shouldFetch(lastFetch: nil, lastFailure: nil, now: now, isVisible: true, force: false))
        let fetched = now.addingTimeInterval(-(RadarRefreshPolicy.catalogTTL - 1))
        #expect(!RadarRefreshPolicy.shouldFetch(lastFetch: fetched, lastFailure: nil, now: now, isVisible: true, force: false))
        #expect(RadarRefreshPolicy.shouldFetch(lastFetch: fetched, lastFailure: nil, now: now, isVisible: true, force: true))
        let old = now.addingTimeInterval(-RadarRefreshPolicy.catalogTTL)
        #expect(RadarRefreshPolicy.shouldFetch(lastFetch: old, lastFailure: nil, now: now, isVisible: true, force: false))
    }

    @Test func radarWaitsAMinuteAfterAFailureEvenWhenForced() {
        let now = F.now
        let failure = now.addingTimeInterval(-59)
        #expect(!RadarRefreshPolicy.shouldFetch(lastFetch: nil, lastFailure: failure, now: now, isVisible: true, force: true))
        #expect(RadarRefreshPolicy.shouldFetch(lastFetch: nil, lastFailure: now.addingTimeInterval(-60), now: now,
                                               isVisible: true, force: false))
    }

    // MARK: Animation

    @Test func playbackStartsOnTheLatestFrameWithoutPlaying() {
        let playback = RadarPlayback(frameCount: 6)
        #expect(playback.index == 5)
        #expect(playback.isOnLatest)
        #expect(!playback.isPlaying)
        #expect(RadarPlayback(frameCount: 0).index == 0)
    }

    @Test func playbackRunsThreeLoopsAndStopsOnTheLatestFrame() {
        var playback = RadarPlayback(frameCount: 6)
        playback.play()
        #expect(playback.index == 0)
        #expect(playback.isPlaying)
        var delays: [Duration] = []
        var visited = [playback.index]
        while let delay = playback.step() {
            delays.append(delay)
            visited.append(playback.index)
            #expect(delays.count < 100)
        }
        visited.append(playback.index)
        #expect(visited.count == 6 * RadarPlayback.loops)
        #expect(Array(visited.prefix(7)) == [0, 1, 2, 3, 4, 5, 0])
        #expect(playback.index == 5)
        #expect(!playback.isPlaying)
        #expect(delays.filter { $0 == RadarPlayback.holdInterval }.count == RadarPlayback.loops - 1)
        #expect(playback.step() == nil)
    }

    @Test func singleFrameNeverAnimates() {
        var playback = RadarPlayback(frameCount: 1)
        playback.play()
        #expect(!playback.isPlaying)
        #expect(playback.step() == nil)
    }

    @Test func hiddenPageOrNewFramesStopTheAnimation() {
        var playback = RadarPlayback(frameCount: 6)
        playback.play()
        _ = playback.step()
        playback.enforce(isVisible: true)
        #expect(playback.isPlaying)
        playback.enforce(isVisible: false)
        #expect(!playback.isPlaying)
        #expect(playback.isOnLatest)

        playback.play()
        playback.reset(frameCount: 4)
        #expect(!playback.isPlaying)
        #expect(playback.index == 3)
    }

    // MARK: Légende

    @Test func frameLabels() {
        let format = FrenchFormat.paris
        let frame = RadarFrame(time: iso("2026-12-08T14:20:00+01:00"), path: "/a", isForecast: false)
        #expect(RadarText.frameLabel(frame, now: iso("2026-12-08T14:30:20+01:00"), format: format) == "14:20, il y a 10 min")
        #expect(RadarText.frameLabel(frame, now: iso("2026-12-08T14:20:40+01:00"), format: format) == "14:20, à l'instant")
        #expect(RadarText.frameLabel(frame, now: iso("2026-12-08T14:10:00+01:00"), format: format) == "14:20, à l'instant")
        #expect(RadarText.frameLabel(frame, now: iso("2026-12-08T15:20:00+01:00"), format: format) == "14:20, il y a 1 h")
        #expect(RadarText.frameLabel(frame, now: iso("2026-12-08T15:25:00+01:00"), format: format) == "14:20, il y a 1 h 05")
        var forecast = frame
        forecast.isForecast = true
        #expect(RadarText.frameLabel(forecast, now: iso("2026-12-08T14:00:00+01:00"), format: format) == "14:20, prévision")
    }
}
