import Foundation
import Testing
@testable import Totem

enum AdminTestData {
    static let time = TimeContext.paris

    /// Minuit à Paris du jour `2026-12-08`.
    static func day(_ text: String) -> Date {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        return time.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
    }

    static func subscription(_ name: String = "Abonnement", amount: Double = 10, period: BillingPeriod = .monthly,
                             interval: Int = 3, due: String, active: Bool = true) -> Subscription {
        Subscription(name: name, amount: amount, period: period, intervalMonths: interval, nextDue: day(due), isActive: active)
    }
}

struct SubscriptionRulesTests {
    private let time = AdminTestData.time

    @Test func monthlyTotalConvertsEveryPeriodAndSkipsCancelled() {
        let subscriptions = [
            AdminTestData.subscription(amount: 13.49, period: .monthly, due: "2026-12-10"),
            AdminTestData.subscription(amount: 120, period: .yearly, due: "2027-03-01"),
            AdminTestData.subscription(amount: 54, period: .custom, interval: 3, due: "2026-12-27"),
            AdminTestData.subscription(amount: 29.90, period: .monthly, due: "2026-12-12", active: false),
        ]
        #expect(abs(SubscriptionRules.monthlyTotal(subscriptions) - (13.49 + 10 + 18)) < 0.0001)
        #expect(SubscriptionRules.monthlyTotal([]) == 0)
    }

    @Test func customPeriodNeverDividesByZero() {
        let odd = AdminTestData.subscription(amount: 30, period: .custom, interval: 0, due: "2026-12-10")
        #expect(odd.months == 1)
        #expect(SubscriptionRules.monthlyEquivalent(odd) == 30)
    }

    @Test func monthEndAnchorKeepsTheLastDayWithoutDrifting() {
        let rent = AdminTestData.subscription(due: "2027-01-31")
        let dates = (0..<4).map { SubscriptionRules.occurrence(rent, index: $0, time: time) }
        #expect(dates == ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"].map(AdminTestData.day))
    }

    @Test func yearlyOnFebruary29FallsOnThe28thInCommonYears() {
        let leap = AdminTestData.subscription(period: .yearly, due: "2028-02-29")
        #expect(SubscriptionRules.occurrence(leap, index: 1, time: time) == AdminTestData.day("2029-02-28"))
        #expect(SubscriptionRules.occurrence(leap, index: 4, time: time) == AdminTestData.day("2032-02-29"))
    }

