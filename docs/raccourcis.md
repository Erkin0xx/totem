# Raccourcis iPhone pour Totem

Recette pas à pas, pour quelqu'un qui n'a jamais créé d'automatisation. Elle couvre :

1. l'arrivée et le départ de la maison (Wi-Fi, localisation, CarPlay), qui préviennent Totem par Supabase ;
2. le bouton « Éteindre » de la notification « Lampes oubliées » ;
3. l'Accès guidé de l'iPad, sans lequel le code du mode Invité ne protège pas grand-chose (paragraphe 9).

Aucune valeur réelle dans ce document : `<projet>`, `<clé publishable>` et `<jeton>` sont à remplacer par les tiennes, sur l'iPhone seulement. Ne jamais les committer.

## Le principe en deux phrases

L'iPhone n'a pas de compte Supabase : il appelle deux fonctions dédiées, `record_presence` et `request_all_off`, avec la clé publishable (publique par nature) et un **jeton** que toi seul connais. La base ne garde que l'empreinte du jeton : même quelqu'un qui lirait la base ne pourrait pas le retrouver.

Rien de secret ne quitte l'iPad : le bouton « Éteindre » de la notification ouvre simplement un raccourci de l'iPhone, et c'est ce raccourci qui porte le jeton. La PWA Totem peut aussi appeler la fonction elle-même avec un jeton gardé sur l'iPhone (voir `docs/notifications-iphone.md`).

## 1. Ce qu'il te faut

