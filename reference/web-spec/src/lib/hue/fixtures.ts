// Charges CLIP v2 d'exemple, au format des reponses de GET /resource/<type> (champ `data`).

export const ROOM_ID = "708d8a89-5d05-408f-b43c-830fbff8316e";
export const ROOM_GROUP_ID = "27a6cc29-57e3-4e3e-b83d-f9cc33cc9629";
export const HOME_GROUP_ID = "709834c7-29e7-4dc9-961e-0f7a3f4c3842";
export const COLOR_LIGHT_ID = "c6b028c8-076e-4817-92b1-bcb0cbb78783";
export const WHITE_LIGHT_ID = "3a6b7a5e-0d5b-4a0e-9f0e-4d2c1b7a9e11";
export const ORPHAN_LIGHT_ID = "9d1f6c2e-6b1a-4c8e-8a53-0f4d2e7b6c90";
export const SCENE_ID = "0e3d2c1b-5a49-4837-a6b5-c4d3e2f1a0b9";

const COLOR_DEVICE_ID = "7b839dff-c2d2-4f90-9509-fea4b461b30d";
const WHITE_DEVICE_ID = "25f1f7e4-e409-4b64-a1d7-8186916de2d6";
const ORPHAN_DEVICE_ID = "a91cde76-1d98-400c-873d-12f241f26145";

export const clipLights = [
  {
    id: COLOR_LIGHT_ID,
    id_v1: "/lights/1",
    owner: { rid: COLOR_DEVICE_ID, rtype: "device" },
    metadata: { name: "Lampadaire", archetype: "floor_shade" },
    on: { on: true },
    dimming: { brightness: 69.57, min_dim_level: 0.2 },
    color_temperature: {
      mirek: null,
      mirek_valid: false,
      mirek_schema: { mirek_minimum: 153, mirek_maximum: 500 },
    },
    color: {
      xy: { x: 0.64, y: 0.33 },
      gamut_type: "C",
      gamut: {
        red: { x: 0.6915, y: 0.3083 },
        green: { x: 0.17, y: 0.7 },
        blue: { x: 0.1532, y: 0.0475 },
      },
    },
    dynamics: { status: "none", speed: 0, speed_valid: false },
    mode: "normal",
    type: "light",
  },
  {
    id: WHITE_LIGHT_ID,
    owner: { rid: WHITE_DEVICE_ID, rtype: "device" },
    metadata: { name: "Bureau", archetype: "sultan_bulb" },
    on: { on: false },
    dimming: { brightness: 0.39 },
    color_temperature: {
      mirek: 366,
      mirek_valid: true,
      mirek_schema: { mirek_minimum: 153, mirek_maximum: 454 },
    },
    type: "light",
  },
  {
    id: ORPHAN_LIGHT_ID,
    owner: { rid: ORPHAN_DEVICE_ID, rtype: "device" },
    metadata: { name: "Prise", archetype: "plug" },
    on: { on: true },
    type: "light",
  },
];

export const clipDevices = [
  {
    id: COLOR_DEVICE_ID,
    metadata: { name: "Lampadaire", archetype: "floor_shade" },
    services: [
      { rid: COLOR_LIGHT_ID, rtype: "light" },
      { rid: "6ec5432f-fb66-4b07-88de-bb0087a0e33d", rtype: "zigbee_connectivity" },
    ],
    type: "device",
  },
  {
    id: WHITE_DEVICE_ID,
    metadata: { name: "Bureau", archetype: "sultan_bulb" },
    services: [
      { rid: WHITE_LIGHT_ID, rtype: "light" },
      { rid: "f2a0c3d4-1b2c-4d5e-8f90-a1b2c3d4e5f6", rtype: "zigbee_connectivity" },
    ],
    type: "device",
  },
];

export const clipRooms = [
  {
    id: ROOM_ID,
    metadata: { name: "Salon", archetype: "living_room" },
    children: [
      { rid: COLOR_DEVICE_ID, rtype: "device" },
      { rid: WHITE_DEVICE_ID, rtype: "device" },
    ],
    services: [{ rid: ROOM_GROUP_ID, rtype: "grouped_light" }],
    type: "room",
  },
];

export const clipConnectivity = [
  {
    id: "6ec5432f-fb66-4b07-88de-bb0087a0e33d",
    owner: { rid: COLOR_DEVICE_ID, rtype: "device" },
    status: "connected",
    type: "zigbee_connectivity",
  },
  {
    id: "f2a0c3d4-1b2c-4d5e-8f90-a1b2c3d4e5f6",
    owner: { rid: WHITE_DEVICE_ID, rtype: "device" },
    status: "connectivity_issue",
    type: "zigbee_connectivity",
  },
];

export const clipScenes = [
  {
    id: SCENE_ID,
    metadata: { name: "Soirée" },
    group: { rid: ROOM_ID, rtype: "room" },
    actions: [],
    type: "scene",
  },
  {
    id: "5f4e3d2c-1b0a-4987-b6a5-d4c3b2a1f0e9",
    metadata: { name: "Etage" },
    group: { rid: "11111111-2222-4333-8444-555555555555", rtype: "zone" },
    type: "scene",
  },
];

export const clipBridgeHomes = [
  {
    id: "91a6626c-8b8f-4c4a-a9e8-18a6be332373",
    services: [{ rid: HOME_GROUP_ID, rtype: "grouped_light" }],
    children: [{ rid: ROOM_ID, rtype: "room" }],
    type: "bridge_home",
  },
];
