# 003 Volume dans MusicService et session audio ambiante

Date : 7 décembre 2026. État : adoptée.

## Décision

- Le volume général (`volume`, `setVolume`, `drivesSystemVolume`) fait partie de `MusicService`, pas d'un service à part : il n'y a qu'une sortie, pilotée par la même app Musique, et cela évite un domaine de plus dans le conteneur.
- Le pilotage du volume système passe par le curseur interne de `MPVolumeView`, contournement non documenté isolé dans `Services/Music/SystemVolumeBridge.swift`. Repli : le curseur système visible.
- La session audio de Totem est en catégorie `.ambient`, réactivée au retour au premier plan. Totem ne joue lui-même que des sons système (fin de minuteur via `AudioServicesPlaySystemSound`) et ne doit jamais couper l'app Musique. Aucun lot ne change cette catégorie sans nouvelle décision.

## Conséquences

- Le volume réel ne se vérifie que sur l'iPad (le simulateur n'a pas de volume système) : la démo simule 42 %.
- Si iOS casse le contournement, le repli reste utilisable sans changement de code ailleurs.

## Révision « Volume façon Apple » (9 décembre 2026)

Lot `lot2/volume-dock`. Erki : « j'aime pas les boutons, enlève, fais vraiment comme les composants d'Apple ».

- Les boutons ronds « − » et « + » autour du curseur disparaissent, ainsi que le pourcentage écrit à droite sur la page Musique. Le volume est un seul composant, `VolumeSlider` (`DesignSystem/Components`), copié du module « À l'écoute » du centre de contrôle et de l'écran verrouillé d'iOS 17 : `speaker.fill` à gauche, `speaker.wave.3.fill` à droite en gris secondaire, piste fine en capsule (7 pt) sans pastille, remplissage blanc découpé par la capsule.
- **Suivi relatif** (`SliderTracking`, testée) : on touche n'importe où sur la ligne, pictos compris, et la valeur bouge de ce que le doigt parcourt, sans saut au point touché. Le déplacement est compté depuis la position précédente : revenu d'une butée, le doigt agit tout de suite.
- **Zone de contact de 60 pt** (`theme.space.minTouch`, exigence du cahier des charges) autour d'une ligne de 44 pt : le contact déborde de 8 pt en haut et en bas sans changer la mise en page des cartes.
- **Geste coupé** (écran présenté par une automatisation, bouton d'accueil, Centre de contrôle) : SwiftUI n'appelle pas la fin du geste. L'état « sous le doigt » est un `@GestureState`, remis à faux à la fin comme à l'annulation, et c'est ce retour qui envoie la valeur finale (`SliderDrag`, testée) : la piste ne reste pas épaisse et le geste suivant ne saute pas. Un toucher sans mouvement n'envoie rien.
- **Sous le doigt** la piste passe à 12 pt et les pictos au blanc, en ressort de 0,25 s sans rebond, puis tout revient au relâcher. Rien n'est animé au repos ; avec « Réduire les animations », le changement est immédiat.
- **Débit inchangé** : `VolumeControl` garde sa valeur provisoire pendant le geste, envoie au plus une commande tous les 100 ms (`ThrottleGate`) et la valeur finale au relâcher.
- **VoiceOver** : élément réglable « Volume », valeur en pourcentage, pas de 5 % calés sur la grille (`VolumeRules.stepped`, testée ; 42 % monte à 45 %), une seule commande par pas. Les crans de 1/16 des anciens boutons ne servent plus.
- Mêmes trois emplacements qu'avant : carte Musique de l'accueil, page Musique, lecteur de l'écran Invité. Les curseurs de luminosité Hue (`ThrottledSlider`) n'avaient pas de boutons « − » et « + » : ils gardent leur pastille, qui dit qu'on règle une lampe et non un son.

