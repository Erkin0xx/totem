import SwiftUI

/// Entrées de la barre latérale des Réglages (décision 027). Une entrée regroupe ce qui va ensemble : ses réglages
/// courants sont sur sa page, le reste derrière une ligne qui mène à une sous-page (`SettingsSubpage`).
enum SettingsSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case status
    case lights, music, automations, energy
    case calendar, daily, weather, trips, sport
    case display, iPhone, guests
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .status: "État"
        case .lights: "Lumières"
        case .music: "Musique et télé"
        case .automations: "Automatisations"
        case .energy: "Énergie"
        case .calendar: "Agenda et travail"
        case .daily: "Vie pratique"
        case .weather: "Météo"
        case .trips: "Trajets"
        case .sport: "Sport"
        case .display: "Écran et style"
        case .iPhone: "iPhone"
        case .guests: "Invités"
        case .advanced: "Avancé"
        }
    }

    var systemImage: String {
        switch self {
        case .status: "waveform.path.ecg"
        case .lights: "lightbulb.fill"
        case .music: "music.note"
        case .automations: "clock.arrow.2.circlepath"
        case .energy: "bolt.fill"
        case .calendar: "calendar"
        case .daily: "checklist"
        case .weather: "cloud.sun.fill"
        case .trips: "tram.fill"
        case .sport: "sportscourt.fill"
        case .display: "sun.max.fill"
        case .iPhone: "iphone"
        case .guests: "person.2.fill"
        case .advanced: "gearshape.2.fill"
        }
    }

    /// Couleur du carré de l'icône, à la manière des Réglages d'iPadOS : seule exception à la palette neutre
    /// (décision 027). Couleurs système sombres, glyphe blanc ; deux entrées voisines n'ont jamais la même.
    var tint: Color {
        switch self {
        case .status: SettingsTint.gray
        case .lights: SettingsTint.yellow
        case .music: SettingsTint.pink
        case .automations: SettingsTint.indigo
        case .energy: SettingsTint.green
        case .calendar: SettingsTint.red
        case .daily: SettingsTint.orange
        case .weather: SettingsTint.blue
        case .trips: SettingsTint.teal
        case .sport: SettingsTint.green
        case .display: SettingsTint.blue
        case .iPhone: SettingsTint.gray
        case .guests: SettingsTint.orange
        case .advanced: SettingsTint.gray
        }
    }
}

/// Couleurs système d'iPadOS en mode sombre, réservées aux carrés d'icône des Réglages.
enum SettingsTint {
    static let gray = Color(hex: 0x8E8E93)
    static let yellow = Color(hex: 0xFFB800)
    static let pink = Color(hex: 0xFF375F)
    static let indigo = Color(hex: 0x5E5CE6)
    static let green = Color(hex: 0x30D158)
    static let red = Color(hex: 0xFF453A)
    static let orange = Color(hex: 0xFF9F0A)
    static let blue = Color(hex: 0x0A84FF)
    static let teal = Color(hex: 0x30B0C7)
}

/// Groupes de la barre latérale, dans l'ordre d'affichage. Chaque entrée est dans un seul groupe (testé) :
/// une entrée ajoutée sans groupe n'apparaîtrait nulle part.
enum SettingsGroup: String, CaseIterable, Identifiable {
    case overview, house, daily, screen, system

    var id: String { rawValue }

    /// État en tête : c'est l'entrée ouverte par défaut, et elle résume les problèmes.
    var sections: [SettingsSection] {
        switch self {
        case .overview: [.status]
        case .house: [.lights, .music, .automations, .energy]
        case .daily: [.calendar, .daily, .weather, .trips, .sport]
        case .screen: [.display, .iPhone, .guests]
        case .system: [.advanced]
        }
    }
}

/// Pages rangées derrière une entrée : réglages rares, longs, ou qui ont leur propre liste.
enum SettingsSubpage: String, CaseIterable, Identifiable, Hashable, Sendable {
    case hueBridge, roomsScenes, ambiance, homeKit
    case presence
    case work
    case bins, kitchen, admin, sharing
    case waze
    case notifications, iPhoneShortcuts, wakeAlarms
    case supabase, signing, journal, sentMessages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hueBridge: "Pont Hue"
        case .roomsScenes: "Pièces et scènes"
        case .ambiance: "Ambiances"
        case .homeKit: "Accessoires de l'app Maison"
        case .presence: "Présence"
        case .work: "Congés et sites"
        case .bins: "Poubelles"
        case .kitchen: "Minuteurs"
        case .admin: "Vie administrative"
        case .sharing: "Partage et dates"
        case .waze: "Destinations Waze"
        case .notifications: "Notifications"
        case .iPhoneShortcuts: "Raccourcis"
        case .wakeAlarms: "Réveils"
        case .supabase: "Supabase"
        case .signing: "Signature et version"
        case .journal: "Journal des automatisations"
        case .sentMessages: "Notifications envoyées"
        }
    }

    /// Entrée de la barre latérale qui mène à cette page.
    var section: SettingsSection {
        switch self {
        case .hueBridge, .roomsScenes, .ambiance, .homeKit: .lights
        case .presence: .automations
        case .work: .calendar
        case .bins, .kitchen, .admin, .sharing: .daily
        case .waze: .trips
        case .notifications, .iPhoneShortcuts, .wakeAlarms: .iPhone
        case .supabase, .signing, .journal, .sentMessages: .advanced
        }
    }
}

/// Endroit des Réglages à montrer : une entrée, et éventuellement une sous-page ouverte par-dessus.
struct SettingsRoute: Hashable, Sendable {
    let section: SettingsSection
    let subpage: SettingsSubpage?
    let target: SettingsTarget?

    init(_ section: SettingsSection, target: SettingsTarget? = nil) {
        self.section = section
        subpage = nil
        self.target = target
    }

    init(_ subpage: SettingsSubpage) {
        section = subpage.section
        self.subpage = subpage
        target = nil
    }

    /// Nom d'une entrée, d'une sous-page, ou d'une ancienne section (avant la décision 027), pour les arguments
    /// Debug `-TotemSettingsSection` des captures déjà écrites.
    init?(name: String) {
        if let section = SettingsSection(rawValue: name) {
            self.init(section)
        } else if let subpage = SettingsSubpage(rawValue: name) {
            self.init(subpage)
        } else if name == "guestWifi" {
            self.init(.guests, target: .wifi)
        } else if let target = SettingsTarget(rawValue: name) {
            self.init(.guests, target: target)
        } else if let section = Self.legacySections[name] {
            self.init(section)
        } else {
            return nil
        }
    }

    private static let legacySections: [String: SettingsSection] = [
        "tv": .music,
        "style": .display,
        "screens": .display,
        "guestMode": .guests,
        "demo": .advanced
    ]
}

/// Endroit précis d'une page des Réglages. Seule la demande du code de sortie (mode invité sans code) ouvre le
/// clavier ; le QR sans réseau fait seulement défiler jusqu'au Wi-Fi invités.
enum SettingsTarget: String, Hashable, Sendable {
    case exitCode
    case wifi
}
