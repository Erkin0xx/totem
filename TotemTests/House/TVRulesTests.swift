import Foundation
import Testing
@testable import Totem

struct TVRulesTests {
    private let recipeId = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
    private let otherRecipe = UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!
    private let kickoff = iso("2026-12-12T21:05:00+01:00")

    private var liveGame: RugbyGame {
        SportTestData.game(kickoff: kickoff, status: "1H", homeScore: 10, awayScore: 3)
    }

    @Test func defaultIsAmbient() {
        #expect(TVRules.content(TVInputs()) == .ambient(isGuest: false))
    }

    @Test func disabledSettingWinsOverEverything() {
        let inputs = TVInputs(isEnabled: false, isGoodNight: true, screen: .fireplace, liveGames: [liveGame])
        #expect(TVRules.content(inputs) == .disabled)
    }

    @Test func goodNightIsBlackEvenWithFireplaceGuestOrMatch() {
        #expect(TVRules.content(TVInputs(isGoodNight: true)) == .black)
        #expect(TVRules.content(TVInputs(isGoodNight: true, isGuest: true, screen: .fireplace, liveGames: [liveGame])) == .black)
    }

    @Test func blackoutVeilIsBlackUnlessGuestsAreThere() {
        #expect(TVRules.content(TVInputs(isBlackout: true)) == .black)
        #expect(TVRules.content(TVInputs(isBlackout: true, liveGames: [liveGame])) == .black)
        #expect(TVRules.content(TVInputs(isGuest: true, isBlackout: true)) == .ambient(isGuest: true))
    }

    @Test func fireplaceTakesTheWholeScreen() {
        #expect(TVRules.content(TVInputs(screen: .fireplace, liveGames: [liveGame])) == .fireplace)
        #expect(TVRules.content(TVInputs(isGuest: true, screen: .fireplace)) == .fireplace)
    }

    @Test func cookingFollowsTheStepShownOnTheIPad() {
        let step = CookingStep(recipeId: recipeId, index: 3)
        #expect(TVRules.content(TVInputs(screen: .cooking(recipeId), cookingStep: step)) == .cooking(step))
        #expect(TVRules.content(TVInputs(screen: .cooking(recipeId), cookingStep: step, liveGames: [liveGame])) == .cooking(step))
    }

    @Test func cookingStartsAtFirstStepWhenTheStepBelongsToAnotherRecipe() {
        let stale = CookingStep(recipeId: otherRecipe, index: 5)
        #expect(TVRules.content(TVInputs(screen: .cooking(recipeId), cookingStep: stale))
            == .cooking(CookingStep(recipeId: recipeId, index: 0)))
        #expect(TVRules.content(TVInputs(screen: .cooking(recipeId)))
            == .cooking(CookingStep(recipeId: recipeId, index: 0)))
    }

    @Test func guestNeverSeesARecipe() {
        let step = CookingStep(recipeId: recipeId, index: 1)
        #expect(TVRules.content(TVInputs(isGuest: true, screen: .cooking(recipeId), cookingStep: step)) == .ambient(isGuest: true))
    }

    @Test func liveMatchShowsAtMostTwoGames() {
        let games = (1...3).map { SportTestData.game(id: $0, kickoff: kickoff, status: "2H", homeScore: $0, awayScore: 0) }
        #expect(TVRules.content(TVInputs(liveGames: games)) == .liveMatch(Array(games.prefix(2))))
        #expect(TVRules.content(TVInputs(isGuest: true, liveGames: [liveGame])) == .liveMatch([liveGame]))
    }

    @Test func otherScreensKeepTheAmbientView() {
        for screen in [Screen.settings, .wifiQR, .energy] {
            #expect(TVRules.content(TVInputs(screen: screen)) == .ambient(isGuest: false))
        }
        #expect(TVRules.content(TVInputs(isGuest: true, screen: .guest)) == .ambient(isGuest: true))
    }

    @Test func settingsDecodeTolerantly() throws {
        #expect(try JSONDecoder().decode(TVSettings.self, from: Data("{}".utf8)).isEnabled)
        #expect(try JSONDecoder().decode(TVSettings.self, from: Data(#"{"isEnabled":"oui"}"#.utf8)).isEnabled)
        #expect(try !JSONDecoder().decode(TVSettings.self, from: Data(#"{"isEnabled":false}"#.utf8)).isEnabled)
        let old = try JSONDecoder().decode(TotemSettings.self, from: Data(#"{"style":{"themeId":"maison"}}"#.utf8))
        #expect(old.tv.isEnabled)
        let broken = try JSONDecoder().decode(TotemSettings.self, from: Data(#"{"tv":42}"#.utf8))
        #expect(broken.tv == TVSettings())
    }
}

@MainActor
struct TVContentServicesTests {
    let clock = TestClock(iso("2026-12-08T19:30:00+01:00"))
    let secrets = InMemorySecretStore()

    func makeServices() -> AppServices {
        try? secrets.set("1234", for: .guestExitCode)
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: InMemoryLocalStore(),
                                             http: NtfyRecordingTransport(), defaultMode: .demo)
        return AppServices(environment: environment)
    }

    @Test func guestModeShowsNoPersonalView() async throws {
        let services = makeServices()
        try await services.modes.activate(.guest)
        // La démo Sport a un match en direct à cette heure : il reste permis, il n'a rien de personnel.
        #expect(isGuestSafe(services.tvContent(at: clock.now)))
        services.router.isBlackout = true
        #expect(isGuestSafe(services.tvContent(at: clock.now)))
        #expect(isGuestSafe(services.tvContent(at: clock.now.addingTimeInterval(6 * 3600))))
    }

    private func isGuestSafe(_ content: TVContent) -> Bool {
        switch content {
        case .ambient(let isGuest): isGuest
        case .liveMatch, .fireplace: true
        case .disabled, .black, .cooking: false
        }
    }

    @Test func absenceAloneKeepsTheTVOnOnceTheVeilIsLifted() {
        let services = makeServices()
        services.router.isBlackout = false
        #expect(services.tvContent(at: clock.now) != .black)
        services.router.isBlackout = true
        #expect(services.tvContent(at: clock.now) == .black)
    }

    @Test func iPadFireplaceFreezesOnlyWhileTheTVShowsIt() {
        let display = ExternalDisplayController()
        display.hasWindow = true
        display.isShowingFireplace = true
        display.hasWindow = false
        #expect(!display.isShowingFireplace)
    }

    @Test func settingOffReleasesTheTV() {
        let services = makeServices()
        services.settings.value.tv.isEnabled = false
        #expect(services.tvContent(at: clock.now) == .disabled)
    }

    @Test func fireplaceAndCookingScreensDriveTheTV() {
        let services = makeServices()
        services.router.present(.fireplace)
        #expect(services.tvContent(at: clock.now) == .fireplace)
        let id = UUID()
        services.router.present(.cooking(id))
        services.externalDisplay.cookingStep = CookingStep(recipeId: id, index: 2)
        #expect(services.tvContent(at: clock.now) == .cooking(CookingStep(recipeId: id, index: 2)))
    }

    @Test func connectionIsTracked() {
        let display = ExternalDisplayController()
        #expect(!display.isConnected)
        display.didConnect(size: CGSize(width: 1920, height: 1080))
        #expect(display.connectedSize == CGSize(width: 1920, height: 1080))
        display.didDisconnect()
        #expect(!display.isConnected)
    }
}
