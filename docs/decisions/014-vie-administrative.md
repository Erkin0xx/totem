# 014 Vie administrative : abonnements, échéances, épargne, vacances scolaires

Date : 8 décembre 2026. Statut : adoptée (lot V2-8).

## Contexte

Le cadrage prévoit quatre cartes pour la page Quotidien : abonnements (prochaines échéances, total mensuel), échéances administratives avec rappel, objectif d'épargne tenu à la main, vacances scolaires de la zone C. Supabase n'est pas encore configuré ; la migration 0004 lui est réservée.

## Décisions

1. **Stockage local** : un fichier `admin-data` (`AdminData`, version 1) dans le `LocalStore` existant, édité sur l'iPad. Modèles `Codable` simples à identifiant `UUID`, prêts pour une synchronisation, sans migration écrite. Lecture tolérante : un champ absent prend sa valeur par défaut, une entrée illisible est écartée sans perdre les autres (`lossyArray`). Dans le simulateur seulement, un fichier absent montre des exemples, écrits à la première modification ; sur l'iPad, la saisie part de zéro.
2. **Abonnements** : montant par échéance et périodicité (mensuelle, annuelle, ou tous les N mois). Total mensuel équivalent des seuls abonnements actifs (annuel divisé par 12, trimestriel par 3). Une échéance connue sert d'ancre, même passée ; l'échéance de rang k est l'ancre plus k périodes calculée depuis l'ancre : le 31 janvier donne le 28 février puis le 31 mars, sans glisser au 28.
3. **Échéances** : libellé, jour, premier rappel (N jours avant ; 0 ou 1 : la veille seulement), récurrence annuelle facultative calculée depuis la date d'origine (un 29 février tombe le 28 les années communes). Notifications iPhone par `services.notifier` : le jour du rappel et la veille, à partir de 9 h. Un rappel manqué (iPad éteint, échéance saisie tard) part dès que possible avant l'échéance ; s'il coïncide avec la veille, seule la veille part. Rien le jour même. Chaque envoi réussi est mémorisé dans `admin-reminders` (clé échéance, jour, type ; oubli après 400 jours) : une seule fois chacun, même après un redémarrage. Un échec d'envoi n'est pas mémorisé et repart au passage suivant. Vérification toutes les 15 min au premier plan, sans réseau, suspendue pendant Bonne nuit.
4. **Épargne** : montant cible, montant actuel saisi, date cible facultative. Effort mensuel = reste à mettre de côté divisé par les mois entamés jusqu'à la date (au moins 1). États : atteint, en cours, sans date, date dépassée. Aucun lien bancaire. Le mode Invité masque déjà toute la page.
5. **Vacances scolaires** : jeu « fr-en-calendrier-scolaire » de data.education.gouv.fr, API Explore v2.1 (Opendatasoft), sans clé, licence ouverte. Requête `records` filtrée sur la zone et les périodes non finies (`end_date >= aujourd'hui`), avec `group_by` : chaque académie de la zone répète les mêmes dates, le regroupement les fusionne (12 lignes pour la zone C au lieu de 60) et reste sous la limite de 100. Dates ramenées à minuit à Paris : `start_date` est le premier jour sans classe, `end_date` le jour de la reprise (exclu). Les vacances d'été des seuls enseignants sont écartées. Une ligne dont la fin égale le début devient un jour (pont de l'Ascension 2027 publié ainsi) ou, pour « Début des vacances d'été », une période dont seul le début est connu (affichée « À partir du... », considérée en cours 60 jours). Noms remis en casse française (« Vacances d'hiver »).
6. **Budget d'appels** : cache `school-holidays-cache` ; lecture au plus une fois par semaine pour une zone, et pas plus d'une tentative toutes les 6 h (réussie ou non). Lecture seulement quand la page Quotidien est regardée (ni écran dédié, ni écran noir, ni Bonne nuit, ni absence), ou au changement de zone dans les Réglages. Zone réglable (`AdminSettings.schoolZone`, `Zone C` par défaut). Nouveau domaine de service `schoolHolidays` avec une démo (dates réelles de la zone C 2026 à 2028).
7. **Interface** : quatre cartes (`LifeAdminCards`) dans une grille simple à deux colonnes posée dans `LifePage`. Édition dans une feuille ouverte depuis chaque carte, et dans la section « Vie administrative » des Réglages (mêmes vues). Montants saisis en texte (virgule ou point) : un champ numérique à format ne rend sa valeur qu'à la validation, et le pavé décimal n'a pas de touche de validation.

## Conséquences

- Les données restent sur l'iPad ; la synchronisation Supabase (migration 0004) reste à écrire, à partir des mêmes modèles.
- Les rappels supposent l'iPad allumé et au premier plan, ce qui est son usage mural.
- Le jeu de données comporte des incohérences ponctuelles (fin égale au début) ; la règle de lecture les tolère sans les corriger.
