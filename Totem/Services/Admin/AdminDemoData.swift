import Foundation

/// Exemples réalistes du simulateur, datés par rapport au jour courant.
enum AdminDemoData {
    static func make(now: Date, time: TimeContext) -> AdminData {
        let today = time.startOfDay(now)
        func inDays(_ days: Int) -> Date { time.startOfDay(today, offsetDays: days) }
        func inMonths(_ months: Int) -> Date {
            time.startOfDay(time.calendar.date(byAdding: .month, value: months, to: today) ?? today)
        }
        return AdminData(
            subscriptions: [
                Subscription(name: "Netflix", amount: 13.49, period: .monthly, nextDue: inDays(3), category: .video),
                Subscription(name: "Apple Music", amount: 10.99, period: .monthly, nextDue: inDays(12), category: .music),
                Subscription(name: "Forfait mobile", amount: 15.99, period: .monthly, nextDue: inDays(6), category: .telecom),
                Subscription(name: "Box internet", amount: 29.99, period: .monthly, nextDue: inDays(19), category: .telecom),
                Subscription(name: "iCloud+", amount: 2.99, period: .monthly, nextDue: inDays(24), category: .software),
                Subscription(name: "Amazon Prime", amount: 69.90, period: .yearly, nextDue: inMonths(5), category: .video),
                Subscription(name: "Assurance habitation", amount: 54, period: .custom, intervalMonths: 3,
                             nextDue: inDays(27), category: .insurance),
                Subscription(name: "Salle de sport", amount: 29.90, period: .monthly, nextDue: inDays(9), category: .sport,
                             isActive: false),
            ],
            deadlines: [
                AdminDeadline(title: "Contrôle technique", date: inDays(23), reminderDaysBefore: 30),
                AdminDeadline(title: "Assurance auto", date: inMonths(2), reminderDaysBefore: 30, recursYearly: true),
                AdminDeadline(title: "Déclaration de revenus", date: inMonths(5), reminderDaysBefore: 21, recursYearly: true),
                AdminDeadline(title: "Passeport", date: inMonths(14), reminderDaysBefore: 90),
            ],
            goals: [
                SavingsGoal(name: "Voyage au Japon", target: 4_000, current: 1_650, targetDate: inMonths(9)),
                SavingsGoal(name: "Vélo électrique", target: 1_800, current: 600, targetDate: nil),
            ]
        )
    }
}