    @Test func pastAnchorIsRolledForward() {
        let netflix = AdminTestData.subscription(due: "2025-03-31")
        #expect(SubscriptionRules.nextDue(netflix, onOrAfter: AdminTestData.day("2026-12-08"), time: time)
                == AdminTestData.day("2026-12-31"))
        #expect(SubscriptionRules.nextDue(netflix, onOrAfter: AdminTestData.day("2026-12-31"), time: time)
                == AdminTestData.day("2026-12-31"))
        let quarterly = AdminTestData.subscription(period: .custom, interval: 3, due: "2026-01-15")
        #expect(SubscriptionRules.nextDue(quarterly, onOrAfter: AdminTestData.day("2026-12-08"), time: time)
                == AdminTestData.day("2027-01-15"))
        let future = AdminTestData.subscription(period: .yearly, due: "2027-06-01")
        #expect(SubscriptionRules.nextDue(future, onOrAfter: AdminTestData.day("2026-12-08"), time: time)
                == AdminTestData.day("2027-06-01"))
    }

    @Test func upcomingListsTheNext30DaysInOrder() {
        let now = iso("2026-12-08T20:00:00+01:00")
        let subscriptions = [
            AdminTestData.subscription("Box", due: "2026-11-20"),
            AdminTestData.subscription("Mobile", due: "2026-12-08"),
            AdminTestData.subscription("Annuel", period: .yearly, due: "2027-03-01"),
            AdminTestData.subscription("Résilié", due: "2026-12-09", active: false),
        ]
        let upcoming = SubscriptionRules.upcoming(subscriptions, now: now, time: time)
        #expect(upcoming.map(\.subscription.name) == ["Mobile", "Box"])
        #expect(upcoming.map(\.date) == ["2026-12-08", "2026-12-20"].map(AdminTestData.day))
        let longer = SubscriptionRules.upcoming(subscriptions, now: now, days: 31, time: time)
        #expect(longer.map(\.subscription.name) == ["Mobile", "Box"])
    }

    @Test func monthlyAppearsOnlyOnceInTheWindow() {
        // Novembre a 30 jours : le 8 décembre est le 30e jour, borne exclue.
        let mobile = AdminTestData.subscription("Mobile", due: "2026-11-08")
        let november = SubscriptionRules.upcoming([mobile], now: iso("2026-11-08T10:00:00+01:00"), time: time)
        #expect(november.map(\.date) == [AdminTestData.day("2026-11-08")])
        // Février en a 28 : la fenêtre s'arrête au mois civil.
        let rent = AdminTestData.subscription("Loyer", due: "2027-01-01")
        let february = SubscriptionRules.upcoming([rent], now: iso("2027-02-01T10:00:00+01:00"), time: time)
        #expect(february.map(\.date) == [AdminTestData.day("2027-02-01")])
        let lastDay = SubscriptionRules.upcoming([mobile], now: iso("2026-11-09T10:00:00+01:00"), time: time)
        #expect(lastDay.map(\.date) == [AdminTestData.day("2026-12-08")])
    }

    @Test func eurosAreFrench() {
        let format = FrenchFormat.paris
        #expect(format.euros(12.99) == "12,99\u{00A0}€")
        #expect(format.euros(216) == "216\u{00A0}€")
        #expect(format.euros(216, alwaysCents: true) == "216,00\u{00A0}€")
        #expect(format.euros(1043.6) == "1\u{00A0}043,60\u{00A0}€")
    }

    @Test func amountInputAcceptsCommaDotAndSpaces() {
        #expect(AmountInput.parse("12,99") == 12.99)
        #expect(AmountInput.parse("12.99") == 12.99)
        #expect(AmountInput.parse(" 1 043 € ") == 1043)
        #expect(AmountInput.parse("1,2,3") == nil)
        #expect(AmountInput.parse("-5") == nil)
        #expect(AmountInput.parse("") == nil)
        #expect(AmountInput.text(12.5) == "12,50")
        #expect(AmountInput.text(216) == "216")
        #expect(AmountInput.text(0) == "")
    }

    @Test func amountInputRejectsAmbiguousOrHugeValues() {
        for text in ["1.043", "1,043", "1e3", "0x10", "12,", ",5", "1 000 000", "100000000000000000000", "inf", "nan"] {
            #expect(AmountInput.parse(text) == nil, "\(text)")
        }
        #expect(AmountInput.parse("999 999,99") == 999_999.99)
        #expect(AmountInput.parse("007") == 7)
        #expect(AmountInput.text(1e20).isEmpty == false)
        #expect(AmountInput.text(.infinity) == "")
        #expect(AmountInput.text(.nan) == "")
    }
}

struct DeadlineRulesTests {
    private let time = AdminTestData.time
    private let format = FrenchFormat.paris

    private func deadline(_ title: String = "Contrôle technique", date: String, reminder: Int = 30,
                          yearly: Bool = false) -> AdminDeadline {
        AdminDeadline(title: title, date: AdminTestData.day(date), reminderDaysBefore: reminder, recursYearly: yearly)
    }

