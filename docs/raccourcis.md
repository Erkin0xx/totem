# Raccourcis iPhone pour Totem

Recette pas à pas, pour quelqu'un qui n'a jamais créé d'automatisation. Elle couvre :

1. l'arrivée et le départ de la maison (Wi-Fi, localisation, CarPlay), qui préviennent Totem par Supabase ;
2. le bouton « Éteindre » de la notification « Lampes oubliées » ;
3. l'Accès guidé de l'iPad, sans lequel le code du mode Invité ne protège pas grand-chose (paragraphe 9) ;
4. les deux raccourcis de sa copine, « Mot pour Totem » et « Ajouter aux courses » (paragraphe 10) ;
5. le partage des raccourcis par lien iCloud, leurs QR codes sur l'iPad et le bouton « Ajouter le raccourci » de la PWA (paragraphe 11) ;
6. les réveils de demain : les alarmes de l'iPhone réglées depuis Totem (paragraphe 12).

Aucune valeur réelle dans ce document : `<projet>`, `<clé publishable>` et `<jeton>` sont à remplacer par les tiennes, sur l'iPhone seulement. Ne jamais les committer.

## Le principe en deux phrases

L'iPhone n'a pas de compte Supabase : il appelle deux fonctions dédiées, `record_presence` et `request_all_off`, avec la clé publishable (publique par nature) et un **jeton** que toi seul connais. La base ne garde que l'empreinte du jeton : même quelqu'un qui lirait la base ne pourrait pas le retrouver.

Rien de secret ne quitte l'iPad : le bouton « Éteindre » de la notification ouvre simplement un raccourci de l'iPhone, et c'est ce raccourci qui porte le jeton. La PWA Totem peut aussi appeler la fonction elle-même avec un jeton gardé sur l'iPhone (voir `docs/notifications-iphone.md`).

## 1. Ce qu'il te faut

- Le projet Supabase créé, avec `supabase/migrations/0001_init.sql` appliqué (voir Réglages de Totem, section Supabase), et les migrations suivantes selon les raccourcis voulus (0003 pour ceux de sa copine, 0006 pour les réveils ; ordre dans `supabase/migrations/README.md`).
- L'app **Raccourcis** de l'iPhone (installée d'office) et la **PWA Totem** installée et appairée (voir `docs/notifications-iphone.md`). En secours seulement, jusqu'à la validation de la PWA : l'app **ntfy** (App Store) abonnée au sujet saisi dans Totem, Réglages, Notifications iPhone, canal ntfy.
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
- **Jeton de partage** (raccourcis de sa copine) : afficher des mots signés de son prénom pendant 24 h (5 par 10 minutes au plus) et ajouter des articles à la liste de courses (20 par 10 minutes au plus). Ni effacer, ni piloter la maison, ni lire les mots ou la liste ; seule nuance, la réponse « déjà dans la liste » révèle qu'un article non coché du même nom y figure. Il ne peut pas choisir le nom affiché, qui vient de la ligne du jeton en base.
- **Jeton des réveils** : lire quelles alarmes « Totem » sont prévues demain, donc à quelle heure tu te lèves, ou que tu ne te lèves pas. Ni écrire le choix, ni toucher à l'iPhone : seul ton raccourci règle les alarmes.
- **Le texte d'appairage de la PWA** : il permet d'envoyer des notifications à ton iPhone (pas de les lire : elles sont chiffrées pour lui seul). S'il fuit, touche « Régénérer les clés » dans Totem et réappaire.
- **Le sujet ntfy** (canal de secours, à retirer après validation de la PWA) : il permet de lire tes notifications et de t'en envoyer de fausses. Garde-le long et aléatoire (bouton « Générer un sujet aléatoire » dans Totem) ; s'il fuit, change-le dans Totem et dans l'app ntfy.

En cas de doute : révoque (paragraphe 7), c'est instantané et sans effet sur le reste.

## 9. Mode Invité : verrouiller vraiment l'iPad avec l'Accès guidé

Le code de sortie du mode Invité (Réglages de Totem, Mode invité) ne verrouille que l'écran de Totem. Sans Accès guidé, un invité peut appuyer sur le bouton principal, ouvrir une autre app, le Centre de contrôle ou les Réglages de l'iPad. Totem rouvre bien le mode Invité s'il est relancé, mais tout ce qui est hors de Totem reste accessible. L'Accès guidé, intégré à iPadOS, enferme l'iPad dans Totem jusqu'à ce qu'on tape son propre code.

Sans code de sortie réglé, Totem n'ouvre pas le mode Invité : il renvoie vers la saisie du code (Réglages, Mode invité), et le bouton d'activation reste grisé tant que le code manque (décision 024).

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

## 10. Pour elle : « Mot pour Totem » et « Ajouter aux courses »

Deux raccourcis ordinaires sur l'iPhone de ta copine. Le premier affiche un mot sur l'accueil de Totem, signé de son prénom, pendant 24 heures ; le second ajoute un article à la liste de courses de la page Recettes, avec « par <son prénom> » sous l'article. Les deux marchent aussi avec Siri : « Dis Siri, Mot pour Totem ».

Il faut que `supabase/migrations/0003_partage.sql` soit appliquée en plus de `0001_init.sql` (SQL Editor, coller le fichier, exécuter).

### Son jeton (sur le Mac)

Un seul jeton pour ses deux raccourcis, distinct des tiens : le scope `share` ne donne que ces deux pouvoirs. Génère-le et calcule son empreinte comme au paragraphe 2, puis dans le SQL Editor :

```sql
insert into public.device_tokens (name, scope, token_hash, display_name)
values ('iphone-partage', 'share', decode('<empreinte du jeton de partage>', 'hex'), '<son prénom>');
```

`display_name` est le nom affiché sur Totem (60 caractères au plus) : c'est la base qui le pose sur chaque mot et chaque article, jamais le raccourci. Pour le changer : `update public.device_tokens set display_name = '<prénom>' where name = 'iphone-partage';` (les mots et articles déjà envoyés gardent l'ancien).

