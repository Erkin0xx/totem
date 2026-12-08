# Totem, cadrage technique

Dec 6, 2026 · @Erki

## Résumé

Totem sera une app iPad native en SwiftUI, installée sur l'iPad 6e génération (A1893) bloqué à iPadOS 17.7.10. Elle tourne seule sur l'iPad : lumières Hue en local, météo et agenda appelés directement, son joué par l'app Musique de l'iPad. Le Mac ne sert que de récepteur AirPlay relié à la Geneva.

Contreparties assumées : une signature à renouveler (automatiquement sur l'iPad avec SideStore, ou une fois par an avec un compte développeur à 99 €), une sortie AirPlay choisie à la main dans le sélecteur système, et le Mac allumé pour écouter sur la Geneva.

&#91;embedded content: architecture de Totem · 1 app, 5 services, 2 sorties audio\]

Lumières, météo, agenda, recettes et minuteurs fonctionnent sans le Mac, et les lumières même sans Internet. Seule l'écoute sur la Geneva demande le Mac allumé.

## SwiftUI plutôt que PWA

Le choix s'est inversé. Une app SwiftUI fait ce qu'une PWA ne peut pas faire sur cet iPad : régler son volume, ouvrir le sélecteur AirPlay, parler au pont Hue en local et garder l'écran allumé, sans aucun serveur. Le prix est la signature à renouveler.

| Critère | PWA (Next.js) | App SwiftUI |
| --- | --- | --- |
| Système de l'iPad | Safari 17 figé | iPadOS 17.7.10, SwiftUI d'iOS 17 |
| Installation | Ajout à l'écran d'accueil | SideStore ou Xcode, signature à renouveler |
| Durée de la signature | Sans objet | 7 jours en compte gratuit (3 apps max), 1 an en compte payant |
| Lumières Hue | API distante, environ 0,5 s de délai, état relu toutes les 5 à 10 s | Pont en local, instantané, flux d'événements |
| Sans Internet | Lumières indisponibles | Lumières disponibles sur le réseau local |
| Volume de l'iPad | Impossible depuis une page web | Curseur système (MPVolumeView) |
| Sortie AirPlay | Impossible | Bouton du sélecteur système (AVRoutePickerView) |
| Musique en cours | Seulement via un agent sur le Mac | App Musique pilotée (systemMusicPlayer) |
| HomeKit | Impossible | Possible avec un compte gratuit |
| Écran toujours allumé | Réglage « Jamais » (Wake Lock exige iPadOS 18.4) | Géré par l'app (isIdleTimerDisabled) |
| Serveur | Vercel et routes API | Aucun |
| Langage | TypeScript, stack connue | Swift et SwiftUI, à apprendre |
| Coût | 0 € | 0 € avec SideStore, ou environ 99 €/an |

**Stabilité à long terme**

- Signature : avec SideStore, le renouvellement des 7 jours se fait sur l'iPad, sans le Mac, après une première installation depuis un ordinateur. Un raccourci lancé par une automatisation de l'app Raccourcis allume le VPN de SideStore et actualise, tous les deux jours la nuit. Le compte payant donne un profil d'un an. AltStore est écarté car il renouvelle depuis le Mac ; le jailbreak aussi, car les apps installées ainsi s'arrêtent dès que l'iPad redémarre sans être rejailbreaké.
- Xcode : chaque version relève l'iOS minimum sur lequel elle installe. Xcode 27 installe encore sur iOS 17 ; le jour où une version exigera iOS 18, il faudra garder un Xcode plus ancien pour Totem, ou ne plus passer que par SideStore avec un .ipa déjà compilé.
- Plus de Safari ni de serveur : le gel de Safari 17 ne touche plus Totem, et il n'y a plus de Vercel à entretenir.

**Verdict**

Partir en SwiftUI. Le projet Next.js déjà écrit devient la spécification : ses contrats de données, ses règles et ses tests décrivent ce que l'app doit faire. Commencer avec SideStore, et prendre le compte payant si l'actualisation automatique se révèle peu fiable.

## Prérequis

Tout est gratuit, sauf un éventuel compte développeur Apple, un support mural et un détecteur de mouvement Hue pour la température. L'iPad est un iPad 6e génération (A1893), plafonné à iPadOS 17.7.10.

| Élément | Ce qu'il faut | Coût |
| --- | --- | --- |
| iPad | iPad 6e génération (A1893), à mettre à jour en iPadOS 17.7.10 ; câble Lightning et chargeur à prévoir | 0 € |
| Mac | Xcode pour compiler Totem ; récepteur AirPlay activé et Geneva branchée pour le son | 0 € |
| Signature | SideStore, installé une fois depuis le Mac, ou compte développeur Apple | 0 € ou environ 99 €/an |
| Pont Philips Hue | Sur le même réseau que l'iPad | Déjà possédé |
| Supabase | Projet sur le bon compte, pour les recettes, les messages et la liste de courses | 0 € |
| Clé Tisséo | Demande par mail à opendata@tisseo.fr | 0 € |
| Détecteur de mouvement Hue | Optionnel, fournit la température de la pièce | Achat |
| Support et alimentation | iPad fixé et branché en permanence | Achat |
| Prise Hue | Sur le chargeur de l'iPad, pour protéger sa batterie | Achat, environ 30 € |

À faire avant tout : recharger l'iPad, installer iPadOS 17.7.10 (Réglages, Général, Mise à jour logicielle), puis vérifier l'état de la batterie après une longue décharge.

## API Philips Hue

Totem parle au pont Hue en local, avec l'API CLIP v2 : rien ne passe par le cloud Philips et les lumières répondent même sans Internet. Une app native peut accepter le certificat auto-signé du pont, ce qu'une page web ne pouvait pas faire.

| Mode | Accès | Dans Totem | Atout |
| --- | --- | --- | --- |
| Local (CLIP v2) | HTTPS sur l'IP du pont, clé créée en appuyant sur le bouton du pont | Retenu | Instantané, flux d'événements en temps réel, marche sans Internet |
| Distant (Remote API) | https://api.meethue.com/route/clip/v2 avec OAuth2 | Écarté | Marche hors de chez soi, inutile pour une borne fixe |

**Mise en place de l'accès local**

1. Trouver le pont sur le réseau (Bonjour, service `_hue._tcp`) ou saisir son adresse IP. Au premier lancement, l'iPad demande d'autoriser l'accès au réseau local.
2. Appuyer sur le bouton du pont, puis créer la clé d'application (POST /api avec generateclientkey) dans les secondes qui suivent.
3. Ranger la clé dans le trousseau de l'iPad.
4. Envoyer chaque appel avec l'en-tête hue-application-key, en n'acceptant le certificat du pont que s'il correspond à celui vu lors de l'appairage.
5. Ouvrir le flux d'événements (/eventstream/clip/v2) et le relancer quand l'app revient au premier plan.

**Règles à respecter**

- Cadence : environ 10 commandes/s au maximum sur les lumières et 1/s sur les groupes, selon la FAQ Hue. Préférer les scènes et les commandes de pièce aux lumières une par une.
- Latence : sans aller-retour par le cloud, la commande part directement au pont ; la transition par défaut reste de 400 ms sur les lumières.
- Temps réel : le flux d'événements remplace la relecture périodique et reflète aussitôt un changement fait depuis l'app Hue ou un interrupteur.
- Hors de chez soi : Totem n'a pas accès aux lumières, ce qui convient à une borne murale. L'app Hue reste là pour ça.

## AirPlay et musique

Le son part de l'iPad. L'app Musique joue Apple Music, et Totem pilote ce qu'une app a le droit de piloter : le volume général, le choix de la sortie AirPlay et la lecture. Le Mac n'intervient que comme récepteur AirPlay relié à la Geneva.

- Volume : le curseur système MPVolumeView règle le volume général de l'iPad, donc celui de la sortie AirPlay. Le curseur est officiel ; le déplacer par code (boutons + et -) passe par une astuce non documentée, peu risquée ici puisque l'iPad ne recevra plus de version majeure.
- Sortie : le bouton AVRoutePickerView ouvre le sélecteur AirPlay de l'iPad. iOS ne laisse pas une app choisir une sortie seule : il faut toucher le Mac dans la liste.
- Musique : MPMusicPlayerController.systemMusicPlayer pilote l'app Musique (lecture, pause, piste suivante et précédente, titre en cours). Optionnel en V1.
- Catalogue : chercher et lancer un titre précis d'Apple Music depuis Totem passe par MusicKit, qui demande le compte développeur payant.
- Mac : simple récepteur AirPlay, fonction intégrée à macOS. Plus d'agent sur le Mac ni de canal Supabase Realtime pour l'audio.

Limite structurelle : Mac éteint ou en veille, pas de son sur la Geneva. Les HomePod et l'Apple TV restent joignables en AirPlay direct depuis l'iPad, et le reste de Totem ne dépend pas du Mac.

## Sources de données

Toutes les sources retenues sont gratuites pour un usage personnel. La température des HomePod est exclue : aucune app ni page web ne peut la lire.

| Source | Usage dans Totem | Accès | Conditions |
| --- | --- | --- | --- |
| Open-Meteo | Météo actuelle et prévisions | Sans clé, CORS autorisé | Usage non commercial, moins de 10 000 appels/jour, 5 000/h, 600/min ; mention « Weather data by Open-Meteo.com » obligatoire |
| API Tisséo v2 | Prochains passages en temps réel, perturbations, messages réseau | Clé demandée par mail à opendata@tisseo.fr | Licence ODbL, lecture seule |
| Détecteur de mouvement Hue | Température et luminosité de la pièce, mouvement | Via l'API Hue déjà en place | Achat du capteur |
| Agenda iCloud ou Google | Événements du jour | Calendrier de l'iPad (EventKit) en lecture et écriture, compte iCloud connecté | Gratuit |
| WeatherKit (Apple) | Non retenu | Compte développeur payant obligatoire | Environ 99 €/an |

Point d'attention Open-Meteo : les limites s'appliquent par adresse IP. L'app l'appelle directement depuis la maison, très loin de ces plafonds.

Température HomePod : l'API HomeKit ne l'expose pas. Le contournement par automatisation de l'app Maison existe, mais il casse régulièrement au fil des mises à jour.

## Fonctionnalités discutées

Sept fonctions forment le cœur de Totem. La V1 couvre lumières, audio, météo, recettes et mode cinéma, qui ne demandent aucune clé de plus ; la V2 ajoute les transports.

### Lumières (V1)

- **Pièces et zones** : allumer, éteindre, régler luminosité et couleur par commande de pièce plutôt que lampe par lampe, dans la limite d'une commande de groupe par seconde.
- **Scènes** : les scènes Hue de chaque pièce, activées d'un geste.
- **Effets** : bougie, feu, scintillement, et effets temporisés lever ou coucher de soleil, selon ce que chaque lampe annonce.
- **Synchronisation** : flux d'événements du pont, donc un changement fait depuis l'app Hue ou un interrupteur apparaît aussitôt.

### Contrôle audio (V1)

- Volume général de l'iPad et bouton AirPlay pour choisir la sortie : le Mac pour la Geneva, les HomePod ou l'Apple TV.
- Titre en cours, lecture, pause, piste suivante et précédente, via l'app Musique.
- Mac éteint : la Geneva n'apparaît simplement pas dans la liste AirPlay.

### Météo et horloge (V1)

- Open-Meteo appelé directement par l'app : conditions actuelles, heure par heure, 7 jours.
- Le même fournisseur donne la qualité de l'air et les pollens (voir Nouveaux usages).

### Recettes envoyées depuis Claude (V1)

1. Pendant une conversation, Claude écrit la recette dans une table Supabase (titre, portions, ingrédients, étapes avec durée) grâce au connecteur Supabase déjà relié.
2. Totem, abonné aux changements de cette table, l'affiche aussitôt.
3. Mode cuisine : une étape à la fois en gros caractères, navigation au toucher, minuteur lancé depuis l'étape.
4. Fin de minuteur : un son, et une lampe de la cuisine clignote via l'API Hue.

### Transports Tisséo (V2)

- Prochains passages en temps réel à un ou deux arrêts choisis, avec les perturbations des lignes concernées.
- Appel direct depuis l'app, clé rangée dans le trousseau, rafraîchi toutes les 30 à 60 secondes quand l'écran est affiché.

### Mode cinéma (V1)

- Un bouton active une scène Hue tamisée et affiche le bouton AirPlay pour passer le son sur l'Apple TV ou les HomePod.
- Un bouton « Fin du film » restaure l'éclairage précédent.

### Température intérieure (plus tard)

- Un détecteur de mouvement Hue fournit température, luminosité et présence par la même API.
- La présence sert aussi à la veille intelligente (voir Nouveaux usages).

## Nouveaux usages

Soixante-six usages vont au-delà de la liste de départ. Les plus rentables réutilisent ce qui sera déjà branché (Hue, Supabase, Open-Meteo) ; les autres demandent une clé gratuite de plus.

| Usage | Ce que ça apporte | Données | Accès |
| --- | --- | --- | --- |
| Éclairage qui suit la journée | Blanc froid le matin, chaud le soir, réglé automatiquement | Température de couleur Hue (2000 à 6500 K) | Déjà branché |
| Mode « Je pars » | Un bouton éteint tout, coupe l'audio et affiche météo et prochain bus | Hue, Musique, Tisséo, Open-Meteo | Clé Tisséo à obtenir |
| Mode nuit | Écran sombre avec l'heure seule, veilleuse tamisée | Hue | Déjà branché |
| Minuteurs visuels | Lessive, four, pause : un minuteur qui fait clignoter une lampe à la fin | Hue | Déjà branché |
| Qualité de l'air et pollens | Indice européen de qualité de l'air, pollens en saison | API Air Quality d'Open-Meteo | Sans clé, gratuit |
| Rappel des poubelles | La veille du ramassage : « sortir le bac jaune » | Règle fixe : mardi bac vert, jeudi bac jaune | Aucun |
| Vélos en libre-service | Vélos et places disponibles à la station la plus proche | API JCDecaux VélôToulouse | Clé gratuite par compte |
| Consommation électrique | Consommation de la veille et tendance de la semaine | Conso API (compteur Linky), après accord et activation de la courbe de charge dans l'espace Enedis | Jeton gratuit |
| Tableau de messages | Notes et rappels envoyés depuis le téléphone ou depuis Claude | Supabase | Déjà branché |
| Cadre photo en veille | Diaporama quand personne n'interagit | Supabase Storage | Déjà branché |
| Wi-Fi invités | QR code du Wi-Fi affiché pour les visiteurs | Saisie manuelle | Aucun |
| Suivi des projets | État des déploiements Vercel et de la base Supabase | API Vercel, Supabase | Jeton gratuit |
| Pluie dans l'heure | Bandeau « pluie dans 20 min » sur l'accueil | Prévisions au quart d'heure d'Open-Meteo | Déjà branché |
| Formule 1 | Prochain GP avec qualifs et sprint, compte à rebours, classements pilotes et constructeurs ; pendant une séance, encart de positions en direct (option payante) ou résultat dès la fin | Calendrier F1 déjà dans l'agenda iCloud ; API Jolpica (successeur d'Ergast) pour les classements et résultats ; direct via OpenF1 Sponsor, 9,90 €/mois | Sans clé, gratuit |
| Lever et coucher du soleil | Heures du jour sur l'accueil, repère pour l'éclairage qui suit la journée | Calculé dans l'app | Aucun |
| Anniversaires à venir | Les prochains anniversaires sur l'accueil, rappel la veille et le jour même | Contacts de l'iPad (dates renseignées) | Autorisation Contacts |
| Voiture (bonus) | Niveau d'essence et autonomie de la Mercedes, station la moins chère à proximité | API non officielle de l'app Mercedes (fragile) ; flux public des prix des carburants | Compte Mercedes séparé ; carburants sans clé |
| Trajet vers l'iPhone | Un bouton par destination (Limoges, bureau, etc.) envoie une notification à l'iPhone ; la toucher lance Waze, repris par CarPlay | PWA Totem, Web Push (notification avec lien Waze https://waze.com/ul?ll=lat,lon&navigate=yes) | Gratuit, PWA Totem sur l'iPhone |
| Arrivée et départ détectés | iPhone qui rejoint le Wi-Fi : salon et entrée allumés si le soleil est couché, dernière ambiance, résumé de ce qui s'est passé. iPhone qui quitte la zone : tout s'éteint, musique coupée | Automatisations Raccourcis de l'iPhone qui écrivent dans Supabase ; déclencheurs à choisir (Wi-Fi, localisation, CarPlay) | Déjà branché |
| Alertes sur l'iPhone | Bus dans 5 min, minuteur terminé, poubelle à sortir si « fait » n'a pas été touché | PWA Totem, Web Push (décision 008) | Gratuit, PWA Totem sur l'iPhone |
| Lumière du matin | Les jours au bureau (ni RTT, ni CP, ni JTT, ni à Limoges, ni jour férié), la chambre s'allume à 8 h 40 et s'éteint à 9 h 10 | Hue, horaires réglables dans Totem | Déjà branché |
| Écran éteint en ton absence | Écran noir à luminosité minimale quand personne n'est là, rallumé à l'arrivée ou au toucher | Départ et arrivée détectés, luminosité de l'écran | Aucun |
| Lampes oubliées | Après ton départ, notification si des lampes restent allumées, avec un bouton « Éteindre » | Hue, PWA Totem (action « Éteindre »), Supabase | Déjà branché |
| Statut du jour | Un bouton pour marquer un jour ou une période, le jour même ou à l'avance, en RTT, CP, JTT ou Limoges : Totem crée l'événement sur toute la journée dans l'agenda iCloud, et les automatisations du matin en tiennent compte | EventKit (agenda iCloud de l'iPad) | Autorisation Calendrier |
| Idées repas | Claude propose des repas selon tes goûts et ton régime ; tu acceptes ou refuses sur Totem, les refus affinent les propositions suivantes, les acceptés rejoignent la liste de courses | Claude, Supabase (propositions et préférences) | Déjà branché |
| Pas et calories | Pas et calories consommées (saisies dans Yazio), du jour et de la semaine ; masqué en mode invité | HealthKit : données Santé synchronisées depuis l'iPhone, Yazio y écrit ses nutriments | Autorisation Santé ; capacité HealthKit à confirmer avec le compte gratuit |
| Compteur RTT et CP | « RTT : 14 sur 20 restants », décomptés à partir des statuts posés ; solde de CP saisi une fois, puis décompté | Événements RTT et CP de l'agenda iCloud | Déjà branché |
| Ponts à poser | Les ponts rentables selon les jours fériés et les RTT restants, en priorité ceux où ta copine est aussi libre | API jours fériés (calendrier.api.gouv.fr), agenda iCloud, agenda partagé de ta copine | Sans clé, gratuit |
| Agenda partagé de ta copine | Ses événements dans une couleur à part sur l'accueil, et les jours libres en commun | Calendrier iCloud qu'elle partage avec ton compte, lu par EventKit | Partage à activer de son côté |
| Mot depuis son téléphone | Ta copine envoie un mot qui s'affiche sur Totem | Raccourci sur son iPhone qui écrit dans la table messages | Déjà branché |
| Liste de courses partagée | Elle ajoute un article depuis son téléphone, il arrive dans la liste de Totem | Raccourci sur son iPhone qui écrit dans shopping\_items | Déjà branché |
| Dates importantes | Anniversaire de rencontre et autres dates, rappel une semaine avant avec une idée demandée à Claude | Agenda iCloud, Claude | Déjà branché |
| État de tes sites | Un voyant par site client, certificats SSL et domaines proches de l'expiration ; site tombé : lampe du bureau rouge et alerte sur l'iPhone | Requêtes HTTPS directes depuis l'app, PWA Totem | Aucun |
| Abonnements | Prochaine échéance de chaque abonnement et total mensuel | Saisie manuelle, Supabase | Déjà branché |
| Sorties du week-end | Concerts, expos et événements à Toulouse le week-end qui vient | Agenda culturel en open data de Toulouse Métropole | Sans clé, à vérifier |
| Matchs Toulouse et UBB | Prochains matchs du Stade Toulousain et de l'UBB ; pendant un match, un encart de score en direct sur l'accueil, façon Apple Sports | API-Sports Rugby (Top 14 couvert), direct en offre gratuite à vérifier | Clé gratuite, 100 requêtes par jour |
| Batterie de l'iPad protégée | Totem coupe la charge à 80 % et la relance à 30 %, pour éviter qu'une batterie toujours branchée gonfle | Niveau de batterie de l'iPad, prise Hue | Achat d'une prise Hue |
| Accueil qui change selon le moment | Matin : trajet, météo, agenda en grand ; soir : musique et lumières ; nuit : l'heure seule. Mise en forme à définir | Heure, statut du jour, présence | Aucun |
| Luminosité de l'écran selon l'heure | Pleine le jour, très basse la nuit pour ne pas éclairer la pièce. Réglage fin à définir | Luminosité de l'écran réglable par l'app, lever et coucher du soleil | Aucun |
| Playlists en affiches | Les playlists favorites affichées par leur pochette sur la page Musique ; un toucher la lance | Bibliothèque de l'app Musique (MPMediaQuery), systemMusicPlayer | Autorisation Musique |
| Radar de pluie | Animation façon Rain Today : les 2 dernières heures de radar, puis la prévision de la prochaine heure en courbe | Tuiles RainViewer (passé seulement, zoom régional) ; prévision au quart d'heure d'Open-Meteo ; radar Météo-France à étudier pour plus de finesse | Sans clé, usage personnel |
| Carte du trafic | Petite carte centrée sur l'appartement et le périphérique, bouchons en couleur ; le radar de pluie peut s'y superposer | Plans d'Apple (MapKit) avec le trafic affiché | Aucun |
| Claude pilote la maison | « Éteins tout » ou « prépare l'appart pour ce soir » écrit à Claude, depuis n'importe où ; Totem exécute et renvoie le résultat. Seules des actions connues sont acceptées (scènes, pièces, musique, modes), jamais une commande libre | Connecteur Supabase de Claude, table commands écoutée en temps réel par Totem | Déjà branché |
| Socle HomeKit | En fond, Totem lit aussi les accessoires HomeKit : tout appareil ajouté plus tard (prise, capteur, Matter) apparaît sans code de plus. Hue reste piloté en direct pour les effets et le flux d'événements | Framework HomeKit, maison de l'app Maison | Autorisation Maison, compte gratuit |
| Rapports de la semaine et du mois | Totem note ce qu'il voit (consommation, éclairage, pas et calories, présence, musique) ; chaque dimanche et chaque début de mois, Claude en tire un bilan court affiché sur Totem | Table daily\_log dans Supabase, Claude | Déjà branché |
| Météo de destination | Pour un événement de l'agenda situé ailleurs (Limoges, déplacement, voyage), la météo sur place pour ces jours-là | Lieu de l'événement (EventKit), Open-Meteo | Déjà branché |
| Fond qui vit | Sur la page Veille, un fond généré qui suit la météo, l'heure et la saison, dans la direction artistique choisie. Rendu à définir | Open-Meteo, lever et coucher du soleil | Aucun |
| Mises à jour automatiques | Chaque push sur main est compilé par GitHub Actions et publié dans une source SideStore ; l'actualisation de SideStore installe la nouvelle version | GitHub Actions (runner macOS), source SideStore | À vérifier : mise à jour par l'actualisation automatique, minutes macOS sur dépôt privé |
| Ciel du soir | Pluies d'étoiles filantes, éclipses, phase de lune et visibilité selon les nuages | Calcul dans l'app, nébulosité d'Open-Meteo | Aucun |
| Geneva prête | Pastille sur la page Musique : le Mac est-il joignable en AirPlay, donc la Geneva va-t-elle répondre | Découverte Bonjour du récepteur AirPlay du Mac sur le réseau local | Autorisation réseau local |
| Pense-bête au départ | Au départ détecté le matin, notification de ce qu'il ne faut pas oublier : parapluie, colis à déposer, sac de sport | Départ détecté, Open-Meteo, agenda, PWA Totem | Déjà branché |
| Recettes favorites | Une note après chaque recette faite ; les meilleures sont gardées et Claude les repropose de temps en temps | Note et date de réalisation dans recipes, Claude | Déjà branché |
| Vacances scolaires zone C | Les prochaines vacances affichées, pour anticiper trafic, foule et prix | Calendrier scolaire en open data (Éducation nationale) | Sans clé, gratuit |
| Échéances administratives | Déclaration de revenus, renouvellement d'assurance, contrôle technique, déclarations URSSAF, avec un rappel un mois avant | Saisie manuelle, Supabase, PWA Totem | Déjà branché |
| Objectif d'épargne | Barre de progression vers un objectif fixé (voyage, achat), mise à jour à la main ; masquée en mode invité | Saisie manuelle, Supabase | Déjà branché |
| Minuteurs par aliment | Plusieurs minuteurs nommés en parallèle (riz, pâtes, poulet), avec des durées prêtes à l'emploi ; à la fin, son, lampe de la cuisine et notification sur l'iPhone | Notifications locales, Hue, PWA Totem | Déjà branché |
| Calories des recettes | Claude indique les kcal par portion de chaque recette, affichées à côté du total Yazio du jour | Champ kcal par portion dans recipes, HealthKit | Déjà branché |
| Totem sur la télé | Deuxième écran sur l'Apple TV : recette en grand, scores, accueil des invités ; vidéos d'ambiance (feu de bois) jouées par Totem ; musique envoyée sur la télé par le bouton AirPlay. Ouvrir l'app d'un match sur l'Apple TV reste impossible (aucune API) | AirPlay vidéo et écran externe de l'iPad, vidéos embarquées | Aucun |
| Bouton Shazam | Totem écoute et identifie le morceau qui passe, puis l'ajoute à une liste | ShazamKit, micro de l'iPad | Probablement compte payant, à vérifier |
| Ambiance cheminée | Un bouton : feu de bois sur la télé, effet « feu » sur les lampes du salon, crépitement sur la Geneva | Vidéo en AirPlay vers l'Apple TV, effets Hue, son joué par Totem | Aucun |
| Jours fériés exclus | La lumière de 8 h 40 et les autres automatisations du matin sautent les jours fériés | API jours fériés (calendrier.api.gouv.fr) | Sans clé, gratuit |
| Mails importants résumés | Les deux ou trois mails qui demandent une action, résumés sur Totem. Exécution à définir, piste : une tâche planifiée de Claude chaque matin qui lit Gmail et écrit dans messages | Connecteur Gmail de Claude, Supabase | Déjà branché côté Claude |
| Nourrir le chat | Un bouton qui déclenche une portion sur le distributeur Xiaoyo Feeder Wi-Fi (app Elspet), et l'heure du dernier repas | Elspet est une app Tuya en marque blanche (confirmé) : distributeur réappairé dans Smart Life, lié à un projet cloud Tuya, portion déclenchée par l'API cloud ; contrôle local sans cloud possible plus tard | Compte développeur Tuya gratuit, essai à renouveler |
| QR code Wi-Fi en un toucher | Un bouton simple dans ton profil (coin de l'accueil) affiche le QR code du Wi-Fi en plein écran, sans passer par le mode invité | QR généré dans l'app, mot de passe dans le trousseau | Aucun |
| Annonces Jinka | Les nouvelles annonces de tes alertes Jinka (prix, surface, quartier, lien) sur Totem | Pas d'API Jinka : tâche planifiée de Claude qui lit les mails d'alerte Jinka dans Gmail et les range dans Supabase ; aucun scraping | Alertes Jinka par mail à activer |
| Choix du style | Un bouton Réglages (engrenage) sur chaque page ouvre la liste des styles réalisés, avec un aperçu ; le changement est immédiat. liquid glass noir pour commencer (décisions du 8 décembre), les autres directions retenues ensuite | Thèmes de l'app, choix gardé sur l'iPad | Aucun |

Commande vocale : faisable en natif avec le framework Speech, à garder pour plus tard. Passer par Claude sur le téléphone, qui écrit dans Supabase, reste le plus simple.

Notifications : les notifications locales suffisent pour un bus imminent ou la fin d'un minuteur quand l'écran affiche autre chose. Les notifications à distance passent par la PWA Totem et Web Push (décision 008), sans compte payant : une app native ne peut pas les recevoir avec le compte gratuit.

## Navigation

Totem se parcourt comme CarPlay : six pages côte à côte, on glisse de l'une à l'autre, l'accueil en premier. Les écrans dédiés (veille, réveil, invité, etc.) s'ouvrent par-dessus et ramènent à la page d'où ils partent.

| Page | Contenu |
| --- | --- |
| 1. Accueil | Heure, volume général, météo, pièces à allumer ou éteindre, musique en cours, agenda du jour, bac à sortir ; en V2, prochains métros et consommation de la veille |
| 2. Plan | Le plan de l'appartement avec chaque lampe à sa place : un toucher l'allume ou l'éteint, un appui long ouvre son réglage |
| 3. Musique | Volume, bouton AirPlay, titre en cours, lecture, piste suivante et précédente, playlists en affiches, pastille « Geneva prête » |
| 4. Recettes | Les recettes envoyées par Claude ; une recette ouvre le mode cuisine |
| 5. Sport | Calendrier rugby (Stade Toulousain, UBB) et F1, classements Top 14 et F1, derniers résultats |
| 6. Météo | Détail heure par heure et sur 7 jours, pluie dans l'heure, qualité de l'air et pollens, lever et coucher du soleil ; en V2, radar de pluie, météo de destination et ciel du soir |

## Écrans dédiés

Six modes plein écran, tirés des usages ci-dessus, sont maquettés dans le style Pont, page « Usages » du [canvas de maquettes](https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T). Chacun s'ouvre depuis l'accueil et y revient en un geste. Le réveil lumineux et la concentration ont été abandonnés.

| Écran | Ce qu'il fait | Dépend de | Prêt en V1 |
| --- | --- | --- | --- |
| Veille | Horloge géante sur fond calme, lampes allumées, prochain rendez-vous ; un toucher ouvre l'accueil | Hue, ICS, Open-Meteo | Oui |
| Bonne nuit | Une routine en 5 étapes : fondu des lumières, chevet, musique, réveil, écran sombre ; résumé du lendemain | Hue, Musique, ICS, collecte des déchets | Oui |
| Mode invité | QR code Wi-Fi, 2 scènes, lecteur simplifié, infos pratiques, prochain métro ; sortie par code | Hue, Musique, Tisséo | Oui, sans Tisséo tant que la clé manque |
| Énergie | Vue jour façon Engie sur la veille : courbe par demi-heure, total en kWh, coût estimé, puissance max, comparaison avec le même jour de la semaine précédente | Conso API (Linky) | Non : consentement Enedis à donner |
| Partir | Départs de 2 arrêts, VélôToulouse, météo du retour, heure de départ conseillée pour le prochain rendez-vous | Tisséo, JCDecaux, Open-Meteo, ICS | Non : 2 clés à obtenir |
| Courses | Liste générée depuis la recette, envoi vers l'iPhone | Supabase | Oui |

Les données affichées dans ces maquettes sont des exemples. Linky n'a pas de temps réel : l'écran Énergie montre la veille au plus tôt.

## Pistes à creuser

Sept idées croisent deux sources déjà prévues ou plus. Le retour à la maison est couvert par la présence en V1, les autres sont en backlog.

| Piste | Comment ça marche | Sources |
| --- | --- | --- |
| Lampe de départ | 5 min avant l'heure de départ conseillée, la lampe de l'entrée passe orange, puis rouge au dernier bus utile | ICS, Tisséo, Hue |
| Lumière accordée à la musique | Couleur des lampes du salon tirée de la pochette en cours, transition de 2 s à chaque morceau | App Musique (pochette), Hue |
| Signal de déploiement | Flash vert sur la lampe du bureau quand un déploiement Vercel réussit, rouge s'il échoue | API Vercel, Hue |
| Retour à la maison | Un raccourci iPhone « J'arrive » allume l'entrée et relance la dernière ambiance | Raccourcis iOS, Supabase, Hue |
| Absence prolongée (backlog) | Après 24 h sans retour, simulation de présence le soir à heures variables, arrêtée à l'arrivée | Départ et arrivée détectés, Hue |
| Écran réveillé par la caméra (backlog) | La caméra frontale détecte quelqu'un devant l'iPad et rallume l'écran ; traitement sur l'iPad, puissance de l'iPad 6 à tester | Caméra frontale, framework Vision |
| Mini-Totem de chevet (backlog) | Un vieil iPhone sur la table de nuit fait tourner une version réduite (réveil, bonne nuit, lumières de la chambre), même code ; attention à la limite de 3 apps du compte gratuit | Code Totem, Hue, Supabase |

La lumière accordée à la musique est la plus visible des six. Elle repose sur la pochette fournie par l'app Musique, à vérifier sur l'iPad : elle manque parfois pour les titres écoutés en streaming.

Trois pistes ont déjà leur maquette dans le canvas (Résumé du matin, Lumière et musique, Mode visio), avec l'éditeur « Placer les lampes » qui sert à poser chaque lampe du pont Hue sur le plan, en mètres.

## Mode borne et vigilance

L'iPad tournera en permanence sur Totem, verrouillé par l'Accès guidé et branché sur secteur.

- Écran allumé : Totem empêche la mise en veille tant qu'il est affiché (isIdleTimerDisabled). Garder en plus le verrouillage automatique sur « Jamais » et l'option « Calquer le verrouillage automatique » de l'Accès guidé, en filet de sécurité.
- Signature : Totem affichera dans ses réglages la date d'expiration de sa signature, et un bandeau d'alerte à J-2 si l'actualisation automatique a raté.
- Renouvellement : avec SideStore, une automatisation Raccourcis à 4 h, les lundi, mercredi, vendredi et dimanche (Raccourcis ne propose pas « tous les 2 jours », ces quatre jours laissent au plus 2 jours d'écart) : VPN allumé, actualisation, notification. À tester en Accès guidé pendant une semaine avant de s'y fier ; à défaut, sortir de l'Accès guidé et actualiser à la main. Avec le compte payant, une réinstallation par an depuis Xcode.
- Secrets : clé d'application Hue, clé Tisséo et session Supabase restent dans le trousseau de l'iPad. Il n'y a plus de serveur à protéger.
- Réseau : les lumières marchent sans Internet ; météo, agenda, transports et recettes en ont besoin. L'app Hue et les interrupteurs physiques restent utilisables dans tous les cas.

## Modèle de données

Sept tables Supabase gardent ce qui arrive de l'extérieur (Claude, l'iPhone) ; deux autres restent sur l'iPad. Les commandes audio ne passent plus par une base.

| Table | Ce qu'elle garde | Où | Qui écrit |
| --- | --- | --- | --- |
| recipes | Les recettes envoyées pendant une conversation : titre, portions, ingrédients, étapes avec durée | Supabase | Claude, via le connecteur Supabase |
| shopping\_items | La liste de courses : libellé, quantité, recette d'origine, coché | Supabase | Totem, l'iPhone, Claude |
| messages | Le tableau de notes et rappels : texte, auteur, dates d'affichage et d'expiration | Supabase | l'iPhone, Claude |
| lamps | Chaque lampe du pont Hue et sa place sur le plan, en mètres | iPad (SwiftData) | Totem, écran « Placer les lampes » |
| mode\_settings | Les réglages de chaque mode (réveil, bonne nuit, invité, concentration) | iPad (SwiftData) | Totem |
| meal\_ideas | Les idées repas proposées par Claude et ta réponse (acceptée, refusée, raison) | Supabase | Claude, Totem |
| food\_preferences | Goûts, aliments refusés, régime suivi | Supabase | Totem, Claude |
| commands | Les commandes envoyées par Claude : action, paramètres, statut (en attente, faite, refusée), résultat | Supabase | Claude (crée), Totem (exécute et met à jour) |
| daily\_log | Le journal quotidien de la maison, et les rapports de la semaine et du mois | Supabase | Totem (journal), Claude (rapports) |

Règles RLS : les tables Supabase ne sont lisibles et modifiables que par le compte d'Erki. hue\_auth disparaît, la clé Hue reste dans le trousseau. La migration déjà écrite (0001\_init.sql) est à alléger avant d'être appliquée sur le bon compte.

## Feuille de route

La V1 couvre l'usage quotidien sans clé à demander : il faut seulement la prise Hue et l'accord Enedis pour Linky. Le chat arrive juste après, en V1 bis. Tout le reste va en V2 ou en backlog ; il n'y a plus de V3.

**V1 · le deck du quotidien**

- Socle : app SwiftUI, pages Accueil, Plan, Musique, Recettes et Météo, bouton Réglages accessible depuis chaque page avec le choix du style, SideStore avec actualisation automatique, mises à jour automatiques
- Lumières : pièces, scènes, effets, temps réel, plan des lampes
- Musique : volume, AirPlay, lecture, playlists en affiches, pastille « Geneva prête », mode cinéma
- Accueil : heure, météo, pluie dans l'heure, qualité de l'air, lever et coucher du soleil, agenda et agenda partagé, anniversaires, bac à sortir
- Journée : statut du jour, jours fériés exclus, lumière de la chambre de 8 h 40 à 9 h 10
- Présence : arrivée et départ détectés, écran éteint en ton absence, lampes oubliées, pense-bête au départ
- Énergie : consommation Linky de la veille, vue jour façon Engie
- Cuisine : recettes de Claude, mode cuisine, minuteurs par aliment
- Claude pilote la maison
- Écrans : Veille, Bonne nuit, Invité avec QR code du Wi-Fi
- iPad : batterie protégée par la prise Hue, luminosité selon l'heure
- iPhone : notifications (minuteurs, trajet Waze)
- QR code du Wi-Fi en un toucher depuis ton profil

**V1 bis · le chat**

- Bouton pour nourrir le chat, dernier et prochain repas, via Tuya

**V2 · étendre**

- Accueil qui change selon le moment
- Page Sport : F1 et matchs du Stade Toulousain et de l'UBB en direct
- Déplacements : métro Tisséo, vélos, carte du trafic, radar de pluie, météo de destination
- Santé : pas et calories, calories des recettes, idées repas, recettes favorites
- Partage : courses partagées, mot depuis son téléphone, dates importantes
- Travail : compteur RTT et CP, ponts à poser, état de tes sites
- Totem sur la télé et ambiance cheminée
- Socle HomeKit
- Abonnements, échéances administratives, objectif d'épargne, vacances scolaires
- Rapports de la semaine et du mois, mails importants résumés, ciel du soir, sorties du week-end

**Backlog**

- Mercedes, absence prolongée, écran réveillé par la caméra, mini-Totem de chevet, Shazam, fond qui vit, cadre photo
- Lumière et musique, lampe de départ, signal de déploiement, température intérieure
- Annonces Jinka, via les mails d'alerte lus par Claude
- Encart Batteries : iPad direct, iPhone par raccourci, Mac et AirPods (connectés au Mac) par un script sur le Mac ; Apple Watch impossible

**Abandonnés :** réveil lumineux, concentration, résumé du matin, mode visio, suivi de colis.

&#91;embedded content: feuille de route · V1, V1 bis, V2, backlog\]

Aucune date n'est fixée : chaque version démarre quand son prérequis est réglé.

## Prochaines étapes

- [ ] Recharger l'iPad et installer iPadOS 17.7.10
- [ ] Régler le verrouillage automatique sur « Jamais » et activer l'option de l'Accès guidé
- [ ] Activer le récepteur AirPlay du Mac et vérifier que la Geneva joue ce que l'iPad envoie
- [ ] Choisir la signature : SideStore (gratuit, actualisation automatique tous les 2 jours, à tester en Accès guidé) ou compte développeur Apple (environ 99 €/an)
- [ ] Créer le dépôt GitHub et y pousser le projet Next.js, qui sert de spécification
- [ ] Créer le projet Xcode SwiftUI (cible iPadOS 17) et lancer Claude Code sur le Mac pour compiler et tester sur simulateur
- [ ] Appairer Totem au pont Hue en local et tester une scène
- [ ] Brancher le volume, le bouton AirPlay et la piste suivante
- [ ] Créer le projet Supabase sur le bon compte, puis tester l'envoi d'une recette depuis Claude
- [ ] Demander une clé Tisséo à opendata@tisseo.fr
- [ ] Définir la direction artistique

  Proposition : le style Pont, détaillé sur la page « Système Pont » du [canvas de maquettes](https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T).

## Sources

- [iPad 6 : dernière version iPadOS 17.7.10 (Apple Community)](https://discussions.apple.com/thread/256229425)
- [Numéros de modèle de l'iPad 6e génération (EveryMac)](https://everymac.com/systems/apple/ipad/ipad-faq/differences-between-ipad-9-7-inch-6th-gen-early-2018-models.html)
- [Versions d'Xcode et cibles prises en charge (Apple)](https://developer.apple.com/support/Xcode/)
- [Notes de version Xcode 27.1 : installation sur iOS 17 et plus (Apple)](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_1-release-notes.md)
- [Xcode 26 et cibles iOS (forum Apple)](https://developer.apple.com/forums/thread/805506)
- [Comptes gratuits : 3 apps, profils de 7 jours (Apple)](https://developer.apple.com/support/compare-memberships/cn/)
- [Capacités iOS par type de compte (Apple)](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)
- [Température HomePod absente de HomeKit (forum Apple)](https://developer.apple.com/forums/thread/724118)
- [Automatisations Maison et requêtes HTTP (Home Assistant)](https://community.home-assistant.io/t/how-to-integrate-homepod-mini-sensors-into-home-assistant-when-direct-integration-isnt-possible/665074?page=7)
- [Endpoints de l'API distante Hue (iPaaS.com)](https://support.ipaas.com/en/articles/12496576-philips-hue-api-endpoints)
- [Configuration de l'app Remote Hue API (n8n)](https://docs.n8n.io/integrations/builtin/credentials/philipshue)
- [Jetons et absence d'événements en distant (test publié)](https://github.com/Tranman324/lighthouse)
- [Cadence de commandes et transitions (FAQ Hue)](https://developers.meethue.com/?p=497)
- [Effets et effets temporisés des lampes Hue (HueMCP)](https://pypi.org/project/huemcp/)
- [Capteurs Hue en API v2 (openHAB)](https://www.openhab.org/addons/bindings/hue/doc/readme_v2)
- [Certificats auto-signés dans Safari (forum Apple)](https://developer.apple.com/forums/thread/787663)
- [Appels locaux depuis une page HTTPS (forum Apple)](https://developer.apple.com/forums/thread/727831)
- [Compatibilité des PWA sur iOS (firt.dev)](https://firt.dev/notes/pwa-ios/)
- [Reconnaissance vocale dans les apps web installées (WebKit)](https://bugs.webkit.org/show_bug.cgi?id=225298)
- [Accès guidé et verrouillage automatique (forum Apple)](https://developer.apple.com/forums/thread/109273)
- [Limites Supabase Realtime](https://supabase.com/docs/guides/realtime/limits)
- [Conditions d'utilisation Open-Meteo](https://open-meteo.com/en%2Fterms)
- [API Air Quality et pollens (Open-Meteo)](https://open-meteo.com/en/docs/air-quality-api)
- [API Tisséo v2 (data.gouv.fr)](https://data.gouv.fr/fr/datasets/api-temps-reel-tisseo-real-time-tisseo-api)
- [Documentation développeur Tisséo v2](https://data.toulouse-metropole.fr/api/explore/v2.1/catalog/datasets/api-temps-reel-tisseo/files/72b8051dbf567762260cfa66baf8c333)
- [Collecte sélective, jours de collecte (Toulouse Métropole)](https://www.data.gouv.fr/datasets/collecte-selective-jours-de-collecte)
- [Ordures ménagères, jours de collecte (Toulouse Métropole)](https://www.data.gouv.fr/datasets/ordures-menageres-jours-de-collecte)
- [VélôToulouse, API JCDecaux (data.gouv.fr)](https://www.data.gouv.fr/datasets/velos-en-libre-service-velotoulouse-api-jc-decaux)
- [Conso API pour compteur Linky (ha-linky)](https://github.com/bokub/ha-linky)
- [API Suivi de La Poste (client Okapi)](https://packagist.org/packages/debuss-a/lapostesuivi)
- [WeatherKit (Apple)](https://developer.apple.com/weatherkit)
- [SideStore](https://sidestore.io)
- [MPVolumeView (Apple)](https://developer.apple.com/documentation/mediaplayer/mpvolumeview)
- [AVRoutePickerView (Apple)](https://developer.apple.com/documentation/avkit/avroutepickerview)
- [systemMusicPlayer (Apple)](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller/systemmusicplayer)
- [API Hue v2 (Philips Hue)](https://developers.meethue.com/develop/hue-api-v2/)
- [Raccourcis d'actualisation automatique SideStore (gist)](https://gist.github.com/SoniaMalki/2b34cfeba427a75e53659cb25fd0289d)
- [Automatiser les actualisations SideStore (r/sideloaded)](https://reddit.birdcat.cafe/r/sideloaded/comments/1bxyx9j/guide_how_to_automate_sidestore_refreshes)
