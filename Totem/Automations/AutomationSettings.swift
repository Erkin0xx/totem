import Foundation

struct AutomationSettings: Codable, Equatable, Sendable {
    var morningLightEnabled = true
    /// Pièce allumée les jours au bureau (la chambre par défaut, choisie dans les Réglages).
    var morningRoomId: String?
    var morningOn = WallClock(hour: 8, minute: 40)
    var morningOff = WallClock(hour: 9, minute: 10)

    var screenBrightnessEnabled = true
    var dayBrightness = 1.0
    var nightBrightness = 0.25

    var absenceBlackoutEnabled = true

    var batteryManagementEnabled = false
    var chargeStopPercent = 80
    var chargeStartPercent = 30

    /// Pièces allumées à l'arrivée si le soleil est couché.
    var arrivalRoomIds: [String] = []

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AutomationSettings()
        morningLightEnabled = c.value(.morningLightEnabled, default: defaults.morningLightEnabled)
        morningRoomId = c.value(.morningRoomId, default: nil)
        morningOn = c.value(.morningOn, default: defaults.morningOn)
        morningOff = c.value(.morningOff, default: defaults.morningOff)
        screenBrightnessEnabled = c.value(.screenBrightnessEnabled, default: defaults.screenBrightnessEnabled)
        dayBrightness = c.value(.dayBrightness, default: defaults.dayBrightness)
        nightBrightness = c.value(.nightBrightness, default: defaults.nightBrightness)
        absenceBlackoutEnabled = c.value(.absenceBlackoutEnabled, default: defaults.absenceBlackoutEnabled)
        batteryManagementEnabled = c.value(.batteryManagementEnabled, default: defaults.batteryManagementEnabled)
        chargeStopPercent = c.value(.chargeStopPercent, default: defaults.chargeStopPercent)
        chargeStartPercent = c.value(.chargeStartPercent, default: defaults.chargeStartPercent)
        arrivalRoomIds = c.value(.arrivalRoomIds, default: [])
    }
}