    @Test func oneOffDeadlineDisappearsOnceItHasPassed() {
        let once = deadline(date: "2026-12-01")
        #expect(DeadlineRules.nextOccurrence(once, onOrAfter: AdminTestData.day("2026-12-08"), time: time) == nil)
        #expect(DeadlineRules.nextOccurrence(once, onOrAfter: AdminTestData.day("2026-12-01"), time: time)
                == AdminTestData.day("2026-12-01"))
    }

    @Test func yearlyDeadlineComesBackEveryYear() {
        let insurance = deadline(date: "2024-03-15", yearly: true)
        #expect(DeadlineRules.nextOccurrence(insurance, onOrAfter: AdminTestData.day("2026-12-08"), time: time)
                == AdminTestData.day("2027-03-15"))
        let leap = deadline(date: "2024-02-29", yearly: true)
        #expect(DeadlineRules.nextOccurrence(leap, onOrAfter: AdminTestData.day("2026-12-08"), time: time)
                == AdminTestData.day("2027-02-28"))
        #expect(DeadlineRules.nextOccurrence(leap, onOrAfter: AdminTestData.day("2027-12-08"), time: time)
                == AdminTestData.day("2028-02-29"))
    }

    @Test func upcomingIsSortedWithDaysLeft() {
        let list = [deadline("Passeport", date: "2027-06-01"), deadline("CT", date: "2026-12-31"),
                    deadline("Vieux", date: "2026-01-01")]
        let upcoming = DeadlineRules.upcoming(list, now: iso("2026-12-08T23:30:00+01:00"), time: time)
        #expect(upcoming.map(\.deadline.title) == ["CT", "Passeport"])
        #expect(upcoming.first?.daysLeft == 23)
        #expect(upcoming.first?.isWithinReminder == true)
        #expect(upcoming.last?.isWithinReminder == false)
    }

    @Test func reminderIsSentOnItsDayThenNeverAgain() {
        let ct = deadline(date: "2027-01-08", reminder: 30)
        var ledger = DeadlineReminderLedger()
        #expect(DeadlineRules.dueReminders([ct], now: iso("2026-12-08T08:59:00+01:00"), ledger: ledger, time: time).isEmpty)
        #expect(DeadlineRules.dueReminders([ct], now: iso("2026-12-07T12:00:00+01:00"), ledger: ledger, time: time).isEmpty)
        let now = iso("2026-12-09T09:00:00+01:00")
        let pending = DeadlineRules.dueReminders([ct], now: now, ledger: ledger, time: time)
        #expect(pending.map(\.kind) == [.reminder])
        #expect(pending.first?.due.daysLeft == 30)
        DeadlineRules.markSent(pending[0], in: &ledger, now: now)
        #expect(DeadlineRules.dueReminders([ct], now: now.addingTimeInterval(3600), ledger: ledger, time: time).isEmpty)
        #expect(DeadlineRules.dueReminders([ct], now: iso("2026-12-20T10:00:00+01:00"), ledger: ledger, time: time).isEmpty)

        let eveNow = iso("2027-01-07T09:30:00+01:00")
        let eve = DeadlineRules.dueReminders([ct], now: eveNow, ledger: ledger, time: time)
        #expect(eve.map(\.kind) == [.eve])
        DeadlineRules.markSent(eve[0], in: &ledger, now: eveNow)
        #expect(DeadlineRules.dueReminders([ct], now: eveNow.addingTimeInterval(600), ledger: ledger, time: time).isEmpty)
        #expect(DeadlineRules.dueReminders([ct], now: iso("2027-01-08T10:00:00+01:00"), ledger: ledger, time: time).isEmpty)
    }

    @Test func missedReminderIsCaughtUpOnceAndMergedIntoTheEve() {
        let ct = deadline(date: "2027-01-08", reminder: 30)
        let late = DeadlineRules.dueReminders([ct], now: iso("2026-12-20T15:00:00+01:00"), ledger: DeadlineReminderLedger(), time: time)
        #expect(late.map(\.kind) == [.reminder])
        #expect(late.first?.due.daysLeft == 19)

        var ledger = DeadlineReminderLedger()
        let now = iso("2027-01-07T18:00:00+01:00")
        let both = DeadlineRules.dueReminders([ct], now: now, ledger: ledger, time: time)
        #expect(both.map(\.kind) == [.eve])
        #expect(both.first?.keys.count == 2)
        DeadlineRules.markSent(both[0], in: &ledger, now: now)
        #expect(DeadlineRules.dueReminders([ct], now: now.addingTimeInterval(60), ledger: ledger, time: time).isEmpty)
    }

    @Test func reminderOfOneDayIsOnlyTheEve() {
        let tax = deadline(date: "2026-12-10", reminder: 1)
        let pending = DeadlineRules.dueReminders([tax], now: iso("2026-12-09T09:00:00+01:00"), ledger: DeadlineReminderLedger(), time: time)
        #expect(pending.map(\.kind) == [.eve])
        #expect(pending.first?.keys.count == 1)
    }

    @Test func yearlyDeadlineGetsNewRemindersEachYear() {
        let insurance = deadline(date: "2026-01-08", reminder: 30, yearly: true)
        var ledger = DeadlineReminderLedger()
        let first = iso("2026-12-09T10:00:00+01:00")
        let pending = DeadlineRules.dueReminders([insurance], now: first, ledger: ledger, time: time)
        #expect(pending.map(\.kind) == [.reminder])
        DeadlineRules.markSent(pending[0], in: &ledger, now: first)
        let nextYear = iso("2027-12-09T10:00:00+01:00")
        #expect(DeadlineRules.dueReminders([insurance], now: nextYear, ledger: ledger, time: time).map(\.kind) == [.reminder])
    }

    @Test func ledgerForgetsVeryOldKeys() {
        var ledger = DeadlineReminderLedger()
        ledger.sent["ancienne"] = iso("2024-01-01T10:00:00+01:00")
        let ct = deadline(date: "2027-01-08")
        let now = iso("2026-12-09T10:00:00+01:00")
        let pending = DeadlineRules.dueReminders([ct], now: now, ledger: ledger, time: time)
        DeadlineRules.markSent(pending[0], in: &ledger, now: now)
        #expect(ledger.sent["ancienne"] == nil)
        #expect(ledger.sent.count == 1)
    }

    @Test func messagesAreShortAndFrench() {
        let ct = deadline(date: "2027-01-08", reminder: 30)
        let reminder = DeadlineRules.dueReminders([ct], now: iso("2026-12-09T09:00:00+01:00"), ledger: DeadlineReminderLedger(), time: time)[0]
        let message = DeadlineRules.message(reminder, format: format)
        #expect(message.title == "Échéance : Contrôle technique")
        #expect(message.body == "Dans 30 jours, le vendredi 8 janvier.")
        #expect(message.tag?.hasPrefix("echeance-") == true)
        #expect((message.tag?.count ?? 0) <= 32)
        let eve = DeadlineRules.dueReminders([ct], now: iso("2027-01-07T09:00:00+01:00"), ledger: DeadlineReminderLedger(), time: time)[0]
        let eveMessage = DeadlineRules.message(eve, format: format)
        #expect(eveMessage.title == "Demain : Contrôle technique")
        #expect(eveMessage.body == "C'est demain, vendredi 8 janvier.")
        #expect(eveMessage.priority == .high)
    }
}

