import Foundation
@testable import Totem

/// Réponses CLIP v2 d'exemple (forme de `GET /clip/v2/resource/<type>`), transposées de la référence.
enum HueFixtures {
    static let roomId = "708d8a89-5d05-408f-b43c-830fbff8316e"
    static let roomGroupId = "27a6cc29-57e3-4e3e-b83d-f9cc33cc9629"
    static let homeGroupId = "709834c7-29e7-4dc9-961e-0f7a3f4c3842"
    static let colorLightId = "c6b028c8-076e-4817-92b1-bcb0cbb78783"
    static let whiteLightId = "3a6b7a5e-0d5b-4a0e-9f0e-4d2c1b7a9e11"
    static let orphanLightId = "9d1f6c2e-6b1a-4c8e-8a53-0f4d2e7b6c90"
    static let sceneId = "0e3d2c1b-5a49-4837-a6b5-c4d3e2f1a0b9"
    static let zoneSceneId = "5f4e3d2c-1b0a-4987-b6a5-d4c3b2a1f0e9"
    static let colorDeviceId = "7b839dff-c2d2-4f90-9509-fea4b461b30d"

    static let lights = """
    {"errors": [], "data": [
      {
        "id": "c6b028c8-076e-4817-92b1-bcb0cbb78783",
        "id_v1": "/lights/1",
        "owner": {"rid": "7b839dff-c2d2-4f90-9509-fea4b461b30d", "rtype": "device"},
        "metadata": {"name": "Lampadaire", "archetype": "floor_shade"},
        "on": {"on": true},
        "dimming": {"brightness": 69.57, "min_dim_level": 0.2},
        "color_temperature": {"mirek": null, "mirek_valid": false, "mirek_schema": {"mirek_minimum": 153, "mirek_maximum": 500}},
        "color": {
          "xy": {"x": 0.64, "y": 0.33},
          "gamut_type": "C",
          "gamut": {"red": {"x": 0.6915, "y": 0.3083}, "green": {"x": 0.17, "y": 0.7}, "blue": {"x": 0.1532, "y": 0.0475}}
        },
        "effects": {"status": "no_effect", "status_values": ["no_effect", "candle", "fire"], "effect_values": ["no_effect", "candle", "fire", "sparkle", "prism"]},
        "timed_effects": {"status": "no_effect", "effect_values": ["no_effect", "sunrise", "sunset"]},
        "dynamics": {"status": "none", "speed": 0, "speed_valid": false},
        "mode": "normal",
        "type": "light"
      },
      {
        "id": "3a6b7a5e-0d5b-4a0e-9f0e-4d2c1b7a9e11",
        "owner": {"rid": "25f1f7e4-e409-4b64-a1d7-8186916de2d6", "rtype": "device"},
        "metadata": {"name": "Bureau", "archetype": "sultan_bulb"},
        "on": {"on": false},
        "dimming": {"brightness": 0.39},
        "color_temperature": {"mirek": 366, "mirek_valid": true, "mirek_schema": {"mirek_minimum": 153, "mirek_maximum": 454}},
        "type": "light"
      },
      {
        "id": "9d1f6c2e-6b1a-4c8e-8a53-0f4d2e7b6c90",
        "owner": {"rid": "a91cde76-1d98-400c-873d-12f241f26145", "rtype": "device"},
        "metadata": {"name": "Prise", "archetype": "plug"},
        "on": {"on": true},
        "type": "light"
      },
      {"metadata": {"name": "Sans identifiant"}, "type": "light"}
    ]}
    """

    static let devices = """
    {"errors": [], "data": [
      {
        "id": "7b839dff-c2d2-4f90-9509-fea4b461b30d",
        "metadata": {"name": "Lampadaire", "archetype": "floor_shade"},
        "services": [
          {"rid": "c6b028c8-076e-4817-92b1-bcb0cbb78783", "rtype": "light"},
          {"rid": "6ec5432f-fb66-4b07-88de-bb0087a0e33d", "rtype": "zigbee_connectivity"}
        ],
        "type": "device"
      },
      {
        "id": "25f1f7e4-e409-4b64-a1d7-8186916de2d6",
        "metadata": {"name": "Bureau", "archetype": "sultan_bulb"},
        "services": [
          {"rid": "3a6b7a5e-0d5b-4a0e-9f0e-4d2c1b7a9e11", "rtype": "light"},
          {"rid": "f2a0c3d4-1b2c-4d5e-8f90-a1b2c3d4e5f6", "rtype": "zigbee_connectivity"}
        ],
        "type": "device"
      }
    ]}
    """

