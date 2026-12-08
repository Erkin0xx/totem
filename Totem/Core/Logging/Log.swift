import os

enum Log {
    private static let subsystem = "fr.piegelin.totem"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let storage = Logger(subsystem: subsystem, category: "storage")
    static let hue = Logger(subsystem: subsystem, category: "hue")
    static let music = Logger(subsystem: subsystem, category: "music")
    static let weather = Logger(subsystem: subsystem, category: "weather")
    static let calendar = Logger(subsystem: subsystem, category: "calendar")
    static let supabase = Logger(subsystem: subsystem, category: "supabase")
    static let commands = Logger(subsystem: subsystem, category: "commands")
    static let kitchen = Logger(subsystem: subsystem, category: "kitchen")
    static let presence = Logger(subsystem: subsystem, category: "presence")
    static let energy = Logger(subsystem: subsystem, category: "energy")
    static let notifications = Logger(subsystem: subsystem, category: "notifications")
    static let automations = Logger(subsystem: subsystem, category: "automations")
    static let device = Logger(subsystem: subsystem, category: "device")
    static let signing = Logger(subsystem: subsystem, category: "signing")
    static let trips = Logger(subsystem: subsystem, category: "trips")
    static let work = Logger(subsystem: subsystem, category: "work")
    static let homeKit = Logger(subsystem: subsystem, category: "homekit")
}
