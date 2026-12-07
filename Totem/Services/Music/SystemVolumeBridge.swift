import MediaPlayer
import SwiftUI

// Contournement non documenté, isolé ici et nulle part ailleurs.
//
// Pourquoi : iOS n'offre aucune API publique pour régler le volume général depuis une app.
// La seule voie admise par l'App Store est `MPVolumeView`, dont le curseur système règle le volume
// de la sortie en cours (haut-parleur ou récepteur AirPlay). Pour garder le curseur dessiné de Totem
// et les boutons - et +, on pilote le `UISlider` interne de `MPVolumeView` : on lui donne une valeur
// et on émet `.valueChanged`, comme si l'utilisateur l'avait glissé.
//
// Limites :
// - la hiérarchie interne de `MPVolumeView` n'est pas garantie : si Apple la change, aucun `UISlider`
//   n'est trouvé et `setVolume` échoue ;
// - la vue doit être dans une fenêtre et non masquée (`isHidden`) pour que le réglage passe ;
//   on l'héberge donc en 1 pt presque transparent derrière le curseur dessiné ;
// - le simulateur n'a pas de volume système : le volume y est simulé par le service.
//
// Repli : si le curseur interne est introuvable, `VolumeControl` affiche le curseur système seul
// (`SystemVolumeHost(visible: true)`), sans boutons - et +.
@MainActor
@Observable
final class SystemVolumeBridge {
    static let shared = SystemVolumeBridge()

    /// nil tant qu'aucune `MPVolumeView` n'a été posée dans une fenêtre.
    private(set) var isSliderAvailable: Bool?

    @ObservationIgnored private let views = NSHashTable<MPVolumeView>.weakObjects()

    private init() {}

    fileprivate func register(_ view: MPVolumeView) {
        views.add(view)
    }

    fileprivate func viewDidLayout(_ view: MPVolumeView) {
        guard view.window != nil else { return }
        let found = Self.slider(in: view) != nil
        if isSliderAvailable != found {
            isSliderAvailable = found
            if !found { Log.music.error("Curseur interne de MPVolumeView introuvable, repli sur le curseur système") }
        }
    }

    /// Règle le volume général. Faux si aucune vue hébergée n'expose son curseur interne.
    @discardableResult
    func setVolume(_ value: Float) -> Bool {
        let hosted = views.allObjects.filter { $0.window != nil }
        guard let slider = hosted.lazy.compactMap({ Self.slider(in: $0) }).first else {
            Log.music.error("Volume non réglé : aucune MPVolumeView utilisable")
            return false
        }
        slider.setValue(min(1, max(0, value)), animated: false)
        slider.sendActions(for: .valueChanged)
        return true
    }

    private static func slider(in view: UIView) -> UISlider? {
        for subview in view.subviews {
            if let slider = subview as? UISlider { return slider }
            if let nested = slider(in: subview) { return nested }
        }
        return nil
    }
}

/// `MPVolumeView` qui prévient le pont après chaque mise en page (le curseur interne apparaît alors).
private final class HostedVolumeView: MPVolumeView {
    override func layoutSubviews() {
        super.layoutSubviews()
        SystemVolumeBridge.shared.viewDidLayout(self)
    }
}

/// Héberge une `MPVolumeView`. Invisible : sert de levier au curseur dessiné. Visible : repli, curseur système.
struct SystemVolumeHost: UIViewRepresentable {
    var visible = false
    var tint: Color = .white

    func makeUIView(context: Context) -> MPVolumeView {
        let view = HostedVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        SystemVolumeBridge.shared.register(view)
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        // Presque transparent mais pas masqué : `isHidden` ou une opacité nulle désactivent le réglage.
        view.alpha = visible ? 1 : 0.01
        view.isUserInteractionEnabled = visible
        view.tintColor = UIColor(tint)
        view.accessibilityElementsHidden = !visible
    }
}
