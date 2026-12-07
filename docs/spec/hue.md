# Spec Hue (résumé de reference/web-spec)

Résumé de `reference/web-spec/src/lib/hue/`, `contracts/lights.ts`, `client/{throttle,color,light-presets,lights,overlay,selection}.ts`. La référence parlait au cloud Hue (OAuth) ; Totem parle au pont en local (CLIP v2, clé d'application). Le mapping, les couleurs, la cadence et la démo se reprennent ; OAuth, token-store et singleton non.

## 1. Modèle exposé à l'UI

**Light** : `id`, `name` ; `roomId?`, `roomName?` ; `on` ; `brightness` 1 à 100 entier, conservée quand la lampe est éteinte ; `colorHex?` `#RRGGBB` majuscule (approximation sRGB de l'état réel) ; `mirek?` ; `supportsColor`, `supportsTemperature`, `reachable`.

**LightPatch** (tout optionnel) : `on`, `brightness` (1..100), `colorHex`, `mirek` (153..500), `transitionMs` (0..60000). Un patch qui ne contient que `transitionMs` est refusé (« Aucun changement demandé »).

**Room** : `id`, `name`, `groupedLightId?`. **Scene** : `id`, `name`, `roomId?`, `roomName?`.

Non modélisé dans la référence : zones (une scène de zone a `roomId` nil), état de groupe, archetype, gamut, `mirek_schema`. Le xy n'est pas exposé, seul le hex. Le xy envoyé n'est pas ramené dans le gamut : le pont s'en charge. Constantes : MIREK_MIN 153, MIREK_MAX 500.

## 2. Mapping CLIP v2 vers le modèle

Ressources lues : `light`, `room`, `device`, `zigbee_connectivity`, `scene`, `bridge_home`, `grouped_light`. Un élément qui ne passe pas le schéma est ignoré (avertissement dans les logs).

- **Appareil d'une lampe** : celui dont les `services` contiennent `{rid: light.id, rtype: "light"}`, sinon `light.owner.rid` si `owner.rtype == "device"`.
- **Pièce** : celle dont les `children` contiennent l'id de l'appareil, sinon celle qui contient directement `light.id`.
- **Nom** : `light.metadata.name`, sinon nom de l'appareil, sinon « Lampe ». Pièce sans nom : « Pièce ». Scène sans nom : « Scène ».
- **on** : `light.on.on`, false par défaut.
- **brightness** : pas de `dimming` (prise) donne 100 ; sinon `clamp(round(dimming.brightness), 1, 100)` (69.57 donne 70, 0.39 donne 1).
- **mirek** : nil si `color_temperature` absent, `mirek_valid == false` ou mirek non numérique ; sinon `round(mirek)`.
- **colorHex** : `xyToHex(color.xy)` si `color` présent (même en mode blanc), sinon `mirekToHex(mirek)` si mirek, sinon nil.
- **supportsColor** = présence de `color` ; **supportsTemperature** = présence de `color_temperature`.
- **reachable** : vrai si aucun statut connu pour l'appareil ou statut `"connected"` ; tout autre statut (`connectivity_issue`) donne faux. Si la lecture de `zigbee_connectivity` échoue, toutes joignables.
- **Pièces** : `groupedLightId` = premier service `rtype == "grouped_light"`, sinon nil. Une pièce vide reste listée.
- **Scènes** : `roomId` = `group.rid` seulement si `group.rtype == "room"` et pièce connue, sinon nil.
- **Tri** (comparaison locale fr) : pièces par nom ; lampes et scènes par `roomName` puis nom, sans pièce en dernier.
- **Groupe de la maison** : premier service `grouped_light` de `bridge_home`, sinon le `grouped_light` dont `owner.rtype == "bridge_home"`, sinon erreur « Groupe de la maison introuvable sur le pont Hue ». Mis en mémoire.
- **applyLightPatch** (état attendu après commande, réutilisé par la démo) : recopie `on` et `brightness` ; `colorHex` passe en majuscules et `mirek` devient nil ; sinon `mirek` : `clampMirek` puis `colorHex = mirekToHex(mirek)` ; `transitionMs` ignoré.

## 3. Couleurs

**hexToXy** : linéarisation sRGB `c/255`, puis `c <= 0.04045 ? c/12.92 : ((c+0.055)/1.055)^2.4`. Matrice :
- X = 0.4124564 r + 0.3575761 g + 0.1804375 b
- Y = 0.2126729 r + 0.7151522 g + 0.072175 b
- Z = 0.0193339 r + 0.119192 g + 0.9503041 b

`x = X/sum`, `y = Y/sum`, arrondis à 4 décimales. Si `sum <= 0`, D65 = (0.3127, 0.329). La luminosité ne passe jamais par xy.

**xyToHex** : si `y <= 0.0001`, `#FFFFFF`. `X = x/y`, `Y = 1`, `Z = (1-x-y)/y`.
- R = 3.2404542 X − 1.5371385 − 0.4985314 Z
- G = −0.969266 X + 1.8760108 + 0.041556 Z
- B = 0.0556434 X − 0.2040259 + 1.0572252 Z

Négatifs ramenés à 0 ; division par le max (max <= 0 : `#FFFFFF`) ; gamma inverse `v <= 0.0031308 ? 12.92v : 1.055 v^(1/2.4) − 0.055` ; ×255, arrondi, borné [0, 255], hex majuscule.

**clampMirek** : `min(500, max(153, round(m)))`. Kelvin = 1e6 / mirek.

**mirekToHex** (Tanner Helland) : `t = 1_000_000 / max(1, mirek) / 100`.
- `t <= 66` : R = 255 ; G = 99.4708025861 ln t − 161.1195681661 ; B = 0 si `t <= 19`, sinon 138.5177312231 ln(t−10) − 305.0447927307.
- sinon : R = 329.698727446 (t−60)^−0.1332047592 ; G = 288.1221695283 (t−60)^−0.0755148492 ; B = 255.

**Côté UI** : luminance relative WCAG (0.2126, 0.7152, 0.0722) ; `inkFor(hex)` : encre sombre si luminance > 0.3 ou hex illisible, sinon claire ; `sameColor` insensible à la casse, faux si l'un est nil.

**Préréglages** : Blanc chaud #FFC46B, Blanc doux #FFE9C4, Corail #FF7A59, Rose #FF5C93, Violet #A78BFA, Bleu #5AA9FF.

## 4. Cadence

- **Limiteur** `RateLimiter(minInterval, clock)` : file FIFO qui espace les **départs** : `wait = lastStart + interval − now`, attente si positif, puis `lastStart = now`. Une tâche lente ne bloque pas la suivante, un échec n'arrête pas la file. Deux files : lampes **100 ms**, groupes **1000 ms** (les rappels de scène passent par la file des groupes).
- **Throttle client** (curseur, 250 ms) : `call(v)` envoie tout de suite si aucun timer et intervalle écoulé ; sinon garde la dernière valeur et arme un timer pour `interval − elapsed`. `flush()` envoie la valeur retenue tout de suite ; `cancel()` la jette.
- **Store client** : `setBrightness` borne [1, 100], applique en optimiste `{on: true, brightness}` et envoie via le throttle de la lampe ; `commitBrightness` fait `flush`. `setOn` annule le throttle. `setColor` envoie `{on: true, colorHex}`. Overlay optimiste : chaque modification d'une lampe reçoit un numéro de séquence, seule la réponse la plus récente lève l'overlay. Échec : retour arrière, message 6 s, relecture.
- En local, le flux d'événements remplace les relectures périodiques (2 s, 5 s) de la référence. Les files 100 ms et 1 s et le throttle 250 ms restent.

## 5. Corps des PUT (`/clip/v2/resource/<type>/<id>`)

- **light** : `{"on":{"on":true},"dimming":{"brightness":42},"color":{"xy":{"x":0.64,"y":0.33}},"dynamics":{"duration":400}}`. Sans `colorHex` mais avec mirek : `"color_temperature":{"mirek":clampMirek(m)}`. Couleur et mirek ensemble : seule la couleur part. Erreurs avant envoi : couleur sur lampe sans `supportsColor`, mirek seul sur lampe sans `supportsTemperature`.
- **grouped_light** : `{"on":{"on":false}}` pour éteindre une pièce ou la maison. Pièce sans `groupedLightId` : no-op silencieux.
- **scene** : `{"recall":{"action":"active"}}`.
- Enveloppe des réponses : `{data:[...], errors:[{description}]}`. 2xx avec `errors` : succès partiel, avertissement dans les logs.

## 6. Erreurs

Types : `unavailable` (statut HTTP optionnel), `notConnected`, `notFound(light|scene|room)`, `unsupported`. Hors 2xx : erreur avec statut et descriptions jointes par « ; », tronquées à 300 caractères. Réponse illisible : « réponse inattendue ». Délai 10 s par requête. En lecture, « non relié » renvoie `connected: false` et des listes vides ; en écriture, erreur.

Messages UI : « Hue n'est pas encore relié », « Lampe introuvable », « Scène introuvable », « Pièce introuvable », « Cette lampe ne gère pas la couleur », « Cette lampe ne gère pas la température de blanc », « Hue est indisponible pour le moment », « <Nom> n'a pas répondu. » (défaut « La lampe »), « Les lampes n'ont pas répondu. », « La scène n'a pas pu être lancée. ».

## 7. Démo

Pièce `demo-salon` « Salon », groupe `demo-salon-groupe`. Lampes (toutes couleur et température, joignables) :

| id | Nom | on | brightness | colorHex | mirek |
|---|---|---|---|---|---|
| demo-lampadaire | Lampadaire | oui | 70 | #FFC46B | nil |
| demo-buffet | Buffet | oui | 55 | #FF5C93 | nil |
| demo-table | Table | oui | 40 | #F6CE7E | 370 |
| demo-bureau | Bureau | non | 60 | #FFE3BF | 300 |

Scènes (Salon) :

| Scène | Lampadaire | Buffet | Table | Bureau |
|---|---|---|---|---|
| demo-soiree « Soirée » | état initial | état initial | état initial | état initial |
| demo-cinema « Cinéma » | on 15 #FF8A3D | on 10 #7A5CFF | off 40 #F6CE7E 370 | off 60 #FFE3BF 300 |
| demo-lecture « Lecture » | on 90 #FFF1DE 250 | on 40 #FFE3BF 300 | on 80 #FFF1DE 250 | on 100 #FFF1DE 250 |
| demo-detente « Détente » | on 45 #FFB45C | on 30 #FF9A76 | on 25 #F6CE7E 370 | off 60 #FFE3BF 300 |

`turnOff` éteint tout en gardant les luminosités ; une scène fusionne son préréglage ; id inconnu : notFound ; deux instances isolées. Totem étoffera la démo (plusieurs pièces : salon, chambre, cuisine, entrée, bureau ; une prise pour le chargeur).

**Fixtures CLIP de test** (`fixtures.ts`, à transposer en JSON) : Lampadaire (couleur, gamut C, xy (0.64, 0.33), dimming 69.57, mirek_valid false, connecté) ; Bureau (blanc, dimming 0.39, mirek 366, `connectivity_issue`) ; Prise (sans dimming, sans appareil ni pièce) ; pièce Salon ; scènes « Soirée » (room) et « Etage » (zone) ; `bridge_home` annonçant le groupe maison.

## 8. Tests à reproduire

**Couleurs**
- hexToXy : #FF0000 → (0.64, 0.33) ; #00FF00 → (0.3, 0.6) ; #0000FF → (0.15, 0.06) ; #FFFFFF ≈ (0.3127, 0.329) à 3 décimales ; #800000 == #FF0000 ; #000000 → (0.3127, 0.329).
- xyToHex(hexToXy(h)) pour #FF0000, #00FF00, #0000FF, #FFC46B, #FF5C93, #F6CE7E : chaque canal à ±3 du canal source × 255/max.
- xyToHex(0.4, 0.4) a un canal max à 255 ; (0.6915, 0.3083) → #FF0000 ; (0.3, 0) → #FFFFFF.
- clampMirek : 100 → 153, 800 → 500, 300.4 → 300.
- mirekToHex(500) : R = 255, B < 100 ; mirekToHex(153) : R > 240, B > 240 ; mirekToHex(370) hex valide majuscule.

**Mapping** : ordre [Bureau, Lampadaire, Prise] ; Lampadaire complet (Salon, on, 70, #FF0000, mirek nil, couleur et température, joignable) ; Bureau off, brightness 1, mirek 366, pas de couleur, température oui, non joignable, colorHex `#FF....` ; Prise pièce nil, 100, colorHex nil, aucune capacité, joignable ; sans appareils, pièce retrouvée via `owner` ; rooms [{Salon, ROOM_GROUP_ID}] ; scènes [Soirée/Salon, Etage/nil].

**patchToClip** : tous les champs (bleu → xy (0.15, 0.06), dynamics 400) ; mirek 900 → 500, 10 → 153 ; couleur et mirek : la couleur l'emporte ; refus couleur sur lampe blanche et mirek sur lampe sans température.

**applyLightPatch** : {off, 12, mirek 250} → mirek 250 et colorHex changé ; #abcdef → #ABCDEF et mirek nil ; l'original n'est pas modifié.

**Limiteur** (horloge factice, départ 1000) : a, b, c partent à 1000, 1100, 1200 ; après 5 s de repos pas d'attente ; après un échec la suivante réussit.

**Throttle** (250 ms) : 100 appels espacés de 10 ms : premier envoi 1, 4 ou 5 envois pendant le geste, dernier 100, 6 envois au plus ; call(1), call(2), call(3), flush → [1, 3] puis rien ; call(1), call(2), cancel → [1].

**Overlay** : deux modifications sur la même clé se cumulent ; seule la séquence la plus récente lève l'overlay.

**Store** : bascule optimiste conservée après la réponse ; échec : retour arrière et « Lampadaire n'a pas répondu. » effacé après 6 s ; curseur 1 à 100 : 6 envois au plus, le dernier `{on: true, brightness: 100}` ; réponses qui se chevauchent : l'état le plus récent gagne ; allOff en échec : affichage restauré et « Les lampes n'ont pas répondu. ».

**Sélection et encre** : lampe choisie, sinon première allumée, sinon première, sinon nil ; inkFor #FFC46B → sombre, #2B4C7E → claire, invalide → sombre.

## Propre au cloud, à ne pas porter

`oauth.ts`, `oauth-state.ts`, `token-store.ts`, `singleton.ts`, rafraîchissement de jeton, en-tête `Authorization: Bearer`, base `api.meethue.com/route/clip/v2`, `HueStatus.expiresAt`. En local : `https://<ip>/clip/v2/resource`, en-tête `hue-application-key`, certificat auto-signé épinglé. Appairage : bouton du pont puis `POST https://<ip>/api {"devicetype":"totem#ipad","generateclientkey":true}` qui renvoie `username` (la clé) et `clientkey`. « Non relié » = pas de clé dans le trousseau.
