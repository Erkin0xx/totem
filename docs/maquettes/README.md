# Maquettes de l'accueil, par style

Une maquette de la page Accueil pour chacun des douze styles retenus par Erki le 8 décembre 2026 lors du tri de la planche (https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T, page « Styles retenus »). Voir `docs/A-INTEGRER-2026-12-08.md`, section 3.

Ce sont des références de direction artistique, pas des écrans validés un par un. La base de la V1 reste le « liquid glass noir » (décision 019) ; ces styles viennent après, un par un, chacun avec sa palette, sa typographie et sa mise en page.

![Les douze accueils](apercu.jpg)

## Styles

| Dossier | Style | Idée de mise en page |
|---|---|---|
| `01-maison-claire` | Maison claire | Cartes blanches façon iPadOS, pastilles en haut à droite |
| `06-suisse` | Suisse | Grille typographique, filets noirs, rouge pour ce qui compte |
| `08-blueprint` | Blueprint noir et blanc | Feuille de plan : course du soleil cotée, nomenclature, cartouche |
| `10-ma` | Ma | Papier washi, beaucoup de vide, vermillon pour aujourd'hui |
| `12-instrument` | Instrument | Modules numérotés, segments, orange de signalisation |
| `14-neumorphe` | Neumorphe | Reliefs doux, cadran central pour le ciel |
| `21-riso` | Riso | Deux encres superposées, heure géante, soleil en aplat |
| `23-topo` | Topo | Style visuel seulement : courbes de niveau, légendes, profil des 5 jours |
| `28-suisse-nuit` | Suisse nuit | Chiffres géants sur noir, une ligne par section |
| `29-papier-calque` | Papier calque | Plan du salon à l'encre, lampes en lavis vermillon |
| `30-instrument-clair` | Instrument clair | Touches en relief, afficheur sombre, puits pour la semaine |
| `32-ceramique` | Céramique | Bol central pour l'heure, lampes en bols émaillés |

Chaque dossier contient `accueil.html` (maquette statique, 1024 x 768 pt, format de l'iPad 6 en paysage) et `accueil.jpg` (son rendu).

## Règles appliquées partout

- Le même contenu dans chaque style, celui de l'Accueil v3 (décision 029) : heure et date, actions rapides (réveil de demain, AirPlay, Wi-Fi invités), météo, pluie, pastille de contexte (bac à sortir), lampes par pièce avec les deux modes, cinq jours d'agenda, musique, message, consommation de la veille.
- Peu de texte, des pictos : température actuelle, maximum et minimum ; lever et coucher du soleil en petit schéma (arc et position actuelle) ; pluie en icône et heure ; pas de vent.
- Pas d'écran de veille : l'accueil sert de vue de repos. Le dock est caché, seule sa poignée paraît en bas quand le style en garde une.
- La couleur des lampes est celle des données (ambre du salon), pas celle du thème.
- Données de démonstration : mercredi 9 décembre, 16:42, foyer Salon et Chambre.

## Ouvrir une maquette

Ouvrir `accueil.html` dans un navigateur, sans serveur. Les polices sont dans `polices/` et chargées par `polices/polices.css` (chemin relatif `../polices/`) : garder les dossiers côte à côte.

Les polices sont toutes sous licence SIL Open Font License 1.1, voir `polices/LICENCES.md`.

## À reprendre en SwiftUI

Les valeurs (couleurs, tailles, rayons, espacements) se lisent dans le bloc `<style>` et les attributs `style` de chaque fichier. Les flous, grains et ombres des maquettes sont statiques ; sur l'A10, même règle que pour le verre : rien d'animé dans ces matières.