struct SavingsRulesTests {
    private let time = AdminTestData.time
    private let now = iso("2026-12-08T10:00:00+01:00")

    @Test func monthsLeftCountsStartedMonths() {
        let today = AdminTestData.day("2026-12-08")
        #expect(SavingsRules.monthsLeft(from: today, to: AdminTestData.day("2027-06-08"), time: time) == 6)
        #expect(SavingsRules.monthsLeft(from: today, to: AdminTestData.day("2027-06-30"), time: time) == 7)
        #expect(SavingsRules.monthsLeft(from: today, to: today, time: time) == 1)
        #expect(SavingsRules.monthsLeft(from: today, to: AdminTestData.day("2026-12-20"), time: time) == 1)
    }

    @Test func monthlyEffortSpreadsWhatRemains() {
        let trip = SavingsGoal(name: "Japon", target: 4_000, current: 1_000, targetDate: AdminTestData.day("2027-06-08"))
        let progress = SavingsRules.progress(trip, now: now, time: time)
        #expect(progress.state == .onTrack)
        #expect(progress.fraction == 0.25)
        #expect(progress.remaining == 3_000)
        #expect(progress.monthsLeft == 6)
        #expect(progress.monthlyEffort == 500)
        #expect(AdminFormat(time: time).savingsLine(progress, goal: trip, now: now) == "500\u{00A0}€ par mois jusqu'au 8 juin 2027")
    }

