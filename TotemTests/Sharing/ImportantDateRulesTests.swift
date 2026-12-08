import Foundation
import Testing
@testable import Totem

struct ImportantDateRulesTests {
    let time = TimeContext.paris
    var format: FrenchFormat { FrenchFormat(time: time) }

    func yearly(_ label: String = "Anniversaire de rencontre", year: Int = 2023, month: Int, day: Int, person: String? = "Léa") -> ImportantDate {
        ImportantDate(id: UUID(uuidString: "0D47E000-0000-4000-8000-000000000001")!, label: label, year: year, month: month,
                      day: day, isYearly: true, person: person)
    }

    // MARK: Occurrences

    @Test func yearlyDateComesBackAndCountsYears() throws {
        let date = yearly(month: 3, day: 14)
        let next = try #require(ImportantDateRules.next(date, from: iso("2027-01-10T12:00:00+01:00"), time: time))
        #expect(next.occurrence == iso("2027-03-14T00:00:00+01:00"))
        #expect(next.daysUntil == 63)
        #expect(next.years == 4)
        #expect(next.key == "0D47E000-0000-4000-8000-000000000001|2027-03-14")
    }

    @Test func theDayItselfCountsUntilMidnightThenMovesToNextYear() throws {
        let date = yearly(month: 3, day: 14)
        let today = try #require(ImportantDateRules.next(date, from: iso("2027-03-14T23:59:00+01:00"), time: time))
        #expect(today.daysUntil == 0)
        let after = try #require(ImportantDateRules.next(date, from: iso("2027-03-15T00:00:00+01:00"), time: time))
        #expect(after.occurrence == iso("2028-03-14T00:00:00+01:00"))
    }

    @Test func firstYearHasNoCount() throws {
        let date = yearly(year: 2027, month: 6, day: 1)
        #expect(try #require(ImportantDateRules.next(date, from: iso("2027-05-01T12:00:00+02:00"), time: time)).years == nil)
    }

    @Test func leapDayFallsOnFebruary28InOtherYears() throws {
        let date = yearly("Anniversaire de Léa", year: 1996, month: 2, day: 29)
        let in2027 = try #require(ImportantDateRules.next(date, from: iso("2027-02-01T12:00:00+01:00"), time: time))
        #expect(in2027.occurrence == iso("2027-02-28T00:00:00+01:00"))
        #expect(in2027.years == 31)
        let in2028 = try #require(ImportantDateRules.next(date, from: iso("2028-02-01T12:00:00+01:00"), time: time))
        #expect(in2028.occurrence == iso("2028-02-29T00:00:00+01:00"))
        // Le 28 février 2027 passé, la suivante est le 29 février 2028.
        let after = try #require(ImportantDateRules.next(date, from: iso("2027-03-01T08:00:00+01:00"), time: time))
        #expect(after.occurrence == iso("2028-02-29T00:00:00+01:00"))
    }

    @Test func oneOffDateHappensOnce() throws {
        let date = ImportantDate(label: "Mariage de Julie", year: 2027, month: 7, day: 3, isYearly: false)
        #expect(try #require(ImportantDateRules.next(date, from: iso("2027-01-01T12:00:00+01:00"), time: time)).years == nil)
        #expect(ImportantDateRules.next(date, from: iso("2027-07-04T00:00:00+02:00"), time: time) == nil)
        #expect(ImportantDateRules.next(date, from: iso("2026-07-01T00:00:00+02:00"), time: time) != nil)
    }

    @Test func oneOffDateYearsAheadIsFound() throws {
        let date = ImportantDate(label: "Mariage", year: 2028, month: 6, day: 10, isYearly: false)
        let next = try #require(ImportantDateRules.next(date, from: iso("2026-12-08T12:00:00+01:00"), time: time))
        #expect(next.occurrence == iso("2028-06-10T00:00:00+02:00"))
        #expect(next.daysUntil == 550)
        #expect(next.years == nil)
    }

    @Test func settingsListAllDatesPastOnesLast() {
        let now = iso("2027-03-10T10:00:00+01:00")
        let dates = [
            ImportantDate(label: "Vieille", year: 2025, month: 7, day: 3, isYearly: false),
            yearly("Rencontre", month: 3, day: 14),
            ImportantDate(label: "Récente", year: 2027, month: 1, day: 2, isYearly: false),
            ImportantDate(label: "Lointaine", year: 2029, month: 1, day: 1, isYearly: false),
        ]
        let rows = ImportantDateRules.settingsListing(dates, now: now, time: time)
        #expect(rows.map(\.date.label) == ["Rencontre", "Lointaine", "Récente", "Vieille"])
        #expect(rows.map { $0.next == nil } == [false, false, true, true])
        #expect(ImportantDateRules.settingsDetail(rows[3], format: format) == "3 juillet 2025 · passée")
        #expect(ImportantDateRules.settingsDetail(rows[0], format: format) == "Dimanche 14 mars, avec Léa, 4 ans · chaque année")
    }

