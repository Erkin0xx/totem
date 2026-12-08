import SwiftUI
import UIKit

/// Texte limité à `lines` lignes, coupé à une fin de mot plutôt qu'en plein mot. Garde la plus longue coupe
/// (`TextClip.wordClips`) qui tient ; si aucune ne tient, la plus courte, tronquée par le système.
struct WordClippedText: View {
    let text: String
    var prefix: Text?
    let font: Font
    /// Taille et graisse de `font`, pour la hauteur d'une ligne.
    let size: CGFloat
    var weight: UIFont.Weight = .semibold
    var lines = 2

    var body: some View {
        let clips = TextClip.wordClips(text)
        let lineHeight = UIFont.systemFont(ofSize: size, weight: weight).lineHeight
        ViewThatFits(in: .vertical) {
            ForEach(clips, id: \.self) { clip in
                label(clip)
                    .fixedSize(horizontal: false, vertical: true)
            }
            label(clips.last ?? text)
                .lineLimit(lines)
        }
        .frame(maxHeight: (lineHeight * CGFloat(lines)).rounded(.up) + 1, alignment: .topLeading)
    }

    private func label(_ clip: String) -> Text {
        (prefix.map { $0 + Text(clip) } ?? Text(clip)).font(font)
    }
}
