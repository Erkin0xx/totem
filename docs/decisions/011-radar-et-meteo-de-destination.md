# 011 Météo plus : radar RainViewer et météo de destination

Date : 8 décembre 2026. Statut : adoptée.

## Contexte

Le lot V2-4 ajoute à la page Météo un radar de pluie et la météo des destinations Waze. Pas de serveur, pas de clé à fournir, l'iPad tourne en permanence sur l'IP de la maison, et l'A10 doit rester fluide.

RainViewer a réduit son offre gratuite le 1er janvier 2026 (FAQ de transition, et `weather-maps.json` réel relu le 8 décembre 2026) : zoom 7 au plus, schéma Universal Blue seul, 2 heures d'images passées toutes les 10 minutes, plus de prévision immédiate (`nowcast` vide) ni de satellite, usage personnel avec attribution. RainViewer ne publie aucune limite officielle de requêtes : le chiffre de 100 par minute et par IP qui circule n'est pas garanti. Au-delà du zoom 7, le serveur répond 200 avec une image « Zoom Level Not Supported » au lieu d'une erreur. L'offre reste suffisante : aucune autre source n'est nécessaire.

## Décisions

1. **Source radar** : `https://api.rainviewer.com/public/weather-maps.json`, puis tuiles `{host}{path}/512/{z}/{x}/{y}/2/1_1.png` (Universal Blue, lissage, neige distinguée). Hôte lu dans la réponse, accepté seulement en `https://`, sinon `tilecache.rainviewer.com`. Délai de 8 s par requête. Attribution « Radar RainViewer » affichée sous la carte, avec un lien vers rainviewer.com comme le demande la FAQ.
2. **Zoom** : jamais de tuile demandée au-delà du zoom 7 (`RainViewer.tileURL` renvoie nil). Pour un zoom plus profond, la tuile parente de zoom 7 est découpée et agrandie sur l'iPad (`RadarTiles.source`, `RadarImage.crop`, CoreGraphics hors du fil principal). La carte est bornée à environ zoom 10 au plus près, où l'agrandissement n'apporte plus rien, et s'ouvre sur 250 km autour de la maison.
3. **Images** : les 6 plus récentes, espacées de 10 minutes (une heure de déplacement), puis la prévision immédiate si RainViewer la rétablit. Radar présenté comme ancien si la dernière image a plus de 30 minutes.
4. **Budget de tuiles** : 60 par minute glissante, nettement sous le chiffre officieux, car aucune limite n'est publiée et l'IP est partagée avec la maison. Au-delà, la tuile reste vide (aucune attente, donc aucun appel qui partirait après qu'on a quitté la page) et la carte affiche « Radar incomplet ». Cache mémoire borné à 8 Mo, découpes comprises, vidé sur avertissement mémoire et dès que la page devient inactive ; appels simultanés dédoublonnés ; tuile en échec non redemandée pendant une minute (MapKit la redemande à chaque redessin). Mesuré dans le simulateur : 36 tuiles à l'ouverture de l'onglet (6 images de 6 tuiles), rien ensuite tant que la carte ne bouge pas.
5. **Rafraîchissement** : la liste d'images est relue au plus toutes les 10 minutes, une minute d'attente après un échec (« Réessayer » annonce l'heure du prochain essai), et seulement quand la page Météo est à l'écran (pas de Veille, Bonne nuit, écran noir ni application en arrière-plan : `WeatherExtrasVisibility`). Hors de ces conditions, la `MKMapView` n'existe pas : un simple fond la remplace, et les appels de tuiles en cours sont annulés.
6. **Animation** : `MKMapView` avec une `MKTileOverlay` par image, toutes posées d'emblée ; l'animation ne change que l'opacité des couches, sans nouvel appel. Lancée au toucher (« Animer »), 3 boucles puis arrêt sur l'image la plus récente, jamais de boucle infinie ; la page cachée l'arrête. SwiftUI `Map` ne sait pas poser de tuiles sur iOS 17.
7. **Destinations** : destinations Waze des Réglages dans leur ordre, puis une ville saisie dans les Réglages (« Ville en plus », recherche par nom avec le géocodage Open-Meteo sans clé). Doublons à moins d'environ 1 km écartés, 6 lieux au plus. Aujourd'hui et demain : températures, pluie, vent et rafales au-dessus de 50 km/h.
8. **Appel groupé** : un seul appel Open-Meteo pour tous les lieux (`latitude=a,b&longitude=c,d`, 3 jours pour passer minuit). Open-Meteo répond un tableau pour plusieurs lieux et un objet pour un seul, les deux sont lus. Même politique que la météo principale : 15 minutes, une minute d'attente après un échec, plus la condition de page visible. Un changement de lieux rend le cache caduc, y compris pendant un appel : un tour de plus part à sa fin. Dernières prévisions gardées sur disque pour l'affichage hors ligne ; trop anciennes pour aujourd'hui et demain, la ligne dit « Pas de prévision récente ».
9. **Interface** : second onglet « Radar et destinations » sur la page Météo, sélecteur dans l'en-tête, retour sur « Prévisions » quand on quitte la page. Radar et destinations suivent le mode (démo ou réel) du domaine Météo. En démo, tuiles dessinées sur l'iPad (une bande de pluie qui arrive sur la maison en 20 minutes) et trois villes d'exemple tant qu'aucune destination Waze n'est réglée.

## Conséquences

- Aucune clé à fournir. Si RainViewer ferme encore son offre, seul `RainViewer` et `RainViewerTileLoader` sont à remplacer derrière `RadarService`.
- Ne jamais demander de tuile hors de `RainViewerTileLoader` : il porte le budget et le cache.
- Si RainViewer publie un jour une limite, ajuster `RadarRequestBudget.limit`.
- À vérifier sur l'iPad : fluidité de la carte et de l'animation sur l'A10.
