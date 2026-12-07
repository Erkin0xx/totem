# Protocole audio : Totem et AirplayPersonalBridge

Version du protocole : 1. Statut : specification. Rien n'est branche tant que Supabase n'est pas disponible
(`docs/decisions/004-sans-supabase-pour-linstant.md`) ; en attendant, Totem utilise `DemoAudioTransport`
(`src/lib/audio/demo-transport.ts`), un faux Mac en memoire qui repond `source: "demo"`.

Ce document est le contrat que l'agent cote Mac devra respecter. Les formes de donnees sont celles de
`src/lib/contracts/audio.ts` (`AudioState`, `AudioCommand`) : en cas d'ecart, le contrat zod fait foi.

Ce qui vient de la documentation Supabase est marque (doc). Les durees et cadences sont des choix de ce
protocole, pas des limites de Supabase. La section 10 liste ce qui n'a pas ete verifie.

## 1. Roles

| Role | Qui | Ce qu'il fait |
| --- | --- | --- |
| agent | AirplayPersonalBridge, sur le Mac | Detient l'etat reel (lecture, volumes, sorties), l'annonce, execute les commandes |
| controleur | Le serveur Totem (`AudioTransport`) | Envoie les commandes, relaie l'etat aux ecrans par `/api/audio/*` |

Le navigateur de l'iPad ne parle jamais a Supabase pour le son : il n'appelle que `/api/audio/state`,
`/api/audio/command` et `/api/audio/stream`.

## 2. Canal

