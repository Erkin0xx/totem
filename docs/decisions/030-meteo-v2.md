# 030. Météo v2

Date : 9 décembre 2026. Lot `lot2/meteo-v2`. Révise, pour la page Météo, le lot D4 (Pictos) et deux arbitrages du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`) : « plus de ressenti, vent, humidité ni description » et « qualité de l'air et pollens en picto avec niveau coloré ».

## Contexte

Retour d'Erki sur la page Météo : « je m'en fous de la qualité de l'air et du pollen ». Il veut du concret, utile au quotidien, avec une finition « comme si Apple l'avait fait ». L'ancienne page empilait quatre cartes de tailles différentes (maintenant, pluie, air et pollen, soleil), douze heures et sept jours en colonnes, puis laissait un vide sous la mention d'Open-Meteo. Référence retenue : l'app Météo d'Apple sur iPad en paysage, avec en-tête, bande des heures, liste de dix jours à barres de plage et modules (vent, UV, lever et coucher), dans le style noir et verre de Totem.

## Décisions

### 1. Air et pollen quittent l'app

Ils ne servaient plus qu'à la page Météo (l'accueil les avait perdus avec la décision 029). Tout est retiré :

- l'appel à `air-quality-api.open-meteo.com` : une requête de moins toutes les 15 minutes ;
- `WeatherService.airQuality`, les modèles `AirQuality`, `PollenLevel`, `PollenKind`, les règles `AirQualityLevel`, `PollenRisk`, `HomeAirBadges`, les teintes `airTint` et `tint(_: PollenRisk)`, les libellés VoiceOver ;
- les tests et les données de test correspondants.

Aucun réglage ne portait sur l'air ou le pollen : il n'y a rien à migrer. Le cache météo déjà enregistré garde sa clé `airQuality`, qui est ignorée à la lecture. Un test décode un cache d'avant ce lot.

### 2. Ressenti, vent et UV reviennent, sans phrases

Le 8 décembre, Erki avait écarté le ressenti, le vent, l'humidité et la description. Sa demande d'aujourd'hui, « du concret, utile au quotidien », l'emporte : le ressenti dit comment s'habiller, le vent d'autan compte à Toulouse, et l'UV compte d'avril à septembre. L'esprit du 8 décembre reste : un picto et un chiffre, jamais de phrase. L'humidité reste absente, personne ne l'a demandée. Le ciel est dit en un mot sous la température (« Nuageux »), comme dans l'app Météo.

### 3. Gabarit fixe, sans défilement vertical

La zone de contenu de l'iPad 6 fait 984 x 644 pt. La bande du bas, de la hauteur de la zone de la poignée du dock (40 pt), ne porte que la mention « Données météo : Open-Meteo.com (licence CC BY 4.0) », un lien vers open-meteo.com comme celui de RainViewer sur l'onglet Radar, alignée à droite, loin de la poignée. Le reste se répartit ainsi :

- **colonne de gauche** (596 pt) :
  - en haut (172 pt), le temps qu'il fait, posé sur le fond comme l'en-tête de l'app Météo : ciel, température en 64 pt, le ciel en mots, puis maximum, minimum et ressenti. À sa droite, la carte Pluie (300 pt) ;
  - la bande des heures (150 pt) ;
  - trois tuiles de même taille : Vent, Indice UV, Lever ou Coucher ;
- **colonne de droite** (372 pt) : les 10 jours, sur toute la hauteur, environ 50 pt par ligne.

Les cartes gardent leur vrai verre au repos : la page ne défile plus, elle ne passe donc plus par `FlatGlassScrollView`.

### 4. Pluie

La carte est toujours là, pour que la page garde sa forme. Règle `RainGlance`, testée :

1. de la pluie dans l'heure (`RainOutlook`) : l'heure de début en grand, ou « Maintenant », puis les cinq quarts d'heure en barres. C'est l'heure que reprend le parapluie de l'accueil ;
2. sinon, la première heure dont la probabilité atteint le seuil du réglage « Parapluie dès » (50 % par défaut, le même que l'annonce de départ) : « Vers 18 h », puis « Probabilité 60 % ». Sous le seuil, c'est le « peut-être » de la bande des heures (affiché dès 30 %), pas une annonce. Des quarts d'heure frais et secs couvrent l'heure en cours, qui est alors écartée ; absents ou de plus de 30 minutes, ils ne disent rien, et l'heure en cours compte : « Maintenant », avec sa probabilité (correction de revue) ;
3. sinon, « Pas de pluie d'ici 24 heures ».

### 5. Bande des heures

- 24 heures à partir de l'heure en cours, huit colonnes visibles d'environ 70 pt. La première se lit « Maint. » et montre les conditions actuelles.
- Le lever et le coucher du soleil prennent une colonne à leur place, comme dans l'app Météo (`HourStripRules.items`, testée) : picto, heure, « Lever » ou « Coucher ».
- Probabilité de pluie sous le ciel à partir de 30 %, la place restant gardée pour aligner les degrés.
- **Défilement** : aimanté à la colonne, sans indicateur. `PagerSwipeLock`, réutilisé (seul changement : son échec n'est plus journalisé avant une mise en page dimensionnée), garde le geste commencé sur la bande : elle ne change pas de page, même en butée. Pendant le mouvement et 0,15 s après, la carte passe en aplat (`PagerMotion`, `flattensGlass`), comme la bande des jours de l'accueil.
- **Retour sur maintenant** une minute après le dernier mouvement (`HourStripRules.returnDelay` : une seule attente sur l'horloge injectée, relancée à chaque nouvelle colonne de tête), et en quittant la page.
- **VoiceOver** : chaque colonne se lit en entier (« Maintenant, 9°, nuageux, pluie 40 % », « 18 h, 10°, nuageux, pluie 40 % », « Demain 2 h, 7°, couvert », « Coucher du soleil à 17 h 21 »). Trois actions : « Heures suivantes », « Heures précédentes » (huit colonnes, bornées, `HourStripRules.leadingIndex`, testée) et « Revenir à maintenant ».
- Données : `WeatherWindow.hourCount` passe de 12 à 24. La règle du parapluie du matin (`ArrivalDepartureRules.rainNote`) voit désormais toutes les heures jusqu'à 21 h, même tôt le matin.

### 6. Dix jours

- `WeatherWindow.dayCount` passe de 7 à 10, et `forecast_days` de 8 à 11 : un jour de marge, pour que la liste garde dix lignes après minuit, avant le prochain appel ou hors ligne. Effet de bord voulu : la bande des jours de l'accueil montre le ciel sur dix jours au lieu de sept, sans changer son code.
- Chaque ligne : le jour (« Aujourd'hui » en gras, « Demain », « Ven. 11 »), le ciel avec la probabilité dessous si elle atteint 30 %, le minimum, la barre de plage, le maximum.
- **Barres de plage** (`TemperatureRangeRules`, testée) : chaque jour sur l'échelle commune aux dix jours, température actuelle comprise. Un repère montre la température actuelle sur la barre d'aujourd'hui. Une barre fait au moins 4 % de la largeur, pour qu'un jour sans amplitude reste visible.
- **Écart assumé avec l'app Météo** : barres neutres, du gris au blanc, sans le dégradé bleu, vert, jaune et orange. Il reprendrait le vert et l'orange des états, et la page n'a droit qu'à deux couleurs sémantiques (`ScreenColorBudget`).

### 7. Tuiles

- **Vent** (`WindRules`, `CompassPoint`, testées) : une rose fixe, avec la vitesse au centre et une flèche qui part d'où vient le vent et pointe où il va. En-tête « Vent d'ouest ». Dessous, les rafales, seulement si elles dépassent le vent moyen d'au moins 5 km/h ; sinon « Sans rafales » ; rien si elles sont inconnues. Sous 1 km/h, ni flèche ni provenance dans l'en-tête.
- **Indice UV** (`UVLevel`, `UVRules`, testées) : l'indice arrondi et son niveau sur l'échelle de l'OMS (Faible, Modéré, Élevé, Très élevé, Extrême), une jauge neutre de 0 à 11, puis la conduite à tenir :
  - « Protection de 11 h à 16 h » quand des heures d'aujourd'hui atteignent 3 une fois arrondies, comme l'indice affiché ;
  - « Protection jusqu'à 16 h » quand la fenêtre est en cours ;
  - sinon « Maximum 2 aujourd'hui », puis « Maximum 1 demain » une fois le soleil couché.
- **Lever ou Coucher** : le prochain des deux en grand (lever le matin, coucher l'après-midi, lever de demain le soir), puis l'arc du soleil de l'accueil (`SunArcView`). L'étincelle d'un beau coucher (`SunsetSparkle`) est gardée.
- Données nouvelles, toutes optionnelles pour que les caches déjà enregistrés se relisent : `wind_direction_10m`, `wind_gusts_10m` et `uv_index` actuels, `uv_index` horaire, `uv_index_max` du jour. Noms vérifiés sur l'API le 9 décembre.

### 8. Couleurs, texte, verre

- Aucune couleur sémantique sur la page : il n'y a plus de picto d'air orange ni de pollen. Seuls les symboles météo gardent leurs couleurs système, qui sont des couleurs de données.
- Cinq tailles de texte : 64 pour la température, 34 pour les valeurs, 22 pour les degrés des heures et les mots du ciel et de l'UV, 17 pour le texte, 13 pour les en-têtes de carte. Les en-têtes reprennent la forme des modules de l'app Météo, picto et nom en gris, sans capitales espacées (décision 019).
- Le thème a des tailles fixes, et la taille du texte d'iOS ne les change pas (décision 019). Les lignes qui pourraient déborder se réduisent jusqu'à 80 % au lieu d'être coupées.
- Rien n'est animé sur le verre au repos. Pas de verre dans le verre : les colonnes, la rose et les jauges sont des tracés, pas des panneaux.

### 9. Radar et destinations

L'onglet reste tel quel. La carte n'existe que l'onglet ouvert, page visible, hors Bonne nuit et hors écran noir, et son animation ne part qu'à la demande (bouton Lecture). Il ne coûte rien au repos sur l'A10, et le mettre dans la page principale aurait demandé une `MKMapView` vivante en permanence.

### 10. Debug

- `-TotemDemoRain later` : rien dans l'heure, une pluie probable dans 5 heures ;
- `-TotemDemoRain dry` : rien dans les 24 heures ;
- `-TotemWeatherHourOffset 8` : la bande des heures part de sa neuvième colonne, pour la capture de la bande défilée ;
- avec les drapeaux existants `-TotemPage weather`, `-TotemMoment night` et `-TotemWeatherTab radar`.

## Conséquences

- La démo météo passe à 24 heures et 10 jours, avec vent, rafales et UV.
- `docs/CDC.md` ne cite plus la qualité de l'air. La spécification `docs/spec/meteo-agenda.md` (section 2) est marquée comme retirée.
- Révisés : lot D4 (air, pollen et pictos de la page) et les deux arbitrages météo du 8 décembre cités en tête.

## À vérifier sur l'iPad 6

- Fluidité de la bande des heures (Instruments, Core Animation) et retour du verre à l'arrêt.
- Le geste au doigt réel sur l'iPad. Au simulateur, après la fusion du glissement du dock (`DockSwipeGesture`), un test d'interface jetable hors dépôt a vérifié que la bande défile, qu'elle ne change pas de page en butée de fin comme de début, et qu'un balayage hors de la bande change de page. Le verrou ne journalise plus son échec qu'après une mise en page dimensionnée : le premier essai, à l'entrée dans la fenêtre, échoue normalement.
- VoiceOver : actions « Heures suivantes », « Heures précédentes », « Revenir à maintenant ».
- Le retour de la bande sur maintenant en quittant la page.
- Lisibilité à 2 m des en-têtes de carte en 13 pt, qui sont des légendes, pas des valeurs.
- Données réelles : vent, rafales et UV d'Open-Meteo à Toulouse, en hiver comme en été.
