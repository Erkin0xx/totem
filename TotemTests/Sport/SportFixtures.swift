import Foundation

/// Réponses réelles réduites (quelques lignes gardées, liens retirés), sans donnée personnelle.
enum SportFixtures {
    /// `current/` réel de Jolpica (8 décembre 2026) : manches 1, 2 (sprint), 3 (passage à
    /// l'heure d'été le dimanche de course), 18 (retour à l'heure d'hiver) et 23.
    static let jolpicaCalendar = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"30","offset":"0","total":"23","RaceTable":{"season":"2026","Races":[
    {"season":"2026","round":"1","raceName":"Australian Grand Prix","Circuit":{"circuitName":"Albert Park Grand Prix Circuit","Location":{"locality":"Melbourne","country":"Australia"}},"date":"2026-03-08","time":"04:00:00Z","FirstPractice":{"date":"2026-03-06","time":"01:30:00Z"},"SecondPractice":{"date":"2026-03-06","time":"05:00:00Z"},"ThirdPractice":{"date":"2026-03-07","time":"01:30:00Z"},"Qualifying":{"date":"2026-03-07","time":"05:00:00Z"}},
    {"season":"2026","round":"2","raceName":"Chinese Grand Prix","Circuit":{"circuitName":"Shanghai International Circuit","Location":{"locality":"Shanghai","country":"China"}},"date":"2026-03-15","time":"07:00:00Z","FirstPractice":{"date":"2026-03-13","time":"03:30:00Z"},"Qualifying":{"date":"2026-03-14","time":"07:00:00Z"},"Sprint":{"date":"2026-03-14","time":"03:00:00Z"},"SprintQualifying":{"date":"2026-03-13","time":"07:30:00Z"}},
    {"season":"2026","round":"3","raceName":"Japanese Grand Prix","Circuit":{"circuitName":"Suzuka Circuit","Location":{"locality":"Suzuka","country":"Japan"}},"date":"2026-03-29","time":"05:00:00Z","FirstPractice":{"date":"2026-03-27","time":"02:30:00Z"},"SecondPractice":{"date":"2026-03-27","time":"06:00:00Z"},"ThirdPractice":{"date":"2026-03-28","time":"02:30:00Z"},"Qualifying":{"date":"2026-03-28","time":"06:00:00Z"}},
    {"season":"2026","round":"18","raceName":"United States Grand Prix","Circuit":{"circuitName":"Circuit of the Americas","Location":{"locality":"Austin","country":"USA"}},"date":"2026-10-25","time":"20:00:00Z","FirstPractice":{"date":"2026-10-23","time":"17:30:00Z"},"SecondPractice":{"date":"2026-10-23","time":"21:00:00Z"},"ThirdPractice":{"date":"2026-10-24","time":"17:30:00Z"},"Qualifying":{"date":"2026-10-24","time":"21:00:00Z"}},
    {"season":"2026","round":"23","raceName":"Abu Dhabi Grand Prix","Circuit":{"circuitName":"Yas Marina Circuit","Location":{"locality":"Abu Dhabi","country":"UAE"}},"date":"2026-12-06","time":"13:00:00Z","FirstPractice":{"date":"2026-12-04","time":"09:30:00Z"},"SecondPractice":{"date":"2026-12-04","time":"13:00:00Z"},"ThirdPractice":{"date":"2026-12-05","time":"10:30:00Z"},"Qualifying":{"date":"2026-12-05","time":"14:00:00Z"}}
    ]}}}
    """#

    /// `current/driverstandings/` réel, trois premiers.
    static let jolpicaDrivers = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"30","offset":"0","total":"25","StandingsTable":{"season":"2026","round":"23","StandingsLists":[{"season":"2026","round":"23","DriverStandings":[
    {"position":"1","positionText":"1","points":"442","wins":"10","Driver":{"permanentNumber":"12","code":"ANT","givenName":"Andrea Kimi","familyName":"Antonelli"},"Constructors":[{"name":"Mercedes"}]},
    {"position":"2","positionText":"2","points":"341","wins":"5","Driver":{"permanentNumber":"3","code":"VER","givenName":"Max","familyName":"Verstappen"},"Constructors":[{"name":"Red Bull"}]},
    {"position":"3","positionText":"3","points":"294","wins":"3","Driver":{"permanentNumber":"63","code":"RUS","givenName":"George","familyName":"Russell"},"Constructors":[{"name":"Mercedes"}]}
    ]}]}}}
    """#

    /// `current/constructorstandings/` réel, trois premiers.
    static let jolpicaConstructors = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"30","offset":"0","total":"11","StandingsTable":{"season":"2026","round":"23","StandingsLists":[{"season":"2026","round":"23","ConstructorStandings":[
    {"position":"1","positionText":"1","points":"736","wins":"13","Constructor":{"name":"Mercedes"}},
    {"position":"2","positionText":"2","points":"545","wins":"2","Constructor":{"name":"Ferrari"}},
    {"position":"3","positionText":"3","points":"485","wins":"5","Constructor":{"name":"Red Bull"}}
    ]}]}}}
    """#

    /// `2026/23/results/` réel, trois premiers ; la ligne d'abandon est ajoutée au même format.
    static let jolpicaResults = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"30","offset":"0","total":"22","RaceTable":{"season":"2026","round":"23","Races":[{"season":"2026","round":"23","raceName":"Abu Dhabi Grand Prix","Circuit":{"circuitName":"Yas Marina Circuit","Location":{"locality":"Abu Dhabi","country":"UAE"}},"date":"2026-12-06","time":"13:00:00Z","Results":[
    {"number":"3","position":"1","positionText":"1","points":"25","Driver":{"permanentNumber":"3","code":"VER","givenName":"Max","familyName":"Verstappen"},"Constructor":{"name":"Red Bull"},"grid":"4","laps":"58","status":"Finished","Time":{"millis":"5256635","time":"1:27:36.635"},"FastestLap":{"rank":"1","lap":"36","Time":{"time":"1:27.335"}}},
    {"number":"81","position":"2","positionText":"2","points":"18","Driver":{"permanentNumber":"81","code":"PIA","givenName":"Oscar","familyName":"Piastri"},"Constructor":{"name":"McLaren"},"grid":"5","laps":"58","status":"Finished","Time":{"millis":"5258307","time":"+1.672"}},
    {"number":"12","position":"3","positionText":"3","points":"15","Driver":{"permanentNumber":"12","code":"ANT","givenName":"Andrea Kimi","familyName":"Antonelli"},"Constructor":{"name":"Mercedes"},"grid":"2","laps":"58","status":"Finished","Time":{"millis":"5258950","time":"+2.315"}},
    {"number":"10","position":"20","positionText":"R","points":"0","Driver":{"permanentNumber":"10","code":"GAS","givenName":"Pierre","familyName":"Gasly"},"Constructor":{"name":"Alpine F1 Team"},"grid":"12","laps":"31","status":"Retired"}
    ]}]}}}
    """#

    /// `2026/23/qualifying/` réel, deux premiers ; la ligne d'un éliminé en Q1 est ajoutée au même format.
    static let jolpicaQualifying = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"30","offset":"0","total":"22","RaceTable":{"season":"2026","round":"23","Races":[{"season":"2026","round":"23","raceName":"Abu Dhabi Grand Prix","Circuit":{"circuitName":"Yas Marina Circuit","Location":{"locality":"Abu Dhabi","country":"UAE"}},"date":"2026-12-06","time":"13:00:00Z","QualifyingResults":[
    {"number":"6","position":"1","Driver":{"permanentNumber":"6","code":"HAD","givenName":"Isack","familyName":"Hadjar"},"Constructor":{"name":"Red Bull"},"Q1":"1:24.544","Q2":"1:24.110","Q3":"1:23.956"},
    {"number":"12","position":"2","Driver":{"permanentNumber":"12","code":"ANT","givenName":"Andrea Kimi","familyName":"Antonelli"},"Constructor":{"name":"Mercedes"},"Q1":"1:25.142","Q2":"1:24.692","Q3":"1:24.073"},
    {"number":"18","position":"22","Driver":{"permanentNumber":"18","code":"STR","givenName":"Lance","familyName":"Stroll"},"Constructor":{"name":"Aston Martin"},"Q1":"1:26.512"}
    ]}]}}}
    """#

    /// `2026/1/results/` réel (Grand Prix d'Australie), huit lignes gardées : deux arrivés, trois
    /// doublés (dont un écart « +4.593 » qui n'est pas un écart au vainqueur), un arrêté classé R
    /// avec le statut `Lapped`, un abandon et un non-partant.
    static let jolpicaResultsAustralia2026 = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"100","offset":"0","total":"22","RaceTable":{"season":"2026","round":"1","Races":[{"season":"2026","round":"1","raceName":"Australian Grand Prix","Circuit":{"circuitName":"Albert Park Grand Prix Circuit","Location":{"locality":"Melbourne","country":"Australia"}},"date":"2026-03-08","time":"04:00:00Z","Results":[
    {"number":"63","position":"1","positionText":"1","points":"25","Driver":{"permanentNumber":"63","code":"RUS","givenName":"George","familyName":"Russell"},"Constructor":{"name":"Mercedes"},"grid":"1","laps":"58","status":"Finished","Time":{"millis":"4986801","time":"1:23:06.801"},"FastestLap":{"rank":"6","lap":"21","Time":{"time":"1:22.670"}}},
    {"number":"12","position":"2","positionText":"2","points":"18","Driver":{"permanentNumber":"12","code":"ANT","givenName":"Andrea Kimi","familyName":"Antonelli"},"Constructor":{"name":"Mercedes"},"grid":"2","laps":"58","status":"Finished","Time":{"millis":"4989775","time":"+2.974"},"FastestLap":{"rank":"3","lap":"57","Time":{"time":"1:22.417"}}},
    {"number":"87","position":"7","positionText":"7","points":"6","Driver":{"permanentNumber":"87","code":"BEA","givenName":"Oliver","familyName":"Bearman"},"Constructor":{"name":"Haas F1 Team"},"grid":"12","laps":"57","status":"Lapped","Time":{"millis":"4991394","time":"+4.593"},"FastestLap":{"rank":"11","lap":"22","Time":{"time":"1:24.020"}}},
    {"number":"43","position":"14","positionText":"14","points":"0","Driver":{"permanentNumber":"43","code":"COL","givenName":"Franco","familyName":"Colapinto"},"Constructor":{"name":"Alpine F1 Team"},"grid":"16","laps":"56","status":"Lapped","Time":{"millis":"4995288","time":"+8.487"},"FastestLap":{"rank":"7","lap":"48","Time":{"time":"1:22.926"}}},
    {"number":"11","position":"16","positionText":"16","points":"0","Driver":{"permanentNumber":"11","code":"PER","givenName":"Sergio","familyName":"Pérez"},"Constructor":{"name":"Cadillac F1 Team"},"grid":"18","laps":"55","status":"Lapped","Time":{"millis":"4994651","time":"+7.850"},"FastestLap":{"rank":"19","lap":"47","Time":{"time":"1:26.070"}}},
    {"number":"18","position":"17","positionText":"R","points":"0","Driver":{"permanentNumber":"18","code":"STR","givenName":"Lance","familyName":"Stroll"},"Constructor":{"name":"Aston Martin"},"grid":"22","laps":"43","status":"Lapped","FastestLap":{"rank":"17","lap":"36","Time":{"time":"1:25.410"}}},
    {"number":"14","position":"18","positionText":"R","points":"0","Driver":{"permanentNumber":"14","code":"ALO","givenName":"Fernando","familyName":"Alonso"},"Constructor":{"name":"Aston Martin"},"grid":"17","laps":"21","status":"Retired","FastestLap":{"rank":"18","lap":"15","Time":{"time":"1:25.713"}}},
    {"number":"81","position":"21","positionText":"W","points":"0","Driver":{"permanentNumber":"81","code":"PIA","givenName":"Oscar","familyName":"Piastri"},"Constructor":{"name":"McLaren"},"grid":"5","laps":"0","status":"Did not start"}
    ]}]}}}
    """#

    /// Manche pas encore courue : Jolpica répond une table vide.
    static let jolpicaEmptyRace = #"""
    {"MRData":{"xmlns":"","series":"f1","limit":"30","offset":"0","total":"0","RaceTable":{"season":"2027","round":"1","Races":[]}}}
    """#

    /// `games?league=16&season=2024` réel (archive du SDK fabricatorsltd/api-sports), un match
    /// de chaque équipe suivie.
    static let apiSportsGames = #"""
    {"get":"games","parameters":{"league":"16","season":"2024"},"errors":[],"results":2,"response":[
    {"id":45921,"date":"2024-09-07T19:05:00+00:00","time":"19:05","timestamp":1725735900,"timezone":"UTC","week":"1","status":{"long":"Finished","short":"FT"},"country":{"id":7,"name":"France","code":"FR","flag":"https://media.api-sports.io/flags/fr.svg"},"league":{"id":16,"name":"Top 14","type":"League","logo":"https://media.api-sports.io/rugby/leagues/16.png","season":2024},"teams":{"home":{"id":96,"name":"Bordeaux Begles","logo":"https://media.api-sports.io/rugby/teams/96.png"},"away":{"id":106,"name":"Stade Francais Paris","logo":"https://media.api-sports.io/rugby/teams/106.png"}},"scores":{"home":46,"away":26},"periods":{"first":{"home":null,"away":null},"second":{"home":null,"away":null},"overtime":{"home":null,"away":null},"second_overtime":{"home":null,"away":null}}},
    {"id":45923,"date":"2024-09-08T19:05:00+00:00","time":"19:05","timestamp":1725822300,"timezone":"UTC","week":"1","status":{"long":"Finished","short":"FT"},"country":{"id":7,"name":"France","code":"FR","flag":"https://media.api-sports.io/flags/fr.svg"},"league":{"id":16,"name":"Top 14","type":"League","logo":"https://media.api-sports.io/rugby/leagues/16.png","season":2024},"teams":{"home":{"id":123,"name":"Vannes","logo":"https://media.api-sports.io/rugby/teams/123.png"},"away":{"id":107,"name":"Stade Toulousain","logo":"https://media.api-sports.io/rugby/teams/107.png"}},"scores":{"home":18,"away":43},"periods":{"first":{"home":null,"away":null},"second":{"home":null,"away":null},"overtime":{"home":null,"away":null},"second_overtime":{"home":null,"away":null}}}
    ]}
    """#

    /// `standings?league=16&season=2024` réel, deux premières lignes (nom tronqué « Lousa » compris).
    static let apiSportsStandings = #"""
    {"get":"standings","parameters":{"league":"16","season":"2024"},"errors":[],"results":1,"response":[[
    {"position":1,"stage":null,"group":{"name":null},"team":{"id":107,"name":"Lousa","logo":"https://media.api-sports.io/rugby/teams/107.png"},"league":{"id":16,"name":"Top 14","type":"League","logo":"https://media.api-sports.io/rugby/leagues/16.png","season":2024},"country":{"id":7,"name":"France","code":"FR","flag":"https://media.api-sports.io/flags/fr.svg"},"games":{"played":26,"win":{"total":18,"percentage":"69.23"},"draw":{"total":1,"percentage":"3.85"},"lose":{"total":7,"percentage":"26.92"}},"goals":{"for":891,"against":462},"points":90,"form":"WLWLW","description":"Playoffs"},
    {"position":2,"stage":null,"group":{"name":null},"team":{"id":96,"name":"Bordeaux Begles","logo":"https://media.api-sports.io/rugby/teams/96.png"},"league":{"id":16,"name":"Top 14","type":"League","logo":"https://media.api-sports.io/rugby/leagues/16.png","season":2024},"country":{"id":7,"name":"France","code":"FR","flag":"https://media.api-sports.io/flags/fr.svg"},"games":{"played":26,"win":{"total":17,"percentage":"65.38"},"draw":{"total":0,"percentage":"0.00"},"lose":{"total":9,"percentage":"34.62"}},"goals":{"for":863,"against":558},"points":81,"form":"WWLWW","description":"Playoffs"}
    ]]}
    """#

    /// `status` réel, compte anonymisé.
    static let apiSportsStatus = #"""
    {"get":"status","parameters":[],"errors":[],"results":0,"paging":{"current":1,"total":1},"response":{"account":{"firstname":"Prénom","lastname":"Nom","email":"test@example.com"},"subscription":{"plan":"Free","end":"2026-05-28T00:00:10+00:00","active":true},"requests":{"current":1,"limit_day":100}}}
    """#

    /// Réponse réelle d'API-Sports sans clé (8 décembre 2026), code 403.
    static let apiSportsMissingKey = #"""
    {"get": "","parameters": [],"errors": {"token": "Missing application key, Check our documentation on how to add your API key in headers.","error": "4xHe"},"results": 0,"paging": {"current": 1,"total": 1},"response": []}
    """#

    /// Quota du jour épuisé : message d'API-Sports dans `errors.requests`, code 200.
    static let apiSportsDailyLimit = #"""
    {"get":"games","parameters":{"id":"45923"},"errors":{"requests":"You have reached the request limit for the day, Go to https://dashboard.api-football.com to upgrade your plan."},"results":0,"paging":{"current":1,"total":1},"response":[]}
    """#

    /// Saison refusée par l'offre gratuite : message dans `errors.plan`, code 200, au format des
    /// erreurs réelles ci-dessus.
    static let apiSportsPlanRefused = #"""
    {"get":"games","parameters":{"team":"107","season":"2026"},"errors":{"plan":"Free plans do not have access to this season, try from 2022 to 2024."},"results":0,"paging":{"current":1,"total":1},"response":[]}
    """#

    /// Un match au format réel de `games`, avec le statut et le score voulus.
    static func apiSportsGame(id: Int, kickoff: Date, status: String, home: Int, away: Int,
                              homeScore: Int?, awayScore: Int?, league: Int = 16) -> String {
        let score = { (value: Int?) in value.map(String.init) ?? "null" }
        let timestamp = Int(kickoff.timeIntervalSince1970)
        let date = ISO8601DateFormatter().string(from: kickoff)
        return """
        {"get":"games","parameters":{"id":"\(id)"},"errors":[],"results":1,"paging":{"current":1,"total":1},"response":[{"id":\(id),"date":"\(date)","time":"20:05","timestamp":\(timestamp),"timezone":"UTC","week":"12","status":{"long":"\(status)","short":"\(status)"},"country":{"id":7,"name":"France","code":"FR","flag":"https://media.api-sports.io/flags/fr.svg"},"league":{"id":\(league),"name":"Top 14","type":"League","logo":"https://media.api-sports.io/rugby/leagues/16.png","season":2026},"teams":{"home":{"id":\(home),"name":"Home","logo":""},"away":{"id":\(away),"name":"Away","logo":""}},"scores":{"home":\(score(homeScore)),"away":\(score(awayScore))},"periods":{"first":{"home":null,"away":null},"second":{"home":null,"away":null},"overtime":{"home":null,"away":null},"second_overtime":{"home":null,"away":null}}}]}
        """
    }
}