    @Test func upcomingIsSortedAndFiltered() {
        let dates = [
            yearly("Zèbre", month: 3, day: 20),
            yearly("Anniversaire", month: 3, day: 20),
            yearly("Rencontre", month: 3, day: 14),
            ImportantDate(label: "Passée", year: 2027, month: 1, day: 2, isYearly: false),
        ]
        let now = iso("2027-03-10T10:00:00+01:00")
        #expect(ImportantDateRules.upcoming(dates, now: now, time: time).map(\.date.label) == ["Rencontre", "Anniversaire", "Zèbre"])
        #expect(ImportantDateRules.upcoming(dates, now: now, time: time, withinDays: 7).map(\.date.label) == ["Rencontre"])
    }

    @Test func validationCleansAndRejects() throws {
        let clean = try #require(ImportantDate(label: "  Rencontre  ", year: 2023, month: 3, day: 14, isYearly: true, person: "  ").validated())
        #expect(clean.label == "Rencontre")
        #expect(clean.person == nil)
        #expect(ImportantDate(label: String(repeating: "a", count: 200), year: 2023, month: 3, day: 14, isYearly: true)
            .validated()?.label.count == ImportantDate.labelMax)
        #expect(ImportantDate(label: " ", year: 2023, month: 3, day: 14, isYearly: true).validated() == nil)
        #expect(ImportantDate(label: "x", year: 2027, month: 2, day: 29, isYearly: false).validated() == nil)
        #expect(ImportantDate(label: "x", year: 2027, month: 2, day: 29, isYearly: true).validated() != nil)
        #expect(ImportantDate(label: "x", year: 2028, month: 2, day: 29, isYearly: false).validated() != nil)
        #expect(ImportantDate(label: "x", year: 2027, month: 4, day: 31, isYearly: true).validated() == nil)
        #expect(ImportantDate(label: "x", year: 2027, month: 13, day: 1, isYearly: true).validated() == nil)
    }

    @Test func storedListSkipsBrokenEntries() throws {
        let json = """
        {"dates": [
          {"id": "0D47E000-0000-4000-8000-000000000001", "label": "Rencontre", "year": 2023, "month": 3, "day": 14},
          {"id": "0D47E000-0000-4000-8000-000000000002", "label": "Sans jour", "year": 2023, "month": 3},
          {"id": "0D47E000-0000-4000-8000-000000000003", "label": "Jour faux", "year": 2023, "month": 2, "day": 30, "isYearly": true},
          {"id": "0D47E000-0000-4000-8000-000000000004", "label": "Fête", "year": 2027, "month": 6, "day": 1, "isYearly": false, "person": "Léa"}
        ]}
        """
        let list = try JSONCoding.decoder.decode(ImportantDateList.self, from: Data(json.utf8))
        #expect(list.dates.map(\.label) == ["Rencontre", "Fête"])
        #expect(list.dates[0].isYearly)
        #expect(list.dates[1].person == "Léa")
        let back = try JSONCoding.decoder.decode(ImportantDateList.self, from: JSONCoding.encoder.encode(list))
        #expect(back == list)
    }

    // MARK: Rappels

    @Test func reminderWindowOpensSevenDaysBeforeAtNine() {
        let dates = [yearly(month: 3, day: 14)]
        func due(_ text: String) -> [String] {
            ImportantDateRules.dueReminders(dates, now: iso(text), time: time, notified: []).map(\.key)
        }
        #expect(due("2027-03-07T08:59:00+01:00").isEmpty)
        #expect(due("2027-03-07T09:00:00+01:00").count == 1)
        #expect(due("2027-03-13T23:59:00+01:00").count == 1)
        // Le jour même : l'accueil le montre, plus de notification.
        #expect(due("2027-03-14T09:00:00+01:00").isEmpty)
    }

    @Test func aDateAddedLateIsRemindedAtOnceButOnlyOnce() {
        let dates = [yearly(month: 3, day: 14)]
        let now = iso("2027-03-11T15:00:00+01:00")
        let due = ImportantDateRules.dueReminders(dates, now: now, time: time, notified: [])
        #expect(due.map(\.daysUntil) == [3])
        #expect(ImportantDateRules.dueReminders(dates, now: now, time: time, notified: Set(due.map(\.key))).isEmpty)
    }

    @Test func reminderStartFollowsWallClockAcrossDaylightSaving() throws {
        // Passage à l'heure d'été le 28 mars 2027 : le rappel reste à 9:00 heure de Paris.
        let item = try #require(ImportantDateRules.next(yearly(month: 4, day: 2), from: iso("2027-03-01T12:00:00+01:00"), time: time))
        #expect(ImportantDateRules.reminderStart(item, time: time) == iso("2027-03-26T09:00:00+01:00"))
        let after = try #require(ImportantDateRules.next(yearly(month: 4, day: 6), from: iso("2027-03-01T12:00:00+01:00"), time: time))
        #expect(ImportantDateRules.reminderStart(after, time: time) == iso("2027-03-30T09:00:00+02:00"))
    }

    @Test func notificationsOnlyDuringTheDay() {
        #expect(!ImportantDateRules.canNotify(at: iso("2027-03-07T08:59:00+01:00"), time: time))
        #expect(ImportantDateRules.canNotify(at: iso("2027-03-07T09:00:00+01:00"), time: time))
        #expect(ImportantDateRules.canNotify(at: iso("2027-03-07T20:59:00+01:00"), time: time))
        #expect(!ImportantDateRules.canNotify(at: iso("2027-03-07T21:00:00+01:00"), time: time))
    }

    // MARK: Textes

    @Test func singleReminderMessage() throws {
        let item = try #require(ImportantDateRules.next(yearly(month: 3, day: 14), from: iso("2027-03-07T09:00:00+01:00"), time: time))
        let asked = try #require(ImportantDateRules.reminderMessage([item], ideaRequested: true, format: format))
        #expect(asked.title == "Dans 7 jours : Anniversaire de rencontre")
        #expect(asked.body == "Dimanche 14 mars, avec Léa, 4 ans.\nIdée demandée à Claude : elle arrivera ici et sur Totem.")
        #expect(asked.tag == "important-date")
        let plain = try #require(ImportantDateRules.reminderMessage([item], ideaRequested: false, format: format))
        #expect(plain.body.hasSuffix("De quoi préparer une attention d'ici là."))
        #expect(!plain.body.contains("Claude"))
        #expect(ImportantDateRules.reminderMessage([], ideaRequested: false, format: format) == nil)
    }

    @Test func groupedReminderMessage() {
        let now = iso("2027-03-12T09:00:00+01:00")
        let items = ImportantDateRules.upcoming([yearly(month: 3, day: 14), yearly("Fête", year: 2027, month: 3, day: 13, person: nil)],
                                                now: now, time: time)
        let message = ImportantDateRules.reminderMessage(items, ideaRequested: false, format: format)
        #expect(message?.title == "2 dates importantes approchent")
        #expect(message?.body.hasPrefix("- Demain : Fête (Samedi 13 mars)\n- Dans 2 jours : Anniversaire de rencontre") == true)
    }

    @Test func ideaRequestCarriesWhatClaudeNeeds() throws {
        let item = try #require(ImportantDateRules.next(yearly(month: 3, day: 14), from: iso("2027-03-07T09:00:00+01:00"), time: time))
        let params = ImportantDateRules.ideaRequestParams(item, format: format)
        #expect(params["kind"] == .string("important_date"))
        #expect(params["label"] == .string("Anniversaire de rencontre"))
        #expect(params["date"] == .string("2027-03-14"))
        #expect(params["person"] == .string("Léa"))
        #expect(params["years"] == .number(4))
        #expect(params["prompt"]?.stringValue?.contains("« Anniversaire de rencontre »") == true)
        let size = try JSONEncoder().encode(params).count
        #expect(size < 4096)
    }

    @Test func ideaOutcomeFromCommandStatus() {
        func command(_ status: CommandStatus, _ result: String?) -> RemoteCommand {
            RemoteCommand(id: UUID(), action: ClaudeRequest.idea, params: [:], status: status, result: result, source: "totem",
                          createdAt: iso("2027-03-07T09:00:00+01:00"))
        }
        #expect(ImportantDateRules.ideaOutcome(nil) == .waiting)
        #expect(ImportantDateRules.ideaOutcome(command(.pending, nil)) == .waiting)
        #expect(ImportantDateRules.ideaOutcome(command(.done, "  Un pique-nique.  ")) == .idea("Un pique-nique."))
        #expect(ImportantDateRules.ideaOutcome(command(.done, " ")) == .closed)
        #expect(ImportantDateRules.ideaOutcome(command(.rejected, "non")) == .closed)
        #expect(ImportantDateRules.ideaOutcome(command(.expired, nil)) == .closed)
        if case .idea(let text) = ImportantDateRules.ideaOutcome(command(.done, String(repeating: "x", count: 900))) {
            #expect(text.count == ImportantDateRules.ideaMax)
        } else {
            Issue.record("Idée attendue")
        }
    }

    @Test func reminderStateForgetsOldOccurrences() throws {
        var state = ImportantDateReminderState()
        state.entries["vieille"] = .init(occurrence: iso("2027-01-01T00:00:00+01:00"), label: "Vieille")
        state.entries["récente"] = .init(occurrence: iso("2027-02-20T00:00:00+01:00"), label: "Récente")
        state.prune(now: iso("2027-03-01T12:00:00+01:00"))
        #expect(Array(state.entries.keys) == ["récente"])
        let back = try JSONCoding.decoder.decode(ImportantDateReminderState.self, from: JSONCoding.encoder.encode(state))
        #expect(back == state)
    }
}
