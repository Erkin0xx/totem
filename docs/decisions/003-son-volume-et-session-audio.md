# 003 Volume dans MusicService et session audio ambiante

Date : 7 décembre 2026. État : adoptée.

## Décision

- Le volume général (`volume`, `setVolume`, `drivesSystemVolume`) fait partie de `MusicService`, pas d'un service à part : il n'y a qu'une sortie, pilotée par la même app Musique, et cela évite un domaine de plus dans le conteneur.
- Le pilotage du volume système passe par le curseur interne de `MPVolumeView`, contournement non documenté isolé dans `Services/Music/SystemVolumeBridge.swift`. Repli : le curseur système visible.
- La session audio de Totem est en catégorie `.ambient`, réactivée au retour au premier plan. Totem ne joue lui-même que des sons système (fin de minuteur via `AudioServicesPlaySystemSound`) et ne doit jamais couper l'app Musique. Aucun lot ne change cette catégorie sans nouvelle décision.

## Conséquences

- Le volume réel ne se vérifie que sur l'iPad (le simulateur n'a pas de volume système) : la démo simule 42 %.
- Si iOS casse le contournement, le repli reste utilisable sans changement de code ailleurs.
