# Exploitation

## Lancer Totem sur le Mac

```bash
nvm use            # Node 22
npm ci
cp .env.example .env.local   # tout est optionnel pour commencer
npm run dev        # http://localhost:3000
```

Sans aucune variable, l'app s'ouvre sans code et affiche des donnees d'exemple marquees "Demo".

## Ouvrir Totem sur l'iPad

En mode production, l'app refuse de demarrer sans code : renseigner `TOTEM_PASSCODE` et `TOTEM_SESSION_SECRET`
(`openssl rand -hex 32`) dans `.env.local`.

Mac et iPad sur le meme Wi-Fi : `npm run build && npm run start -- -H 0.0.0.0`, puis sur l'iPad ouvrir
`http://<nom-du-mac>.local:3000` dans Safari et "Sur l'ecran d'accueil". Reglages iPad : verrouillage automatique
sur "Jamais".

## Brancher les services

- Hue : creer l'app "Remote Hue API" sur developers.meethue.com, URL de retour `http://localhost:3000/api/hue/callback`,
  renseigner `HUE_CLIENT_ID` et `HUE_CLIENT_SECRET`, puis Reglages, "Relier Hue".
  La liaison se fait depuis le Mac, sur `http://localhost:3000` (l'origine de l'URL de retour), pas depuis l'iPad.
- Agenda : dans Calendrier iCloud, partager le calendrier en "Calendrier public" et coller le lien dans `CALENDAR_ICS_URL`.
- Supabase : voir `docs/decisions/004-sans-supabase-pour-linstant.md`.

## Comptes

| Service | Proprietaire | Etat |
| --- | --- | --- |
| GitHub | Erkin0xx | depot a creer |
| Supabase | a definir | en attente |
| Vercel | a definir | pas encore |
| Hue developers | a creer | pas encore |
