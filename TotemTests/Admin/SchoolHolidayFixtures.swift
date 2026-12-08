import Foundation

/// Réponses réelles de data.education.gouv.fr (API Explore v2.1, jeu « fr-en-calendrier-scolaire »), relevées le
/// 8 décembre 2026 avec la requête de `SchoolHolidayAPI.request` (`group_by`, périodes non finies).
enum SchoolHolidayFixtures {
    /// Zone C, réponse complète.
    static let zoneC = #"""
{"total_count": 12, "results": [{"description": "Vacances de No\u00ebl", "population": "-", "start_date": "2026-12-18T23:00:00+00:00", "end_date": "2027-01-03T23:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2026-2027"}, {"description": "Vacances d'Hiver", "population": "-", "start_date": "2027-02-05T23:00:00+00:00", "end_date": "2027-02-21T23:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2026-2027"}, {"description": "Vacances de Printemps", "population": "-", "start_date": "2027-04-02T22:00:00+00:00", "end_date": "2027-04-18T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2026-2027"}, {"description": "Pont de l'Ascension", "population": "-", "start_date": "2027-05-06T22:00:00+00:00", "end_date": "2027-05-06T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2026-2027"}, {"description": "Vacances d'\u00c9t\u00e9", "population": "Enseignants", "start_date": "2027-07-02T22:00:00+00:00", "end_date": "2027-08-31T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2026-2027"}, {"description": "Vacances d'\u00c9t\u00e9", "population": "\u00c9l\u00e8ves", "start_date": "2027-07-02T22:00:00+00:00", "end_date": "2027-09-01T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2026-2027"}, {"description": "Vacances de la Toussaint", "population": "-", "start_date": "2027-10-22T22:00:00+00:00", "end_date": "2027-11-07T23:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2027-2028"}, {"description": "Vacances de No\u00ebl", "population": "-", "start_date": "2027-12-17T23:00:00+00:00", "end_date": "2028-01-02T23:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2027-2028"}, {"description": "Vacances d'Hiver", "population": "-", "start_date": "2028-02-11T23:00:00+00:00", "end_date": "2028-02-27T23:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2027-2028"}, {"description": "Vacances de Printemps", "population": "-", "start_date": "2028-04-14T22:00:00+00:00", "end_date": "2028-05-01T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2027-2028"}, {"description": "Pont de l'Ascension", "population": "-", "start_date": "2028-05-24T22:00:00+00:00", "end_date": "2028-05-28T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2027-2028"}, {"description": "D\u00e9but des Vacances d'\u00c9t\u00e9", "population": "-", "start_date": "2028-07-03T22:00:00+00:00", "end_date": "2028-07-03T22:00:00+00:00", "zones": "Zone C", "annee_scolaire": "2027-2028"}]}
"""#

    /// Zone A, trois premières périodes (`limit=3`).
    static let zoneA = #"""
{"total_count": 3, "results": [{"description": "Vacances de Noël", "population": "-", "start_date": "2026-12-18T23:00:00+00:00", "end_date": "2027-01-03T23:00:00+00:00", "zones": "Zone A", "annee_scolaire": "2026-2027"}, {"description": "Vacances d'Hiver", "population": "-", "start_date": "2027-02-12T23:00:00+00:00", "end_date": "2027-02-28T23:00:00+00:00", "zones": "Zone A", "annee_scolaire": "2026-2027"}, {"description": "Vacances de Printemps", "population": "-", "start_date": "2027-04-09T22:00:00+00:00", "end_date": "2027-04-25T22:00:00+00:00", "zones": "Zone A", "annee_scolaire": "2026-2027"}]}
"""#

    /// Réponse sans `group_by` (une ligne par académie, champ `location`), avec des lignes abîmées :
    /// champ manquant, date illisible, type inattendu, date seule, champ inconnu.
    static let damaged = #"""
{"total_count": 7, "results": [
{"description": "Vacances de Noël", "population": "-", "start_date": "2026-12-18T23:00:00+00:00", "end_date": "2027-01-03T23:00:00+00:00", "location": "Toulouse", "zones": "Zone C", "annee_scolaire": "2026-2027"},
{"description": "Vacances de Noël", "population": "-", "start_date": "2026-12-18T23:00:00+00:00", "end_date": "2027-01-03T23:00:00+00:00", "location": "Paris", "zones": "Zone C", "annee_scolaire": "2026-2027"},
{"description": "Vacances d'Hiver", "population": "-", "end_date": "2027-02-21T23:00:00+00:00", "location": "Toulouse", "zones": "Zone C"},
{"description": "Vacances de Printemps", "population": "-", "start_date": "bientôt", "end_date": "2027-04-18T22:00:00+00:00", "location": "Toulouse", "zones": "Zone C"},
{"description": 42, "population": "-", "start_date": "2027-05-06T22:00:00+00:00", "end_date": "2027-05-09T22:00:00+00:00", "zones": "Zone C"},
{"description": "Vacances d'Été", "start_date": "2027-07-03", "end_date": "2027-09-02", "zones": "Zone C", "nouveau": true},
"pas un objet"
]}
"""#
}