- Le projet Supabase créé, avec `supabase/migrations/0001_init.sql` appliqué (voir Réglages de Totem, section Supabase).
- L'app **Raccourcis** de l'iPhone (installée d'office) et la **PWA Totem** installée et appairée (voir `docs/notifications-iphone.md`). En secours, l'app **ntfy** (App Store) abonnée au sujet saisi dans Totem, Réglages, Notifications iPhone, canal ntfy.
- Le Mac, pour générer les jetons.

### Où trouver l'URL du projet et la clé publishable

Dans le tableau de bord Supabase, ouvre ton projet, puis :

- **URL du projet** : bouton « Connect » en haut, ou Project Settings, Data API. Elle a la forme `https://<projet>.supabase.co`.
- **Clé publishable** : Project Settings, API Keys, ligne « Publishable key ». Elle commence par `sb_publishable_`.

N'utilise **jamais** la clé secrète (`sb_secret_...`) ni l'ancienne clé `service_role` dans un raccourci : elles contournent toute la sécurité de la base.

## 2. Générer les jetons (sur le Mac)

Il faut deux jetons distincts : un pour la présence, un pour « Éteindre ». Ainsi, un jeton volé ne donne qu'un seul pouvoir.

Dans le Terminal du Mac :

```bash
openssl rand -hex 32
```

La commande affiche 64 caractères hexadécimaux : c'est le jeton. Copie-le dans une note temporaire, il ira dans le raccourci.

Calcule ensuite son empreinte (remplace `<jeton>` par le jeton, entre apostrophes) :

```bash
printf %s '<jeton>' | shasum -a 256
```

Garde seulement les 64 premiers caractères affichés (avant l'espace et le tiret) : c'est l'empreinte.

Recommence pour le second jeton.

### Insérer les empreintes dans Supabase

Dans Supabase, SQL Editor, nouvelle requête :

```sql
insert into public.device_tokens (name, scope, token_hash)
values ('iphone-presence', 'presence', decode('<empreinte du jeton de présence>', 'hex'));

insert into public.device_tokens (name, scope, token_hash)
values ('iphone-eteindre', 'all_off', decode('<empreinte du jeton Éteindre>', 'hex'));
```

Seules les empreintes entrent en base. Les jetons en clair ne vivent que dans les raccourcis de l'iPhone. Une fois les raccourcis créés, efface la note temporaire et vide l'historique du Terminal si tu veux (`history -c`).

## 3. La requête HTTP, une fois pour toutes

Tous les raccourcis utilisent la même action, **« Obtenir le contenu de l'URL »** (catégorie Web), réglée ainsi. Touche la flèche de l'action pour voir tous les champs.

| Champ | Valeur |
| --- | --- |
| URL | `https://<projet>.supabase.co/rest/v1/rpc/record_presence` (ou `.../rpc/request_all_off`) |
| Méthode | `POST` |
| En-têtes | `apikey` : `<clé publishable>` ; `Content-Type` : `application/json` |
| Corps de la requête | `JSON` |

Pas d'en-tête `Authorization` : la clé publishable n'est pas un JWT, l'en-tête `apikey` suffit.

Corps JSON pour la présence (trois champs de type **Texte**, noms exacts) :

| Clé | Valeur |
| --- | --- |
| `p_token` | `<jeton de présence>` |
| `p_kind` | `arrive` ou `leave` |
| `p_source` | `wifi`, `location` ou `carplay` |

Ce qui donne :

```json
{"p_token": "<jeton de présence>", "p_kind": "arrive", "p_source": "wifi"}
```

Corps JSON pour « Éteindre » (un seul champ) :

```json
{"p_token": "<jeton Éteindre>"}
```

Toute autre valeur de `p_kind` ou `p_source` est refusée par la base. Les valeurs sont en anglais et en minuscules, exactement comme ci-dessus.

Réponses :

- `record_presence` renvoie `"enregistré"`, ou `"ignoré"` si le même mouvement (arrivée ou départ) a déjà été reçu il y a moins de 60 secondes. C'est voulu : le Wi-Fi et la localisation peuvent se déclencher l'un après l'autre.
- `request_all_off` renvoie l'identifiant de la commande créée (une suite de chiffres et de lettres). Deux appuis rapprochés renvoient la même commande.
- Jeton faux ou révoqué : erreur 401 avec « jeton invalide ».

## 4. Arrivée et départ

Dans Raccourcis, onglet **Automatisation**, bouton **+** (ou « Nouvelle automatisation »), puis le déclencheur. Pour chaque automatisation :

1. Choisis le déclencheur (voir plus bas).
2. Coche **« Exécuter immédiatement »** et décoche **« M'avertir lors de l'exécution »** : sinon l'iPhone te demande de confirmer à chaque fois.
3. Touche « Suivant », puis « Nouveau raccourci vide ».
4. Ajoute l'action « Obtenir le contenu de l'URL » réglée comme au paragraphe 3, avec le bon `p_kind` et le bon `p_source`.

### Les trois déclencheurs possibles

| Déclencheur dans Raccourcis | `p_kind` | `p_source` | Remarques |
| --- | --- | --- | --- |
| **Wi-Fi**, « Rejoint », réseau de la maison | `arrive` | `wifi` | Le plus rapide et le plus fiable pour l'arrivée. |
| **Wi-Fi**, « Quitte », réseau de la maison | `leave` | `wifi` | Se déclenche aussi si le Wi-Fi de l'iPhone se coupe ou si la box redémarre : risque de faux départs. |
| **Arrivée**, lieu « Maison » | `arrive` | `location` | Rayon de 100 à 200 m conseillé. Un peu plus lent que le Wi-Fi. |
| **Départ**, lieu « Maison » | `leave` | `location` | Fiable pour le départ, quelques minutes de retard possibles. |
| **CarPlay**, « Se connecte » | `leave` | `carplay` | Utile si la voiture est garée près de la maison ; se déclenche aussi ailleurs, à chaque trajet. |
| **CarPlay**, « Se déconnecte » | `arrive` | `carplay` | Même limite : se déclenche à chaque arrêt de la voiture, pas seulement à la maison. |

Conseil de départ : **arrivée par le Wi-Fi, départ par la localisation**. Tu peux en ajouter d'autres plus tard : Totem accepte les trois sources, ignore une arrivée alors qu'il te sait déjà présent, et la base ignore les doublons à moins de 60 secondes.

## 5. Le bouton « Éteindre » des lampes oubliées

Quand tu pars et que des lampes restent allumées malgré tout, Totem t'envoie une notification « Lampes oubliées ». iOS n'affiche pas de bouton dans une notification de la PWA : touche-la, la PWA s'ouvre sur le message avec un bouton **« Éteindre »**. Ce bouton, et lui seul, ouvre le raccourci de l'iPhone dont le nom est réglé dans Totem, Réglages, Notifications iPhone (par défaut **`Totem Éteindre`**). Si la PWA a reçu ses réglages Supabase, elle appelle `request_all_off` elle-même après confirmation, sans ce raccourci. Avec ntfy en secours, le bouton est directement dans la notification. Lire la notification n'éteint rien.

Ce n'est pas une automatisation mais un raccourci ordinaire :

1. Raccourcis, onglet **Raccourcis**, bouton **+**.
2. Renomme-le exactement comme dans Totem : `Totem Éteindre` (majuscule, accent et espace compris).
3. Ajoute « Afficher l'alerte » avec le texte « Éteindre toute la maison ? » et l'option **Afficher le bouton Annuler** activée. Toucher « Annuler » arrête le raccourci : un appui par erreur sur « Éteindre » ne coupe rien.
4. Ajoute « Obtenir le contenu de l'URL » : URL `https://<projet>.supabase.co/rest/v1/rpc/request_all_off`, méthode `POST`, en-têtes `apikey` et `Content-Type` comme au paragraphe 3, corps JSON avec le seul champ `p_token` = `<jeton Éteindre>`.
5. Ajoute « Afficher la notification » avec le texte « Totem éteint la maison. » pour avoir un retour.

Totem reçoit la commande `all.off` en quelques secondes et éteint toutes les lampes, sauf la prise du chargeur de l'iPad. Si l'iPad est hors ligne, la commande attend puis expire au bout de 10 minutes.

Si le bouton n'ouvre pas Raccourcis, lance le raccourci `Totem Éteindre` à la main depuis l'app Raccourcis ou un widget : il demande la même confirmation.

## 6. Tester

### Depuis le Mac, avant de toucher à l'iPhone

Arrivée de test (attention : Totem réagit vraiment, il peut allumer le salon) :

```bash
curl -i -X POST 'https://<projet>.supabase.co/rest/v1/rpc/record_presence' \
  -H 'apikey: <clé publishable>' \
  -H 'Content-Type: application/json' \
  -d '{"p_token": "<jeton de présence>", "p_kind": "arrive", "p_source": "wifi"}'
```

Réponse attendue : `HTTP/2 200` puis `"enregistré"`. Même chose pour `request_all_off` avec `{"p_token": "<jeton Éteindre>"}` : `200` et un identifiant.

Puis, dans le SQL Editor :

```sql
select kind, source, created_at from public.presence_events order by created_at desc limit 5;
select action, status, result, created_at from public.commands order by created_at desc limit 5;
select name, scope, created_at, last_used_at from public.device_tokens;
```

`last_used_at` montre quand chaque jeton a servi pour la dernière fois.

### Depuis l'iPhone

- Ouvre chaque automatisation et touche le bouton de lecture en bas : la requête part comme si le déclencheur avait eu lieu.
- Pour « Éteindre », lance le raccourci `Totem Éteindre` à la main, puis teste le lien depuis Safari : `shortcuts://run-shortcut?name=Totem%20%C3%89teindre` doit ouvrir Raccourcis et le lancer.
- Côté Totem, Réglages, Démo, « Simuler une arrivée » et « Simuler un départ » permettent d'essayer les réactions de l'iPad sans l'iPhone.

## 7. Révoquer un jeton

iPhone perdu, raccourci partagé par erreur, doute : supprime le jeton dans le SQL Editor.

```sql
delete from public.device_tokens where name = 'iphone-presence';
```

Il est refusé immédiatement. Génère ensuite un nouveau jeton (paragraphe 2), insère son empreinte sous un nouveau nom et remplace-le dans les raccourcis.

## 8. Ce qu'un jeton volé permet, et ce qu'il ne permet pas

Les raccourcis sont synchronisés par iCloud : quiconque a accès à ton iPhone déverrouillé ou à ton compte iCloud peut lire les jetons.

- **Jeton de présence** : simuler des arrivées et des départs. Totem allumerait ou éteindrait des lampes, mettrait la musique en pause, éteindrait l'écran. Il ne permet de lire aucune donnée, ni d'envoyer d'autre commande.
- **Jeton « Éteindre »** : tout éteindre (la prise du chargeur reste allumée), autant de fois qu'il veut. Rien d'autre : ni lire, ni allumer.
- **La clé publishable seule** : rien. Les tables sont fermées au rôle public, et les deux fonctions refusent un jeton absent ou faux.
- **Le texte d'appairage de la PWA** : il permet d'envoyer des notifications à ton iPhone (pas de les lire : elles sont chiffrées pour lui seul). S'il fuit, touche « Régénérer les clés » dans Totem et réappaire.
- **Le sujet ntfy** (canal de secours) : il permet de lire tes notifications et de t'en envoyer de fausses. Garde-le long et aléatoire (bouton « Générer un sujet aléatoire » dans Totem) ; s'il fuit, change-le dans Totem et dans l'app ntfy.

En cas de doute : révoque (paragraphe 7), c'est instantané et sans effet sur le reste.

## 9. Mode Invité : verrouiller vraiment l'iPad avec l'Accès guidé

Le code de sortie du mode Invité (Réglages de Totem, Wi-Fi invités) ne verrouille que l'écran de Totem. Sans Accès guidé, un invité peut appuyer sur le bouton principal, ouvrir une autre app, le Centre de contrôle ou les Réglages de l'iPad. Totem rouvre bien le mode Invité s'il est relancé, mais tout ce qui est hors de Totem reste accessible. L'Accès guidé, intégré à iPadOS, enferme l'iPad dans Totem jusqu'à ce qu'on tape son propre code.

Le mode Invité refuse d'ailleurs de s'ouvrir tant qu'aucun code de sortie n'est réglé.

### Activer l'Accès guidé (une fois)

1. Sur l'iPad : **Réglages > Accessibilité > Accès guidé**, puis active **Accès guidé**.
2. **Réglages des codes > Définir le code d'Accès guidé** : choisis un code à six chiffres, différent du code de sortie de Totem. Laisse **Touch ID** activé si tu veux sortir avec ton doigt.
3. Active **Raccourci d'accessibilité** : un triple-clic sur le bouton principal lancera l'Accès guidé.
4. **Verrouillage auto** : choisis **Jamais**, sinon l'iPad se verrouille pendant le séjour et l'écran Invité disparaît derrière l'écran de verrouillage.

### Avant l'arrivée des invités

1. Ouvre le mode Invité dans Totem.
2. Triple-clic sur le bouton principal, puis **Démarrer** en haut à droite. La première fois, iPadOS propose des **Options** : laisse **Toucher** activé, désactive **Boutons de volume** si tu veux garder le son de la maison sous contrôle.

### Après leur départ

1. Triple-clic sur le bouton principal, code d'Accès guidé (ou Touch ID), puis **Fin** en haut à gauche.
2. Quitte le mode Invité dans Totem avec son code de sortie.
