# 024 Profils Erki et Invité

Date : 8 décembre 2026. Statut : adoptée (lot D5 Profils).

## Contexte

Décisions du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`, sections 5 et 6, réponses d'Erki) : deux profils, Erki et Invité, sans sélecteur de profil. Le mode Invité s'active depuis les Réglages d'Erki ; le menu lune garde un raccourci et la commande Claude `mode.activate guest` reste. En mode Invité, l'engrenage n'ouvre qu'une sortie avec le code à 4 chiffres choisi par Erki (trousseau). L'écran Invité garde la disposition de la maquette U4, restylée en verre noir (spécification, 4.3 ; décisions 019 et 023).

## Décisions

1. **Un profil = un mode, pas un compte.** Le profil Invité est le mode `HouseMode.guest` déjà en place : écran dédié de priorité 3 (`AppRouter`), au-dessus de tout sauf Bonne nuit. Pas de sélecteur ni de modèle de profil : rien d'autre ne change entre les deux.
2. **Section « Mode invité » des Réglages**, à part de « Wi-Fi invités » : bouton « Activer le mode invité », code de sortie, Wi-Fi montré aux invités, scènes proposées et infos pratiques. Le Wi-Fi garde aussi sa propre section, puisqu'il sert en mode Erki à la fenêtre du QR (décision 021) ; les deux sections affichent les mêmes champs (`GuestWifiFields`) et écrivent au même endroit (réglage et trousseau).
3. **Sans code, l'activation renvoie vers sa saisie.** Règle pure `GuestRules.activation(exitCode:)` (testée) ; `GuestModeHandler.activateOrAskForCode` sert au menu lune et aux Réglages : sans code, il ouvre les Réglages sur la section Mode invité (`AppRouter.presentSettings`, lu une fois par `SettingsView`), champ du code au clavier. Le bouton des Réglages est grisé tant que le code manque. La commande Claude passe toujours par `activate()` et échoue avec un message qui nomme la section ; une commande à distance n'a personne devant l'écran pour saisir un code.
4. **Engrenage réduit.** Sur l'écran Invité, l'engrenage (rond de verre, zone de 60) remplace le cadenas et n'ouvre que « Quitter le mode invité » : fenêtre opaque `elevated` sur voile noir à 55 %, points de saisie, clavier à touches de 72 pt, « Annuler » et « Effacer ». `GuestExitGuard` est inchangé (trois essais, puis attente qui double, persistée). Les Réglages complets ne peuvent pas s'ouvrir par-dessus l'écran Invité (priorité 1 contre 3), testé.
5. **Écran Invité (U4 en verre noir)** : légende « MODE INVITÉ » en gris, « Bienvenue » en display léger ; l'heure, la météo (ciel, température, maximum et minimum) et l'engrenage à droite. Panneau du Wi-Fi de 340 pt toujours affiché à gauche (QR de 240, réseau, mot de passe ; sans réseau réglé, « Demande le code du Wi-Fi à ton hôte »). À droite, trois rangées : deux scènes en grands boutons (la dernière lancée porte un rond blanc et une coche), le lecteur simplifié (pochette, titre, lecture ou pause, suivant, volume) et les infos pratiques, rangée absente si Erki n'en a pas saisi. Sept flous au plus, pas de défilement.
6. **Rien de masqué n'est atteignable.** Agenda, messages, énergie, statut du jour, santé et épargne ne sont pas sur l'écran Invité, et aucun de ses contrôles ne mène à une page : la pastille météo n'a pas d'action (celles de l'accueil passent par `AppRouter.show`, qui fermerait l'écran). Énergie, Courses, Cheminée, Cuisine et Réglages ne passent pas par-dessus ; le retour à l'accueil et le voile d'absence ne le ferment pas (testé).
7. **Survie au redémarrage** : déjà assurée par `guest.active` (lot 7), gardée. Le mode est maintenant rouvert en tout premier dans `AppServices.start`, avant Hue, la musique, la météo et Supabase : rouvert en dernier, l'accueil d'Erki restait visible pendant tout le démarrage réseau.
8. **Debug** : `-TotemGuestCode 1234` pose un code de sortie de démo par `DebugSecretOverlay`, qui l'emporte sur le trousseau sans rien y écrire ; un code qui n'a pas quatre chiffres est ignoré. `-TotemScreen guest` active le mode au lancement (ou ouvre la section du code s'il manque) et `-TotemGuestExit YES` ouvre la fenêtre de sortie. Tout est sous `#if DEBUG`.

## Conséquences

- Le raccourci du menu lune s'appelle « Invité » dans tous les cas ; il n'annonce plus le code manquant, il y mène.
- La section « Wi-Fi invités » ne porte plus que le Wi-Fi : code, scènes et infos pratiques sont passés dans « Mode invité ».
- La scène « Ambiance soirée » n'est pas teintée par ses couleurs Hue (spécification, 4.3) : `HueScene` ne porte pas de couleur. À reprendre si le service Hue lit un jour la palette des scènes.
- La carte « Prochain métro » de U4 n'est pas reprise : les trajets ne sont pas dans la liste de ce qu'on montre aux invités, et leur service ne se rafraîchit que page visible.
