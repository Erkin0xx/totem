import Foundation
import Testing
@testable import Totem

/// Structure des Réglages façon iPadOS (décision 027).
struct SettingsGroupTests {
    @Test func everySectionIsInExactlyOneGroup() {
        let listed = SettingsGroup.allCases.flatMap(\.sections)
        #expect(listed.count == SettingsSection.allCases.count)
        #expect(Set(listed) == Set(SettingsSection.allCases))
    }

    /// Une barre latérale courte, visible sans défiler : environ 12 à 15 entrées.
    @Test func theSidebarStaysShort() {
        #expect((12...15).contains(SettingsSection.allCases.count))
    }

    @Test func statusComesFirstAndAdvancedLast() {
        #expect(SettingsGroup.allCases.first?.sections == [.status])
        #expect(SettingsGroup.allCases.flatMap(\.sections).last == .advanced)
    }

    @Test func mergedEntriesHoldWhatGoesTogether() {
        #expect(SettingsGroup.screen.sections == [.display, .iPhone, .guests])
        let iPhone = SettingsSubpage.allCases.filter { $0.section == .iPhone }
        #expect(iPhone == [.notifications, .iPhoneShortcuts, .wakeAlarms])
        let advanced = SettingsSubpage.allCases.filter { $0.section == .advanced }
        #expect(Set(advanced) == [.supabase, .signing, .journal, .sentMessages])
    }

    /// Deux entrées qui se suivent n'ont jamais la même couleur d'icône.
    @Test func neighbouringIconsHaveDifferentColours() {
        let sections = SettingsGroup.allCases.flatMap(\.sections)
        for (first, second) in zip(sections, sections.dropFirst()) {
            #expect(first.tint != second.tint, "\(first) et \(second)")
        }
    }

    @Test func titlesAreUnique() {
        let titles = SettingsSection.allCases.map(\.title) + SettingsSubpage.allCases.map(\.title)
        #expect(Set(titles).count == titles.count)
    }

    // MARK: Endroit demandé

    @Test func aSubpageOpensWithItsEntry() {
        let route = SettingsRoute(.wakeAlarms)
        #expect(route.section == .iPhone)
        #expect(route.subpage == .wakeAlarms)
        #expect(SettingsRoute(.guests).subpage == nil)
    }

    /// Arguments Debug `-TotemSettingsSection` : nouveaux noms, sous-pages, et anciens noms des captures déjà écrites.
    @Test func debugNamesFindTheirPlace() {
        #expect(SettingsRoute(name: "display") == SettingsRoute(.display))
        #expect(SettingsRoute(name: "iPhoneShortcuts") == SettingsRoute(.iPhoneShortcuts))
        #expect(SettingsRoute(name: "supabase") == SettingsRoute(.supabase))
        #expect(SettingsRoute(name: "style") == SettingsRoute(.display))
        #expect(SettingsRoute(name: "screens") == SettingsRoute(.display))
        #expect(SettingsRoute(name: "guestMode") == SettingsRoute(.guests))
        #expect(SettingsRoute(name: "guestWifi") == SettingsRoute(.guests, target: .wifi))
        #expect(SettingsRoute(name: "wifi") == SettingsRoute(.guests, target: .wifi))
        #expect(SettingsRoute(name: "exitCode") == SettingsRoute(.guests, target: .exitCode))
        #expect(SettingsRoute(name: "demo") == SettingsRoute(.advanced))
        #expect(SettingsRoute(name: "tv") == SettingsRoute(.music))
        #expect(SettingsRoute(name: "inconnu") == nil)
    }

    @MainActor @Test func presentSettingsKeepsTheSubpage() {
        let router = AppRouter()
        #expect(router.presentSettings(.wakeAlarms))
        #expect(router.screen == .settings)
        #expect(router.takeRequestedSettingsRoute() == SettingsRoute(.wakeAlarms))
        #expect(router.takeRequestedSettingsRoute() == nil)
    }
}

/// Ligne État et interrupteur général de la démo.
struct SettingsStatusRulesTests {
    @Test func onlyLiveServicesInTroubleCount() {
        let statuses = [
            ServiceStatus(mode: .live, health: .ok),
            ServiceStatus(mode: .live, health: .loading),
            ServiceStatus(mode: .live, health: .degraded("Lent")),
            ServiceStatus(mode: .live, health: .notConfigured("Clé")),
            ServiceStatus(mode: .demo, health: .unavailable("Panne"))
        ]
        let summary = SettingsStatusRules.summary(statuses, signingWarns: false)
        #expect(summary.issueCount == 2)
        #expect(summary.label == "2 à vérifier")
    }

    @Test func aSigningAboutToExpireIsAnIssue() {
        let summary = SettingsStatusRules.summary([ServiceStatus(mode: .live, health: .ok)], signingWarns: true)
        #expect(summary.label == "1 à vérifier")
    }

    /// Rien n'apparaît pour dire que tout va bien ; « Démo » quand tout est factice.
    @Test func nothingIsShownWhenAllIsWell() {
        #expect(SettingsStatusRules.summary([ServiceStatus(mode: .live, health: .ok)], signingWarns: false).label == nil)
        let demo = SettingsStatusRules.summary([ServiceStatus(mode: .demo, health: .ok)], signingWarns: false)
        #expect(demo.label == "Démo")
        #expect(!demo.hasIssues)
    }

    @Test func theDemoSwitchIsOnOnlyWhenEverythingIsDemo() {
        let demo = DomainModeChoice(requested: .demo, isLiveAvailable: true)
        let live = DomainModeChoice(requested: .live, isLiveAvailable: true)
        #expect(SettingsStatusRules.isDemoEverywhere([demo, demo]))
        #expect(!SettingsStatusRules.isDemoEverywhere([demo, live]))
        #expect(!SettingsStatusRules.isDemoEverywhere([]))
    }

    @Test func servicesWithoutLiveVersionDoNotCountForTheGeneralSwitch() {
        // Santé ou HomeKit, demandés en réel mais sans version réelle dans ce build : ils tournent en démo.
        let stuck = DomainModeChoice(requested: .live, isLiveAvailable: false)
        #expect(stuck.effective == .demo)
        #expect(DomainModeChoice(requested: .live, isLiveAvailable: true).effective == .live)
        let demo = DomainModeChoice(requested: .demo, isLiveAvailable: true)
        let live = DomainModeChoice(requested: .live, isLiveAvailable: true)
        #expect(SettingsStatusRules.isDemoEverywhere([demo, stuck]))
        #expect(!SettingsStatusRules.isDemoEverywhere([live, DomainModeChoice(requested: .demo, isLiveAvailable: false)]))
    }

    @Test func switchingDemoOffKeepsDemoWhereThereIsNoLiveVersion() {
        #expect(SettingsStatusRules.modeForAll(demo: true, isLiveAvailable: true) == .demo)
        #expect(SettingsStatusRules.modeForAll(demo: false, isLiveAvailable: true) == .live)
        #expect(SettingsStatusRules.modeForAll(demo: false, isLiveAvailable: false) == .demo)
    }
}
