import Foundation
@testable import Totem

/// Réponses réelles enregistrées le 8 décembre 2026 (RainViewer, Open-Meteo prévisions et géocodage).
enum WeatherExtrasFixtures {
    /// Génération de `weather-maps.json` : 2026-12-08 13:50:31 à Paris.
    static let now = Date(timeIntervalSince1970: 1_796_734_231)
    static let latestFrame = Date(timeIntervalSince1970: 1_796_734_200)

    /// `weather-maps.json` : 13 images passées toutes les 10 minutes, `nowcast` vide (offre gratuite 2026).
    static let catalog = #"""
{"version":"2.0","generated":1796734231,"host":"https://tilecache.rainviewer.com","radar":{"past":[{"time":1796727000,"path":"/v2/radar/a5306589ae56"},{"time":1796727600,"path":"/v2/radar/f97b9760f2d5"},{"time":1796728200,"path":"/v2/radar/d444069e2f09"},{"time":1796728800,"path":"/v2/radar/3e04a395cfc8"},{"time":1796729400,"path":"/v2/radar/695ad7bad63e"},{"time":1796730000,"path":"/v2/radar/769d927afd9e"},{"time":1796730600,"path":"/v2/radar/d10e54a9f401"},{"time":1796731200,"path":"/v2/radar/5b5cb4df29c4"},{"time":1796731800,"path":"/v2/radar/2c301172e419"},{"time":1796732400,"path":"/v2/radar/4245514aaa18"},{"time":1796733000,"path":"/v2/radar/f9699d6d9a85"},{"time":1796733600,"path":"/v2/radar/ee59afeeb5ad"},{"time":1796734200,"path":"/v2/radar/aa357df6ac7b"}],"nowcast":[]},"satellite":{"infrared":[]}}
"""#

    /// Limoges puis Bordeaux, `forecast_days=2`.
    static let multiForecast = #"""
[{"latitude":45.834496,"longitude":1.2517552,"generationtime_ms":0.5824565887451172,"utc_offset_seconds":3600,"timezone":"Europe/Paris","timezone_abbreviation":"GMT+1","elevation":271.0,"daily_units":{"time":"unixtime","weather_code":"wmo code","temperature_2m_max":"°C","temperature_2m_min":"°C","precipitation_sum":"mm","precipitation_probability_max":"%","wind_speed_10m_max":"km/h","wind_gusts_10m_max":"km/h"},"daily":{"time":[1796684400,1796770800],"weather_code":[77,51],"temperature_2m_max":[1.9,6.5],"temperature_2m_min":[-2.4,1.1],"precipitation_sum":[0.00,0.10],"precipitation_probability_max":[0,13],"wind_speed_10m_max":[6.2,6.8],"wind_gusts_10m_max":[14.4,14.4]}},{"latitude":44.842926,"longitude":-0.57560784,"generationtime_ms":0.3070831298828125,"utc_offset_seconds":3600,"timezone":"Europe/Paris","timezone_abbreviation":"GMT+1","elevation":16.0,"location_id":1,"daily_units":{"time":"unixtime","weather_code":"wmo code","temperature_2m_max":"°C","temperature_2m_min":"°C","precipitation_sum":"mm","precipitation_probability_max":"%","wind_speed_10m_max":"km/h","wind_gusts_10m_max":"km/h"},"daily":{"time":[1796684400,1796770800],"weather_code":[51,61],"temperature_2m_max":[1.9,7.9],"temperature_2m_min":[0.6,1.9],"precipitation_sum":[0.00,0.08],"precipitation_probability_max":[0,13],"wind_speed_10m_max":[5.4,9.3],"wind_gusts_10m_max":[11.5,18.7]}}]
"""#

    /// Limoges seul, `forecast_days=3` : Open-Meteo répond un objet et non un tableau.
    static let singleForecast = #"""
{"latitude":45.834496,"longitude":1.2517552,"generationtime_ms":244.02320384979248,"utc_offset_seconds":3600,"timezone":"Europe/Paris","timezone_abbreviation":"GMT+1","elevation":271.0,"daily_units":{"time":"unixtime","weather_code":"wmo code","temperature_2m_max":"°C","temperature_2m_min":"°C","precipitation_sum":"mm","precipitation_probability_max":"%","wind_speed_10m_max":"km/h","wind_gusts_10m_max":"km/h"},"daily":{"time":[1796684400,1796770800,1796857200],"weather_code":[77,51,61],"temperature_2m_max":[1.2,6.5,10.6],"temperature_2m_min":[-2.4,1.0,6.0],"precipitation_sum":[0.00,0.00,2.35],"precipitation_probability_max":[0,13,81],"wind_speed_10m_max":[6.4,7.5,18.4],"wind_gusts_10m_max":[14.8,16.6,40.0]}}
"""#

    /// Recherche « Carcassonne » (codes postaux raccourcis).
    static let geocoding = #"""
{"results":[{"id":3028641,"name":"Carcassonne","latitude":43.21649,"longitude":2.34863,"elevation":113.0,"feature_code":"PPLA2","country_code":"FR","admin1_id":11071623,"admin2_id":3036264,"admin3_id":3028640,"admin4_id":6447020,"timezone":"Europe/Paris","population":49600,"postcodes":["11000","11001 CEDEX","11002 CEDEX"],"country_id":3017382,"country":"France","admin1":"Occitanie","admin2":"Aude","admin3":"Carcassonne","admin4":"Carcassonne"},{"id":4286973,"name":"Carcassonne","latitude":37.1751,"longitude":-82.99155,"elevation":566.0,"feature_code":"PPL","country_code":"US","admin1_id":6254925,"admin2_id":4297909,"timezone":"America/New_York","country_id":6252001,"country":"États-Unis","admin1":"Kentucky","admin2":"Comté de Letcher"},{"id":6299416,"name":"Aéroport de Carcassonne","latitude":43.21598,"longitude":2.30632,"elevation":131.0,"feature_code":"AIRP","country_code":"FR","admin1_id":11071623,"admin2_id":3036264,"admin3_id":3028640,"admin4_id":6447020,"timezone":"Europe/Paris","country_id":3017382,"country":"France","admin1":"Occitanie","admin2":"Aude","admin3":"Carcassonne","admin4":"Carcassonne"}],"generationtime_ms":0.22220612}
"""#

    /// Recherche sans résultat : pas de clé `results`.
    static let geocodingEmpty = #"""
{"generationtime_ms":0.13828278}
"""#

    static let limoges = WeatherPlace(id: "limoges", name: "Limoges", coordinates: Coordinates(latitude: 45.8336, longitude: 1.2611))
    static let bordeaux = WeatherPlace(id: "bordeaux", name: "Bordeaux", coordinates: Coordinates(latitude: 44.8378, longitude: -0.5792))
}
