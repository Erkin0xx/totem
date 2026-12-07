# 002 Profil de rendu

Date : 2026-12-06. Statut : acceptee.

Profil A du socle : Next complet avec Route Handlers. Le navigateur n'appelle que `/api` ; le serveur appelle Hue,
Open-Meteo et le flux ICS. Les secrets OAuth restent cote serveur. L'interface est une app cliente qui interroge
ces routes ; il n'y a aucune page publique, donc ni SEO ni ISR.
