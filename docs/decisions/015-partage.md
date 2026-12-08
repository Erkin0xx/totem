# 015 Partage : mots et courses depuis son iPhone, dates importantes

Date : 8 décembre 2026. Statut : adoptée (lot V2-6).

## Contexte

Sa copine doit pouvoir afficher un mot sur Totem et ajouter un article aux courses depuis son iPhone, sans compte Supabase. Totem doit aussi rappeler les dates importantes (anniversaire de rencontre...) une semaine avant, avec une idée demandée à Claude. Aucun serveur, aucun APNs. Les tables `messages` (avec `author`) et `shopping_items` existent depuis 0001 ; seuls le compte d'Erki et les RPC à jeton y écrivent.

## Décisions

1. **Deux RPC sur le modèle de `record_presence`** (`supabase/migrations/0003_partage.sql`) : `post_message(p_token, p_text)` et `add_shopping_item(p_token, p_name, p_quantity)`, `security definer`, `search_path` vide, droits retirés à `public`, `anon` et `authenticated` puis accordés à `anon` seul. Appel avec la clé publishable et un jeton dont seule l'empreinte SHA-256 est en base.
2. **Un scope `share` dédié** dans `device_tokens`, un seul jeton pour ses deux raccourcis, distinct de ceux d'Erki. L'auteur est le `display_name` de la ligne du jeton (contrainte : obligatoire pour ce scope), lu par `private.device_token_author` ; l'appelant ne peut jamais le fournir.
3. **Nettoyage côté base** : retours chariot unifiés, caractères de contrôle et marques de direction Unicode retirés, espaces répétés réduits. Mot de 280 caractères au plus (une ou deux lignes de bandeau), visible 24 h. Article : contrats de Totem (160 et 60 caractères), sur une ligne. Texte brut borné avant les expressions régulières. Aucun SQL dynamique.
4. **Anti-rafale simple, compté sur l'auteur**, sous verrou consultatif comme les RPC de 0001 : un mot identique reçu moins de 10 minutes après est ignoré (« déjà reçu »), plus de 5 mots ou 20 articles en 10 minutes sont refusés (statut HTTP 429 par le code PostgREST `PT429`), liste plafonnée à 300 articles non cochés (`PT409`).
5. **Dédoublonnage des courses : la règle de Totem** (`ShoppingListBuilder`) : un article non coché de même libellé, sans casse ni accents, est déjà dans la liste ; rien n'est ajouté ni modifié. La clé SQL (`private.shopping_match_key`) utilise `translate` plutôt que l'extension `unaccent`, qui transformerait « œ » en « oe » contrairement à Totem ; un test vérifie que la table de correspondance donne la même clé que `String.matchKey`.
6. **Colonne `shopping_items.author`** (nulle pour Totem et les recettes), lue de façon tolérante : avant la migration, la colonne absente vaut nil. Affichée « par Léa » sous l'article. Le mot s'affiche avec son auteur dans le bandeau existant, deux lignes au plus.
7. **Alerte discrète** : un mot de moins de 15 minutes est entouré et marqué « Nouveau » sur l'accueil. Pas de son : un mot peut arriver la nuit.
8. **Dates importantes locales** (fichier `important-dates`, éditées dans Réglages, Partage et dates) : libellé, jour, récurrence annuelle, personne. Le 29 février annuel tombe le 28 février les années non bissextiles. Carte sur la page Quotidien, carte « Bientôt » pour l'accueil les 7 jours avant.
9. **Une seule notification par occurrence** : fenêtre ouverte 7 jours avant à 9:00 et fermée au début du jour J, envois entre 9:00 et 21:00 seulement, clé d'occurrence persistée (`important-dates-reminders`) avant et après l'envoi. Échec d'envoi : nouvel essai au plus toutes les 30 minutes tant que la fenêtre est ouverte. Plusieurs dates dues ensemble : une notification groupée. Première vérification une minute après le lancement, le temps que la session Supabase s'ouvre.
10. **Idée demandée à Claude par la table `commands`** : action `claude.idea`, source `totem`. C'est une extension additive du contrat (`docs/commandes-claude.md`, « Demandes de Totem à Claude ») : le `CommandRunner` ignore toute action `claude.*`, Claude termine la ligne (`done` et l'idée dans `result`). Totem lit la réponse par le temps réel et, à défaut, relit la ligne au plus une fois par heure ; il affiche l'idée et l'envoie une fois à l'iPhone. Sans Supabase, le rappel est une simple notification. Une demande sans réponse après la date passe à `expired`.

## Conséquences

- Erki crée le jeton de sa copine et insère son empreinte avec son prénom (`docs/raccourcis.md`, paragraphe 10) ; il programme une tâche de Claude qui répond aux demandes en attente.
- Un jeton de partage volé permet d'afficher des mots signés de son prénom et de remplir la liste de courses, dans les limites ci-dessus ; rien d'autre. Révocation immédiate en supprimant la ligne.
- La contrainte des scopes de `device_tokens` est remplacée : une migration ultérieure qui ajoute un scope doit reprendre la liste complète (`presence`, `all_off`, `share`).
- Une idée arrive sur l'iPhone sans délai garanti : elle dépend de la tâche planifiée de Claude.
- Migration relue à la main et par des tests mécaniques (droits, `search_path`, absence de SQL dynamique, longueurs alignées sur `Contract`), jamais exécutée : aucun Postgres sur le Mac ni projet Supabase.
