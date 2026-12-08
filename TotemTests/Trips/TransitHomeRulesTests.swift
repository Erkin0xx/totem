import Foundation
import Testing
@testable import Totem

struct TransitHomeRulesTests {
    @Test func aDestinationIsTriedWholeThenCutAtAHyphen() {
        #expect(TransitHomeRules.nameCandidates("Balma-Gramont") == ["Balma-Gramont", "Balma…"])
        #expect(TransitHomeRules.nameCandidates("Basso Cambo") == ["Basso Cambo", "Basso…"])
        #expect(TransitHomeRules.nameCandidates("Arènes") == ["Arènes"])
    }

    @Test func longNamesAreAbbreviatedBeforeBeingCut() {
        #expect(TransitHomeRules.nameCandidates("Université Paul Sabatier")
                == ["Université Paul Sabatier", "Univ. Paul Sabatier", "Univ. Paul…"])
        #expect(TransitHomeRules.abbreviate("Saint-Agne SNCF") == "St-Agne SNCF")
        #expect(TransitHomeRules.abbreviate("Place de l'Europe") == "Pl. de l'Europe")
    }

    @Test func aNameIsNeverCutRightAfterAnAbbreviation() {
        #expect(TransitHomeRules.nameCandidates("Saint Cyprien République")
                == ["Saint Cyprien République", "St Cyprien République", "St Cyprien…"])
        #expect(TransitHomeRules.nameCandidates("Boulevard Lascrosses") == ["Boulevard Lascrosses", "Bd Lascrosses"])
        #expect(TransitHomeRules.nameCandidates("Centre Ville") == ["Centre Ville", "Ctre Ville"])
    }

    @Test func aColonGluedToTheLineIsRecognised() {
        #expect(TransitHomeRules.disruptionCandidates("Ligne A: ascenseur hors service à Arènes")
                == ["Ligne A: ascenseur hors service à Arènes", "Ligne A: ascenseur hors service…",
                    "Ligne A: ascenseur hors…", "Ligne A: ascenseur…"])
    }

    @Test func aDisruptionKeepsItsLineAndIsNeverCutAfterAnEmptyWord() {
        let candidates = TransitHomeRules.disruptionCandidates(
            "Tram T1 : bus de remplacement entre Arènes et Palais de Justice")
        #expect(candidates == [
            "Tram T1 : bus de remplacement entre Arènes et Palais de Justice",
            "Tram T1 : bus de remplacement entre Arènes et Palais…",
            "Tram T1 : bus de remplacement entre Arènes…",
            "Tram T1 : bus de remplacement…",
            "Tram T1 : bus…",
        ])
        for candidate in candidates.dropFirst() {
            #expect(candidate.hasPrefix("Tram T1 : "))
            let last = candidate.dropLast().split(separator: " ").last.map(String.init) ?? ""
            #expect(!TransitHomeRules.stopWords.contains(last.lowercased()))
        }
        #expect(TransitHomeRules.disruptionCandidates("Grève") == ["Grève"])
    }

    @Test func theCountdownIsInMinutesUnderAnHour() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(TransitHomeRules.countdown(now.addingTimeInterval(30), now: now) == .imminent)
        #expect(TransitHomeRules.countdown(now.addingTimeInterval(190), now: now) == .minutes(3))
        let later = now.addingTimeInterval(3_700)
        #expect(TransitHomeRules.countdown(later, now: now) == .at(later))
    }
}
