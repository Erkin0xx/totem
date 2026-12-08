import Foundation

extension AppServices {
    /// Ce que l'écran montre du sport, relu par le service à chaque réveil.
    var sportAttention: SportAttention {
        SportAttention.evaluate(
            page: router.page,
            hasScreen: router.screen != nil,
            isBlackout: router.isBlackout,
            isGoodNight: modes.isActive(.goodNight),
            isAbsent: supabase.presence.state == .absent
        )
    }
}