- Topic : `totem:audio`.
- Canal prive : `config.private = true` des deux cotes (doc : sans cela les policies ne s'appliquent pas).
- Broadcast pour les messages `command`, `state`, `state_request` et `command_error`.
- Presence, sur le meme canal, pour savoir si l'agent est la.
- Options Broadcast : accuse de reception active (`ack` en JavaScript, `acknowledgeBroadcasts` en Swift) ;
  pas de reception de ses propres messages (comportement par defaut, doc).

Les messages Broadcast emis par un client ne sont pas conserves (doc : le rejeu ne concerne que les messages
emis depuis la base). Un message envoye quand personne n'ecoute est perdu : tout le protocole en decoule.

## 3. Enveloppe et version

Chaque payload est un objet JSON qui porte `v`, le numero de version du protocole (entier, aujourd'hui `1`).

- Un message dont `v` est inconnu est ignore par le controleur ; l'agent y repond par `command_error`
  avec le code `unsupported_version` quand il s'agit d'une commande.
- Un champ inconnu est ignore. Ajouter un champ optionnel ne change pas `v` ; retirer ou changer le sens
  d'un champ l'incremente.
- Les dates sont en ISO 8601 UTC (`2026-12-07T09:00:00.000Z`). Les volumes vont de 0 a 100.

## 4. Messages

### 4.1 `command` (controleur vers agent)

```json
{
  "v": 1,
  "id": "0b0f6c1e-6f0b-4b62-9d0c-2f2f8f1f7a11",
  "sentAt": "2026-12-07T09:00:00.000Z",
  "command": { "type": "setOutputVolume", "outputId": "geneva", "volume": 40 }
}
```

`command` a exactement la forme `AudioCommand` :

| `type` | Champs | Effet attendu |
| --- | --- | --- |
| `play` | | Lance la lecture |
| `pause` | | Met en pause |
| `toggle` | | Bascule lecture et pause |
| `next` | | Morceau suivant |
| `previous` | | Morceau precedent |
| `setMasterVolume` | `volume` | Volume general |
| `setOutputVolume` | `outputId`, `volume` | Volume d'une sortie |
| `setOutputActive` | `outputId`, `active` | Active ou coupe une sortie |

Regles pour l'agent :

- valider la commande (type connu, volume entre 0 et 100, sortie existante) avant de l'appliquer ;
- repondre a chaque commande, soit par un `state` avec `replyTo` egal a l'`id` recu, soit par un `command_error` ;
- ne pas appliquer deux fois le meme `id` (le controleur peut renvoyer une commande restee sans reponse) :
  garder en memoire les derniers `id` traites et repondre par l'etat courant sans rien rejouer.

### 4.2 `state` (agent vers controleur)

```json
{
  "v": 1,
  "sentAt": "2026-12-07T09:00:00.120Z",
  "replyTo": "0b0f6c1e-6f0b-4b62-9d0c-2f2f8f1f7a11",
  "state": {
    "playing": true,
    "masterVolume": 42,
    "track": {
      "title": "Titre du morceau",
      "artist": null,
      "album": null,
      "positionSec": 72.4,
      "durationSec": 245,
      "artworkColorHex": "#3B6FD9"
    },
    "outputs": [
      { "id": "homepod", "name": "HomePod", "kind": "airplay2", "active": true, "volume": 45 },
      { "id": "apple-tv", "name": "Apple TV", "kind": "airplay2", "active": true, "volume": 40 },
      { "id": "geneva", "name": "Geneva", "kind": "airplay1", "active": true, "volume": 55 }
    ],
    "updatedAt": "2026-12-07T09:00:00.100Z"
  }
}
```

- `state` a la forme `AudioState` sans `source` ni `online`. Ces deux champs sont ajoutes par Totem :
  `source: "live"`, et `online` deduit de la presence (section 5). L'agent ne peut pas annoncer sa propre absence.
- `replyTo` : `id` de la commande ou de la demande a laquelle cet etat repond, `null` pour un envoi spontane.
- L'etat est toujours complet, jamais un differentiel : le dernier `state` recu remplace le precedent.
- `outputs[].id` est stable d'un lancement a l'autre de l'app (il sert de cle cote interface).
  `kind` vaut `airplay1`, `airplay2`, `local` ou `unknown`.
- `track` vaut `null` quand rien n'est charge. `artist`, `album`, `durationSec` et `artworkColorHex`
  valent `null` quand l'information manque (flux sans duree, pochette absente).
- `positionSec` est la position mesuree a l'instant `updatedAt`.

### 4.3 `state_request` (controleur vers agent)

```json
{ "v": 1, "id": "5d7c0a52-1f8e-4f2b-8a7e-0c4a1b9e3d10" }
```

L'agent repond aussitot par un `state` dont `replyTo` vaut cet `id`. Le controleur s'en sert quand il vient
de rejoindre le canal : faute de conservation des messages, il n'a encore rien recu.

### 4.4 `command_error` (agent vers controleur)

```json
{ "v": 1, "replyTo": "0b0f6c1e-6f0b-4b62-9d0c-2f2f8f1f7a11", "code": "unknown_output", "message": "Sortie inconnue" }
```

| `code` | Cas | Reponse de `POST /api/audio/command` |
| --- | --- | --- |
| `unknown_output` | `outputId` absent de l'etat | 404 `unknown_output` |
| `invalid_command` | Forme ou valeur refusee | 502 `audio_unavailable` |
| `unsupported_version` | `v` non gere par l'agent | 502 `audio_unavailable` |

`message` sert au diagnostic (logs), il n'est pas affiche.

## 5. Presence

L'agent, une fois abonne au canal, publie sa presence avec `track()` :

```json
{ "role": "agent", "app": "AirplayPersonalBridge", "appVersion": "1.4.0", "protocol": 1, "since": "2026-12-07T08:55:00.000Z" }
```

- Cle de presence fixee a `agent` (`config.presence.key`, doc) pour qu'un redemarrage remplace l'entree
  au lieu d'en ajouter une.
- A la fermeture normale de l'app : `untrack()` puis depart du canal. En cas de coupure brutale (veille,
  reseau), c'est Supabase qui retire la presence quand la connexion tombe.
- Le controleur calcule `online` a chaque evenement `sync` a partir de l'etat de presence complet
  (`presenceState()`) : `online` est vrai s'il contient une entree `role: "agent"` dont `protocol` vaut 1.
  Ne pas se fier aux evenements `join` et `leave` isoles : la doc precise qu'ils peuvent arriver par paires
  lors d'une resynchronisation sans que personne ne soit parti.
- La presence ne porte que ces champs. Jamais de volume, de morceau ni de position : la doc deconseille
  Presence pour les mises a jour frequentes, c'est le role de Broadcast.
- Le controleur n'a pas besoin de publier sa propre presence.

## 6. Cadence d'envoi de l'etat

L'agent envoie un `state` :

1. juste apres avoir publie sa presence (demarrage, reconnexion, sortie de veille) ;
2. en reponse a chaque `command` et a chaque `state_request` ;
3. a chaque changement reel (lecture, pause, morceau, volume, sortie, y compris un changement fait
   directement sur le Mac), regroupes pour ne pas depasser 5 messages par seconde : pendant un glissement
   de curseur, seul le dernier etat de chaque tranche de 200 ms part, et le dernier etat part toujours ;
4. a intervalle regulier : toutes les 10 secondes en lecture, toutes les 60 secondes en pause.

La position ne declenche jamais d'envoi a elle seule. Entre deux etats, celui qui affiche la progression
l'extrapole : en lecture, position = `positionSec` + temps ecoule depuis la reception du message, bornee par
`durationSec`. Mieux vaut partir de l'heure de reception que de `updatedAt`, les horloges du Mac et de l'iPad
n'etant pas forcement accordees.

Supabase limite le debit des messages, celui de la presence et la taille des payloads selon l'offre du projet
(doc : le canal est ferme avec un message du type `Too many messages per second`). Les chiffres ne sont pas
repris ici : les lire dans la page des limites Realtime du projet avant de resserrer ces cadences. En cas de
fermeture pour debit, l'agent attend avant de rejoindre le canal et espace ses envois.

## 7. Quand le Mac est absent

Cote Totem (controleur) :

- Aucun agent dans la presence : `online: false`. Totem sert le dernier etat recu avec `online: false` et
  `playing: false`, pour que l'ecran garde les sorties et le dernier morceau mais grise les commandes.
  S'il n'a jamais rien recu : `playing: false`, `masterVolume: 0`, `track: null`, `outputs: []`.
- `POST /api/audio/command` repond 503 `audio_offline` sans rien emettre : la commande serait perdue.
- Agent present mais sans reponse dans les 3 secondes : le controleur renvoie une fois la commande avec le
  meme `id`, puis repond 504 `audio_timeout`.
- Au retour de l'agent (presence puis `state`), `online` repasse a vrai et l'etat est diffuse sur
  `/api/audio/stream`.

Cote agent :

- Sans reseau ou sans Supabase, l'app continue de jouer normalement : Totem n'est qu'une telecommande.
- A la reconnexion : rejoindre le canal, publier la presence, envoyer un `state`. Les commandes emises pendant
  l'absence n'arrivent jamais, il n'y a rien a rattraper.

Tant que Supabase n'est pas configure, rien de tout cela ne tourne : `/api/audio/*` repond avec le transport
de demonstration et `source: "demo"`.

## 8. Securite : qui a le droit d'emettre

Principe : seuls les membres du foyer (table `public.members`, fonction `public.is_member()` de la migration
`0001_init.sql`) peuvent rejoindre le canal, y lire et y ecrire.

- Canal prive. Dans les reglages Realtime du projet, desactiver "Allow public access" pour que les canaux
  publics soient refuses (doc).
- Autorisations par policies RLS sur `realtime.messages` (doc) : `select` pour recevoir, `insert` pour
  emettre, `realtime.topic()` pour viser le topic, `extension` pour distinguer `broadcast` et `presence`.
  A ajouter dans une migration au moment du branchement :

```sql
create policy "totem_audio_recevoir" on realtime.messages
for select to authenticated
using (
  (select realtime.topic()) = 'totem:audio'
  and realtime.messages.extension in ('broadcast', 'presence')
  and (select public.is_member())
);

create policy "totem_audio_emettre" on realtime.messages
for insert to authenticated
with check (
  (select realtime.topic()) = 'totem:audio'
  and realtime.messages.extension in ('broadcast', 'presence')
  and (select public.is_member())
);
```

- Identite de l'agent : un compte Supabase Auth dedie au Mac, inscrit dans `members`. L'app se connecte avec
  la cle publiable et la session de ce compte, gardee dans le trousseau macOS. Elle n'embarque jamais
  `SUPABASE_SECRET_KEY`.
- Identite du controleur : le serveur Totem, avec ses identifiants gardes cote serveur. Aucune cle ni jeton
  Supabase lie au son n'est envoye au navigateur.
- Les droits sont calcules a l'entree dans le canal puis gardes en cache pour la duree de la connexion, et la
  connexion est coupee a l'expiration du jeton s'il n'est pas renouvele (doc). L'agent doit donc laisser la
  bibliotheque Supabase renouveler la session et savoir rejoindre le canal apres une coupure.
- Limite connue : ces policies portent sur le topic et le type de message (broadcast ou presence), pas sur le
  nom de l'evenement. Elles ne peuvent pas dire "seul l'agent emet `state`". Pour un foyer unique, c'est
  accepte : tout membre peut emettre commandes et etats. S'il fallait durcir, separer en deux topics
  (`totem:audio:commands`, ecriture par les membres ; `totem:audio:state`, ecriture par le seul compte de
  l'agent) sans changer la forme des messages.
- Un refus RLS a l'emission est silencieux, meme avec l'accuse de reception (doc). Une policy mal ecrite
  ressemble donc a un agent muet : la tester explicitement au branchement.
- Chaque cote valide ce qu'il recoit (schemas zod cote Totem, types decodes cote Swift) et ignore un message
  invalide. L'agent borne lui-meme les volumes : il ne fait pas confiance au controleur.
- Les payloads ne contiennent que l'etat de lecture. Pas de jeton, pas d'adresse, pas de chemin de fichier.

## 9. Correspondance avec le code Totem

L'interface `AudioTransport` (`src/lib/audio/transport.ts`) est la seule chose que les routes connaissent.
Le futur transport Supabase la remplira ainsi :

| Methode | Transport Supabase |
| --- | --- |
| `getState()` | Dernier `state` recu ; a defaut, `state_request` puis attente de la reponse |
| `send(command)` | Emission de `command`, attente du `state` ou du `command_error` portant le meme `replyTo` |
| `subscribe(listener)` | Appel a chaque `state` recu et a chaque changement de presence |

Erreurs : `AudioTransportError` avec le code `offline`, `timeout` ou `unknown_output`, deja traduits par
`POST /api/audio/command` en 503, 504 et 404.

Point a trancher au branchement : ce transport garde une connexion WebSocket ouverte, ce qui convient a un
serveur qui tourne en continu (le Mac aujourd'hui). Sur un hebergement sans processus permanent, il faudra
decider comment recevoir l'etat ; l'envoi seul peut passer par l'API HTTP de Broadcast
(`POST /realtime/v1/api/broadcast`, doc).

## 10. Verifie et non verifie

Verifie dans la documentation Supabase (Realtime : Broadcast, Presence, Authorization, Protocol), decembre 2026 :

- envoi et reception Broadcast par les bibliotheques clientes, option d'accuse de reception, pas de reception
  de ses propres messages par defaut, envoi possible par requete HTTP ;
- absence de conservation des messages Broadcast emis par un client ;
- Presence : `track()`, `untrack()`, evenements `sync`, `join`, `leave`, cle de presence personnalisable,
  mise en garde contre les mises a jour frequentes ;
- autorisations : canal prive, policies sur `realtime.messages`, `realtime.topic()`, colonne `extension`,
  calcul a l'entree dans le canal, cache pour la duree de la connexion, coupure a l'expiration du jeton,
  reglage "Allow public access" ;
- refus RLS silencieux a l'emission ; fermeture du canal en cas de depassement de debit.

Non verifie, a confirmer au branchement :

- les limites chiffrees (messages par seconde, presence, taille de payload) de l'offre retenue ;
- le delai entre une coupure brutale du Mac et la disparition de sa presence ;
- le comportement d'une connexion faite avec la cle secrete vis-a-vis de ces policies, et l'envoi HTTP vers un
  canal prive ;
- les noms exacts des API de la bibliotheque Swift au moment de l'ecriture de l'agent (la doc montre
  `isPrivate`, `broadcast(event:message:)`, `broadcastStream(event:)`, `track`, `presenceChange()`) ;
- les policies SQL ci-dessus : ecrites d'apres les exemples de la doc, jamais executees.
