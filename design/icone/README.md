# Icône de Totem

Motif : un toit, deux cartes de verre, une lueur. Les SVG sont les sources, les PNG sont leurs exports en 1024 x 1024.

| Fichier | Usage |
| --- | --- |
| `totem-icone-couleur` | Icône de l'app : verre noir, lueur ambre. Carré plein, sans alpha, sans coins arrondis (iOS applique le masque). |
| `totem-icone-mono` | Même icône sans ambre, en niveaux de gris. |
| `totem-icone-blanc` | Glyphe blanc seul, fond transparent, pour fonds sombres. |
| `totem-icone-noir` | Glyphe noir seul, fond transparent, pour fonds clairs. |

Changer les couleurs : dans `couleur` et `mono`, tout est regroupé dans `<defs>` (dégradés `fond`, `verre`, `lisere`, `toit`, `lueur`) plus le halo dans le groupe `lueur-forme`. Dans `blanc` et `noir`, une seule couleur à remplacer.

Réexporter un PNG après modification :

```bash
rsvg-convert -w 1024 totem-icone-couleur.svg -o totem-icone-couleur.png
```
