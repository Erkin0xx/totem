import Testing
@testable import Totem

struct SettingsGroupTests {
    @Test func everySectionIsInExactlyOneGroup() {
        let listed = SettingsGroup.allCases.flatMap(\.sections)
        #expect(listed.count == SettingsSection.allCases.count)
        #expect(Set(listed) == Set(SettingsSection.allCases))
    }

    @Test func relatedSectionsSitTogether() {
        let daily = SettingsGroup.daily.sections
        let trips = daily.firstIndex(of: .trips)
        #expect(trips.map { daily.index(after: $0) } == daily.firstIndex(of: .waze))
        #expect(SettingsGroup.screen.sections == [.style, .screens])
        #expect(SettingsGroup.iPhone.sections.contains(.iPhoneShortcuts))
        #expect(SettingsGroup.iPhone.sections.contains(.wakeAlarms))
        #expect(SettingsGroup.guests.sections == [.guestMode, .guestWifi])
    }

    @Test func defaultSectionIsFirst() {
        #expect(SettingsGroup.allCases.first?.sections.first == .status)
    }
}
