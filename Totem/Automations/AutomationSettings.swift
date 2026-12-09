import Foundation

struct AutomationSettings: Codable, Equatable, Sendable {
    var morningLightEnabled = true
    /// Pièce allumée les jours au bureau (la chambre par défaut, choisie dans les Réglages).
    var morningRoomId: String?
    var morningOn = WallClock(hour: 8, minute: 40)
    var morningOff = WallClock(hour: 9, minute: 10)

    /// Luminosité de l'écran qui suit le soleil : coupée par défaut (décision 027).
    var screenBrightnessEnabled = false
    var dayBrightness = 1.0
    var nightBrightness = 0.25
    /// Durée du fondu entre jour et nuit, centrée sur le lever et sur le coucher.
    var brightnessTransitionMinutes = 60

    var absenceBlackoutEnabled = true
    /// En absence, l'écran rallumé d'un toucher redevient noir après ce délai sans interaction.
    var blackoutRelockMinutes = 5

    var batteryManagementEnabled = false
    var chargeStopPercent = 80
    var chargeStartPercent = 30

    var arrivalLightsEnabled = true
    /// Pièces allumées à l'arrivée si le soleil est couché. Vide : les pièces nommées Salon et Entrée.
    var arrivalRoomIds: [String] = []
    /// Les lampes s'allument à l'arrivée dès ce nombre de minutes avant le coucher du soleil.
    var arrivalDarkMarginMinutes = 30
    /// Remet les lampes de ces pièces comme elles étaient au départ, si elles étaient allumées.
    var arrivalRestoresAmbiance = true

    var departureLightsOff = true
    var departurePausesMusic = true
    var forgottenLightsEnabled = true
    var forgottenLightsDelayMinutes = 2

    var morningReminderEnabled = true
    /// Un départ dans cette plage envoie le pense-bête du matin.
    var morningReminderStart = WallClock(hour: 6, minute: 0)
    var morningReminderEnd = WallClock(hour: 11, minute: 0)
    /// Probabilité de pluie à partir de laquelle le parapluie est rappelé.
    var rainThresholdPercent = 50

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
        brightnessTransitionMinutes = c.value(.brightnessTransitionMinutes, default: defaults.brightnessTransitionMinutes)
        absenceBlackoutEnabled = c.value(.absenceBlackoutEnabled, default: defaults.absenceBlackoutEnabled)
        blackoutRelockMinutes = c.value(.blackoutRelockMinutes, default: defaults.blackoutRelockMinutes)
        batteryManagementEnabled = c.value(.batteryManagementEnabled, default: defaults.batteryManagementEnabled)
        chargeStopPercent = c.value(.chargeStopPercent, default: defaults.chargeStopPercent)
        chargeStartPercent = c.value(.chargeStartPercent, default: defaults.chargeStartPercent)
        arrivalLightsEnabled = c.value(.arrivalLightsEnabled, default: defaults.arrivalLightsEnabled)
        arrivalRoomIds = c.value(.arrivalRoomIds, default: [])
        arrivalDarkMarginMinutes = c.value(.arrivalDarkMarginMinutes, default: defaults.arrivalDarkMarginMinutes)
        arrivalRestoresAmbiance = c.value(.arrivalRestoresAmbiance, default: defaults.arrivalRestoresAmbiance)
        departureLightsOff = c.value(.departureLightsOff, default: defaults.departureLightsOff)
        departurePausesMusic = c.value(.departurePausesMusic, default: defaults.departurePausesMusic)
        forgottenLightsEnabled = c.value(.forgottenLightsEnabled, default: defaults.forgottenLightsEnabled)
        forgottenLightsDelayMinutes = c.value(.forgottenLightsDelayMinutes, default: defaults.forgottenLightsDelayMinutes)
        morningReminderEnabled = c.value(.morningReminderEnabled, default: defaults.morningReminderEnabled)
        morningReminderStart = c.value(.morningReminderStart, default: defaults.morningReminderStart)
        morningReminderEnd = c.value(.morningReminderEnd, default: defaults.morningReminderEnd)
        rainThresholdPercent = c.value(.rainThresholdPercent, default: defaults.rainThresholdPercent)
    }

    static let chargePercentStep = 5
    static let chargeStopRange = 50...100
    static let chargeStartRange = 5...60
    /// Écart minimal entre coupure et remise sous tension : sans lui, la prise basculerait à chaque pas de 5 %.
    static let minimumChargeGap = 20
}