Transmets-lui le jeton par AirDrop dans une note, puis efface la note des deux côtés une fois les raccourcis créés.

### « Mot pour Totem »

1. Raccourcis, onglet **Raccourcis**, bouton **+**, nomme-le `Mot pour Totem`.
2. Action **« Demander une entrée »** : type **Texte**, question « Ton mot pour Totem ? ».
3. Action **« Obtenir le contenu de l'URL »** réglée comme au paragraphe 3, avec l'URL `https://<projet>.supabase.co/rest/v1/rpc/post_message` et un corps JSON à deux champs **Texte** : `p_token` = `<jeton de partage>`, `p_text` = la variable **Entrée fournie** (touche le champ, puis choisis-la au-dessus du clavier).
4. Action **« Afficher la notification »** avec le texte « Totem : » suivi de la variable **Contenu de l'URL**.

```json
{"p_token": "<jeton de partage>", "p_text": "Je rentre vers 19 h, je m'occupe du pain."}
```

Réponses : `"envoyé"`, ou `"déjà reçu"` si le même mot a été envoyé il y a moins de 10 minutes (deux appuis). Le mot fait 280 caractères au plus ; retours à la ligne gardés (deux au plus d'affilée), tabulations et espaces insécables changés en espaces, caractères invisibles retirés. Au-delà de 5 mots en 10 minutes, la base refuse avec « trop de mots d'un coup ». Chaque mot reçu efface les messages expirés depuis plus de 7 jours. Sur Totem, un mot de moins de 15 minutes est entouré et marqué « Nouveau », sans son.

### « Ajouter aux courses »

1. Nouveau raccourci `Ajouter aux courses`.
2. **« Demander une entrée »**, texte, « Quel article ? ».
3. **« Définir la variable »** `article` avec **Entrée fournie**.
4. **« Demander une entrée »**, texte, « Quelle quantité ? (facultatif) », et laisse « Réponse par défaut » vide : un champ vide est accepté.
5. **« Obtenir le contenu de l'URL »** : URL `https://<projet>.supabase.co/rest/v1/rpc/add_shopping_item`, corps JSON à trois champs **Texte** : `p_token` = `<jeton de partage>`, `p_name` = la variable `article`, `p_quantity` = **Entrée fournie**.
6. **« Afficher la notification »** avec **Contenu de l'URL**.

```json
{"p_token": "<jeton de partage>", "p_name": "Tomates cerises", "p_quantity": "1 barquette"}
```

Réponses : `"ajouté"`, ou `"déjà dans la liste"` si un article non coché du même nom y est déjà, sans tenir compte des majuscules ni des accents (« creme » trouve « Crème ») : rien n'est ajouté ni modifié, comme quand Totem génère les courses d'une recette. Un article coché compte comme acheté : il est ajouté de nouveau. Libellé de 160 caractères au plus, quantité de 60, sur une ligne. Plus de 20 articles en 10 minutes ou une liste de 300 articles non cochés : refus.

### Tester depuis le Mac

```bash
curl -i -X POST 'https://<projet>.supabase.co/rest/v1/rpc/post_message' \
  -H 'apikey: <clé publishable>' -H 'Content-Type: application/json' \
  -d '{"p_token": "<jeton de partage>", "p_text": "Test du raccourci"}'

curl -i -X POST 'https://<projet>.supabase.co/rest/v1/rpc/add_shopping_item' \
  -H 'apikey: <clé publishable>' -H 'Content-Type: application/json' \
  -d '{"p_token": "<jeton de partage>", "p_name": "Pain"}'
```

Le mot apparaît sur l'accueil en quelques secondes, l'article dans la liste de courses. Révocation : `delete from public.device_tokens where name = 'iphone-partage';` (paragraphe 7).

## 11. Partager les raccourcis : liens iCloud, QR codes et PWA

Totem garde, dans Réglages, **Raccourcis iPhone**, le lien de partage iCloud de chaque raccourci : Totem Arrivée, Totem Départ, Totem Éteindre, Mot pour Totem, Ajouter aux courses, et Réveils de demain (paragraphe 12). Chaque lien renseigné y affiche un QR code, en grand d'un toucher, et la PWA de ton iPhone affiche un bouton « Ajouter le raccourci » par lien (décision 025).

Un lien iCloud est **public** : quiconque l'a peut importer le raccourci. Il ne doit donc contenir ni adresse de projet, ni clé, ni jeton. Ce sont les **questions d'importation** qui s'en chargent : Apple vide les champs concernés dans la copie partagée et les demande à celui qui ajoute le raccourci.

### Préparer un raccourci à partager (une fois par raccourci)

1. Construis le raccourci comme aux paragraphes 4, 5 et 10, avec une différence : place en tête trois actions **« Texte »**, une pour l'adresse du projet (`https://<projet>.supabase.co`), une pour la clé publishable, une pour le jeton. Dans « Obtenir le contenu de l'URL », utilise ces textes comme variables (URL : la variable de l'adresse suivie de `/rest/v1/rpc/...` ; en-tête `apikey` et champ `p_token` : leurs variables).
2. Ouvre le raccourci, touche le bouton d'options (le rond avec un « i » ou les curseurs selon la version), puis **Configuration** en haut, et **Ajouter une question**.
3. Touche le texte de l'adresse, puis saisis la question : « Adresse du projet Supabase (https://...supabase.co) ? ». Recommence pour la clé (« Clé publishable (sb_publishable_...) ? ») et pour le jeton (« Jeton ? »). Laisse la réponse par défaut vide.
4. Touche **OK**. Pour vérifier, « Personnaliser le raccourci » repose les questions : tes réponses remplacent les valeurs actuelles, rien n'est perdu.

Les deux raccourcis de présence partagés envoient `p_source` fixe : **Totem Arrivée** `arrive` + `wifi` (automatisation Wi-Fi « Rejoint »), **Totem Départ** `leave` + `location` (automatisation « Départ » de la maison), suivant le conseil du paragraphe 4. Après l'import, crée l'automatisation et choisis « Exécuter le raccourci » avec le raccourci importé.

### Vérifier qu'aucun secret ne part avec le lien (avant de le donner à Totem)

Apple ne vide **que** les champs qui portent une question d'importation. Un jeton tapé directement dans le corps JSON d'« Obtenir le contenu de l'URL », comme dans les recettes des paragraphes 4, 5 et 10, partirait en clair avec le lien, lisible par quiconque l'a.

1. Copie le lien iCloud (étape suivante) et ouvre-le sur un autre appareil, ou dans Raccourcis sur le Mac, **sans** répondre aux questions (ou en répondant n'importe quoi).
2. Ouvre la copie importée : les trois actions « Texte » doivent être vides (ou contenir ta réponse bidon), et aucun corps JSON, en-tête ou URL ne doit montrer d'adresse de projet, de clé ni de jeton.
3. Supprime ensuite cette copie de test.

Si un jeton apparaît : **ne donne pas ce lien à Totem**. Considère le jeton comme publié, révoque-le (paragraphe 7), crée-en un nouveau (paragraphe 2), corrige le raccourci pour qu'il passe par les questions d'importation, puis repartage-le : Raccourcis crée un nouveau lien.

### Copier le lien et le donner à Totem

1. Sur l'iPhone, dans Raccourcis, appui long sur le raccourci, **Partager**, puis **Copier le lien iCloud**. Le lien a la forme `https://www.icloud.com/shortcuts/<identifiant>`.
2. Sur l'iPad, Totem, Réglages, **Raccourcis iPhone** : colle le lien dans le champ du raccourci (presse-papiers universel, ou AirDrop dans une note). Totem refuse tout autre lien.
3. En bas de la section, **Envoyer la liste à l'iPhone** : une notification « Raccourcis Totem » arrive dans la PWA, qui garde la liste. Il faut le canal PWA (Réglages, Notifications iPhone) et un iPhone appairé. Sans aucun lien saisi, l'envoi retire la liste de la PWA.

La notification expire au bout de 12 heures : si l'iPhone est resté éteint ou hors ligne plus longtemps, elle n'arrive jamais. Si la carte « Raccourcis iPhone » de la PWA ne se remplit pas, renvoie la liste.

Un raccourci modifié garde son ancien lien, qui montre l'ancienne version : repartage-le, colle le nouveau lien et renvoie la liste.

### Ajouter un raccourci sur un iPhone

- **Ton iPhone** : PWA Totem, carte « Raccourcis iPhone », bouton **Ajouter le raccourci**. La page d'Apple s'ouvre dans une vue Safari intégrée à la PWA, puis Raccourcis : réponds aux questions (adresse, clé publishable, jeton) et touche « Ajouter le raccourci ». Si Raccourcis ne s'ouvre pas depuis cette vue, touche **Copier le lien** dans la PWA et colle-le dans Safari, ou scanne le QR code de l'iPad.
- **L'iPhone de ta copine** : Réglages de l'iPad, Raccourcis iPhone, touche le QR code de « Mot pour Totem » (puis la flèche pour « Ajouter aux courses ») ; elle le vise avec l'appareil photo de son iPhone. Elle répond aux questions avec **son** jeton de partage (paragraphe 10), jamais le tien.

### Plus tard : fichiers `.shortcut` signés

Piste notée dans la décision 025 : générer les raccourcis dans le dépôt et les signer sur le Mac (`shortcuts sign --mode anyone`), pour ne plus les recréer à la main. Pas encore fait.

## 12. Réveils de demain

Le soir, sur Totem, tu coches les alarmes du lendemain ; un raccourci de l'iPhone les active et coupe les autres. Totem propose lui-même un choix : rien si demain est en RTT, en CP, à Limoges ou férié (« Demain : RTT »), sinon ton réveil habituel du jour de semaine. Décision 026.

Il faut `supabase/migrations/0006_reveils.sql` appliquée, après 0001 (SQL Editor, coller le fichier, exécuter). 0003 et 0006 peuvent être rejouées dans n'importe quel ordre : chacune n'ajoute son scope à `device_tokens` que s'il manque, sans retirer celui de l'autre.

### Une fois : les alarmes de l'iPhone

1. App **Horloge** de l'iPhone, onglet **Alarmes**, **+** : une alarme par heure utile (7:15, 7:30, 8:00...).
2. Pour chacune, **Libellé** : `Totem 7:15`, exactement : « Totem », une espace, l'heure sans zéro devant (`Totem 7:05`, pas `Totem 07:05`). Répétition : **Jamais** ; le raccourci s'occupe de les allumer chaque soir.
3. Sur l'iPad, Totem, Réglages, **Réveils** : ajoute les mêmes heures (Totem affiche le libellé à recopier), puis le **réveil habituel** de chaque jour de semaine (« Aucun » le week-end si tu veux).

Le raccourci ne touche qu'aux alarmes dont le libellé commence par « Totem » ; les autres alarmes de l'iPhone ne bougent jamais. Une alarme « Totem » que Totem ne connaît pas est coupée.

### Le jeton (sur le Mac)

Un jeton à part, scope `wake` : il ne permet que de lire le choix des réveils. Génère-le et calcule son empreinte comme au paragraphe 2, puis dans le SQL Editor :

```sql
insert into public.device_tokens (name, scope, token_hash)
values ('iphone-reveils', 'wake', decode('<empreinte du jeton des réveils>', 'hex'));
```

### Le raccourci « Réveils de demain »

Nom exact : `Réveils de demain` (c'est celui que la notification ouvre). Actions dans l'ordre :

1. Trois actions **« Texte »** : l'adresse du projet (`https://<projet>.supabase.co`), la clé publishable, le jeton des réveils. Ce seront les trois questions d'importation (paragraphe 11).
2. **« Obtenir le contenu de l'URL »** : URL = variable de l'adresse suivie de `/rest/v1/rpc/get_wake_alarms`, méthode `POST`, en-têtes `apikey` (variable de la clé) et `Content-Type` : `application/json`, corps JSON à un champ **Texte** `p_token` (variable du jeton).
3. **« Obtenir le dictionnaire à partir de »** le **Contenu de l'URL**.
4. **« Obtenir la valeur du dictionnaire »** : clé `statut` dans **Dictionnaire**.
5. **« Si »** **Valeur du dictionnaire** *n'est pas* `ok` : **« Afficher la notification »** « Réveils : aucun choix pour demain, rien n'a changé. », puis **« Arrêter ce raccourci »**. Fin du Si.
6. **« Obtenir la valeur du dictionnaire »** : clé `alarmes` dans **Dictionnaire**, puis **« Définir la variable »** `Alarmes` avec cette valeur.
7. **« Rechercher une alarme »** (catégorie Horloge), filtre **Libellé** *commence par* `Totem`. Depuis iOS 17, cette action remplace « Obtenir toutes les alarmes », qui n'existe plus ([support Apple](https://support.apple.com/fr-fr/111098)) ; le filtre suffit, plus besoin de « Si » dans la boucle. Puis **« Répéter avec chaque élément »** sur les **Alarmes** trouvées. Dans la boucle :
   1. **« Obtenir la valeur du dictionnaire »** : clé = **Élément répété**, propriété **Libellé** ; dictionnaire = la variable `Alarmes`.
   2. **« Si »** **Valeur du dictionnaire** *est* `oui` : l'action qui allume ou éteint une alarme (« Toggle Alarm » dans Raccourcis en anglais ; nom français à vérifier, probablement « Activer/désactiver l'alarme »), réglée sur **Activer**, alarme = **Élément répété**. **Sinon** : la même action réglée sur **Désactiver**. Fin du Si.
8. Après la boucle, **« Obtenir la valeur du dictionnaire »** : clé `actives`, puis **« Afficher la notification »** « Réveils réglés : » suivi de cette valeur (vide : aucun réveil).

Réponse de `get_wake_alarms` :

```json
{"statut": "ok", "jour": "2026-12-09", "alarmes": {"Totem 7:15": "oui", "Totem 7:30": "non", "Totem 8:00": "non"},
 "actives": "Totem 7:15", "defaut": false, "raison": null}
```

`statut` vaut `aucun` si Totem n'a rien posé pour ce jour (iPad éteint toute la journée par exemple) : le raccourci s'arrête au point 5 sans couper aucune alarme. Le jour visé est demain, ou aujourd'hui avant 4 h du matin : lancé à 0 h 30, le raccourci règle encore le matin qui vient. Jeton faux : erreur 401, `statut` absent, le raccourci s'arrête aussi au point 5.

À vérifier sur l'iPhone (noms des actions selon la version d'iOS) : le nom français de l'action « Toggle Alarm » et la propriété **Libellé** de l'élément répété. Si la propriété n'est pas proposée, touche la variable **Élément répété** et choisis-la dans la liste de ses propriétés.

#### Si l'action « Toggle Alarm » échoue

Elle a été signalée défaillante sous iOS 18.3 (alarme introuvable ou inchangée). Variante qui supprime les alarmes « Totem » puis recrée seulement celles du lendemain :

1. Une fois : Raccourcis, **Réglages**, **Avancés**, active **« Autoriser la suppression sans confirmation »**. Sans cela, l'automatisation de 22 h 30 s'arrêterait sur une demande de confirmation.
2. Remplace le point 7 par :
   1. **« Rechercher une alarme »**, filtre **Libellé** *commence par* `Totem`, puis **« Supprimer des alarmes »** sur ces **Alarmes**.
   2. **« Obtenir la valeur du dictionnaire »** : clé `actives`, puis **« Si »** cette valeur *a une valeur* : **« Diviser le texte »** par le séparateur personnalisé `, ` et **« Répéter avec chaque élément »** :
      1. **« Remplacer le texte »** `Totem ` par rien dans **Élément répété** (il reste `7:15`).
      2. **« Créer une alarme »** : heure = **Texte mis à jour**, libellé = **Élément répété**, répétition : aucune.
      Fin du Répéter et du Si.

Les alarmes « Totem » inutiles demain disparaissent de l'app Horloge ; le raccourci recrée chaque soir celles qu'il faut. Une alarme « Totem » réglée à la main (son, rappel d'alarme) perd ces réglages à chaque passage : c'est le prix de cette variante, à réserver au cas où la première ne marche pas.

### Déclenchement immédiat : la notification

Quand tu enregistres un choix qui change quelque chose, Totem envoie une notification « Réveils de demain » à la PWA (« Mercredi 9 décembre : 7:15 »). Touche-la : la PWA s'ouvre sur le message avec le bouton **« Régler les alarmes »**, qui lance le raccourci (`shortcuts://run-shortcut?name=R%C3%A9veils%20de%20demain`). La notification ne porte aucun jeton.

### Filet de sécurité : l'automatisation

Si tu ne touches pas la notification, ou si tu n'as rien choisi, une automatisation applique le choix enregistré (Totem pose chaque jour le choix par défaut tant que tu n'as rien coché) :

1. Raccourcis, onglet **Automatisation**, **+**.
2. **Heure de la journée**, 22:30, **Quotidien** ; ou **Chargeur**, « Est connecté », si tu branches l'iPhone en te couchant. Les deux peuvent coexister : le raccourci est sans effet de bord s'il tourne deux fois.
3. **Exécuter immédiatement**, et décoche **M'avertir lors de l'exécution**.
4. Action **« Exécuter le raccourci »** : `Réveils de demain`.

### Partager et tester

- Partage le raccourci comme au paragraphe 11, vérifie la copie importée, colle le lien dans Totem, Réglages, Raccourcis iPhone, ligne « Réveils de demain ».
- Test depuis le Mac :

```bash
curl -i -X POST 'https://<projet>.supabase.co/rest/v1/rpc/get_wake_alarms' \
  -H 'apikey: <clé publishable>' -H 'Content-Type: application/json' \
  -d '{"p_token": "<jeton des réveils>"}'
```

- Dans le SQL Editor : `select day, enabled, is_default, reason, updated_at from public.wake_alarm_choices order by day desc limit 5;`
- Révocation : `delete from public.device_tokens where name = 'iphone-reveils';` (paragraphe 7).