    static let rooms = """
    {"errors": [], "data": [
      {
        "id": "708d8a89-5d05-408f-b43c-830fbff8316e",
        "metadata": {"name": "Salon", "archetype": "living_room"},
        "children": [
          {"rid": "7b839dff-c2d2-4f90-9509-fea4b461b30d", "rtype": "device"},
          {"rid": "25f1f7e4-e409-4b64-a1d7-8186916de2d6", "rtype": "device"}
        ],
        "services": [{"rid": "27a6cc29-57e3-4e3e-b83d-f9cc33cc9629", "rtype": "grouped_light"}],
        "type": "room"
      }
    ]}
    """

    static let zones = """
    {"errors": [], "data": [
      {
        "id": "11111111-2222-4333-8444-555555555555",
        "metadata": {"name": "Etage"},
        "children": [{"rid": "c6b028c8-076e-4817-92b1-bcb0cbb78783", "rtype": "light"}],
        "services": [{"rid": "aaaaaaaa-2222-4333-8444-555555555555", "rtype": "grouped_light"}],
        "type": "zone"
      }
    ]}
    """

    static let connectivity = """
    {"errors": [], "data": [
      {"id": "6ec5432f-fb66-4b07-88de-bb0087a0e33d", "owner": {"rid": "7b839dff-c2d2-4f90-9509-fea4b461b30d", "rtype": "device"}, "status": "connected", "type": "zigbee_connectivity"},
      {"id": "f2a0c3d4-1b2c-4d5e-8f90-a1b2c3d4e5f6", "owner": {"rid": "25f1f7e4-e409-4b64-a1d7-8186916de2d6", "rtype": "device"}, "status": "connectivity_issue", "type": "zigbee_connectivity"}
    ]}
    """

    static let scenes = """
    {"errors": [], "data": [
      {
        "id": "0e3d2c1b-5a49-4837-a6b5-c4d3e2f1a0b9",
        "metadata": {"name": "Soirée"},
        "group": {"rid": "708d8a89-5d05-408f-b43c-830fbff8316e", "rtype": "room"},
        "actions": [
          {"target": {"rid": "3a6b7a5e-0d5b-4a0e-9f0e-4d2c1b7a9e11", "rtype": "light"},
           "action": {"on": {"on": true}, "dimming": {"brightness": 35}, "color_temperature": {"mirek": 400}}}
        ],
        "type": "scene"
      },
      {
        "id": "5f4e3d2c-1b0a-4987-b6a5-d4c3b2a1f0e9",
        "metadata": {"name": "Etage"},
        "group": {"rid": "11111111-2222-4333-8444-555555555555", "rtype": "zone"},
        "type": "scene"
      }
    ]}
    """

    static let groupedLights = """
    {"errors": [], "data": [
      {"id": "27a6cc29-57e3-4e3e-b83d-f9cc33cc9629", "owner": {"rid": "708d8a89-5d05-408f-b43c-830fbff8316e", "rtype": "room"}, "on": {"on": true}, "type": "grouped_light"},
      {"id": "709834c7-29e7-4dc9-961e-0f7a3f4c3842", "owner": {"rid": "91a6626c-8b8f-4c4a-a9e8-18a6be332373", "rtype": "bridge_home"}, "on": {"on": true}, "type": "grouped_light"}
    ]}
    """

    static let bridgeHomes = """
    {"errors": [], "data": [
      {
        "id": "91a6626c-8b8f-4c4a-a9e8-18a6be332373",
        "services": [{"rid": "709834c7-29e7-4dc9-961e-0f7a3f4c3842", "rtype": "grouped_light"}],
        "children": [{"rid": "708d8a89-5d05-408f-b43c-830fbff8316e", "rtype": "room"}],
        "type": "bridge_home"
      }
    ]}
    """

    static let responses: [String: String] = [
        "light": lights,
        "device": devices,
        "room": rooms,
        "zone": zones,
        "zigbee_connectivity": connectivity,
        "scene": scenes,
        "grouped_light": groupedLights,
        "bridge_home": bridgeHomes,
    ]

    static func resources(skipping skipped: Set<String> = []) -> HueResources {
        var resources = HueResources()
        for (type, body) in responses where !skipped.contains(type) {
            let json = try! HueJSON.parse(body)
            resources.replace(type, with: HueEnvelope.data(json))
        }
        return resources
    }
}