    @Test func reachedOverdueAndUndatedGoals() {
        let reached = SavingsGoal(name: "Vélo", target: 1_000, current: 1_200, targetDate: AdminTestData.day("2026-01-01"))
        #expect(SavingsRules.progress(reached, now: now, time: time).state == .reached)
        #expect(SavingsRules.progress(reached, now: now, time: time).fraction == 1)
        let overdue = SavingsGoal(name: "Canapé", target: 1_000, current: 700, targetDate: AdminTestData.day("2026-12-07"))
        let late = SavingsRules.progress(overdue, now: now, time: time)
        #expect(late.state == .overdue)
        #expect(late.remaining == 300)
        let undated = SavingsGoal(name: "Réserve", target: 3_000, current: 600, targetDate: nil)
        #expect(SavingsRules.progress(undated, now: now, time: time).state == .noDate)
        #expect(SavingsRules.progress(undated, now: now, time: time).monthlyEffort == nil)
        let empty = SavingsGoal(name: "Vide", target: 0, current: 0, targetDate: nil)
        #expect(SavingsRules.progress(empty, now: now, time: time).fraction == 0)
    }

    @Test func dueTodayAsksForEverythingNow() {
        let goal = SavingsGoal(name: "Cadeau", target: 200, current: 50, targetDate: AdminTestData.day("2026-12-08"))
        let progress = SavingsRules.progress(goal, now: now, time: time)
        #expect(progress.state == .onTrack)
        #expect(progress.monthlyEffort == 150)
    }
}

struct AdminDataDecodingTests {
    @Test func badEntriesAreDroppedWithoutLosingTheOthers() throws {
        let json = #"""
        {"version": 1, "futur": "ignoré",
         "subscriptions": [
           {"id": "8A1E0F55-2C38-4F8B-9E4A-111111111111", "name": "Netflix", "amount": 13.49, "period": "monthly", "nextDue": "2026-12-10T23:00:00Z", "category": "video", "isActive": true},
           {"name": "Sans date", "amount": 5},
           {"name": "Période inconnue", "amount": 9, "period": "weekly", "nextDue": "2026-12-10T23:00:00Z", "category": "jeux"}
         ],
         "deadlines": [{"title": "CT", "date": "2027-01-07T23:00:00Z"}, 12],
         "goals": "pas un tableau"}
        """#
        let data = try JSONCoding.decoder.decode(AdminData.self, from: Data(json.utf8))
        #expect(data.subscriptions.map(\.name) == ["Netflix", "Période inconnue"])
        #expect(data.subscriptions[1].period == .monthly)
        #expect(data.subscriptions[1].category == .other)
        #expect(data.subscriptions[1].isActive)
        #expect(data.deadlines.count == 1)
        #expect(data.deadlines[0].reminderDaysBefore == 30)
        #expect(data.deadlines[0].recursYearly == false)
        #expect(data.goals.isEmpty)
        #expect(data.version == 1)
    }

    @Test func roundTripKeepsEverything() throws {
        let original = AdminDemoData.make(now: iso("2026-12-08T10:00:00+01:00"), time: .paris)
        let encoded = try JSONCoding.encoder.encode(original)
        #expect(try JSONCoding.decoder.decode(AdminData.self, from: encoded) == original)
    }

    @Test func settingsDefaultToZoneC() throws {
        let settings = try JSONCoding.decoder.decode(TotemSettings.self, from: Data("{}".utf8))
        #expect(settings.admin.schoolZone == "Zone C")
        let custom = try JSONCoding.decoder.decode(TotemSettings.self, from: Data(#"{"admin": {"schoolZone": "Zone A"}}"#.utf8))
        #expect(custom.admin.schoolZone == "Zone A")
    }
}
