# Spec météo et agenda (résumé de reference/web-spec)

Résumé de `src/lib/weather/`, `src/lib/calendar/`, `contracts/{weather,calendar}.ts`, `format/date.ts`, routes et composants d'accueil.

**Absents de la référence, à concevoir d'après le CDC** : `minutely_15` (pluie dans l'heure), pollens, icônes météo (SF Symbols à choisir, variantes jour et nuit avec `isDay`), regroupement « aujourd'hui / demain matin » (la référence montrait les N prochains événements sur 7 jours glissants).

## 1. Météo

**Requête forecast** `https://api.open-meteo.com/v1/forecast` :
- `latitude`, `longitude` (test : Toulouse 43.6045 / 1.444)
- `current=temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m`
- `hourly=temperature_2m,precipitation_probability,weather_code`
- `daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max`
- `timezone=Europe/Paris`, `timeformat=unixtime`, `wind_speed_unit=kmh`, `forecast_days=6` (Totem : 11 pour afficher 10 jours, et ajouter `minutely_15=precipitation`, `daily=sunrise,sunset`, puis le vent, les rafales et l'UV, décision 030)

`unixtime` : avec des heures ISO locales, Open-Meteo applique un décalage figé à toute la réponse, faux après un changement d'heure.

**Qualité de l'air** `https://air-quality-api.open-meteo.com/v1/air-quality` : `current=european_aqi`, `timezone=Europe/Paris`, `timeformat=unixtime` (Totem : ajouter les `*_pollen`). Requêtes en parallèle, délai 8 s chacune.

**Modèle** : `current` {temperatureC, apparentC, weatherCode, label, isDay (`is_day == 1`), windKmh, humidity} ; `hourly` 12 éléments {time, temperatureC, precipitationProbability?, weatherCode} : heures dont `start + 3600 > now` (heure en cours incluse), heure sautée si température ou code nil, probabilité nil conservée ; `daily` 5 éléments (Totem : 7) {date, minC, maxC, weatherCode, label, precipitationProbabilityMax?} depuis aujourd'hui à Paris, jours passés ou incomplets écartés ; `airQuality` {europeanAqi?, label?} ou nil si la requête a échoué ; `fetchedAt`. Heures et jours recalculés à chaque lecture par rapport à `now`, même depuis le cache.

**Bug à ne pas reproduire** : date d'un jour calculée avec `start + utc_offset_seconds` (décalage figé). En Swift : `Calendar` réglé sur `Europe/Paris`.

**Codes WMO** (inconnu : « Indéterminé ») :

| Code | Libellé | Code | Libellé |
|---|---|---|---|
| 0 | Dégagé | 66 | Pluie verglaçante |
| 1 | Peu nuageux | 67 | Forte pluie verglaçante |
| 2 | Nuageux | 71 | Neige faible |
| 3 | Couvert | 73 | Neige |
| 45 | Brouillard | 75 | Neige forte |
| 48 | Brouillard givrant | 77 | Grains de neige |
| 51 | Bruine faible | 80 | Averses faibles |
| 53 | Bruine | 81 | Averses |
| 55 | Bruine forte | 82 | Averses violentes |
| 56 | Bruine verglaçante | 85 | Averses de neige |
| 57 | Forte bruine verglaçante | 86 | Fortes averses de neige |
| 61 | Pluie faible | 95 | Orage |
| 63 | Pluie | 96 | Orage avec grêle |
| 65 | Pluie forte | 97 | Orage fort |
| | | 99 | Orage avec forte grêle |

**Arrondis** : codes arrondis à l'entier ; températures brutes, affichées « 9° » (arrondi façon JS, -0 affiché « 0° ») ; pourcentage « 70 % » avec espace insécable ; vent en km/h ; AQI arrondi.

**Cache et erreurs (référence)** : données valables 10 min ; après un échec, pas d'appel pendant 60 s (429 en cas de quota) ; échec avec cache : dernier résultat servi (`fetchedAt` inchangé) ; échec sans cache : indisponible ; seule la qualité de l'air échoue : `airQuality` nil, le reste servi ; appels simultanés dédoublonnés. UI en erreur : pastille « Météo » avec « Réessayer ». **CDC** : prévisions toutes les 15 min, pluie dans l'heure toutes les 5 min, dernière valeur affichée hors ligne avec son heure.

## 2. Qualité de l'air

Retirée de l'app le 9 décembre 2026 (décision 030) : section gardée pour l'historique.

| AQI européen | Libellé |
|---|---|
| < 20 | Bon |
| 20 à < 40 | Moyen |
| 40 à < 60 | Dégradé |
| 60 à < 80 | Mauvais |
| 80 à < 100 | Très mauvais |
| ≥ 100 | Extrêmement mauvais |

Valeur nil, non finie ou négative : libellé nil.

## 3. Agenda

**Modèle** : `id`, `title` (« Sans titre » si vide après trim), `start`, `end`, `allDay`, `location` (nil si vide après trim).

**Fenêtre** : `[now, now + days × 24 h[`, `days` 7 par défaut (1 à 31). Retenu si `start < fin` et `end > now` (en cours inclus). Durée nulle retenue si `start >= now`. **Tri** : début puis titre (locale fr).

**Journée entière** : début à minuit à Paris ; fin exclusive (un jour sans fin se termine à minuit le lendemain) ; fin avant début ramenée au début ; journée de durée nulle reçoit +24 h. Multi-jours affiché tant qu'il n'est pas terminé.

**Fuseau** : tout affiché en Europe/Paris.

**ZonedTime** (à porter avec `Calendar` et `TimeZone`) : `wallClockAt(instant, tz)` ; `wallClockToInstant(wall, tz)` (heure inexistante ou double au changement d'heure : instant voisin stable) ; `startOfZonedDay(instant, offsetDays)` ; sortie ISO `2026-12-07T09:30:00+01:00`.

**Affichage** : « À suivre » au plus 3 événements non terminés ; pastille d'en-tête = premier événement non terminé, titre « En ce moment » s'il est en cours (hors journée), sinon jour relatif. Vide : « Rien de prévu dans les 7 prochains jours. » ou « L'agenda n'est pas encore relié. ». Erreur : « L'agenda est indisponible. » avec Réessayer. Horloge mise à jour à chaque minute et au retour au premier plan.

**Propre à l'ICS, sans objet avec EventKit** : webcal, téléchargement et cache, RRULE/EXDATE/RECURRENCE-ID, VTIMEZONE. EventKit développe les récurrences. Garder : recoupement de fenêtre, tri, fin exclusive des journées entières, affichage à Paris, formats. Filtrer `EKEvent.status == .canceled`. Id = `eventIdentifier` + date de début de l'occurrence. Rafraîchir sur `EKEventStoreChanged`.

## 4. Démo

**Météo** : current 9 °C, ressenti 7, code 2 « Nuageux », vent 12 km/h, humidité 78 %, `isDay` entre 8 h et 18 h, AQI 32 « Moyen ». Hourly : 12 h depuis l'heure pleine, température `8 + round(3 × sin((heure − 9) / 24 × 2π))`, index 0 à 7 pluie 10 % code 2, index 8 à 11 pluie 40 % code 61. Daily (min, max, code, % pluie) : J0 5/11/2/10, J1 6/12/61/70, J2 4/10/3/30, J3 2/9/0/0, J4 3/10/1/5 (Totem : compléter J5, J6, ajouter une pluie dans l'heure démo).

**Agenda** (relatif au jour à Paris, ids demo-1 à demo-5) : J0 « Télétravail » journée ; J1 « Réunion d'équipe » 9:30, 60 min, « Salle Garonne » ; J2 « Déjeuner en ville » 12:30, 90 min, « Centre-ville » ; J3 « Collecte des encombrants » journée ; J4 « Séance de sport » 18:30, 60 min, « Salle de sport ».

## 5. Tests à reproduire

**ZonedTime**
- 2026-12-07 08:30Z → `2026-12-07T09:30:00+01:00` ; 2026-07-14 08:30Z → `…10:30:00+02:00` ; en America/New_York, 2026-12-07 08:30Z → `…03:30:00-05:00`.
- Mural vers instant : 2026-03-28 9:30 → 08:30Z ; 2026-03-30 9:30 → 07:30Z ; aller-retour stable.
- now = 2026-12-06 23:30Z : `startOfZonedDay(now)` → `2026-12-07T00:00+01:00`, +1 jour → `2026-12-08T00:00+01:00`. `startOfZonedDay(2026-03-29 12:00Z, +1)` → `2026-03-30T00:00+02:00`.
- `Europe/Paris` connu, `Romance Standard Time` inconnu.

**Météo** (`NOW` = 2026-12-07 13:20Z). Fixture : 6 jours × 24 heures depuis 2026-12-06 23:00Z ; à l'index i : température `5 + (i % 24) / 4`, probabilité nil à i = 15 sinon `i % 100`, code nil à i = 16, 61 à i = 14, 3 ailleurs. Daily : codes [2, 61, 3, 0, 95, 71], max [11.2, 12, 10.4, 9, 13, 4], min [5.1, 6, 4.2, 2, 7, -1], probabilités [10, 70, 30, 0, nil, 55]. Current 9.3, 7.1, code 2, is_day 1, 12.6, 78. AQI 32.
- current = {9.3, 7.1, 2, « Nuageux », vrai, 12.6, 78} ; airQuality {32, « Moyen »} ; fetchedAt 13:20Z.
- 12 heures : [0] = {2026-12-07T14:00+01:00, 8.5, 14, 61} ; [1] probabilité nil ; 16:00 absente ; [11] = 2026-12-08T02:00+01:00.
- 5 jours : 07 à 11 décembre ; [0] = {5.1, 11.2, 2, « Nuageux », 10} ; [1] « Pluie faible » ; [4] « Orage », probabilité nil.
- now + 24 h : jours 08 à 12, hourly[0] = 2026-12-08T14:00+01:00.
- Libellés : 0 Dégagé, 2 Nuageux, 3 Couvert, 45 Brouillard, 61 Pluie faible, 75 Neige forte, 82 Averses violentes, 95 Orage, 42 Indéterminé.
- AQI : 0 et 19 Bon, 20 Moyen, 55 Dégradé, 79 Mauvais, 99 Très mauvais, 140 Extrêmement mauvais, nil → nil.
- URL : latitude 43.6045, timezone Europe/Paris, current contient apparent_temperature, daily contient precipitation_probability_max, air-quality current = european_aqi.
- Cache : 2 appels au départ ; à TTL − 1 s toujours 2 ; à TTL + 1 s, 4 appels et fetchedAt neuf.
- 429 après expiration : ancien fetchedAt et même current servis ; pas de nouvel appel avant 60 s ; puis données fraîches.
- Erreur réseau sans cache : indisponible. Seule la qualité de l'air échoue : airQuality nil, label « Nuageux ». 3 demandes simultanées : 2 appels.
- Démo : aucun appel réseau, 12 heures dont la première à 2026-12-07T14:00+01:00, 5e jour 2026-12-11.

**Agenda** (`NOW` = 2026-12-07 09:00Z) à rejouer sur des événements injectés (faux store) :
- Fenêtre 7 jours, dans l'ordre : « Collecte des encombrants » 07 00:00 (journée), « Atelier en cours » 07 08:00 (en cours, inclus), « Réunion d'équipe » 07 09:30, « Séance de sport (avancée) » 08 07:30, « Livraison » 08 18:00, « Appel avec Tokyo » 09 09:00, « Appel avec New York » 10 16:00. Ids uniques.
- Exclus : « Rendez-vous passé » (07:00 à 08:00) et « Dîner annulé » (annulé).
- Changement d'heure : now = 2027-03-22 07:00Z, 8 jours : réunions à 2027-03-22T09:30+01:00 puis 2027-03-29T09:30+02:00.
- Journées entières : « Vacances » 2026-12-24T00:00+01:00 → 2026-12-27T00:00+01:00 ; « Encombrants » fin 2026-12-08T00:00+01:00.
- Lieu vide → nil.

**Formats** : à tester (absents de la référence) : jour relatif, `formatEventWhen`, « 1er », `formatClock`, -0 de la température. Voir `contrats-regles.md` section 4.
